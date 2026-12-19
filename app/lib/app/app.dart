import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../bootstrap.dart';
import '../core/brand/app_brand.dart';
import '../design/app_theme.dart';
import '../design/system_ui.dart';
import '../design/theme_mode_controller.dart';
import '../features/plus/application/plus_controller.dart';
import '../features/plus/application/plus_scope.dart';
import '../features/plus/plus_dependencies.dart';
import '../features/tracking/application/active_hike_session_store.dart';
import '../features/tracking/application/tracking_controller.dart';
import '../infrastructure/notifications/push_notification_overlay.dart';
import '../infrastructure/tracking/android_foreground_tracking_backend.dart';
import 'router.dart';

class NamaApp extends StatelessWidget {
  const NamaApp({
    super.key,
    required this.config,
    this.themeController,
    this.plusController,
  });

  final AppConfig config;

  /// Disuntikkan untuk uji; produksi memakai [ThemeModeController.instance].
  final ThemeModeController? themeController;

  /// Disuntikkan untuk uji; produksi memakai [PlusDependencies.controller].
  final PlusController? plusController;

  @override
  Widget build(BuildContext context) {
    final controller = themeController ?? ThemeModeController.instance;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, child) => PlusScope(
        controller: plusController ?? PlusDependencies.controller,
        child: MaterialApp.router(
          title: AppBrand.name,
          debugShowCheckedModeBanner: config.flavor != Flavor.prod,
          theme: hiqeoLightTheme,
          darkTheme: hiqeoDarkTheme,
          themeMode: controller.mode,
          themeAnimationDuration: const Duration(milliseconds: 320),
          themeAnimationCurve: Curves.easeOutCubic,
          routerConfig: hiqeoRouter,
          // Ikon status dan navigasi mengikuti tema aktif di semua rute,
          // termasuk Peta yang peta terangnya diredam di mode malam.
          builder: (context, child) => HiqeoSystemUiRegion(
            brightness: Theme.of(context).brightness,
            child: _ActiveHikeLifecycleHost(
              router: hiqeoRouter,
              child: PushNotificationOverlayHost(
                router: hiqeoRouter,
                child: child ?? const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Menangani warm resume dari background serta ketukan notifikasi foreground
/// di luar siklus HiqeoShell (termasuk saat user berada di Beranda/Lacak).
class _ActiveHikeLifecycleHost extends StatefulWidget {
  const _ActiveHikeLifecycleHost({
    required this.router,
    required this.child,
  });

  final GoRouter router;
  final Widget child;

  @override
  State<_ActiveHikeLifecycleHost> createState() =>
      _ActiveHikeLifecycleHostState();
}

class _ActiveHikeLifecycleHostState extends State<_ActiveHikeLifecycleHost>
    with WidgetsBindingObserver {
  StreamSubscription<void>? _notifTapSub;
  bool _wasBackgrounded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    TrackingNotificationBridge.instance.initialize();
    _notifTapSub = TrackingNotificationBridge.instance.taps.listen((_) {
      unawaited(_handleForegroundNotificationTap());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _wasBackgrounded = true;
      return;
    }
    if (state == AppLifecycleState.resumed && _wasBackgrounded) {
      _wasBackgrounded = false;
      ActiveHikeSessionStore.instance.clearUserLeftMapFlag();
      unawaited(_handleWarmResume());
    }
  }

  Future<void> _handleWarmResume() async {
    if (!mounted) return;
    await TrackingController.instance.refreshPermissionsAndResume();
    if (!mounted) return;
    final openedHike = await reopenActiveHikeMap(
      widget.router,
      onSyncActiveRoute: TrackingController.instance.setActiveRoute,
      forceIgnoreLeftFlag: true,
    );
    if (openedHike || !mounted) return;
    final tracking = TrackingController.instance;
    if ((tracking.isRecording || tracking.isPaused) &&
        tracking.isJoggingSession) {
      final path = widget.router.routeInformationProvider.value.uri.path;
      if (path != '/lacak/jogging' && path != '/sos') {
        unawaited(widget.router.push('/lacak/jogging'));
      }
    }
  }

  Future<void> _handleForegroundNotificationTap() async {
    if (!mounted) return;
    ActiveHikeSessionStore.instance.clearUserLeftMapFlag();
    await TrackingController.instance.refreshPermissionsAndResume();
    if (!mounted) return;
    final openedHike = await reopenActiveHikeMap(
      widget.router,
      onSyncActiveRoute: TrackingController.instance.setActiveRoute,
      forceIgnoreLeftFlag: true,
    );
    if (openedHike || !mounted) return;
    final tracking = TrackingController.instance;
    if (tracking.isRecording || tracking.isPaused) {
      final targetRoute = tracking.isJoggingSession
          ? '/lacak/jogging'
          : '/lacak/hiking';
      final path = widget.router.routeInformationProvider.value.uri.path;
      if (path != targetRoute && path != '/peta/jalur' && path != '/sos') {
        unawaited(widget.router.push(targetRoute));
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_notifTapSub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
