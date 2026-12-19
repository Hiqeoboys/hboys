import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:geo_utils/geo_utils.dart';

import '../../../core/monitoring/sentry_service.dart';
import '../../../core/utils/clock.dart';
import '../../../core/utils/connectivity_utils.dart';
import '../../onboarding/permission_service.dart';
import '../../../infrastructure/auth/active_account_scope.dart';
import '../../../infrastructure/database/app_database.dart';
import '../../../infrastructure/database/database_connection.dart';
import '../../../infrastructure/database/repositories/drift_tracking_repository.dart';
import '../../../infrastructure/location/location_source.dart';
import '../../../infrastructure/location/pedometer_step_counter.dart';
import '../../../infrastructure/location/shared_location_service.dart';
import '../../../infrastructure/api/app_presence_service.dart';
import '../../map/domain/mountain_pack_data.dart';
import '../../preparation/application/packing_list_store.dart';
import '../../profile/application/body_metrics_store.dart';
import '../../../infrastructure/tracking/android_foreground_tracking_backend.dart';
import '../../../infrastructure/tracking/ios_local_tracking_backend.dart';
import '../../trails/data/gpx_loader.dart';
import '../../trails/domain/track_route.dart';
import '../domain/calorie_estimator.dart';
import '../domain/leaderboard_eligibility.dart';
import '../domain/session_distance_validator.dart';
import '../domain/track_point.dart';
import '../domain/tracking_repository.dart';
import '../domain/tracking_session.dart';
import '../presentation/tracking_view_data.dart';
import 'active_hike_session_store.dart';
import 'hike_sync_outbox_worker.dart';
import 'tracking_backend.dart';
import 'tracking_session_checkpoint.dart';
import 'tracking_status.dart';

enum TrackingPhase {
  uninitialized,
  initializing,
  idle,
  preparing,
  recording,
  paused,
  stopping,
  finished,
  error,
}

enum TrackingStopOutcome {
  saved,
  discardedTooShort,
  ignored,
}

/// Pengendali tunggal untuk layar rekam. Dibuat sekali agar rekaman iOS tidak
/// berhenti ketika pengguna berpindah layar.
class TrackingController extends ChangeNotifier {
  TrackingController._();

  static final TrackingController instance = TrackingController._();

  TrackingPhase _phase = TrackingPhase.uninitialized;
  TrackingStatus? _status;
  PermissionReport? _permission;
  String? _error;
  String? _notice;
  bool _initialized = false;
  bool _recoveryPending = false;
  Future<void>? _initializationFuture;

  AppDatabase? _database;
  TrackingRepository? _repository;
  TrackingBackend? _backend;
  TrackingBackend? _realBackend;
  TrackingBackend? _simulationBackend;
  StreamSubscription<TrackingEvent>? _events;
  Clock _clock = const SystemClock();

  bool _simulationEnabled = false;
  String _simulationRouteAsset = GpxLoader.defaultGpxAssetPath;
  SimulatedLocationSource? _simulatedLocationSource;

  String? _activeMountainId;
  String? _activeMountainName;
  String? _activeTrailName;
  String? _activeTrailId;
  TrackRoute? _activeRoute;
  String _activeActivityType = TrackingSession.activityHiking;

  /// Sumber tunggal timer bergerak & durasi berjalan untuk MapPage dan TrackingPage.
  final ValueNotifier<int> liveMovingSecondsNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> liveElapsedSecondsNotifier = ValueNotifier<int>(0);
  Timer? _liveClockTimer;
  String? _timerSessionId;
  DateTime? _sessionStartedAtUtc;
  TrackingSessionCheckpointStore _checkpointStore =
      TrackingSessionCheckpointStore.instance;
  TrackingSessionCheckpoint? _checkpoint;
  bool _manualStopInProgress = false;
  LocationLease? _descentLease;
  bool _descentKeepAliveActive = false;
  int? _lastSyncedNotifMovingSeconds;
  bool? _lastSyncedNotifPaused;
  String? _lastSyncedNotifDistText;
  String? _lastSyncedNotifPaceText;
  final Stopwatch _monotonicMovingStopwatch = Stopwatch();
  int _sessionOfflineSeconds = 0;
  int _sessionBacktrackingSeconds = 0;
  bool _sessionOfflineMapDownloaded = false;
  bool _lastTickWasOffline = false;
  int _connectivitySampleTick = 0;

  void markOfflineMapDownloaded(bool downloaded) {
    _sessionOfflineMapDownloaded = downloaded;
  }

  void _resetAchievementSessionSignals() {
    _monotonicMovingStopwatch
      ..stop()
      ..reset();
    _sessionOfflineSeconds = 0;
    _sessionBacktrackingSeconds = 0;
    _sessionOfflineMapDownloaded = false;
    _lastTickWasOffline = false;
    _connectivitySampleTick = 0;
  }

  int get liveMovingSeconds => liveMovingSecondsNotifier.value;
  int get liveElapsedSeconds => liveElapsedSecondsNotifier.value;
  TrackingSessionCheckpoint? get checkpoint => _checkpoint;
  String? get checkpointStatus => _checkpoint?.status;
  int get currentActiveDurationMs => _computeActiveDurationMs();
  Duration get activeDuration =>
      Duration(milliseconds: currentActiveDurationMs);
  DateTime? get sessionStartedAtUtc =>
      _status?.startedAtUtc ?? _sessionStartedAtUtc;
  Duration get elapsedDuration => activeDuration;
  String? get activeMountainId => _activeMountainId;
  String? get activeMountainName => _activeMountainName;
  String? get activeTrailName => _activeTrailName;
  String? get activeTrailId => _activeTrailId;
  String get activeActivityType => _status?.activityType ?? _activeActivityType;
  bool get isJoggingSession =>
      activeActivityType == TrackingSession.activityJogging;
  double get currentDistanceM {
    final dist = _status?.distanceM ?? 0.0;
    return dist.isFinite && dist > 0 ? dist : 0.0;
  }

  /// Mengambil jarak sesi aktif terbaik dari status live maupun SQLite lokal.
  Future<double> resolveCurrentDistanceM() async {
    var best = currentDistanceM;
    try {
      final active = await _repository?.findActiveSession();
      final dbDist = active?.distanceM ?? 0.0;
      if (dbDist.isFinite && dbDist > best) {
        best = dbDist;
      }
    } catch (_) {}
    return best;
  }

  /// Menetapkan gunung dan jalur yang sedang didaki agar tercatat di Riwayat
  /// dan disinkronkan ke server Hiqeo.
  void setActiveRoute({
    String? mountainId,
    String? mountainName,
    String? trailName,
    String? trailId,
    TrackRoute? route,
  }) {
    _activeActivityType = TrackingSession.activityHiking;
    _activeMountainId = mountainId;
    _activeMountainName = mountainName;
    _activeTrailName = trailName;
    _activeTrailId = trailId;
    _activeRoute = route;
  }

  /// Menghapus konteks rute aktif setelah sesi pendakian berhenti.
  void clearActiveRoute() {
    _activeMountainId = null;
    _activeMountainName = null;
    _activeTrailName = null;
    _activeTrailId = null;
    _activeRoute = null;
  }

  bool get simulationEnabled => kDebugMode && _simulationEnabled;
  String get simulationRouteAsset => _simulationRouteAsset;
  SimulatedLocationSource? get simulatedLocationSource =>
      _simulatedLocationSource;

  TrackingPhase get phase => _phase;
  TrackingStatus? get status => _status;
  PermissionReport? get permission => _permission;
  String? get error => _error;
  String? get notice => _notice;
  bool get isRecording =>
      _phase == TrackingPhase.recording ||
      _phase == TrackingPhase.paused ||
      _phase == TrackingPhase.preparing;
  bool get isPaused => _phase == TrackingPhase.paused;
  bool get isBusy =>
      _phase == TrackingPhase.initializing ||
      _phase == TrackingPhase.preparing ||
      _phase == TrackingPhase.stopping;
  bool get recoveryPending => _recoveryPending;
  TrackingRepository? get repository => _repository;

  String? get currentSessionId => _status?.sessionId;

  /// Titik sesi yang sedang ditampilkan peta. Kosong bila belum ada sesi.
  Future<List<TrackPoint>> currentTrackPoints() async {
    final sessionId = _status?.sessionId;
    final repository = _repository;
    if (sessionId == null || repository == null) return const [];
    return repository.points(sessionId);
  }

  /// Menghapus seluruh titik rekaman sesi aktif saat ini (mis. skenario teleport debug).
  Future<void> clearCurrentTrackPoints() async {
    final sessionId = _status?.sessionId;
    final repository = _repository;
    if (sessionId != null && repository != null) {
      await repository.clearPoints(sessionId);
    }
    if (_backend is IosLocalTrackingBackend) {
      (_backend as IosLocalTrackingBackend).clearCurrentPoints();
    } else if (_backend is AndroidForegroundTrackingBackend) {
      (_backend as AndroidForegroundTrackingBackend).clearCurrentPoints();
    }
    notifyListeners();
  }

  Future<TrackPoint?> latestRecordedPoint() async {
    final livePoint = _status?.lastValidPoint;
    final sessionId = _status?.sessionId;
    final repository = _repository;
    if (sessionId == null || repository == null) return livePoint;
    final dbPoint = await repository.latestPoint(sessionId);
    if (livePoint == null) return dbPoint;
    if (dbPoint == null) return livePoint;
    return livePoint.timestampUtc.isAfter(dbPoint.timestampUtc)
        ? livePoint
        : dbPoint;
  }

  Future<void> initialize() {
    if (_initialized) return Future<void>.value();
    return _initializationFuture ??= _initializeOnce();
  }

  Future<PermissionReport> _safeCheckPermissions() async {
    try {
      return await const PermissionService().check();
    } catch (_) {
      return PermissionReport(
        notificationGranted: !Platform.isAndroid,
        locationWhileInUse: false,
        locationAlways: false,
        locationServiceEnabled: false,
        preciseLocation: false,
        ignoringBatteryOptimizations: false,
      );
    }
  }

  Future<void> _initializeOnce() async {
    final sw = Stopwatch()..start();
    void lap(String name) {
      if (kDebugMode) {
        debugPrint('INIT_LAP $name ${sw.elapsedMilliseconds}ms');
      }
    }

    _error = null;
    _phase = TrackingPhase.initializing;
    notifyListeners();
    try {
      if (!Platform.isAndroid && !Platform.isIOS) {
        throw UnsupportedError('Pelacakan GPS hanya untuk Android/iOS.');
      }
      final file = await defaultAppDatabaseFile();
      lap('db_file');
      _database = openAppDatabase(file);
      final repository = DriftTrackingRepository(_database!);
      _repository = repository;
      _permission = await _safeCheckPermissions();
      lap('db_open+permission');

      final backend = Platform.isAndroid
          ? AndroidForegroundTrackingBackend(
              repository: repository,
              clock: _clock,
              checkpointStore: _checkpointStore,
              databasePath: file.path,
            )
          : IosLocalTrackingBackend(
              repository: repository,
              clock: _clock,
              checkpointStore: _checkpointStore,
            );
      _realBackend = backend;
      _backend = backend;
      _events = backend.events.listen(_onEvent);
      lap('backend');

      final active = await repository.findActiveSession();
      lap('active_session');
      ActiveHikeSession? restoredHike;
      try {
        restoredHike = await ActiveHikeSessionStore.instance.load(
          expectedOwnerUserId: ActiveAccountScope.currentUserId(),
        );
        restoredHike ??= await ActiveHikeSessionStore.instance.load();
      } catch (_) {}
      if (restoredHike != null && restoredHike.isActiveHike) {
        if (_activeMountainName == null && _activeMountainId == null) {
          if (restoredHike.mountainId.trim().isNotEmpty) {
            _activeMountainId = restoredHike.mountainId.trim();
          }
          if (restoredHike.mountainName.trim().isNotEmpty) {
            _activeMountainName = restoredHike.mountainName.trim();
          }
          if (restoredHike.trailName?.trim().isNotEmpty == true) {
            _activeTrailName = restoredHike.trailName!.trim();
          }
          if (restoredHike.routeId?.trim().isNotEmpty == true) {
            _activeTrailId = restoredHike.routeId!.trim();
          }
        }
        if (restoredHike.gpxAssetPath?.trim().isNotEmpty == true) {
          await ActiveHikeProgressTracker.instance.ensureRouteLoadedForSession(
            restoredHike,
          );
        }
        if (_activeRoute == null &&
            active != null &&
            active.activityType != TrackingSession.activityJogging) {
          _activeRoute = ActiveHikeProgressTracker.instance.ascentRoute;
        }
      }
      final canResumeForeground = _permission!.locationServiceEnabled &&
          (_permission!.locationWhileInUse || _permission!.locationAlways);
      final restoredActive = await _restoreActiveSessionIfAny(
        backend: backend,
        repository: repository,
        canStartLocation:
            _permission!.readyForBackground || canResumeForeground,
        allowForegroundOnly: !_permission!.readyForBackground,
      );
      lap('is_running');
      if (!restoredActive &&
          restoredHike != null &&
          restoredHike.isActiveHike &&
          restoredHike.mode == ActiveHikeMode.descent) {
        unawaited(startDescentKeepAlive(restoredHike));
      }
      _error = null;
      _initialized = true;
      lap('initialized');
    } catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint('TrackingController.initialize failed: $error');
      }
      unawaited(
        HiqeoMonitoring.captureException(
          error,
          stackTrace,
          context: 'tracking.initialize',
        ),
      );
      _initializationFuture = null;
      _phase = TrackingPhase.error;
      _error =
          'Pelacakan di perangkat belum siap. Coba buka ulang halaman ini.';
    } finally {
      notifyListeners();
    }
  }

  /// Memulihkan sesi aktif dari checkpoint lokal sebelum menyalakan timer apa pun.
  /// Jika sesi tersimpan dalam status `paused`, sesi dipulihkan tetap terjeda
  /// tanpa auto-resume dan tanpa menyalakan timer.
  Future<bool> _restoreActiveSessionIfAny({
    required TrackingBackend backend,
    required TrackingRepository repository,
    required bool canStartLocation,
    required bool allowForegroundOnly,
  }) async {
    var running = false;
    try {
      running = await backend.isRunning();
    } catch (_) {
      running = false;
    }
    if (running) {
      final persisted = await _checkpointStore.load();
      if (persisted != null) {
        _checkpoint = persisted;
        _activeActivityType = persisted.activityType;
        _sessionStartedAtUtc = persisted.startedAtUtc;
        _timerSessionId = persisted.sessionId;
      }
      if (persisted?.isPaused == true) {
        _phase = TrackingPhase.paused;
        liveElapsedSecondsNotifier.value =
            persisted!.activeDurationMs ~/ 1000;
        _syncLiveClockTimer();
      } else {
        _phase = TrackingPhase.preparing;
      }
      await backend.requestStatus();
      return true;
    }

    final active = await repository.findActiveSession();
    if (active == null) {
      _checkpoint = null;
      await _checkpointStore.clear();
      _phase = TrackingPhase.idle;
      _syncLiveClockTimer();
      return false;
    }

    final persisted = await _checkpointStore.load(expectedSessionId: active.id);
    final checkpoint = persisted ??
        TrackingSessionCheckpoint.start(
          sessionId: active.id,
          activityType: active.activityType,
          startedAtMs: active.startedAtUtc.toUtc().millisecondsSinceEpoch,
          ownerUserId: active.ownerUserId,
        );
    _checkpoint = checkpoint;
    _activeActivityType = active.activityType;
    _sessionStartedAtUtc = active.startedAtUtc;
    _timerSessionId = active.id;

    if (checkpoint.isPaused) {
      _phase = TrackingPhase.paused;
      _recoveryPending = false;
      liveElapsedSecondsNotifier.value = checkpoint.activeDurationMs ~/ 1000;
      liveMovingSecondsNotifier.value = active.movingSeconds;
      _syncLiveClockTimer();
      await _startBackend(
        auto: true,
        startPaused: true,
        activityType: active.activityType,
        allowForegroundOnly: allowForegroundOnly,
      );
      return true;
    }

    _recoveryPending = true;
    if (canStartLocation) {
      await _startBackend(
        auto: true,
        startPaused: false,
        activityType: active.activityType,
        allowForegroundOnly: allowForegroundOnly,
      );
    } else {
      _notice =
          'Sesi aktif ditemukan. Aktifkan GPS dan izin lokasi agar rekaman dapat dilanjutkan.';
      _phase = TrackingPhase.idle;
      _syncLiveClockTimer();
    }
    return true;
  }

  @visibleForTesting
  Future<bool> Function()? startOverride;

  bool get hasCustomStartOverride => startOverride != null;

  @visibleForTesting
  Future<void> configureForTesting({
    TrackingBackend? backend,
    TrackingRepository? repository,
    Clock? clock,
    TrackingSessionCheckpointStore? checkpointStore,
  }) async {
    _liveClockTimer?.cancel();
    _liveClockTimer = null;
    if (clock != null) _clock = clock;
    if (repository != null) _repository = repository;
    if (checkpointStore != null) _checkpointStore = checkpointStore;
    if (backend != null) {
      await _switchActiveBackend(backend);
      _realBackend = backend;
    }
    _phase = TrackingPhase.idle;
    _status = null;
    _sessionStartedAtUtc = null;
    _checkpoint = null;
    _timerSessionId = null;
    _recoveryPending = false;
    _manualStopInProgress = false;
    _error = null;
    _notice = null;
    liveMovingSecondsNotifier.value = 0;
    liveElapsedSecondsNotifier.value = 0;
    _initialized = true;
  }

  /// Mensimulasikan aplikasi mati total lalu cold-restart dari storage lokal.
  @visibleForTesting
  Future<void> reinitializeFromStorageForTesting({
    required TrackingBackend backend,
    required TrackingRepository repository,
    required Clock clock,
    TrackingSessionCheckpointStore? checkpointStore,
    bool canStartLocation = true,
    bool allowForegroundOnly = true,
  }) async {
    _liveClockTimer?.cancel();
    _liveClockTimer = null;
    _clock = clock;
    _repository = repository;
    _checkpointStore =
        checkpointStore ?? TrackingSessionCheckpointStore();
    _checkpointStore.clearCacheOnly();
    await _switchActiveBackend(backend);
    _realBackend = backend;
    _status = null;
    _checkpoint = null;
    _timerSessionId = null;
    _sessionStartedAtUtc = null;
    _recoveryPending = false;
    _manualStopInProgress = false;
    _error = null;
    _notice = null;
    _lastSyncedNotifMovingSeconds = null;
    _lastSyncedNotifPaused = null;
    _lastSyncedNotifDistText = null;
    _lastSyncedNotifPaceText = null;
    liveMovingSecondsNotifier.value = 0;
    liveElapsedSecondsNotifier.value = 0;
    _phase = TrackingPhase.initializing;

    await _restoreActiveSessionIfAny(
      backend: backend,
      repository: repository,
      canStartLocation: canStartLocation,
      allowForegroundOnly: allowForegroundOnly,
    );
    _initialized = true;
    notifyListeners();
  }

  @visibleForTesting
  Future<bool> startBackendDirectForTesting({
    String activityType = TrackingSession.activityHiking,
  }) =>
      _startBackend(activityType: activityType, allowForegroundOnly: true);

  @visibleForTesting
  void tickLiveClockForTesting() => _onLiveClockTick(forceUpdateElapsed: true);

  @visibleForTesting
  void setRecordingForTesting({
    bool recording = true,
    TrackingStatus? status,
    bool startLiveClock = false,
  }) {
    final paused = recording && (status?.isPaused ?? false);
    _phase = !recording
        ? TrackingPhase.idle
        : (paused ? TrackingPhase.paused : TrackingPhase.recording);
    _status = status;
    _activeActivityType =
        status?.activityType ?? TrackingSession.activityHiking;
    _timerSessionId = status?.sessionId;
    final nowUtc = _clock.nowUtc();
    _sessionStartedAtUtc =
        recording ? (status?.startedAtUtc ?? nowUtc) : null;
    if (recording) {
      final startedMs =
          (_sessionStartedAtUtc ?? nowUtc).toUtc().millisecondsSinceEpoch;
      final activeMs = status?.effectiveActiveDurationMs ?? 0;
      _checkpoint = TrackingSessionCheckpoint(
        sessionId: status?.sessionId ?? 'test-session',
        activityType: _activeActivityType,
        status: paused
            ? TrackingSessionCheckpoint.statusPaused
            : TrackingSessionCheckpoint.statusRunning,
        startedAtMs: startedMs,
        activeDurationMs: activeMs,
        lastResumedAtMs: paused ? null : nowUtc.millisecondsSinceEpoch,
        pausedAtMs: paused ? nowUtc.millisecondsSinceEpoch : null,
        totalPausedDurationMs: status?.totalPausedDurationMs ?? 0,
      );
    } else {
      _checkpoint = null;
    }
    liveMovingSecondsNotifier.value = status?.movingSeconds ?? 0;
    liveElapsedSecondsNotifier.value = status?.elapsedSeconds ?? 0;
    if (recording && !paused && startLiveClock) {
      _syncLiveClockTimer();
    } else {
      _liveClockTimer?.cancel();
      _liveClockTimer = null;
    }
    notifyListeners();
  }

  @visibleForTesting
  void setErrorForTesting(
    String? error, {
    TrackingPhase? phase,
    bool? initialized,
  }) {
    _error = error;
    if (phase != null) _phase = phase;
    if (initialized != null) _initialized = initialized;
    notifyListeners();
  }

  Future<bool> start({
    String activityType = TrackingSession.activityHiking,
    bool allowForegroundOnly = false,
  }) async {
    final normalizedType = TrackingSession.normalizeActivityType(activityType);
    _activeActivityType = normalizedType;
    _error = null;
    if (normalizedType == TrackingSession.activityJogging) {
      _activeMountainId = null;
      _activeMountainName = null;
      _activeTrailName = null;
      _activeTrailId = null;
      _activeRoute = null;
      if (_descentKeepAliveActive) {
        await stopDescentKeepAlive();
      }
    }
    if (startOverride != null) return startOverride!();
    await initialize();
    if (!_initialized) return false;
    if (isRecording || _phase == TrackingPhase.stopping) return false;
    if (simulationEnabled) {
      await _ensureSimulationBackendReady();
      _simulatedLocationSource?.reset();
      return _startBackend(
        activityType: normalizedType,
        allowForegroundOnly: allowForegroundOnly,
      );
    }
    final permission = await _safeCheckPermissions();
    _permission = permission;
    final hasAnyLocationPermission = permission.locationServiceEnabled &&
        (permission.locationWhileInUse || permission.locationAlways);
    final allowed = allowForegroundOnly
        ? hasAnyLocationPermission
        : permission.readyForBackground;
    if (!allowed) {
      _notice = allowForegroundOnly
          ? 'Layanan lokasi (GPS) dan izin lokasi perlu diaktifkan untuk merekam.'
          : 'Izin lokasi "Selalu", lokasi presisi, layanan lokasi, dan notifikasi perlu diaktifkan.';
      _phase = TrackingPhase.idle;
      notifyListeners();
      return false;
    }
    return _startBackend(
      activityType: normalizedType,
      allowForegroundOnly: allowForegroundOnly,
    );
  }

  /// Mengaktifkan atau menonaktifkan sumber lokasi simulasi (khusus `kDebugMode`).
  Future<void> setSimulationEnabled(bool enabled) async {
    if (!kDebugMode) return;
    await initialize();
    if (_simulationEnabled == enabled) return;
    if (isRecording) {
      await stop();
    }
    _simulationEnabled = enabled;
    if (enabled) {
      await _ensureSimulationBackendReady();
      await _switchActiveBackend(_simulationBackend);
    } else {
      await _switchActiveBackend(_realBackend);
    }
    notifyListeners();
  }

  /// Memilih berkas jalur GPX untuk simulasi (khusus `kDebugMode`).
  Future<void> setSimulationRouteAsset(String assetPath) async {
    if (!kDebugMode) return;
    _simulationRouteAsset = assetPath;
    try {
      final route = await GpxLoader.loadAsset(assetPath);
      if (_simulatedLocationSource != null) {
        _simulatedLocationSource!.setRoute(route);
      } else {
        _simulatedLocationSource = SimulatedLocationSource(route: route)
          ..addListener(notifyListeners);
      }
    } catch (error) {
      if (kDebugMode) {
        debugPrint('TrackingController.setSimulationRouteAsset failed: $error');
      }
      _error = 'Jalur simulasi tidak dapat dibuka.';
    }
    notifyListeners();
  }

  /// Skenario A: Posisikan di titik awal rute dan mulai merekam jejak.
  Future<void> startSimulationAtBeginning() async {
    if (!kDebugMode) return;
    await _ensureSimulationBackendReady();
    _simulatedLocationSource?.startAtBeginning();
    if (!isRecording) {
      await start();
    }
    notifyListeners();
  }

  /// Skenario B: Berjalan di jalur sejauh 400 m sambil merekam jejak.
  Future<void> runSimulationWalk400m() async {
    if (!kDebugMode) return;
    await _ensureSimulationBackendReady();
    if (!isRecording) {
      await start();
    }
    _simulatedLocationSource?.walkRoute400m();
    notifyListeners();
  }

  /// Skenario C: Menyimpang berbelok tegak lurus sejauh 150 m (jalur memutar),
  /// tetap merekam jejak.
  Future<void> runSimulationCurvedDeviation150m() async {
    if (!kDebugMode) return;
    await _ensureSimulationBackendReady();
    if (!isRecording) {
      await start();
    }
    _simulatedLocationSource?.startCurvedDeviation150m();
    notifyListeners();
  }

  /// Skenario D: Teleport 100 m dari jalur sambil menghapus jejak rekaman
  /// untuk menguji mode petunjuk garis lurus.
  Future<void> runSimulationTeleport100m() async {
    if (!kDebugMode) return;
    await _ensureSimulationBackendReady();
    await _simulatedLocationSource?.teleportWithoutTrack100m(
      onClearTrack: clearCurrentTrackPoints,
    );
    notifyListeners();
  }

  /// Skenario E: Berjalan mengikuti arahan kembali ke jalur sampai terdeteksi
  /// sudah kembali.
  Future<void> runSimulationWalkBack() async {
    if (!kDebugMode) return;
    await _ensureSimulationBackendReady();
    _simulatedLocationSource?.walkBackToTrail();
    notifyListeners();
  }

  /// Memicu sinyal GPS buruk (akurasi 40 m selama 20 detik).
  void triggerSimulationPoorSignal() {
    if (!kDebugMode) return;
    _simulatedLocationSource?.triggerPoorSignal();
  }

  /// Jeda atau lanjut simulasi.
  void toggleSimulationPause() {
    if (!kDebugMode) return;
    _simulatedLocationSource?.togglePauseSimulation();
  }

  /// Reset posisi dan seluruh skenario simulasi.
  void resetSimulation() {
    if (!kDebugMode) return;
    _simulatedLocationSource?.reset();
  }

  Future<void> _ensureSimulationBackendReady() async {
    if (_simulatedLocationSource == null) {
      TrackRoute route;
      try {
        route = await GpxLoader.loadAsset(_simulationRouteAsset);
      } catch (_) {
        route = TrackRoute.fromPoints(
          id: 'fallback',
          name: 'Jalur Simulasi',
          points: const <TrackRoutePoint>[],
        );
      }
      _simulatedLocationSource = SimulatedLocationSource(route: route)
        ..addListener(notifyListeners);
    }
    if (_simulationBackend == null && _repository != null) {
      _simulationBackend = IosLocalTrackingBackend(
        repository: _repository!,
        clock: _clock,
        locationSource: _simulatedLocationSource!,
        checkpointStore: _checkpointStore,
      );
    }
  }

  Future<void> _switchActiveBackend(TrackingBackend? next) async {
    if (next == null || _backend == next) return;
    await _events?.cancel();
    _backend = next;
    _events = next.events.listen(_onEvent);
  }

  Future<bool> _startBackend({
    bool auto = false,
    bool startPaused = false,
    String? activityType,
    bool allowForegroundOnly = false,
  }) async {
    final backend = _backend;
    if (backend == null) return false;
    final resolvedType = TrackingSession.normalizeActivityType(
      activityType ?? _activeActivityType,
    );
    _activeActivityType = resolvedType;
    _manualStopInProgress = false;
    _error = null;
    _phase = startPaused ? TrackingPhase.paused : TrackingPhase.preparing;
    if (!auto) {
      _status = null;
      _timerSessionId = null;
      _sessionStartedAtUtc = _clock.nowUtc();
      _checkpoint = null;
      _lastSyncedNotifMovingSeconds = null;
      _lastSyncedNotifPaused = null;
      _resetAchievementSessionSignals();
      liveMovingSecondsNotifier.value = 0;
      liveElapsedSecondsNotifier.value = 0;
    } else {
      _sessionStartedAtUtc ??= _clock.nowUtc();
    }
    if (startPaused) {
      _liveClockTimer?.cancel();
      _liveClockTimer = null;
    } else {
      _syncLiveClockTimer();
    }
    notifyListeners();
    try {
      await backend.start(
        activityType: resolvedType,
        allowForegroundOnly: allowForegroundOnly,
      );
      final cachedCheckpoint = _checkpointStore.cached;
      if (cachedCheckpoint != null) {
        _checkpoint = cachedCheckpoint;
        _timerSessionId = cachedCheckpoint.sessionId;
        _sessionStartedAtUtc = cachedCheckpoint.startedAtUtc;
      }
      final isPausedNow = startPaused || (_checkpoint?.isPaused ?? false);
      if (isPausedNow) {
        _phase = TrackingPhase.paused;
        if (_checkpoint != null) {
          liveElapsedSecondsNotifier.value =
              _checkpoint!.activeDurationMs ~/ 1000;
        }
      } else if (_phase == TrackingPhase.preparing) {
        _phase = TrackingPhase.recording;
      }
      _recoveryPending = false;
      if (auto && !isPausedNow) {
        _notice = 'Melanjutkan sesi yang belum selesai...';
      }
      _syncLiveClockTimer();
      notifyListeners();
      return true;
    } catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint('TrackingController._startBackend failed: $error');
      }
      unawaited(
        HiqeoMonitoring.captureException(
          error,
          stackTrace,
          context: 'tracking.start',
          extras: <String, Object?>{'activity_type': resolvedType},
        ),
      );
      _phase = TrackingPhase.error;
      if (!startPaused) {
        _sessionStartedAtUtc = null;
        _checkpoint = null;
      }
      _syncLiveClockTimer();
      _error = 'Rekaman belum bisa dimulai. Pastikan GPS aktif lalu coba lagi.';
      notifyListeners();
      return false;
    }
  }

  Future<void> _syncActiveHikePausedState({required bool isPaused}) async {
    if (isJoggingSession) return;
    final activeHike = ActiveHikeSessionStore.instance.cached;
    if (activeHike == null ||
        !activeHike.isActiveHike ||
        activeHike.mode != ActiveHikeMode.ascent) {
      return;
    }
    final desiredRecording = !isPaused;
    if (activeHike.isRecording == desiredRecording) return;
    await ActiveHikeSessionStore.instance.save(
      activeHike.copyWith(isRecording: desiredRecording),
    );
  }

  Future<void> pause() async {
    final backend = _backend;
    if (backend == null ||
        (_phase != TrackingPhase.recording &&
            _phase != TrackingPhase.preparing)) {
      return;
    }
    try {
      final nowUtc = _clock.nowUtc();
      final nowMs = nowUtc.millisecondsSinceEpoch;
      final base = _checkpoint ??
          TrackingSessionCheckpoint.start(
            sessionId: _status?.sessionId ?? _timerSessionId ?? 'pending',
            activityType: activeActivityType,
            startedAtMs:
                (_status?.startedAtUtc ?? _sessionStartedAtUtc ?? nowUtc)
                    .toUtc()
                    .millisecondsSinceEpoch,
            ownerUserId: ActiveAccountScope.currentUserId(),
          );
      final pausedFallback = base.pauseAt(nowMs);
      _checkpoint = pausedFallback;
      _phase = TrackingPhase.paused;
      liveElapsedSecondsNotifier.value =
          pausedFallback.activeDurationMs ~/ 1000;
      _syncLiveClockTimer();
      await backend.pause();
      final stored = _checkpointStore.cached;
      if (stored != null && stored.isPaused) {
        _checkpoint = stored;
      } else {
        await _checkpointStore.save(pausedFallback);
      }
      liveElapsedSecondsNotifier.value =
          _checkpoint!.activeDurationMs ~/ 1000;
      await _syncActiveHikePausedState(isPaused: true);
      _syncBackendNotificationMovingTime(force: true);
    } catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint('TrackingController.pause failed: $error');
      }
      unawaited(
        HiqeoMonitoring.captureException(
          error,
          stackTrace,
          context: 'tracking.pause',
        ),
      );
      _error = 'Rekaman belum bisa dijeda. Coba lagi.';
    }
    notifyListeners();
  }

  Future<void> resume() async {
    final backend = _backend;
    if (backend == null || _phase != TrackingPhase.paused) return;
    try {
      final nowMs = _clock.nowUtc().millisecondsSinceEpoch;
      await backend.resume();
      final stored = _checkpointStore.cached;
      if (stored != null && stored.isRunning) {
        _checkpoint = stored;
      } else if (_checkpoint != null) {
        _checkpoint = _checkpoint!.resumeAt(nowMs);
        await _checkpointStore.save(_checkpoint!);
      }
      _phase = TrackingPhase.recording;
      await _syncActiveHikePausedState(isPaused: false);
      _onLiveClockTick(forceUpdateElapsed: true);
      _syncLiveClockTimer();
      _syncBackendNotificationMovingTime(force: true);
    } catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint('TrackingController.resume failed: $error');
      }
      unawaited(
        HiqeoMonitoring.captureException(
          error,
          stackTrace,
          context: 'tracking.resume',
        ),
      );
      _error = 'Rekaman belum bisa dilanjutkan. Coba lagi.';
    }
    notifyListeners();
  }

  void _syncBackendNotificationMovingTime({bool force = false}) {
    final backend = _backend;
    if (backend is AndroidForegroundTrackingBackend && isJoggingSession) {
      final movingSeconds = liveMovingSecondsNotifier.value;
      final paused = isPaused;
      final metrics = JoggingDisplayMetrics.fromStatus(
        _status,
        nowUtc: _clock.nowUtc(),
        movingSecondsOverride: movingSeconds,
      );
      if (!force &&
          _lastSyncedNotifMovingSeconds == movingSeconds &&
          _lastSyncedNotifPaused == paused &&
          _lastSyncedNotifDistText == metrics.distanceKmText &&
          _lastSyncedNotifPaceText == metrics.paceText) {
        return;
      }
      _lastSyncedNotifMovingSeconds = movingSeconds;
      _lastSyncedNotifPaused = paused;
      _lastSyncedNotifDistText = metrics.distanceKmText;
      _lastSyncedNotifPaceText = metrics.paceText;
      unawaited(
        backend.syncNotificationMovingTime(
          movingSeconds: movingSeconds,
          isPaused: paused,
          statusOverride: _status,
        ),
      );
    }
  }

  Future<TrackRoute?> _resolveRouteForCompletion({
    TrackRoute? explicitRoute,
    String? mountainId,
    String? mountainName,
    String? trailId,
    String? trailName,
    ActiveHikeSession? activeHike,
  }) async {
    if (explicitRoute != null && explicitRoute.isNotEmpty) {
      return explicitRoute;
    }
    final activeRoute = _activeRoute;
    if (activeRoute != null && activeRoute.isNotEmpty) {
      return activeRoute;
    }
    final progressRoute = ActiveHikeProgressTracker.instance.ascentRoute;
    if (progressRoute != null && progressRoute.isNotEmpty) {
      return progressRoute;
    }
    try {
      final resolvedHike = activeHike ?? await ActiveHikeSessionStore.instance.load();
      final candidate = resolvedHike ??
          ((mountainId != null && mountainId.isNotEmpty) ||
                  (mountainName != null && mountainName.isNotEmpty)
              ? ActiveHikeSession(
                  isActiveHike: false,
                  mountainId: mountainId ?? '',
                  mountainName: mountainName ?? '',
                  routeId: trailId,
                  trailName: trailName,
                  mode: ActiveHikeMode.ascent,
                  startedAtUtc:
                      _sessionStartedAtUtc ?? _clock.nowUtc(),
                  isRecording: false,
                )
              : null);
      if (candidate == null) return null;
      final target = await resolveActiveHikeTarget(candidate);
      final gpxPath = target?.trail?.gpxAssetPath ??
          target?.package.gpxAssetPath ??
          candidate.gpxAssetPath;
      if (gpxPath != null && gpxPath.trim().isNotEmpty) {
        final loaded = await GpxLoader.loadAsset(
          gpxPath.trim(),
          id: target?.trail?.id ?? candidate.routeId ?? '',
          defaultName:
              target?.trail?.name ?? candidate.trailName ?? candidate.mountainName,
        );
        if (loaded.isNotEmpty) return loaded;
      }
    } catch (_) {}
    return null;
  }

  Future<
      ({
        String? mountainId,
        String? mountainName,
        String? trailId,
        String? trailName
      })> _resolveMountainContext({
    required bool isJogging,
    String? mountainId,
    String? mountainName,
    String? trailId,
    String? trailName,
    TrackingSession? activeSession,
    ActiveHikeSession? activeHikeOverride,
  }) async {
    if (isJogging) {
      return (
        mountainId: null,
        mountainName: null,
        trailId: null,
        trailName: null,
      );
    }

    String? clean(String? value) {
      final trimmed = value?.trim();
      return (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
    }

    ActiveHikeSession? activeHike = activeHikeOverride;
    if (activeHike == null) {
      try {
        activeHike = await ActiveHikeSessionStore.instance.load();
      } catch (_) {}
    }

    SoloHikePlan? soloPlan = GroupHikePlanStore.instance.soloPlan;
    if (soloPlan == null) {
      try {
        await GroupHikePlanStore.instance.load();
        soloPlan = GroupHikePlanStore.instance.soloPlan;
      } catch (_) {}
    }

    final resolvedId = clean(mountainId) ??
        clean(_activeMountainId) ??
        clean(activeSession?.mountainId) ??
        clean(activeHike?.mountainId) ??
        clean(soloPlan?.mountainId);
    final resolvedTrailId = clean(trailId) ??
        clean(_activeTrailId) ??
        clean(activeSession?.trailId) ??
        clean(activeHike?.routeId) ??
        clean(soloPlan?.trailId);
    final resolvedTrailName = clean(trailName) ??
        clean(_activeTrailName) ??
        clean(activeSession?.trailName) ??
        clean(activeHike?.trailName) ??
        clean(soloPlan?.trailName);

    var resolvedName = clean(mountainName) ??
        clean(_activeMountainName) ??
        clean(activeSession?.mountainName) ??
        clean(activeHike?.mountainName) ??
        clean(soloPlan?.mountainName);

    final lowerName = resolvedName?.toLowerCase();
    final isGenericName = resolvedName == null ||
        lowerName == 'pendakian' ||
        lowerName == 'pendakian gunung';
    if (isGenericName) {
      final catalogName = clean(
        MountainPackData.resolveMountainDisplayName(
          mountainId: resolvedId,
          trailId: resolvedTrailId,
        ),
      );
      if (catalogName != null) {
        resolvedName = catalogName;
      }
    }

    return (
      mountainId: resolvedId,
      mountainName: resolvedName,
      trailId: resolvedTrailId,
      trailName: resolvedTrailName,
    );
  }

  Future<({double? caloriesKcal, int? steps})> _resolveFinalTelemetry({
    double? caloriesKcal,
    int? steps,
    TrackingSession? activeSession,
    required int movingSeconds,
  }) async {
    try {
      await BodyMetricsStore.instance.load();
    } catch (_) {}
    final weightKg = BodyMetricsStore.instance.effectiveWeightKg;
    final heightCm = BodyMetricsStore.instance.effectiveHeightCm;

    final distanceM = math.max(
      _status?.distanceM ?? 0.0,
      activeSession?.distanceM ?? 0.0,
    );
    final elevationGainM = math.max(
      _status?.elevationGainM ?? 0.0,
      activeSession?.elevationGainM ?? 0.0,
    );
    final effectiveMovingSeconds = math.max(
      movingSeconds,
      activeSession?.movingSeconds ?? 0,
    );

    double? resolvedCalories;
    if (caloriesKcal != null && caloriesKcal.isFinite && caloriesKcal > 0) {
      resolvedCalories = double.parse(caloriesKcal.toStringAsFixed(1));
    } else if ((_status?.kcalPerKg ?? 0) > 0 && _status!.kcalPerKg.isFinite) {
      resolvedCalories =
          double.parse((_status!.kcalPerKg * weightKg).toStringAsFixed(1));
    } else if (activeSession?.caloriesKcal != null &&
        activeSession!.caloriesKcal!.isFinite &&
        activeSession.caloriesKcal! > 0) {
      resolvedCalories =
          double.parse(activeSession.caloriesKcal!.toStringAsFixed(1));
    } else if (effectiveMovingSeconds > 0) {
      final avgGradePercent = distanceM > 0
          ? (elevationGainM / distanceM * 100).clamp(0.0, 25.0).toDouble()
          : 0.0;
      final estimated = estimateKcal(
        weightKg: weightKg,
        movingTime: Duration(seconds: effectiveMovingSeconds),
        avgGradePercent: avgGradePercent,
      );
      if (estimated.isFinite && estimated > 0) {
        resolvedCalories = double.parse(estimated.toStringAsFixed(1));
      }
    }

    int? resolvedSteps;
    if (steps != null && steps > 0) {
      resolvedSteps = steps;
    } else if ((_status?.stepCount ?? 0) > 0) {
      resolvedSteps = _status!.stepCount;
    } else if (activeSession?.steps != null && activeSession!.steps! > 0) {
      resolvedSteps = activeSession.steps;
    } else if (distanceM > 0) {
      final estimated = estimateStepsFromDistance(
        distanceM: distanceM,
        heightCm: heightCm,
      );
      if (estimated > 0) resolvedSteps = estimated;
    }

    return (caloriesKcal: resolvedCalories, steps: resolvedSteps);
  }

  Future<TrackingStopOutcome> stop({
    bool reachedSummit = false,
    String? mountainId,
    String? mountainName,
    String? trailName,
    TrackRoute? route,
    double? caloriesKcal,
    int? steps,
  }) async {
    final backend = _backend;
    if (backend == null) return TrackingStopOutcome.ignored;
    if (_phase == TrackingPhase.stopping) return TrackingStopOutcome.ignored;
    _manualStopInProgress = true;
    final finalElapsedSeconds = math.max(
      liveElapsedSecondsNotifier.value,
      _computeActiveDurationMs() ~/ 1000,
    );
    _phase = TrackingPhase.stopping;
    _syncLiveClockTimer();
    notifyListeners();

    final repo = _repository;
    final activeBeforeStop = await repo?.findActiveSession();
    final sessionIdBeforeStop = _status?.sessionId ?? activeBeforeStop?.id;
    final engineMoving = _status?.movingSeconds ?? 0;
    final finalMovingSeconds = _status != null
        ? math.min(
            math.max(engineMoving, liveMovingSecondsNotifier.value),
            engineMoving + 2,
          )
        : liveMovingSecondsNotifier.value;
    final resolvedActivity = activeActivityType;
    final isJogging = resolvedActivity == TrackingSession.activityJogging;
    final effectiveDistanceM = math.max(
      currentDistanceM,
      (activeBeforeStop?.distanceM.isFinite ?? false)
          ? activeBeforeStop!.distanceM
          : 0.0,
    );

    if (!isValidSessionDistance(
      activityType: resolvedActivity,
      distanceM: effectiveDistanceM,
    )) {
      try {
        await _discardSessionInternal(
          backend: backend,
          repo: repo,
          isJogging: isJogging,
          sessionIds: <String>{
            if (sessionIdBeforeStop != null) sessionIdBeforeStop,
            if (activeBeforeStop != null) activeBeforeStop.id,
          },
        );
      } finally {
        scheduleMicrotask(() {
          _manualStopInProgress = false;
        });
      }
      notifyListeners();
      return TrackingStopOutcome.discardedTooShort;
    }

    final resolvedReachedSummit = isJogging ? false : reachedSummit;
    final mountainContext = await _resolveMountainContext(
      isJogging: isJogging,
      mountainId: mountainId,
      mountainName: mountainName,
      trailName: trailName,
      activeSession: activeBeforeStop,
    );
    final telemetry = await _resolveFinalTelemetry(
      caloriesKcal: caloriesKcal,
      steps: steps,
      activeSession: activeBeforeStop,
      movingSeconds: finalMovingSeconds,
    );

    var outcome = TrackingStopOutcome.saved;
    try {
      final result = await backend.stop();
      final effectiveRoute = isJogging
          ? null
          : await _resolveRouteForCompletion(
              explicitRoute: route,
              mountainId: mountainContext.mountainId,
              mountainName: mountainContext.mountainName,
              trailId: mountainContext.trailId,
              trailName: mountainContext.trailName,
            );
      List<TrackPoint> recordedPoints = const <TrackPoint>[];
      if (!isJogging && repo != null && sessionIdBeforeStop != null) {
        try {
          recordedPoints = await repo.points(sessionIdBeforeStop);
        } catch (_) {}
      }
      if (recordedPoints.isEmpty &&
          !isJogging &&
          repo != null &&
          activeBeforeStop != null) {
        try {
          recordedPoints = await repo.points(activeBeforeStop.id);
        } catch (_) {}
      }
      final eligibility = isJogging
          ? null
          : evaluateLeaderboardEligibility(
              route: effectiveRoute,
              recordedPoints: recordedPoints,
              trackedDistanceM:
                  activeBeforeStop?.distanceM ?? _status?.distanceM,
            );
      final finalReachedSummit = !isJogging &&
          (resolvedReachedSummit || (eligibility?.reachedFinalSummit ?? false));

      final monotonicMovingSec = _monotonicMovingStopwatch.elapsed.inSeconds;
      final offlineDurSec = _sessionOfflineSeconds;
      final backtrackingSec = isJogging ? 0 : _sessionBacktrackingSeconds;
      final offlineMapReady = !isJogging && _sessionOfflineMapDownloaded;

      final closedOrphan = await _closeActiveSessionIfAny(
        reachedSummit: finalReachedSummit,
        mountainId: mountainContext.mountainId,
        mountainName: mountainContext.mountainName,
        trailName: mountainContext.trailName,
        trailId: mountainContext.trailId,
        activityType: resolvedActivity,
        movingSecondsOverride: finalMovingSeconds,
        caloriesKcal: telemetry.caloriesKcal,
        steps: telemetry.steps,
        eligibility: eligibility,
        offlineMapDownloaded: offlineMapReady,
        offlineDurationSeconds: offlineDurSec,
        backtrackingSeconds: backtrackingSec,
        monotonicMovingSeconds: monotonicMovingSec > 0 ? monotonicMovingSec : null,
      );
      var savedByMetadata = false;
      if (sessionIdBeforeStop != null) {
        savedByMetadata = await _persistCompletionMetadata(
          sessionId: sessionIdBeforeStop,
          reachedSummit: finalReachedSummit,
          mountainId: mountainContext.mountainId,
          mountainName: mountainContext.mountainName,
          trailName: mountainContext.trailName,
          trailId: mountainContext.trailId,
          activityType: resolvedActivity,
          movingSecondsOverride: finalMovingSeconds,
          caloriesKcal: telemetry.caloriesKcal,
          steps: telemetry.steps,
          eligibility: eligibility,
          offlineMapDownloaded: offlineMapReady,
          offlineDurationSeconds: offlineDurSec,
          backtrackingSeconds: backtrackingSec,
          monotonicMovingSeconds: monotonicMovingSec > 0 ? monotonicMovingSec : null,
        );
      }
      if (!closedOrphan && !savedByMetadata && repo != null) {
        await _saveFallbackCompletedSession(
          repo: repo,
          reachedSummit: finalReachedSummit,
          mountainId: mountainContext.mountainId,
          mountainName: mountainContext.mountainName,
          trailName: mountainContext.trailName,
          trailId: mountainContext.trailId,
          activityType: resolvedActivity,
          movingSeconds: finalMovingSeconds,
          caloriesKcal: telemetry.caloriesKcal,
          steps: telemetry.steps,
          eligibility: eligibility,
          offlineMapDownloaded: offlineMapReady,
          offlineDurationSeconds: offlineDurSec,
          backtrackingSeconds: backtrackingSec,
          monotonicMovingSeconds: monotonicMovingSec > 0 ? monotonicMovingSec : null,
        );
      }

      _resetAchievementSessionSignals();
      _phase = TrackingPhase.finished;
      _sessionStartedAtUtc = null;
      _checkpoint = null;
      await _checkpointStore.clear(onlyIfSessionId: sessionIdBeforeStop);
      _syncLiveClockTimer();
      final notes = <String>[
        if (result.warning != null) result.warning!,
        if (closedOrphan)
          'Sesi aktif ditutup dari data tersimpan karena layanan tidak '
              'mengonfirmasi selesai.',
      ];
      _notice = notes.isEmpty ? null : notes.join(' ');
      if (_status != null) {
        _status = _status!.copyWith(
          sessionStatus: TrackingSessionStatus.completed,
          movingSeconds: finalMovingSeconds,
          elapsedSeconds: finalElapsedSeconds,
          isMoving: false,
          isPaused: false,
        );
      }
      liveMovingSecondsNotifier.value = finalMovingSeconds;
      liveElapsedSecondsNotifier.value = finalElapsedSeconds;
      if (!isJogging) {
        await _resetPrepareHikeAfterStop();
      }
      DriftTrackingRepository.notifyExternalChange();
      unawaited(
        HikeSyncOutboxWorker.instance.flushPending(
          repositoryOverride: repo is DriftTrackingRepository ? repo : null,
        ),
      );
    } catch (error, stackTrace) {
      outcome = TrackingStopOutcome.ignored;
      if (kDebugMode) {
        debugPrint('TrackingController.stop failed: $error');
      }
      unawaited(
        HiqeoMonitoring.captureException(
          error,
          stackTrace,
          context: 'tracking.stop',
        ),
      );
      _phase = TrackingPhase.error;
      _error = 'Rekaman belum bisa dihentikan dengan aman. Coba lagi.';
    } finally {
      scheduleMicrotask(() {
        _manualStopInProgress = false;
      });
    }
    notifyListeners();
    return outcome;
  }

  /// Menghentikan perekaman dan membuang sesi aktif secara bersih tanpa
  /// menyimpan ke Riwayat, outbox sinkronisasi, Streak, Lencana, maupun Analitik.
  Future<void> discardActiveSession() async {
    final backend = _backend;
    if (_phase == TrackingPhase.stopping) return;
    _manualStopInProgress = true;
    _phase = TrackingPhase.stopping;
    _syncLiveClockTimer();
    notifyListeners();
    try {
      final repo = _repository;
      final activeBeforeStop = await repo?.findActiveSession();
      final sessionIds = <String>{
        if (_status?.sessionId != null) _status!.sessionId,
        if (activeBeforeStop != null) activeBeforeStop.id,
      };
      await _discardSessionInternal(
        backend: backend,
        repo: repo,
        isJogging: isJoggingSession,
        sessionIds: sessionIds,
      );
    } finally {
      scheduleMicrotask(() {
        _manualStopInProgress = false;
      });
      notifyListeners();
    }
  }

  Future<void> _discardSessionInternal({
    required TrackingBackend? backend,
    required TrackingRepository? repo,
    required bool isJogging,
    required Set<String> sessionIds,
  }) async {
    if (backend != null) {
      try {
        await backend.discard();
      } catch (_) {}
    }
    if (repo != null) {
      for (final sid in sessionIds) {
        try {
          if (repo is DriftTrackingRepository) {
            await repo.discardSession(sid);
          } else {
            await repo.deleteSession(sid);
          }
        } catch (_) {}
      }
    }
    _status = null;
    _timerSessionId = null;
    _sessionStartedAtUtc = null;
    _checkpoint = null;
    await _checkpointStore.clear();
    _lastSyncedNotifMovingSeconds = null;
    _lastSyncedNotifPaused = null;
    _lastSyncedNotifDistText = null;
    _lastSyncedNotifPaceText = null;
    _resetAchievementSessionSignals();
    liveMovingSecondsNotifier.value = 0;
    liveElapsedSecondsNotifier.value = 0;
    _error = null;
    _notice = null;
    _recoveryPending = false;
    _phase = TrackingPhase.idle;
    _syncLiveClockTimer();
    if (!isJogging) {
      await _resetPrepareHikeAfterStop();
    }
  }

  Future<void> _resetPrepareHikeAfterStop() async {
    clearActiveRoute();
    try {
      await ActiveHikeSessionStore.instance.clear();
    } catch (_) {}
    try {
      await PackingListStore.instance.clearAll();
    } catch (_) {}
    try {
      await GroupHikePlanStore.instance.completeAndResetAfterHike();
    } catch (_) {}
  }

  Future<double?> _resolveMaxElevationM(
    TrackingRepository repo,
    String sessionId, {
    double? initial,
  }) async {
    var best =
        (initial != null && initial.isFinite && initial > 0) ? initial : null;
    final statusAlt = _status?.lastAltitudeM;
    if (statusAlt != null && statusAlt.isFinite && statusAlt > 0) {
      if (best == null || statusAlt > best) best = statusAlt;
    }
    try {
      final points = await repo.points(sessionId);
      for (final pt in points) {
        final alt = pt.altitudeM;
        if (alt == null || !alt.isFinite || alt <= 0) continue;
        if (best == null || alt > best) best = alt;
      }
    } catch (_) {}
    return best;
  }

  Future<bool> _closeActiveSessionIfAny({
    bool reachedSummit = false,
    String? mountainId,
    String? mountainName,
    String? trailName,
    String? trailId,
    String? activityType,
    int? movingSecondsOverride,
    double? caloriesKcal,
    int? steps,
    LeaderboardEligibilityResult? eligibility,
    bool offlineMapDownloaded = false,
    int offlineDurationSeconds = 0,
    int backtrackingSeconds = 0,
    int? monotonicMovingSeconds,
  }) async {
    final repository = _repository;
    if (repository == null) return false;
    final active = await repository.findActiveSession();
    if (active == null) return false;
    final resolvedType = TrackingSession.normalizeActivityType(
      activityType ?? active.activityType,
    );
    final isJogging = resolvedType == TrackingSession.activityJogging;
    final maxElevationM = isJogging
        ? null
        : await _resolveMaxElevationM(
            repository,
            active.id,
            initial: active.maxElevationM,
          );
    final resolvedUuid = active.localUuid?.trim().isNotEmpty == true
        ? active.localUuid!
        : generateLocalUuid();
    final completed = active.copyWith(
      endedAtUtc: _clock.nowUtc(),
      status: TrackingSessionStatus.completed,
      movingSeconds: movingSecondsOverride != null
          ? math.max(active.movingSeconds, movingSecondsOverride)
          : active.movingSeconds,
      reachedSummit: isJogging ? false : reachedSummit,
      mountainId: isJogging ? null : (mountainId ?? active.mountainId),
      mountainName: isJogging ? null : (mountainName ?? active.mountainName),
      trailName: isJogging ? null : (trailName ?? active.trailName),
      trailId: isJogging ? null : (trailId ?? _activeTrailId ?? active.trailId),
      activityType: resolvedType,
      ownerUserId: active.ownerUserId ?? ActiveAccountScope.currentUserId(),
      localUuid: resolvedUuid,
      syncStatus: TrackingSession.syncStatusPending,
      maxElevationM: maxElevationM,
      caloriesKcal: caloriesKcal ?? active.caloriesKcal,
      steps: steps ?? active.steps,
      trailDistanceM: isJogging ? null : (eligibility?.trailDistanceM ?? active.trailDistanceM),
      startDistanceM: isJogging ? null : (eligibility?.startDistanceM ?? active.startDistanceM),
      summitDistanceM: isJogging ? null : (eligibility?.summitDistanceM ?? active.summitDistanceM),
      startToleranceM: isJogging ? null : (eligibility?.startToleranceM ?? active.startToleranceM),
      summitToleranceM: isJogging ? null : (eligibility?.summitToleranceM ?? active.summitToleranceM),
      leaderboardEligible: !isJogging && (eligibility?.isEligible ?? false),
      offlineMapDownloaded: !isJogging && (offlineMapDownloaded || active.offlineMapDownloaded),
      offlineDurationSeconds: math.max(offlineDurationSeconds, active.offlineDurationSeconds),
      backtrackingSeconds: isJogging ? 0 : math.max(backtrackingSeconds, active.backtrackingSeconds),
      monotonicMovingSeconds: monotonicMovingSeconds ?? active.monotonicMovingSeconds,
    );
    await repository.saveSession(completed);
    return true;
  }

  Future<bool> _persistCompletionMetadata({
    required String sessionId,
    required bool reachedSummit,
    String? mountainId,
    String? mountainName,
    String? trailName,
    String? trailId,
    String? activityType,
    int? movingSecondsOverride,
    double? caloriesKcal,
    int? steps,
    LeaderboardEligibilityResult? eligibility,
    bool offlineMapDownloaded = false,
    int offlineDurationSeconds = 0,
    int backtrackingSeconds = 0,
    int? monotonicMovingSeconds,
  }) async {
    final repository = _repository;
    if (repository == null) return false;
    final existing = await repository.findSession(sessionId);
    if (existing == null) return false;
    final resolvedType = TrackingSession.normalizeActivityType(
      activityType ?? existing.activityType,
    );
    final isJogging = resolvedType == TrackingSession.activityJogging;
    final maxElevationM = isJogging
        ? null
        : await _resolveMaxElevationM(
            repository,
            sessionId,
            initial: existing.maxElevationM,
          );
    final resolvedUuid = existing.localUuid?.trim().isNotEmpty == true
        ? existing.localUuid!
        : generateLocalUuid();
    final updated = existing.copyWith(
      status: TrackingSessionStatus.completed,
      endedAtUtc: existing.endedAtUtc ?? _clock.nowUtc(),
      movingSeconds: movingSecondsOverride != null
          ? math.max(existing.movingSeconds, movingSecondsOverride)
          : existing.movingSeconds,
      reachedSummit:
          isJogging ? false : (reachedSummit || existing.reachedSummit),
      mountainId: isJogging ? null : (mountainId ?? existing.mountainId),
      mountainName: isJogging ? null : (mountainName ?? existing.mountainName),
      trailName: isJogging ? null : (trailName ?? existing.trailName),
      trailId:
          isJogging ? null : (trailId ?? _activeTrailId ?? existing.trailId),
      activityType: resolvedType,
      ownerUserId: existing.ownerUserId ?? ActiveAccountScope.currentUserId(),
      localUuid: resolvedUuid,
      syncStatus: existing.syncStatus == TrackingSession.syncStatusSynced
          ? TrackingSession.syncStatusSynced
          : TrackingSession.syncStatusPending,
      maxElevationM: maxElevationM,
      caloriesKcal: caloriesKcal ?? existing.caloriesKcal,
      steps: steps ?? existing.steps,
      trailDistanceM: isJogging ? null : (eligibility?.trailDistanceM ?? existing.trailDistanceM),
      startDistanceM: isJogging ? null : (eligibility?.startDistanceM ?? existing.startDistanceM),
      summitDistanceM: isJogging ? null : (eligibility?.summitDistanceM ?? existing.summitDistanceM),
      startToleranceM: isJogging ? null : (eligibility?.startToleranceM ?? existing.startToleranceM),
      summitToleranceM: isJogging ? null : (eligibility?.summitToleranceM ?? existing.summitToleranceM),
      leaderboardEligible:
          !isJogging && (eligibility?.isEligible ?? existing.leaderboardEligible),
      offlineMapDownloaded: !isJogging && (offlineMapDownloaded || existing.offlineMapDownloaded),
      offlineDurationSeconds: math.max(offlineDurationSeconds, existing.offlineDurationSeconds),
      backtrackingSeconds: isJogging ? 0 : math.max(backtrackingSeconds, existing.backtrackingSeconds),
      monotonicMovingSeconds: monotonicMovingSeconds ?? existing.monotonicMovingSeconds,
    );
    await repository.saveSession(updated);
    return true;
  }

  Future<void> _saveFallbackCompletedSession({
    required TrackingRepository repo,
    required bool reachedSummit,
    String? mountainId,
    String? mountainName,
    String? trailName,
    String? trailId,
    required String activityType,
    required int movingSeconds,
    double? caloriesKcal,
    int? steps,
    LeaderboardEligibilityResult? eligibility,
    bool offlineMapDownloaded = false,
    int offlineDurationSeconds = 0,
    int backtrackingSeconds = 0,
    int? monotonicMovingSeconds,
  }) async {
    final now = _clock.nowUtc();
    final status = _status;
    final sessionId = status?.sessionId ?? 'sesi-${now.microsecondsSinceEpoch}';
    final isJogging = activityType == TrackingSession.activityJogging;
    final maxElevationM =
        isJogging ? null : await _resolveMaxElevationM(repo, sessionId);
    final session = TrackingSession(
      id: sessionId,
      startedAtUtc: status?.startedAtUtc ?? now,
      endedAtUtc: now,
      trailId: isJogging ? null : (trailId ?? _activeTrailId),
      distanceM: status?.distanceM ?? 0,
      movingSeconds: movingSeconds,
      elevationGainM: status?.elevationGainM ?? 0,
      elevationLossM: status?.elevationLossM ?? 0,
      status: TrackingSessionStatus.completed,
      reachedSummit: reachedSummit,
      mountainId: mountainId,
      mountainName: mountainName,
      trailName: trailName,
      activityType: activityType,
      ownerUserId: ActiveAccountScope.currentUserId(),
      localUuid: generateLocalUuid(),
      syncStatus: TrackingSession.syncStatusPending,
      maxElevationM: maxElevationM,
      caloriesKcal: caloriesKcal,
      steps: steps,
      trailDistanceM: isJogging ? null : eligibility?.trailDistanceM,
      startDistanceM: isJogging ? null : eligibility?.startDistanceM,
      summitDistanceM: isJogging ? null : eligibility?.summitDistanceM,
      startToleranceM: isJogging ? null : eligibility?.startToleranceM,
      summitToleranceM: isJogging ? null : eligibility?.summitToleranceM,
      leaderboardEligible: !isJogging && (eligibility?.isEligible ?? false),
      offlineMapDownloaded: !isJogging && offlineMapDownloaded,
      offlineDurationSeconds: offlineDurationSeconds,
      backtrackingSeconds: isJogging ? 0 : backtrackingSeconds,
      monotonicMovingSeconds: monotonicMovingSeconds,
    );
    await repo.saveSession(session);
  }

  /// Dipanggil setelah halaman onboarding ditutup, tab Track dibuka, atau aplikasi aktif kembali.
  Future<void> refreshPermissionsAndResume() async {
    if (!_initialized) {
      await initialize();
      return;
    }
    _permission = await _safeCheckPermissions();
    final backend = _backend;
    if (backend == null) {
      _error = null;
      if (_phase == TrackingPhase.error) {
        _phase = TrackingPhase.idle;
      }
      notifyListeners();
      return;
    }
    var running = false;
    try {
      running = await backend.isRunning();
    } catch (_) {
      running = false;
    }
    if (running || _phase == TrackingPhase.error) {
      _error = null;
      if (!running && _phase == TrackingPhase.error) {
        _phase = TrackingPhase.idle;
      }
    } else if (_initialized && _error != null) {
      _error = null;
    }
    if (isRecording && !isPaused) {
      _onLiveClockTick(forceUpdateElapsed: true);
    }
    if (_phase == TrackingPhase.paused) {
      if (running) {
        await backend.requestStatus();
        _syncLiveClockTimer();
        _syncBackendNotificationMovingTime(force: true);
      } else if (_repository != null) {
        final canResumeForeground = _permission!.locationServiceEnabled &&
            (_permission!.locationWhileInUse || _permission!.locationAlways);
        await _restoreActiveSessionIfAny(
          backend: backend,
          repository: _repository!,
          canStartLocation:
              _permission!.readyForBackground || canResumeForeground,
          allowForegroundOnly: !_permission!.readyForBackground,
        );
      }
    } else if (!running && _phase == TrackingPhase.recording) {
      final active = await _repository?.findActiveSession();
      if (active == null) {
        _phase = TrackingPhase.finished;
        _recoveryPending = false;
        _checkpoint = null;
        await _checkpointStore.clear();
        _notice = 'Layanan latar sudah berhenti dan tidak ada sesi aktif.';
        _syncLiveClockTimer();
      } else {
        final canResumeForeground = _permission!.locationServiceEnabled &&
            (_permission!.locationWhileInUse || _permission!.locationAlways);
        await _restoreActiveSessionIfAny(
          backend: backend,
          repository: _repository!,
          canStartLocation:
              _permission!.readyForBackground || canResumeForeground,
          allowForegroundOnly: !_permission!.readyForBackground,
        );
      }
    } else if (!running && _recoveryPending && _repository != null) {
      final canResumeForeground = _permission!.locationServiceEnabled &&
          (_permission!.locationWhileInUse || _permission!.locationAlways);
      await _restoreActiveSessionIfAny(
        backend: backend,
        repository: _repository!,
        canStartLocation:
            _permission!.readyForBackground || canResumeForeground,
        allowForegroundOnly: !_permission!.readyForBackground,
      );
    }
    notifyListeners();
  }

  Future<bool> openPermissionSettings() async {
    final opened = await const PermissionService().openSettings();
    _permission = await _safeCheckPermissions();
    notifyListeners();
    return opened;
  }

  /// Menghitung durasi aktif dalam milidetik berdasarkan rumus checkpoint:
  /// - `paused`: membeku total di `activeDurationMs`.
  /// - `running`: `activeDurationMs + (nowMs - lastResumedAtMs)`.
  int _computeActiveDurationMs() {
    final cp = _checkpoint;
    if (cp != null) {
      return cp.currentActiveDurationMs(
        _clock.nowUtc().millisecondsSinceEpoch,
      );
    }
    final status = _status;
    if (status != null) {
      return status.effectiveActiveDurationMs;
    }
    return liveElapsedSecondsNotifier.value * 1000;
  }

  void _syncLiveClockTimer() {
    final active = (_phase == TrackingPhase.recording ||
            _phase == TrackingPhase.preparing) &&
        !isPaused &&
        (_checkpoint?.isPaused != true) &&
        (_status != null || _sessionStartedAtUtc != null);
    if (active && _liveClockTimer == null) {
      if (!_monotonicMovingStopwatch.isRunning) {
        _monotonicMovingStopwatch.start();
      }
      _liveClockTimer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => _onLiveClockTick(),
      );
    } else if (!active && _liveClockTimer != null) {
      if (_monotonicMovingStopwatch.isRunning) {
        _monotonicMovingStopwatch.stop();
      }
      _liveClockTimer?.cancel();
      _liveClockTimer = null;
    }
  }

  void _onLiveClockTick({bool forceUpdateElapsed = false}) {
    if (isPaused || _checkpoint?.isPaused == true) {
      _syncLiveClockTimer();
      return;
    }
    if (!(_phase == TrackingPhase.recording ||
        _phase == TrackingPhase.preparing)) {
      if (!forceUpdateElapsed) {
        _syncLiveClockTimer();
        return;
      }
    }
    final status = _status;
    final nextElapsed = math.max(
      status?.elapsedSeconds ?? 0,
      _computeActiveDurationMs() ~/ 1000,
    );
    if (nextElapsed != liveElapsedSecondsNotifier.value) {
      liveElapsedSecondsNotifier.value = nextElapsed;
    }
    if (!forceUpdateElapsed) {
      if (!isJoggingSession &&
          (_descentKeepAliveActive ||
              ActiveHikeSessionStore.instance.cached?.mode ==
                  ActiveHikeMode.descent)) {
        _sessionBacktrackingSeconds++;
      }
      if (_lastTickWasOffline) {
        _sessionOfflineSeconds++;
      }
      _connectivitySampleTick++;
      if (_connectivitySampleTick == 1 || _connectivitySampleTick % 15 == 0) {
        unawaited(() async {
          try {
            final results = await Connectivity().checkConnectivity();
            _lastTickWasOffline = !hasInternetTransport(results);
          } catch (_) {}
        }());
      }
    }
    if (status == null) {
      _syncBackendNotificationMovingTime();
      return;
    }
    final nowUtc = _clock.nowUtc();
    final fixAt = status.lastValidFixAtUtc;
    final stale =
        fixAt != null && nowUtc.difference(fixAt) > const Duration(seconds: 10);
    if (status.hasValidFix && status.isMoving && !stale) {
      final maxOptimistic = status.movingSeconds + 2;
      final candidate = math.max(
        liveMovingSecondsNotifier.value + 1,
        status.movingSeconds,
      );
      final nextMoving = math.min(candidate, maxOptimistic);
      if (nextMoving != liveMovingSecondsNotifier.value) {
        liveMovingSecondsNotifier.value = nextMoving;
      }
    } else if (status.movingSeconds > liveMovingSecondsNotifier.value) {
      liveMovingSecondsNotifier.value = status.movingSeconds;
    }
    _syncBackendNotificationMovingTime();
  }

  /// Menjalankan pembaruan progres pos & notifikasi foreground secara ringan
  /// saat mode turun aktif tanpa menulis sesi ke riwayat pendakian.
  Future<void> startDescentKeepAlive(ActiveHikeSession session) async {
    if (!session.isActiveHike || session.mode != ActiveHikeMode.descent) {
      return;
    }
    await ActiveHikeProgressTracker.instance.ensureRouteLoadedForSession(
      session,
    );
    final loc = SharedLocationService.instance;
    final pos = (loc.freshPoint ?? loc.lastValidPoint)?.position;
    ActiveHikeProgressTracker.instance.updateFromPosition(
      pos,
      sessionOverride: session,
    );
    if (!_descentKeepAliveActive) {
      _descentKeepAliveActive = true;
      unawaited(loc.setBackgroundMode(true));
      _descentLease ??= loc.acquire();
      loc.addListener(_onDescentLocationTick);
    } else {
      unawaited(loc.setBackgroundMode(true));
    }
    final backend = _backend;
    if (backend is AndroidForegroundTrackingBackend) {
      await backend.startDescentNotification(session);
    }
  }

  Future<void> stopDescentKeepAlive() async {
    if (_descentKeepAliveActive) {
      _descentKeepAliveActive = false;
      SharedLocationService.instance.removeListener(_onDescentLocationTick);
    }
    unawaited(SharedLocationService.instance.setBackgroundMode(false));
    _descentLease?.release();
    _descentLease = null;
    final backend = _backend;
    if (backend is AndroidForegroundTrackingBackend) {
      await backend.stopDescentNotification();
    }
  }

  void _onDescentLocationTick() {
    if (!_descentKeepAliveActive) return;
    final session = ActiveHikeSessionStore.instance.cached;
    if (session == null ||
        !session.isActiveHike ||
        session.mode != ActiveHikeMode.descent) {
      unawaited(stopDescentKeepAlive());
      return;
    }
    final loc = SharedLocationService.instance;
    final pos = (loc.freshPoint ?? loc.lastValidPoint)?.position;
    ActiveHikeProgressTracker.instance.updateFromPosition(
      pos,
      sessionOverride: session,
    );
    unawaited(syncHikingNotificationNow(isDescentMode: true));
  }

  Future<void> syncHikingNotificationNow({bool isDescentMode = false}) async {
    final backend = _backend;
    if (backend is AndroidForegroundTrackingBackend) {
      await backend.syncHikingNotificationNow(isDescentMode: isDescentMode);
    }
  }

  /// Membatalkan sesi yang masih menunggu kunci GPS awal tanpa menyisakan
  /// entri kosong di Riwayat.
  Future<void> cancelPendingSession() async {
    final backend = _backend;
    if (backend == null) return;
    if (_phase == TrackingPhase.stopping || !isRecording) return;
    _manualStopInProgress = true;
    _phase = TrackingPhase.stopping;
    _syncLiveClockTimer();
    notifyListeners();
    try {
      final repo = _repository;
      final activeBeforeStop = await repo?.findActiveSession();
      final sessionId = _status?.sessionId ?? activeBeforeStop?.id;
      final pointCount = _status?.pointCount ?? 0;
      await backend.discard();
      if (repo != null && sessionId != null && pointCount == 0) {
        if (repo is DriftTrackingRepository) {
          await repo.discardSession(sessionId);
        } else {
          await repo.deleteSession(sessionId);
        }
      }
      _status = null;
      _timerSessionId = null;
      _sessionStartedAtUtc = null;
      _checkpoint = null;
      await _checkpointStore.clear(onlyIfSessionId: sessionId);
      _lastSyncedNotifMovingSeconds = null;
      _lastSyncedNotifPaused = null;
      _resetAchievementSessionSignals();
      liveMovingSecondsNotifier.value = 0;
      liveElapsedSecondsNotifier.value = 0;
      _error = null;
      _notice = null;
      _phase = TrackingPhase.idle;
      _syncLiveClockTimer();
    } catch (_) {
      _phase = TrackingPhase.idle;
    } finally {
      scheduleMicrotask(() {
        _manualStopInProgress = false;
      });
      notifyListeners();
    }
  }

  Future<void> _syncActiveHikeBackgroundProgress(LatLng? position) async {
    final session = ActiveHikeSessionStore.instance.cached ??
        await ActiveHikeSessionStore.instance.load(
          expectedOwnerUserId: ActiveAccountScope.currentUserId(),
        );
    if (session == null || !session.isActiveHike) return;
    await ActiveHikeProgressTracker.instance.ensureRouteLoadedForSession(
      session,
    );
    ActiveHikeProgressTracker.instance.updateFromPosition(
      position,
      sessionOverride: session,
    );
    await syncHikingNotificationNow(
      isDescentMode: session.mode == ActiveHikeMode.descent,
    );
  }

  void _onEvent(TrackingEvent event) {
    switch (event) {
      case TrackingProgressEvent(:final status):
        _status = status;
        final completed =
            status.sessionStatus == TrackingSessionStatus.completed;
        final cachedCp = _checkpointStore.cached;
        if (!completed) {
          if (cachedCp != null && cachedCp.sessionId == status.sessionId) {
            _checkpoint = cachedCp;
          } else if (_checkpoint == null ||
              _checkpoint!.sessionId != status.sessionId ||
              _checkpoint!.isPaused != status.isPaused) {
            final nowMs = _clock.nowUtc().millisecondsSinceEpoch;
            _checkpoint = TrackingSessionCheckpoint(
              sessionId: status.sessionId,
              activityType: status.activityType,
              status: status.isPaused
                  ? TrackingSessionCheckpoint.statusPaused
                  : TrackingSessionCheckpoint.statusRunning,
              startedAtMs: status.startedAtUtc.toUtc().millisecondsSinceEpoch,
              activeDurationMs: status.effectiveActiveDurationMs,
              lastResumedAtMs: status.isPaused
                  ? null
                  : (status.lastResumedAtUtc
                          ?.toUtc()
                          .millisecondsSinceEpoch ??
                      nowMs),
              pausedAtMs: status.isPaused
                  ? (status.pausedAtUtc?.toUtc().millisecondsSinceEpoch ??
                      nowMs)
                  : null,
              totalPausedDurationMs: status.totalPausedDurationMs,
            );
          }
        }
        final nextPhase = completed
            ? TrackingPhase.finished
            : (status.isPaused
                ? TrackingPhase.paused
                : TrackingPhase.recording);
        _phase = nextPhase;
        _error = null;
        final isNewSession = _timerSessionId != status.sessionId;
        if (isNewSession) {
          _timerSessionId = status.sessionId;
          _sessionStartedAtUtc ??= status.startedAtUtc;
        }
        if (status.isPaused) {
          if (status.movingSeconds > liveMovingSecondsNotifier.value) {
            liveMovingSecondsNotifier.value = status.movingSeconds;
          }
          liveElapsedSecondsNotifier.value = _computeActiveDurationMs() ~/ 1000;
        } else if (isNewSession) {
          liveMovingSecondsNotifier.value = math.max(
            liveMovingSecondsNotifier.value,
            status.movingSeconds,
          );
          liveElapsedSecondsNotifier.value = math.max(
            liveElapsedSecondsNotifier.value,
            math.max(status.elapsedSeconds, _computeActiveDurationMs() ~/ 1000),
          );
        } else {
          final currentMoving = liveMovingSecondsNotifier.value;
          final nextMoving = status.movingSeconds >= currentMoving
              ? status.movingSeconds
              : currentMoving;
          if (nextMoving != currentMoving) {
            liveMovingSecondsNotifier.value = nextMoving;
          }
          final nextElapsed = math.max(
            liveElapsedSecondsNotifier.value,
            math.max(status.elapsedSeconds, _computeActiveDurationMs() ~/ 1000),
          );
          if (nextElapsed != liveElapsedSecondsNotifier.value) {
            liveElapsedSecondsNotifier.value = nextElapsed;
          }
        }
        _syncLiveClockTimer();
        _syncBackendNotificationMovingTime();
        if (!status.isPaused &&
            !status.isJogging &&
            status.lastValidPoint != null &&
            ActiveHikeSessionStore.instance.cached?.isActiveHike == true) {
          unawaited(
            _syncActiveHikeBackgroundProgress(
              status.lastValidPoint!.position,
            ),
          );
        }
        if (!status.isPaused &&
            !simulationEnabled &&
            status.lastValidPoint != null) {
          final pt = status.lastValidPoint!;
          unawaited(
            AppPresenceService.instance.syncDeviceLocation(
              lat: pt.lat,
              lon: pt.lon,
              accuracyM: pt.accuracyM.isFinite ? pt.accuracyM.round() : null,
            ),
          );
        }
        if (completed) {
          _sessionStartedAtUtc = null;
          _checkpoint = null;
          unawaited(_checkpointStore.clear(onlyIfSessionId: status.sessionId));
          DriftTrackingRepository.notifyExternalChange();
        }
      case TrackingStoppedEvent(:final status, :final warning):
        final wasStopping = _manualStopInProgress ||
            _phase == TrackingPhase.stopping ||
            _phase == TrackingPhase.finished;
        if (status != null) {
          _status = status;
          if (status.movingSeconds > liveMovingSecondsNotifier.value) {
            liveMovingSecondsNotifier.value = status.movingSeconds;
          }
          if (status.elapsedSeconds > liveElapsedSecondsNotifier.value) {
            liveElapsedSecondsNotifier.value = status.elapsedSeconds;
          }
        }
        _error = null;
        _phase = TrackingPhase.finished;
        _sessionStartedAtUtc = null;
        _checkpoint = null;
        unawaited(_checkpointStore.clear(onlyIfSessionId: status?.sessionId));
        _notice = warning;
        _syncLiveClockTimer();
        if (!wasStopping) {
          unawaited(_completeStoppedFromNotification(status));
        } else {
          DriftTrackingRepository.notifyExternalChange();
        }
      case TrackingFailureEvent(:final message, :final fatal):
        if (fatal) {
          _error = message;
          _phase = TrackingPhase.error;
          _syncLiveClockTimer();
          unawaited(_abortServiceAfterFailure());
        } else {
          _notice = message;
        }
    }
    notifyListeners();
  }

  Future<void> _completeStoppedFromNotification(TrackingStatus? status) async {
    final repo = _repository;
    ActiveHikeSession? activeHike;
    try {
      activeHike = await ActiveHikeSessionStore.instance.load();
    } catch (_) {}

    final resolvedActivity = activeActivityType;
    final isJogging = resolvedActivity == TrackingSession.activityJogging;
    final sessionId = status?.sessionId ?? activeHike?.sessionId;
    final existing = (repo != null && sessionId != null)
        ? await repo.findSession(sessionId)
        : null;
    final effectiveDistanceM = math.max(
      (status?.distanceM.isFinite ?? false) ? status!.distanceM : 0.0,
      (existing?.distanceM.isFinite ?? false) ? existing!.distanceM : 0.0,
    );
    if (!isValidSessionDistance(
      activityType: resolvedActivity,
      distanceM: effectiveDistanceM,
    )) {
      await _discardSessionInternal(
        backend: null,
        repo: repo,
        isJogging: isJogging,
        sessionIds: <String>{
          if (sessionId != null) sessionId,
          if (existing != null) existing.id,
        },
      );
      _notice = kShortSessionDiscardedSnackMessage;
      notifyListeners();
      return;
    }
    final mountainContext = await _resolveMountainContext(
      isJogging: isJogging,
      activeSession: existing,
      activeHikeOverride: activeHike,
    );
    final movingSeconds = math.max(
      status?.movingSeconds ?? 0,
      liveMovingSecondsNotifier.value,
    );
    final telemetry = await _resolveFinalTelemetry(
      activeSession: existing,
      movingSeconds: movingSeconds,
    );
    LeaderboardEligibilityResult? eligibility;
    if (!isJogging && repo != null && sessionId != null) {
      final effectiveRoute = await _resolveRouteForCompletion(
        mountainId: mountainContext.mountainId,
        mountainName: mountainContext.mountainName,
        trailId: mountainContext.trailId,
        trailName: mountainContext.trailName,
        activeHike: activeHike,
      );
      List<TrackPoint> recordedPoints = const <TrackPoint>[];
      try {
        recordedPoints = await repo.points(sessionId);
      } catch (_) {}
      eligibility = evaluateLeaderboardEligibility(
        route: effectiveRoute,
        recordedPoints: recordedPoints,
        trackedDistanceM: existing?.distanceM ?? status?.distanceM,
      );
    }
    if (repo != null && sessionId != null) {
      await _persistCompletionMetadata(
        sessionId: sessionId,
        reachedSummit: !isJogging && (eligibility?.reachedFinalSummit ?? false),
        mountainId: mountainContext.mountainId,
        mountainName: mountainContext.mountainName,
        trailName: mountainContext.trailName,
        trailId: mountainContext.trailId,
        activityType: resolvedActivity,
        movingSecondsOverride:
            movingSeconds > 0 ? movingSeconds : status?.movingSeconds,
        caloriesKcal: telemetry.caloriesKcal,
        steps: telemetry.steps,
        eligibility: eligibility,
      );
    }
    if (!isJogging) {
      await _resetPrepareHikeAfterStop();
    }
    DriftTrackingRepository.notifyExternalChange();
    await HikeSyncOutboxWorker.instance.flushPending(
      repositoryOverride: repo is DriftTrackingRepository ? repo : null,
    );
  }

  Future<void> _abortServiceAfterFailure() async {
    try {
      await _backend?.stop();
    } catch (_) {
      // Pesan kegagalan utama sudah ditampilkan; kegagalan pembersihan tidak
      // boleh menutupinya.
    }
  }

  /// Membersihkan status tampilan sesi selesai di memori saat akun berganti.
  void resetForAccountChange() {
    if (isRecording) return;
    if (_descentKeepAliveActive) {
      unawaited(stopDescentKeepAlive());
    }
    _status = null;
    clearActiveRoute();
    _activeActivityType = TrackingSession.activityHiking;
    _recoveryPending = false;
    _timerSessionId = null;
    _sessionStartedAtUtc = null;
    _checkpoint = null;
    _lastSyncedNotifMovingSeconds = null;
    _lastSyncedNotifPaused = null;
    liveMovingSecondsNotifier.value = 0;
    liveElapsedSecondsNotifier.value = 0;
    _syncLiveClockTimer();
    _error = null;
    _notice = null;
    if (_initialized) {
      _phase = TrackingPhase.idle;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _liveClockTimer?.cancel();
    _liveClockTimer = null;
    liveMovingSecondsNotifier.dispose();
    liveElapsedSecondsNotifier.dispose();
    unawaited(stopDescentKeepAlive());
    _simulatedLocationSource?.removeListener(notifyListeners);
    _simulatedLocationSource?.dispose();
    _simulatedLocationSource = null;
    unawaited(_events?.cancel());
    _events = null;
    final backends = <TrackingBackend>{
      if (_realBackend != null) _realBackend!,
      if (_simulationBackend != null) _simulationBackend!,
      if (_backend != null) _backend!,
    };
    for (final backend in backends) {
      unawaited(backend.dispose());
    }
    _realBackend = null;
    _simulationBackend = null;
    _backend = null;
    final db = _database;
    _database = null;
    if (db != null) {
      DriftTrackingRepository.unregisterDatabase(db);
      unawaited(db.close());
    }
    super.dispose();
  }
}
