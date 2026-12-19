import 'dart:async';

import '../../core/utils/clock.dart';
import '../../features/tracking/application/recording_session.dart';
import '../../features/tracking/application/tracking_backend.dart';
import '../../features/tracking/application/tracking_runtime.dart';
import '../../features/tracking/application/tracking_session_checkpoint.dart';
import '../../features/tracking/application/tracking_status.dart';
import '../../features/tracking/domain/tracking_repository.dart';
import '../../features/tracking/domain/tracking_session.dart';
import '../auth/active_account_scope.dart';
import '../location/location_source.dart';
import '../power/device_battery_reader.dart';

/// iOS tidak memakai TaskHandler: background location membuat isolate utama
/// tetap hidup saat layar terkunci. Sesi tetap ditulis ke DB yang sama.
/// Juga dipakai saat mode simulasi debug diaktifkan agar sumber lokasi simulasi
/// dapat dikendalikan langsung dari UI melalui kode tracking yang sama.
class IosLocalTrackingBackend implements TrackingBackend {
  IosLocalTrackingBackend({
    required TrackingRepository repository,
    Clock clock = const SystemClock(),
    LocationSource locationSource = const RealLocationSource(),
    BatteryReader? batteryReader,
    TrackingSessionCheckpointStore? checkpointStore,
  })  : _repository = repository,
        _clock = clock,
        _locationSource = locationSource,
        _batteryReader = batteryReader,
        _checkpointStore =
            checkpointStore ?? TrackingSessionCheckpointStore.instance;

  final TrackingRepository _repository;
  final Clock _clock;
  final LocationSource _locationSource;
  final BatteryReader? _batteryReader;
  final TrackingSessionCheckpointStore _checkpointStore;
  final StreamController<TrackingEvent> _events =
      StreamController<TrackingEvent>.broadcast();

  TrackingRuntime? _runtime;
  TrackingStatus? _lastStatus;
  bool _startedEmitted = false;

  @override
  Stream<TrackingEvent> get events => _events.stream;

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
    final recording = await openOrStartRecordingSession(
      repository: _repository,
      clock: _clock,
      activityType: TrackingSession.normalizeActivityType(activityType),
      ownerUserId: ActiveAccountScope.currentUserId(),
      checkpointStore: _checkpointStore,
    );
    _startedEmitted = false;
    final runtime = TrackingRuntime(
      recording: recording,
      location: _locationSource,
      battery: _batteryReader ?? DeviceBatteryReader(),
      clock: _clock,
      onUpdate: (update) {
        final status = TrackingStatus.fromRuntimeUpdate(update);
        _lastStatus = status;
        final started = !_startedEmitted;
        _startedEmitted = true;
        if (!_events.isClosed) {
          _events.add(TrackingProgressEvent(status, started: started));
        }
      },
      onError: (error) {
        if (!_events.isClosed) {
          _events.add(TrackingFailureEvent(error.message, fatal: error.fatal));
        }
      },
      allowForegroundOnly: allowForegroundOnly,
    );
    await runtime.start();
    _runtime = runtime;
  }

  @override
  Future<TrackingStopResult> stop() async {
    final runtime = _runtime;
    if (runtime == null) return const TrackingStopResult(clean: true);
    await runtime.stop();
    _runtime = null;
    final status = _lastStatus;
    final event = TrackingStoppedEvent(status: status);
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
    return const TrackingStopResult(clean: true);
  }

  @override
  Future<void> pause() async {
    await _runtime?.pause();
  }

  @override
  Future<void> resume() async {
    await _runtime?.resume();
  }

  /// Menghapus titik pada runtime sesi saat ini (khusus pengujian/skenario debug).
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
    await _runtime?.suspend();
    _runtime = null;
    await _events.close();
  }
}
