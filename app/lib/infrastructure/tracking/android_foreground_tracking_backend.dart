import 'dart:async';
import 'dart:io';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../../core/utils/clock.dart';
import '../../features/tracking/application/recording_session.dart';
import '../../features/tracking/application/tracking_backend.dart';
import '../../features/tracking/application/tracking_runtime.dart';
import '../../features/tracking/application/tracking_status.dart';
import '../../features/tracking/domain/tracking_repository.dart';
import '../../features/tracking/domain/tracking_session.dart';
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
    this.databasePath,
    ForegroundServiceStartFn? startForegroundServiceOverride,
    ForegroundServiceUpdateFn? updateForegroundServiceOverride,
    ForegroundServiceStopFn? stopForegroundServiceOverride,
  })  : _repository = repository,
        _clock = clock,
        _locationSource = locationSource,
        _batteryReader = batteryReader,
        _startForegroundServiceOverride = startForegroundServiceOverride,
        _updateForegroundServiceOverride = updateForegroundServiceOverride,
        _stopForegroundServiceOverride = stopForegroundServiceOverride {
    if (_startForegroundServiceOverride == null && Platform.isAndroid) {
      try {
        TrackingForegroundService.initialize();
        FlutterForegroundTask.addTaskDataCallback(_onTaskData);
        _callbackRegistered = true;
      } catch (_) {}
    }
  }

  final TrackingRepository _repository;
  final Clock _clock;
  final LocationSource _locationSource;
  final BatteryReader? _batteryReader;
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
  DateTime? _lastNotificationAt;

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
    final recording = await openOrStartRecordingSession(
      repository: _repository,
      clock: _clock,
      activityType: normalizedType,
      ownerUserId: ActiveAccountScope.currentUserId(),
    );

    _startedEmitted = false;
    final runtime = TrackingRuntime(
      recording: recording,
      location: _locationSource,
      battery: _batteryReader ?? DeviceBatteryReader(),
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
    unawaited(_startForegroundKeepAlive(normalizedType));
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

  Future<void> _startForegroundKeepAlive(String activityType) async {
    final title = activityType == TrackingSession.activityJogging
        ? 'Merekam jogging'
        : 'Merekam pendakian';
    const text = 'Perekaman GPS aktif';
    try {
      final overrideStart = _startForegroundServiceOverride;
      if (overrideStart != null) {
        _foregroundServiceActive = await overrideStart(
          activityType: activityType,
          title: title,
          text: text,
        );
        return;
      }
      if (!Platform.isAndroid) return;
      if (await FlutterForegroundTask.isRunningService) {
        _foregroundServiceActive = true;
        return;
      }
      final result = await FlutterForegroundTask.startService(
        serviceId: 4101,
        serviceTypes: const <ForegroundServiceTypes>[
          ForegroundServiceTypes.location,
        ],
        notificationTitle: title,
        notificationText: text,
        notificationIcon: const NotificationIcon(
          metaDataName: 'com.pravera.flutter_foreground_task.notification_icon',
        ),
        notificationButtons: const <NotificationButton>[
          NotificationButton(id: 'stop', text: 'Hentikan'),
        ],
        callback: trackingTaskCallback,
      );
      _foregroundServiceActive = result is! ServiceRequestFailure;
    } catch (_) {
      _foregroundServiceActive = false;
    }
  }

  Future<void> _updateForegroundNotification(
    TrackingStatus status, {
    bool force = false,
  }) async {
    if (!_foregroundServiceActive) return;
    final now = _clock.nowUtc();
    final last = _lastNotificationAt;
    if (!force &&
        last != null &&
        now.difference(last) < const Duration(seconds: 15)) {
      return;
    }
    _lastNotificationAt = now;

    final title = status.isPaused
        ? 'Rekaman dijeda'
        : (status.isJogging ? 'Merekam jogging' : 'Merekam pendakian');
    final distKm = '${(status.distanceM / 1000).toStringAsFixed(2)} km';
    final elapsedSec = now.difference(status.startedAtUtc).inSeconds;
    final h = elapsedSec ~/ 3600;
    final m = (elapsedSec % 3600) ~/ 60;
    final s = elapsedSec % 60;
    final durText = h > 0
        ? '${h}j ${m.toString().padLeft(2, '0')}m'
        : '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    final text = status.isPaused ? 'Jeda · $distKm · $durText' : '$distKm · $durText';

    try {
      final overrideUpdate = _updateForegroundServiceOverride;
      if (overrideUpdate != null) {
        await overrideUpdate(title: title, text: text);
        return;
      }
      if (!Platform.isAndroid) return;
      await FlutterForegroundTask.updateService(
        notificationTitle: title,
        notificationText: text,
      );
    } catch (_) {}
  }

  Future<void> _stopForegroundKeepAlive() async {
    _foregroundServiceActive = false;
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
      unawaited(stop());
    }
  }

  @override
  Future<TrackingStopResult> stop() async {
    final runtime = _runtime;
    if (runtime == null) {
      await _stopForegroundKeepAlive();
      return const TrackingStopResult(clean: true);
    }
    await runtime.stop();
    _runtime = null;
    await _stopForegroundKeepAlive();
    final event = TrackingStoppedEvent(status: _lastStatus);
    if (!_events.isClosed) {
      _events.add(event);
    }
    return const TrackingStopResult(clean: true);
  }

  @override
  Future<void> pause() async {
    await _runtime?.pause();
    final status = _lastStatus;
    if (status != null) {
      unawaited(_updateForegroundNotification(status, force: true));
    }
  }

  @override
  Future<void> resume() async {
    await _runtime?.resume();
    final status = _lastStatus;
    if (status != null) {
      unawaited(_updateForegroundNotification(status, force: true));
    }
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
