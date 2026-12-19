import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/utils/clock.dart';
import '../../../infrastructure/power/power_profile_manager.dart';
import '../domain/track_point.dart';
import '../domain/tracking_diagnostics.dart';
import '../domain/tracking_engine.dart';
import '../domain/tracking_session.dart';
import 'recording_session.dart';
import 'tracking_session_checkpoint.dart';

enum TrackingAccess {
  granted,
  whileInUse,
  denied,
  deniedForever,
  unableToDetermine,
  serviceDisabled,
}

class TrackingAccessException implements Exception {
  const TrackingAccessException(this.access);

  final TrackingAccess access;

  String get message => switch (access) {
        TrackingAccess.granted => 'Izin lokasi tersedia.',
        TrackingAccess.whileInUse =>
          'Izin lokasi harus "Selalu" agar rekaman berjalan di latar belakang.',
        TrackingAccess.denied => 'Izin lokasi belum diberikan.',
        TrackingAccess.deniedForever =>
          'Izin lokasi ditolak permanen. Buka pengaturan aplikasi.',
        TrackingAccess.unableToDetermine =>
          'Status izin lokasi tidak diketahui.',
        TrackingAccess.serviceDisabled => 'Layanan lokasi perangkat dimatikan.',
      };

  @override
  String toString() => message;
}

abstract interface class TrackingLocationSource {
  Future<TrackingAccess> checkAccess();
  Stream<TrackPoint> positions(PowerProfileConfig config);
}

abstract interface class BatteryReader {
  Future<int> levelPercent();
  Future<bool> isCharging();
}

class TrackingRuntimeUpdate {
  const TrackingRuntimeUpdate({
    required this.session,
    required this.snapshot,
    required this.pointCount,
    required this.profile,
    required this.batteryPercent,
    required this.isPaused,
    this.diagnostics,
    this.checkpoint,
    this.activeDurationMs,
  });

  final TrackingSession session;
  final TrackingSnapshot? snapshot;
  final int pointCount;
  final PowerProfile profile;
  final int? batteryPercent;
  final bool isPaused;
  final TrackingDiagnostics? diagnostics;
  final TrackingSessionCheckpoint? checkpoint;
  final int? activeDurationMs;
}

class TrackingRuntimeError {
  const TrackingRuntimeError(this.message, {this.fatal = false});

  final String message;
  final bool fatal;
}

/// Menjalankan aliran GPS, menulis tiap fix lewat [RecordingSession], dan
/// menyesuaikan interval/akurasi GPS ketika profil daya berubah.
class TrackingRuntime {
  TrackingRuntime({
    required RecordingSession recording,
    required TrackingLocationSource location,
    required BatteryReader battery,
    required void Function(TrackingRuntimeUpdate update) onUpdate,
    required void Function(TrackingRuntimeError error) onError,
    PowerProfileManager? power,
    Clock clock = const SystemClock(),
    this.batteryPollInterval = const Duration(minutes: 1),
    this.checkpointInterval = const Duration(seconds: 15),
    this.allowForegroundOnly = false,
  })  : _recording = recording,
        _location = location,
        _battery = battery,
        _onUpdate = onUpdate,
        _onError = onError,
        _power = power ?? PowerProfileManager(),
        _clock = clock,
        _paused = recording.isPaused;

  final RecordingSession _recording;
  final TrackingLocationSource _location;
  final BatteryReader _battery;
  final void Function(TrackingRuntimeUpdate update) _onUpdate;
  final void Function(TrackingRuntimeError error) _onError;
  final PowerProfileManager _power;
  final Clock _clock;
  final Duration batteryPollInterval;
  final Duration checkpointInterval;
  final bool allowForegroundOnly;

  StreamSubscription<TrackPoint>? _subscription;
  Timer? _batteryTimer;
  Timer? _gpsRetryTimer;
  Timer? _checkpointTimer;
  Future<void> _fixQueue = Future<void>.value();
  int? _batteryPercent;
  bool _started = false;
  bool _stopped = false;
  bool _paused = false;

  PowerProfile get profile => _power.profile;
  TrackingSession get session => _recording.session;
  TrackingSessionCheckpoint get checkpoint => _recording.checkpoint;
  bool get isPaused => _paused;

  Future<void> _ensureLocationAccess() async {
    final access = await _location.checkAccess();
    final allowed = access == TrackingAccess.granted ||
        (allowForegroundOnly && access == TrackingAccess.whileInUse);
    if (!allowed) {
      throw TrackingAccessException(access);
    }
  }

  void _startCheckpointTimer() {
    _checkpointTimer?.cancel();
    if (_stopped || _paused) return;
    _checkpointTimer = Timer.periodic(
      checkpointInterval,
      (_) {
        if (_started && !_stopped && !_paused) {
          unawaited(_recording.persistCheckpoint());
        }
      },
    );
  }

  Future<void> start() async {
    if (_started) return;
    _paused = _recording.isPaused;
    if (!_paused) {
      await _ensureLocationAccess();
    }
    await _refreshBattery();
    _started = true;
    if (!_paused) {
      await _startLocation();
      _startCheckpointTimer();
    }
    _batteryTimer = Timer.periodic(
      batteryPollInterval,
      (_) => unawaited(_refreshBattery()),
    );
    _emit();
  }

  Future<void> _startLocation() async {
    _gpsRetryTimer?.cancel();
    _gpsRetryTimer = null;
    await _subscription?.cancel();
    final config = PowerProfileConfig.of(_power.profile);
    _subscription = _location.positions(config).listen(
      _enqueueFix,
      onError: (Object error) {
        if (kDebugMode) {
          debugPrint('TrackingRuntime GPS stream error: $error');
        }
        _onError(
          const TrackingRuntimeError(
            'Sinyal GPS terputus sementara.',
            fatal: false,
          ),
        );
        if (_started && !_paused && !_stopped) {
          _gpsRetryTimer?.cancel();
          _gpsRetryTimer = Timer(const Duration(seconds: 3), () {
            if (_started && !_paused && !_stopped) {
              unawaited(_startLocation());
            }
          });
        }
      },
    );
  }

  void _enqueueFix(TrackPoint point) {
    if (_stopped || _paused) return;
    _fixQueue = _fixQueue.then((_) async {
      if (_stopped || _paused) return;
      try {
        await _recording.onFix(point);
        if (_stopped || _paused) return;
        // Selalu kabari UI, juga untuk fix yang ditolak: hitungan diagnosa dan
        // umur fix harus tetap bergerak agar angka lama tidak tampak segar.
        _emit();
      } catch (error) {
        if (kDebugMode) {
          debugPrint('TrackingRuntime onFix error: $error');
        }
        _onError(
          const TrackingRuntimeError(
            'Titik lokasi belum bisa disimpan di perangkat.',
            fatal: true,
          ),
        );
      }
    });
  }

  Future<void> _refreshBattery() async {
    try {
      final level = await _battery.levelPercent();
      final charging = await _battery.isCharging();
      _batteryPercent = level;
      final before = _power.profile;
      final after = _power.update(level, charging: charging);
      if (_started && !_paused && after != before) {
        await _startLocation();
        _emit();
      }
    } catch (error) {
      if (kDebugMode) {
        debugPrint('TrackingRuntime _refreshBattery error: $error');
      }
      // Kegagalan pembacaan sensor sekunder (baterai) tidak boleh menghentikan
      // atau memicu spanduk kesalahan perekaman GPS.
    }
  }

  /// Menghentikan aliran GPS sementara dan menjeda perhitungan waktu aktif/gerak,
  /// jarak, elevasi, serta estimator hingga [resume] dipanggil.
  Future<void> pause() async {
    if (!_started || _stopped || _paused) return;
    _paused = true;
    _gpsRetryTimer?.cancel();
    _gpsRetryTimer = null;
    _checkpointTimer?.cancel();
    _checkpointTimer = null;
    await _subscription?.cancel();
    _subscription = null;
    await _fixQueue;
    await _recording.pauseRecording(_clock.nowUtc());
    _emit();
  }

  void clearPoints() {
    _recording.clearPoints();
    _emit();
  }

  Future<void> resume() async {
    if (!_started || _stopped || !_paused) return;
    await _ensureLocationAccess();
    await _recording.resumeRecording(_clock.nowUtc());
    _paused = false;
    await _startLocation();
    _startCheckpointTimer();
    _emit();
  }

  Future<TrackingSession> stop() async {
    if (_stopped) return _recording.session;
    _stopped = true;
    _batteryTimer?.cancel();
    _gpsRetryTimer?.cancel();
    _gpsRetryTimer = null;
    _checkpointTimer?.cancel();
    _checkpointTimer = null;
    await _subscription?.cancel();
    _subscription = null;
    await _fixQueue;
    final finished = await _recording.finish();
    _emit();
    return finished;
  }

  /// Menghentikan sumber daya tanpa menyelesaikan sesi. Dipakai ketika proses
  /// layanan dimatikan; sesi tetap aktif untuk dipulihkan.
  Future<void> suspend() async {
    if (_stopped) return;
    _stopped = true;
    _batteryTimer?.cancel();
    _gpsRetryTimer?.cancel();
    _gpsRetryTimer = null;
    _checkpointTimer?.cancel();
    _checkpointTimer = null;
    await _subscription?.cancel();
    _subscription = null;
    await _fixQueue;
  }

  void _emit() {
    try {
      _onUpdate(
        TrackingRuntimeUpdate(
          session: _recording.session,
          snapshot: _recording.snapshot,
          pointCount: _recording.pointCount,
          profile: _power.profile,
          batteryPercent: _batteryPercent,
          isPaused: _paused,
          diagnostics: _recording.diagnostics,
          checkpoint: _recording.checkpoint,
          activeDurationMs: _recording.currentActiveDurationMs(_clock.nowUtc()),
        ),
      );
    } catch (_) {
      // Callback UI/task tidak boleh menghentikan penulisan titik.
    }
  }
}
