import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../../core/utils/clock.dart';
import '../../features/map/presentation/widgets/trail_map_bottom_panel.dart';
import '../../features/tracking/application/active_hike_session_store.dart';
import '../../features/tracking/application/recording_session.dart';
import '../../features/tracking/application/tracking_backend.dart';
import '../../features/tracking/application/tracking_runtime.dart';
import '../../features/tracking/application/tracking_session_checkpoint.dart';
import '../../features/tracking/application/tracking_status.dart';
import '../../features/tracking/domain/session_distance_validator.dart';
import '../../features/tracking/domain/tracking_repository.dart';
import '../../features/tracking/domain/tracking_session.dart';
import '../../features/tracking/presentation/tracking_view_data.dart';
import '../auth/active_account_scope.dart';
import '../location/location_source.dart';
import '../power/device_battery_reader.dart';
import 'tracking_foreground_service.dart';
import 'tracking_task_handler.dart';

typedef ForegroundServiceStartFn = Future<bool> Function({
  required String activityType,
  required String title,
  required String text,
});

typedef ForegroundServiceUpdateFn = Future<void> Function({
  required String title,
  required String text,
});

typedef ForegroundServiceStopFn = Future<void> Function();

/// Pasangan judul + isi notifikasi foreground Android.
class TrackingNotificationContent {
  const TrackingNotificationContent({
    required this.title,
    required this.text,
  });

  final String title;
  final String text;
}

/// Menyusun konten notifikasi foreground terpisah secara ketat antara mode
/// Hiking (gunung, jalur, naik/turun, dan persenan menuju pos berikutnya) dan
/// mode Jogging (satu sumber kebenaran dengan halaman Tracking Jogging).
TrackingNotificationContent buildTrackingNotificationContent({
  required String activityType,
  TrackingStatus? status,
  ActiveHikeSession? activeHike,
  NextPostProgress? progress,
  bool isDescentMode = false,
  bool isPaused = false,
  int? movingSecondsOverride,
  DateTime? nowUtc,
  String? mountainNameOverride,
  String? trailNameOverride,
}) {
  final effectiveDescent =
      isDescentMode || activeHike?.mode == ActiveHikeMode.descent;
  final isJogging = !effectiveDescent &&
      TrackingSession.normalizeActivityType(activityType) ==
          TrackingSession.activityJogging;

  if (isJogging) {
    final title = isPaused ? 'Jogging dijeda' : 'Merekam jogging';
    final metrics = JoggingDisplayMetrics.fromStatus(
      status,
      nowUtc: nowUtc,
      movingSecondsOverride: movingSecondsOverride,
    );
    final core =
        'Waktu ${metrics.timerText} · ${metrics.distanceWithUnit} · Pace ${metrics.paceText}/km';
    return TrackingNotificationContent(
      title: title,
      text: isPaused ? 'Jeda · $core' : core,
    );
  }

  final mountain =
      (mountainNameOverride ?? activeHike?.mountainName)?.trim() ?? '';
  final trail = (trailNameOverride ?? activeHike?.trailName)?.trim() ?? '';
  final directionTag = isPaused
      ? 'Dijeda'
      : (effectiveDescent ? 'Turun' : 'Naik');
  final String routeTitle;
  if (mountain.isNotEmpty && trail.isNotEmpty) {
    routeTitle = '$mountain · $trail · $directionTag';
  } else if (mountain.isNotEmpty) {
    routeTitle = '$mountain · $directionTag';
  } else if (trail.isNotEmpty) {
    routeTitle = '$trail · $directionTag';
  } else {
    routeTitle = isPaused
        ? 'Tracking dijeda'
        : (effectiveDescent ? 'Pendakian · Turun' : 'Pendakian · Naik');
  }

  final storedProgress = progress ?? activeHike?.toStoredProgress();
  final pct = (storedProgress?.percent ?? 0).clamp(0, 100);
  final nextPostRaw = storedProgress?.nextPostName.trim() ?? '';
  final targetName = nextPostRaw.isNotEmpty
      ? nextPostRaw
      : (effectiveDescent ? 'Basecamp' : 'Puncak');
  final text = isPaused
      ? 'Tracking dijeda · $pct% menuju $targetName'
      : '$pct% menuju $targetName';

  return TrackingNotificationContent(title: routeTitle, text: text);
}

/// Jembatan ketukan notifikasi foreground Android (baik saat cold start via intent
/// [MainActivity] maupun saat aplikasi sudah berjalan via [TrackingTaskHandler]).
class TrackingNotificationBridge {
  TrackingNotificationBridge._();

  static final TrackingNotificationBridge instance =
      TrackingNotificationBridge._();

  static const MethodChannel _channel =
      MethodChannel('id.nama.nama_app/tracking_notification');

  final StreamController<void> _taps = StreamController<void>.broadcast();
  bool _initialized = false;
  bool _pendingTap = false;

  Stream<void> get taps => _taps.stream;

  void initialize() {
    if (_initialized || !Platform.isAndroid) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onNotificationTapped') {
        emitTap();
      }
    });
  }

  void emitTap() {
    _pendingTap = true;
    if (!_taps.isClosed) {
      _taps.add(null);
    }
  }

  Future<bool> consumePendingColdStartTap() async {
    var pressed = _pendingTap;
    _pendingTap = false;
    if (!Platform.isAndroid) return pressed;
    initialize();
    try {
      final nativePending =
          await _channel.invokeMethod<bool>('consumePendingTap');
      if (nativePending == true) {
        pressed = true;
      }
    } catch (_) {}
    return pressed;
  }
}

/// Backend pelacakan Android yang menjalankan [TrackingRuntime] di proses utama
/// dengan satu koneksi SQLite & `FusedLocationProviderClient`, sembari menyalakan
/// Foreground Service lokasi sebagai keep-alive non-fatal.
///
/// Jika Foreground Service ditolak/gagal (mis. `POST_NOTIFICATIONS` ditolak atau
/// pembatasan OS), perekaman GPS dan timer elapsed tetap berjalan penuh.
class AndroidForegroundTrackingBackend implements TrackingBackend {
  AndroidForegroundTrackingBackend({
    required TrackingRepository repository,
    Clock clock = const SystemClock(),
    LocationSource locationSource = const RealLocationSource(),
    BatteryReader? batteryReader,
    TrackingSessionCheckpointStore? checkpointStore,
    this.databasePath,
    ForegroundServiceStartFn? startForegroundServiceOverride,
    ForegroundServiceUpdateFn? updateForegroundServiceOverride,
    ForegroundServiceStopFn? stopForegroundServiceOverride,
  })  : _repository = repository,
        _clock = clock,
        _locationSource = locationSource,
        _batteryReader = batteryReader,
        _checkpointStore =
            checkpointStore ?? TrackingSessionCheckpointStore.instance,
        _startForegroundServiceOverride = startForegroundServiceOverride,
        _updateForegroundServiceOverride = updateForegroundServiceOverride,
        _stopForegroundServiceOverride = stopForegroundServiceOverride {
    if (_startForegroundServiceOverride == null && Platform.isAndroid) {
      try {
        TrackingForegroundService.initialize();
        TrackingNotificationBridge.instance.initialize();
        FlutterForegroundTask.addTaskDataCallback(_onTaskData);
        _callbackRegistered = true;
      } catch (_) {}
    }
  }

  final TrackingRepository _repository;
  final Clock _clock;
  final LocationSource _locationSource;
  final BatteryReader? _batteryReader;
  final TrackingSessionCheckpointStore _checkpointStore;
  final String? databasePath;
  final ForegroundServiceStartFn? _startForegroundServiceOverride;
  final ForegroundServiceUpdateFn? _updateForegroundServiceOverride;
  final ForegroundServiceStopFn? _stopForegroundServiceOverride;

  final StreamController<TrackingEvent> _events =
      StreamController<TrackingEvent>.broadcast();

  TrackingRuntime? _runtime;
  TrackingStatus? _lastStatus;
  bool _startedEmitted = false;
  bool _foregroundServiceActive = false;
  bool _callbackRegistered = false;
  String? _lastNotificationTitle;
  String? _lastNotificationText;
  int? _syncedMovingSecondsOverride;
  String _activeActivityType = TrackingSession.activityHiking;
  bool _manualPaused = false;

  @override
  Stream<TrackingEvent> get events => _events.stream;

  bool get isForegroundServiceActive => _foregroundServiceActive;

  @override
  Future<bool> isRunning() async => _runtime != null;

  @override
  Future<void> start({
    String activityType = TrackingSession.activityHiking,
    bool allowForegroundOnly = false,
  }) async {
    if (_runtime != null) {
      await requestStatus();
      return;
    }

    final normalizedType = TrackingSession.normalizeActivityType(activityType);
    _activeActivityType = normalizedType;
    final recording = await openOrStartRecordingSession(
      repository: _repository,
      clock: _clock,
      activityType: normalizedType,
      ownerUserId: ActiveAccountScope.currentUserId(),
      checkpointStore: _checkpointStore,
    );
    _manualPaused = recording.isPaused;

    _startedEmitted = false;
    _lastNotificationTitle = null;
    _lastNotificationText = null;
    _syncedMovingSecondsOverride = null;
    final runtime = TrackingRuntime(
      recording: recording,
      location: _locationSource,
      battery: _batteryReader ?? DeviceBatteryReader(),
      clock: _clock,
      onUpdate: _onRuntimeUpdate,
      onError: (error) {
        if (!_events.isClosed) {
          _events.add(TrackingFailureEvent(error.message, fatal: error.fatal));
        }
      },
      allowForegroundOnly: allowForegroundOnly,
    );

    await runtime.start();
    _runtime = runtime;
    await _startForegroundKeepAlive(normalizedType);
    unawaited(
      _syncCheckpointToForegroundService(
        recording.checkpoint,
        command: recording.isPaused
            ? TrackingTaskProtocol.pauseCommand
            : TrackingTaskProtocol.resumeCommand,
      ),
    );
  }

  Future<void> _syncCheckpointToForegroundService(
    TrackingSessionCheckpoint? checkpoint, {
    required String command,
  }) async {
    if (_startForegroundServiceOverride != null || !Platform.isAndroid) return;
    try {
      if (checkpoint == null) {
        await FlutterForegroundTask.removeData(
          key: TrackingTaskProtocol.checkpointKey,
        );
        return;
      }
      final payload = checkpoint.toJson();
      await FlutterForegroundTask.saveData(
        key: TrackingTaskProtocol.checkpointKey,
        value: jsonEncode(payload),
      );
      FlutterForegroundTask.sendDataToTask(<String, Object?>{
        TrackingTaskProtocol.commandKey: command,
        'checkpoint': payload,
      });
    } catch (_) {}
  }

  void _onRuntimeUpdate(TrackingRuntimeUpdate update) {
    final status = TrackingStatus.fromRuntimeUpdate(update);
    _lastStatus = status;
    final started = !_startedEmitted;
    _startedEmitted = true;
    if (!_events.isClosed) {
      _events.add(TrackingProgressEvent(status, started: started));
    }
    unawaited(_updateForegroundNotification(status, force: started));
  }

  TrackingNotificationContent _resolveContent({
    required String activityType,
    TrackingStatus? status,
    bool isPaused = false,
    bool isDescentMode = false,
    int? movingSecondsOverride,
  }) {
    final activeHike = ActiveHikeSessionStore.instance.cached;
    final liveProgress = ActiveHikeProgressTracker.instance.progressNotifier.value;
    final effectiveMoving = movingSecondsOverride ??
        (status == null
            ? _syncedMovingSecondsOverride
            : (_syncedMovingSecondsOverride != null
                ? math.max(status.movingSeconds, _syncedMovingSecondsOverride!)
                : status.movingSeconds));
    return buildTrackingNotificationContent(
      activityType: activityType,
      status: status,
      activeHike: activeHike,
      progress: liveProgress,
      isDescentMode: isDescentMode,
      isPaused: isPaused,
      movingSecondsOverride: effectiveMoving,
      nowUtc: _clock.nowUtc(),
    );
  }

  Future<void> _startForegroundKeepAlive(
    String activityType, {
    bool isDescentMode = false,
  }) async {
    final content = _resolveContent(
      activityType: activityType,
      status: _lastStatus,
      isPaused: _manualPaused || (_lastStatus?.isPaused ?? false),
      isDescentMode: isDescentMode,
    );
    _lastNotificationTitle = content.title;
    _lastNotificationText = content.text;
    try {
      final overrideStart = _startForegroundServiceOverride;
      if (overrideStart != null) {
        _foregroundServiceActive = await overrideStart(
          activityType: activityType,
          title: content.title,
          text: content.text,
        );
        return;
      }
      if (!Platform.isAndroid) return;
      if (await FlutterForegroundTask.isRunningService) {
        _foregroundServiceActive = true;
        await FlutterForegroundTask.updateService(
          notificationTitle: content.title,
          notificationText: content.text,
        );
        return;
      }
      final buttons = activityType == TrackingSession.activityJogging
          ? const <NotificationButton>[
              NotificationButton(id: 'stop', text: 'Hentikan'),
            ]
          : const <NotificationButton>[];
      final result = await FlutterForegroundTask.startService(
        serviceId: 4101,
        serviceTypes: const <ForegroundServiceTypes>[
          ForegroundServiceTypes.location,
        ],
        notificationTitle: content.title,
        notificationText: content.text,
        notificationIcon: const NotificationIcon(
          metaDataName: 'com.pravera.flutter_foreground_task.notification_icon',
        ),
        notificationButtons: buttons,
        callback: trackingTaskCallback,
      );
      _foregroundServiceActive = result is! ServiceRequestFailure;
    } catch (_) {
      _foregroundServiceActive = false;
    }
  }

  Future<void> _pushNotificationContent(
    TrackingNotificationContent content, {
    bool force = false,
  }) async {
    if (!_foregroundServiceActive) return;
    final contentChanged = _lastNotificationTitle != content.title ||
        _lastNotificationText != content.text;
    if (!contentChanged) {
      return;
    }
    _lastNotificationTitle = content.title;
    _lastNotificationText = content.text;

    try {
      final overrideUpdate = _updateForegroundServiceOverride;
      if (overrideUpdate != null) {
        await overrideUpdate(title: content.title, text: content.text);
        return;
      }
      if (!Platform.isAndroid) return;
      await FlutterForegroundTask.updateService(
        notificationTitle: content.title,
        notificationText: content.text,
      );
    } catch (_) {}
  }

  Future<void> _updateForegroundNotification(
    TrackingStatus status, {
    bool force = false,
  }) async {
    if (!_foregroundServiceActive) return;
    final content = _resolveContent(
      activityType: status.activityType,
      status: status,
      isPaused: status.isPaused,
    );
    await _pushNotificationContent(content, force: force);
  }

  /// Memperbarui metrik notifikasi foreground segera agar identik setiap perubahan
  /// dengan halaman tracking jogging sebagai satu sumber kebenaran.
  Future<void> syncNotificationMovingTime({
    required int movingSeconds,
    required bool isPaused,
    TrackingStatus? statusOverride,
  }) async {
    _syncedMovingSecondsOverride = movingSeconds;
    if (statusOverride != null) {
      _lastStatus = statusOverride;
    }
    if (!_foregroundServiceActive) return;
    final status = statusOverride ?? _lastStatus;
    final activityType =
        status?.activityType ?? TrackingSession.activityJogging;
    final content = _resolveContent(
      activityType: activityType,
      status: status,
      isPaused: isPaused,
      movingSecondsOverride: movingSeconds,
    );
    await _pushNotificationContent(content, force: true);
  }

  /// Memperbarui notifikasi foreground pendakian/turun segera saat progres
  /// pos dihitung ulang agar angkanya identik 100% dengan halaman Peta.
  Future<void> syncHikingNotificationNow({bool isDescentMode = false}) async {
    if (!_foregroundServiceActive) return;
    final status = _lastStatus;
    final activityType = status?.activityType ?? _activeActivityType;
    final content = _resolveContent(
      activityType: activityType,
      status: status,
      isPaused: (status?.isPaused ?? false) || _manualPaused,
      isDescentMode: isDescentMode,
    );
    await _pushNotificationContent(content, force: true);
  }

  Future<void> startDescentNotification(ActiveHikeSession session) async {
    await _startForegroundKeepAlive(
      TrackingSession.activityHiking,
      isDescentMode: true,
    );
  }

  Future<void> updateDescentNotification(ActiveHikeSession session) async {
    if (!_foregroundServiceActive) {
      await startDescentNotification(session);
      return;
    }
    await syncHikingNotificationNow(isDescentMode: true);
  }

  Future<void> stopDescentNotification() async {
    if (_runtime != null) return;
    await _stopForegroundKeepAlive();
  }

  Future<void> _stopForegroundKeepAlive() async {
    _foregroundServiceActive = false;
    _manualPaused = false;
    _lastNotificationTitle = null;
    _lastNotificationText = null;
    _syncedMovingSecondsOverride = null;
    try {
      final overrideStop = _stopForegroundServiceOverride;
      if (overrideStop != null) {
        await overrideStop();
        return;
      }
      if (!Platform.isAndroid) return;
      if (await FlutterForegroundTask.isRunningService) {
        await FlutterForegroundTask.stopService();
      }
    } catch (_) {}
  }

  void _onTaskData(Object data) {
    if (data is! Map) return;
    final type = data['type'];
    if (type == TrackingTaskProtocol.stopCommand) {
      final status = _lastStatus;
      final isTooShort = status != null &&
          !isValidSessionDistance(
            activityType: status.activityType,
            distanceM: status.distanceM,
          );
      if (isTooShort) {
        unawaited(_stopShortFromNotification());
      } else {
        unawaited(stop());
      }
    } else if (type == TrackingTaskProtocol.notificationPressedType) {
      TrackingNotificationBridge.instance.emitTap();
    }
  }

  Future<void> _stopShortFromNotification() async {
    final runtime = _runtime;
    final status = _lastStatus;
    if (runtime != null) {
      await runtime.suspend();
      _runtime = null;
    }
    await _stopForegroundKeepAlive();
    if (!_events.isClosed) {
      _events.add(TrackingStoppedEvent(status: status));
    }
  }

  @override
  Future<TrackingStopResult> stop() async {
    final runtime = _runtime;
    if (runtime == null) {
      await _stopForegroundKeepAlive();
      unawaited(
        _syncCheckpointToForegroundService(
          null,
          command: TrackingTaskProtocol.stopCommand,
        ),
      );
      return const TrackingStopResult(clean: true);
    }
    await runtime.stop();
    _runtime = null;
    await _stopForegroundKeepAlive();
    unawaited(
      _syncCheckpointToForegroundService(
        null,
        command: TrackingTaskProtocol.stopCommand,
      ),
    );
    final event = TrackingStoppedEvent(status: _lastStatus);
    if (!_events.isClosed) {
      _events.add(event);
    }
    return const TrackingStopResult(clean: true);
  }

  @override
  Future<TrackingStopResult> discard() async {
    final runtime = _runtime;
    final sessionId = runtime?.session.id ?? _lastStatus?.sessionId;
    if (runtime != null) {
      await runtime.suspend();
      _runtime = null;
    }
    _lastStatus = null;
    await _checkpointStore.clear(onlyIfSessionId: sessionId);
    unawaited(
      _syncCheckpointToForegroundService(
        null,
        command: TrackingTaskProtocol.stopCommand,
      ),
    );
    await _stopForegroundKeepAlive();
    return const TrackingStopResult(clean: true);
  }

  @override
  Future<void> pause() async {
    _manualPaused = true;
    await _runtime?.pause();
    final cp = _runtime?.checkpoint;
    if (cp != null) {
      unawaited(
        _syncCheckpointToForegroundService(
          cp,
          command: TrackingTaskProtocol.pauseCommand,
        ),
      );
    }
    final status = _lastStatus;
    final content = _resolveContent(
      activityType: status?.activityType ?? _activeActivityType,
      status: status,
      isPaused: true,
    );
    unawaited(_pushNotificationContent(content, force: true));
  }

  @override
  Future<void> resume() async {
    _manualPaused = false;
    await _runtime?.resume();
    final cp = _runtime?.checkpoint;
    if (cp != null) {
      unawaited(
        _syncCheckpointToForegroundService(
          cp,
          command: TrackingTaskProtocol.resumeCommand,
        ),
      );
    }
    final status = _lastStatus;
    final content = _resolveContent(
      activityType: status?.activityType ?? _activeActivityType,
      status: status,
      isPaused: false,
    );
    unawaited(_pushNotificationContent(content, force: true));
  }

  void clearCurrentPoints() {
    _runtime?.clearPoints();
  }

  @override
  Future<void> requestStatus() async {
    final status = _lastStatus;
    if (status != null && !_events.isClosed) {
      _events.add(TrackingProgressEvent(status));
    }
  }

  @override
  Future<void> dispose() async {
    if (_callbackRegistered) {
      try {
        FlutterForegroundTask.removeTaskDataCallback(_onTaskData);
      } catch (_) {}
      _callbackRegistered = false;
    }
    await _runtime?.suspend();
    _runtime = null;
    await _stopForegroundKeepAlive();
    await _events.close();
  }
}
