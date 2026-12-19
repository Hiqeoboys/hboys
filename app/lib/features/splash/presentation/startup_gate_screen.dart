import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';

import '../../../core/brand/app_brand.dart';
import '../../../core/config/hiqeo_api_config.dart';
import '../../../design/app_theme.dart';
import '../../../design/glass/glass_config.dart';
import '../../../design/system_ui.dart';
import '../../../design/theme_mode_controller.dart';
import '../../../design/tokens.dart';
import '../../../infrastructure/auth/active_account_scope.dart';
import '../../../infrastructure/cache/avatar_disk_cache.dart';
import '../../../infrastructure/cache/media_cache_manager.dart';
import '../../../infrastructure/cache/offline_account_cache.dart';
import '../../../infrastructure/notifications/push_notification_overlay.dart';
import '../../../infrastructure/notifications/push_notification_service.dart';
import '../../../infrastructure/api/hiqeo_backend_services.dart';
import '../../../infrastructure/tracking/android_foreground_tracking_backend.dart';
import '../../../infrastructure/tracking/tracking_foreground_service.dart';
import '../../home/beranda_page.dart';
import '../../map/application/offline_map_access_guard.dart';
import '../../map/data/mountain_catalog_repository.dart';
import '../../map/domain/map_package.dart';
import '../../plus/plus_dependencies.dart';
import '../../preparation/application/packing_list_store.dart';
import '../../shell/hiqeo_shell.dart';
import '../../social/data/chat_mute_service.dart';
import '../../tracking/application/active_hike_session_store.dart';
import '../../tracking/application/tracking_controller.dart';

/// Lapisan 3 startup lokal-first: latar Obsidian `#080B12` dan ikon 1:1
/// `logo_light_transparent.webp` sejajar dengan Native Android/iOS Splash agar serah-terima
/// OS -> Flutter mulus tanpa distorsi maupun lompatan ukuran.
///
/// Seluruh inisialisasi inti dan preload cache lokal dijalankan paralel dalam
/// satu `Future.wait` (tanpa panggilan jaringan online), lalu sinkronisasi server
/// berjalan asinkron di latar setelah pengguna masuk ke Beranda.
class StartupGateScreen extends StatefulWidget {
  const StartupGateScreen({
    super.key,
    this.initializer,
    this.minimumDuration = defaultMinimumDuration,
    this.onReady,
    this.onPostEntrySync,
  });

  static const Duration defaultMinimumDuration = Duration(milliseconds: 650);
  static const String logoAssetPath = 'assets/brand/logo_light_transparent.webp';
  static const double logoExtent = 188;

  /// Kait uji: menggantikan paket inisialisasi lokal bawaan.
  final Future<void> Function()? initializer;

  /// Batas durasi tampil minimum (bawaan 650 ms agar mulus di layar 120Hz).
  final Duration minimumDuration;

  /// Kait uji: menggantikan navigasi ke Beranda.
  final VoidCallback? onReady;

  /// Kait uji: menggantikan sinkronisasi online latar setelah masuk Beranda.
  final VoidCallback? onPostEntrySync;

  @override
  State<StartupGateScreen> createState() => _StartupGateScreenState();
}

class _StartupGateScreenState extends State<StartupGateScreen> {
  final Completer<void> _minimumDone = Completer<void>();
  Timer? _minimumTimer;
  final Set<Timer> _safeRunTimers = <Timer>{};
  bool _logoPrecached = false;

  @override
  void initState() {
    super.initState();
    if (widget.minimumDuration <= Duration.zero) {
      _minimumDone.complete();
    } else {
      _minimumTimer = Timer(widget.minimumDuration, () {
        if (!_minimumDone.isCompleted) _minimumDone.complete();
      });
    }
    unawaited(_runStartupGate());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_logoPrecached) {
      _logoPrecached = true;
      unawaited(
        precacheImage(
          const AssetImage(StartupGateScreen.logoAssetPath),
          context,
          onError: (_, __) {},
        ),
      );
    }
  }

  Future<void> _runStartupGate() async {
    final customInit = widget.initializer;
    if (customInit != null) {
      await Future.wait<void>(<Future<void>>[
        _safeRun(customInit),
        _minimumDone.future,
      ]);
    } else {
      await Future.wait<void>(<Future<void>>[
        // (a) Hidrasi akun harus selesai dulu sebelum Beranda membaca ringkasan
        // sesi terakhir agar ActiveAccountScope sudah terisi saat cold start.
        _safeRun(() async {
          await _initCoreServicesAndAccountCache();
          await PlusDependencies.controller.loadCached();
          if (HiqeoBackendServices.isAvailable &&
              !HiqeoBackendServices.isSignedIn &&
              ActiveAccountScope.currentUserId() == null) {
            await PlusDependencies.controller.clearAccountPlus();
          }
          await OfflineMapAccessGuard.instance.ensureLoaded();
          await _recoverTrackingAndPreloadLastTrip();
        }),
        _safeRun(_initFirebaseAndLocalNotifications),
        _safeRun(_initDeviceAndTheme),
        // (b) Preload katalog GPX gunung & jalur, & rencana.
        _safeRun(() => MountainCatalogRepository.instance.loadPacks()),
        _safeRun(_preloadHikePlanAndPurgeLegacyPrefs),
        // (c) Durasi minimum 650 ms agar transisi tenang dan halus pada layar 120Hz.
        _minimumDone.future,
      ]);
    }
    if (!mounted) return;

    // Keputusan navigasi cukup dari sesi lokal (offline-first, tanpa auth.getUser()).
    final hasLocalSession = HiqeoBackendServices.hasLocalSession;
    ActiveHikeSession? restoredActiveHike;
    ({MountainMapPackage package, MapTrail? trail})? restoredTarget;
    if (customInit == null && widget.onReady == null) {
      try {
        await TrackingNotificationBridge.instance.consumePendingColdStartTap();
      } catch (_) {}
      try {
        restoredActiveHike = await ActiveHikeSessionStore.instance.load(
          expectedOwnerUserId: ActiveAccountScope.currentUserId(),
        );
        if (restoredActiveHike == null &&
            (TrackingController.instance.isRecording ||
                TrackingController.instance.isPaused) &&
            !TrackingController.instance.isJoggingSession) {
          final activeDb =
              await TrackingController.instance.repository?.findActiveSession();
          final ctrl = TrackingController.instance;
          final mId = ctrl.activeMountainId ?? activeDb?.mountainId ?? '';
          final mName =
              ctrl.activeMountainName ?? activeDb?.mountainName ?? '';
          if (mId.isNotEmpty || mName.isNotEmpty) {
            restoredActiveHike = ActiveHikeSession(
              isActiveHike: true,
              mountainId: mId.isNotEmpty ? mId : mName.toLowerCase(),
              mountainName: mName.isNotEmpty ? mName : mId,
              routeId: ctrl.activeTrailId ?? activeDb?.trailId,
              trailName: ctrl.activeTrailName ?? activeDb?.trailName,
              mode: ActiveHikeMode.ascent,
              startedAtUtc: activeDb?.startedAtUtc ??
                  ctrl.sessionStartedAtUtc ??
                  DateTime.now().toUtc(),
              isRecording: !ctrl.isPaused,
              allowStartAscent: true,
              ownerUserId:
                  activeDb?.ownerUserId ?? ActiveAccountScope.currentUserId(),
              sessionId: activeDb?.id ?? ctrl.currentSessionId,
            );
          }
        }
        if (restoredActiveHike != null && restoredActiveHike.isActiveHike) {
          restoredTarget = await resolveActiveHikeTarget(restoredActiveHike)
              .timeout(const Duration(seconds: 5));
        }
      } catch (_) {}
      if (!mounted) return;
    }

    final onReady = widget.onReady;
    if (onReady != null) {
      onReady();
    } else if (restoredActiveHike != null && restoredActiveHike.isActiveHike) {
      ActiveHikeSessionStore.instance.clearUserLeftMapFlag();
      if (restoredActiveHike.mode == ActiveHikeMode.ascent) {
        TrackingController.instance.setActiveRoute(
          mountainId:
              restoredTarget?.package.id ?? restoredActiveHike.mountainId,
          mountainName:
              restoredTarget?.package.name ?? restoredActiveHike.mountainName,
          trailName: restoredTarget?.trail?.name ?? restoredActiveHike.trailName,
          trailId: restoredTarget?.trail?.id ?? restoredActiveHike.routeId,
        );
      }
      context.go(
        '/peta/jalur',
        extra: <String, dynamic>{
          'package': restoredTarget?.package,
          'trail': restoredTarget?.trail,
          'allowStartAscent': restoredActiveHike.allowStartAscent,
          'restoredActiveHike': restoredActiveHike,
          'initialDescentMode':
              restoredActiveHike.mode == ActiveHikeMode.descent,
          'initialDirection': restoredActiveHike.mode,
        },
      );
      final initialUrgentPush =
          PushNotificationService.instance.takePendingInitialTap();
      if (initialUrgentPush != null && initialUrgentPush.isUrgent) {
        final router = GoRouter.of(context);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          dispatchPushNavigation(
            router,
            initialUrgentPush,
            dialogContext: router.routerDelegate.navigatorKey.currentContext,
          );
        });
      }
    } else {
      context.go('/beranda');
      final tracking = TrackingController.instance;
      if (tracking.isRecording || tracking.isPaused) {
        final targetRoute = tracking.isJoggingSession
            ? '/lacak/jogging'
            : '/lacak/hiking';
        final router = GoRouter.of(context);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final currentPath =
              router.routeInformationProvider.value.uri.path;
          if (currentPath != targetRoute &&
              currentPath != '/peta/jalur' &&
              currentPath != '/sos') {
            unawaited(router.push(targetRoute));
          }
        });
      }
      final initialPush =
          PushNotificationService.instance.takePendingInitialTap();
      if (initialPush != null) {
        final router = GoRouter.of(context);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          dispatchPushNavigation(
            router,
            initialPush,
            dialogContext: router.routerDelegate.navigatorKey.currentContext,
          );
        });
      }
    }

    // Sinkronisasi online berjalan sekali via HiqeoShell (atau langsung bila
    // navigasi langsung masuk ke /peta/jalur melewati shell).
    final postSync = widget.onPostEntrySync;
    if (postSync != null) {
      postSync();
    } else if (customInit == null &&
        restoredActiveHike != null &&
        restoredActiveHike.isActiveHike) {
      HiqeoShell.ensurePostStartupSync(hasLocalSession: hasLocalSession);
    }
  }

  Future<void> _safeRun(Future<void> Function() task) async {
    final done = Completer<void>();
    late final Timer timer;
    timer = Timer(const Duration(seconds: 5), () {
      _safeRunTimers.remove(timer);
      if (!done.isCompleted) done.complete();
    });
    _safeRunTimers.add(timer);
    unawaited(() async {
      try {
        await task();
      } on Object {
        // Galat atau batas waktu inisialisasi lokal tidak boleh menahan startup gate.
      } finally {
        timer.cancel();
        _safeRunTimers.remove(timer);
        if (!done.isCompleted) done.complete();
      }
    }());
    await done.future;
  }

  Future<void> _initCoreServicesAndAccountCache() async {
    await MediaCacheManager.instance.ensureCacheUpToDate();
    await AvatarDiskCache.instance.init();
    await HiqeoApiConfig.loadEnv();
    final mapboxToken = HiqeoApiConfig.mapboxAccessToken;
    if (mapboxToken.isNotEmpty &&
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      MapboxOptions.setAccessToken(mapboxToken);
    }
    await HiqeoBackendServices.initialize();
    await HiqeoBackendServices.warmUpLocalAccountCache();
  }

  Future<void> _initFirebaseAndLocalNotifications() async {
    await ChatMuteService.instance.ensureLoaded(forceReload: true);
    await PushNotificationService.instance.initializeFirebase();
    await PushNotificationService.instance.initializeLocalNotifications();
  }

  Future<void> _initDeviceAndTheme() async {
    if (!kIsWeb && Platform.isAndroid) {
      TrackingForegroundService.initialize();
    }
    await Future.wait<void>(<Future<void>>[
      _safeRun(GlassConfig.detectFromDevice),
      _safeRun(ThemeModeController.instance.load),
    ]);
  }

  Future<void> _preloadHikePlanAndPurgeLegacyPrefs() async {
    await SqliteOfflineAccountCache.purgeLegacyGroupAndMeshPrefs();
    await GroupHikePlanStore.instance.load();
  }

  Future<void> _recoverTrackingAndPreloadLastTrip() async {
    await TrackingController.instance.initialize();
    await BerandaPage.preloadLastTrip(
      repository: TrackingController.instance.repository,
    );
  }

  @override
  void dispose() {
    for (final timer in _safeRunTimers.toList(growable: false)) {
      timer.cancel();
    }
    _safeRunTimers.clear();
    _minimumTimer?.cancel();
    if (!_minimumDone.isCompleted) _minimumDone.complete();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const dark = HiqeoColors.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: hiqeoOverlayStyle(Brightness.dark),
      child: Theme(
        data: hiqeoDarkTheme,
        child: Scaffold(
          backgroundColor: dark.background,
          body: Center(
            child: Semantics(
              label: AppBrand.name,
              image: true,
              child: SizedBox.square(
                dimension: StartupGateScreen.logoExtent,
                child: Image.asset(
                  StartupGateScreen.logoAssetPath,
                  width: StartupGateScreen.logoExtent,
                  height: StartupGateScreen.logoExtent,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.medium,
                  gaplessPlayback: true,
                  errorBuilder: (_, __, ___) => const SizedBox.square(
                    dimension: StartupGateScreen.logoExtent,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
