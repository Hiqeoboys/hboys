import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../design/widgets/nav_bar_visibility.dart';
import '../../features/safety/presentation/widgets/nearby_sos_modal_overlay.dart';
import '../../features/social/data/community_service.dart';
import '../../features/social/data/social_unread_store.dart';
import 'push_notification_service.dart';

const Set<String> _kShellBranchPaths = <String>{
  '/beranda',
  '/peta',
  '/lacak',
  '/grup',
  '/profil',
};

/// Melakukan navigasi otomatis saat notifikasi perangkat diketuk (dari
/// foreground, background, maupun terminated state) melalui shell/router utama
/// agar Floating Bottom Navbar tetap utuh.
void dispatchPushNavigation(
  GoRouter router,
  InAppPushNotification notif, {
  BuildContext? dialogContext,
}) {
  final sosMode = notif.rawData['sos_mode']?.trim().toLowerCase();
  final hasCoordsOrArea = notif.rawData['lat']?.isNotEmpty == true ||
      notif.rawData['mountain_name']?.isNotEmpty == true;
  final isNearbySos = notif.type == 'sos_nearby' ||
      ((notif.type == 'sos' || notif.type == 'sos_alert') &&
          (sosMode == 'nearby' || hasCoordsOrArea));
  if (isNearbySos) {
    final modalCtx = (dialogContext != null && dialogContext.mounted)
        ? dialogContext
        : router.routerDelegate.navigatorKey.currentContext;
    if (modalCtx != null && modalCtx.mounted) {
      unawaited(showNearbySosModalOverlay(modalCtx, notif));
    }
    return;
  }

  final rootNav = router.routerDelegate.navigatorKey.currentState;
  if (rootNav != null) {
    rootNav.popUntil((route) => route.settings is Page || route.isFirst);
  }
  NavBarVisibilityController.instance.reset();

  void pushOverShell(String location) {
    final currentPath = router.routerDelegate.currentConfiguration.uri.path;
    if (!_kShellBranchPaths.contains(currentPath)) {
      router.go('/beranda');
    }
    router.push(location);
  }

  switch (notif.type) {
    case 'community_chat':
    case 'community_mention':
      unawaited(SocialUnreadStore.instance.refresh());
      unawaited(CommunityService.instance.loadCommunities());
      final cid = notif.communityId ?? notif.targetId;
      if (cid != null && cid.isNotEmpty) {
        PushNotificationService.instance.queueSocialIntent(
          SocialNavigationTargetKind.communityRoom,
          cid,
          messageId: notif.messageId,
        );
      }
      router.go('/grup');

    case 'friend_request':
      pushOverShell('/teman');

    case 'sos':
    case 'sos_alert':
      pushOverShell('/sos');

    case 'emergency_contact_request':
      router.go('/profil');

    default:
      switch (notif.route) {
        case '/teman':
          pushOverShell('/teman');
        case '/sos':
          pushOverShell('/sos');
        case '/siap-naik':
          pushOverShell('/siap-naik');
        case '/notifikasi':
          pushOverShell('/notifikasi');
        case '/profil':
          router.go('/profil');
        case '/grup':
          router.go('/grup');
        default:
          router.go('/beranda');
      }
  }
}

class _PushOverlayScope extends InheritedWidget {
  const _PushOverlayScope({required super.child});

  @override
  bool updateShouldNotify(_PushOverlayScope oldWidget) => false;
}

/// Penampung global tanpa overlay visual yang menangani ketukan notifikasi
/// perangkat (dari foreground, background, maupun terminated state) melalui
/// [GoRouter] utama agar Floating Bottom Navbar tetap utuh.
class PushNotificationOverlayHost extends StatefulWidget {
  const PushNotificationOverlayHost({
    super.key,
    required this.router,
    required this.child,
  });

  final GoRouter router;
  final Widget child;

  static bool isActiveIn(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_PushOverlayScope>() != null;

  @override
  State<PushNotificationOverlayHost> createState() =>
      _PushNotificationOverlayHostState();
}

class _PushNotificationOverlayHostState
    extends State<PushNotificationOverlayHost> {
  StreamSubscription<InAppPushNotification>? _tapSub;

  @override
  void initState() {
    super.initState();
    final service = PushNotificationService.instance;
    _tapSub = service.onNotificationTap.listen(_handleTap);

    final currentPath = widget.router.routerDelegate.currentConfiguration.uri.path;
    if (currentPath != '/splash') {
      final initial = service.takePendingInitialTap();
      if (initial != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _handleTap(initial);
        });
      }
    }
  }

  @override
  void dispose() {
    unawaited(_tapSub?.cancel());
    super.dispose();
  }

  void _handleTap(InAppPushNotification notif) {
    if (!mounted) return;
    final navContext = widget.router.routerDelegate.navigatorKey.currentContext;
    dispatchPushNavigation(
      widget.router,
      notif,
      dialogContext: navContext,
    );
  }

  @override
  Widget build(BuildContext context) {
    return _PushOverlayScope(child: widget.child);
  }
}
