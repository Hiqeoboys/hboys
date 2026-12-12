import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/core/utils/clock.dart';
import 'package:nama_app/features/tracking/application/tracking_controller.dart';
import 'package:nama_app/features/tracking/application/tracking_runtime.dart';
import 'package:nama_app/features/tracking/application/tracking_status.dart';
import 'package:nama_app/features/tracking/domain/track_point.dart';
import 'package:nama_app/features/tracking/domain/tracking_engine.dart';
import 'package:nama_app/features/tracking/domain/tracking_repository.dart';
import 'package:nama_app/features/tracking/domain/tracking_session.dart';
import 'package:nama_app/infrastructure/location/location_source.dart';
import 'package:nama_app/infrastructure/power/power_profile_manager.dart';
import 'package:nama_app/infrastructure/tracking/android_foreground_tracking_backend.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _InMemoryTrackingRepo implements TrackingRepository {
  final Map<String, TrackingSession> _sessions = <String, TrackingSession>{};
  final Map<String, List<TrackPoint>> _points = <String, List<TrackPoint>>{};
  final StreamController<List<TrackingSession>> _watch =
      StreamController<List<TrackingSession>>.broadcast();

  @override
  Future<void> saveSession(TrackingSession session) async {
    _sessions[session.id] = session;
    if (!_watch.isClosed) {
      _watch.add(_sessions.values.toList());
    }
  }

  @override
  Future<TrackingSession?> findSession(String id) async => _sessions[id];

  @override
  Future<TrackingSession?> findActiveSession() async {
    for (final s in _sessions.values) {
      if (s.status == TrackingSessionStatus.active) return s;
    }
    return null;
  }

  @override
  Stream<List<TrackingSession>> watchSessions() => _watch.stream;

  @override
  Future<void> deleteSession(String id) async {
    _sessions.remove(id);
    _points.remove(id);
  }

  @override
  Future<void> addPoint(String sessionId, TrackPoint point) async {
    _points.putIfAbsent(sessionId, () => <TrackPoint>[]).add(point);
  }

  @override
  Future<void> clearPoints(String sessionId) async {
    _points.remove(sessionId);
  }

  @override
  Future<List<TrackPoint>> points(String sessionId) async =>
      List<TrackPoint>.unmodifiable(_points[sessionId] ?? const <TrackPoint>[]);

  @override
  Future<TrackPoint?> latestPoint(String sessionId) async {
    final list = _points[sessionId];
    if (list == null || list.isEmpty) return null;
    return list.last;
  }
}

class _StubLocationSource implements LocationSource {
  final StreamController<TrackPoint> _controller =
      StreamController<TrackPoint>.broadcast();

  void emit(TrackPoint point) {
    if (!_controller.isClosed) _controller.add(point);
  }

  @override
  Future<TrackingAccess> checkAccess() async => TrackingAccess.granted;

  @override
  Stream<TrackPoint> positions(PowerProfileConfig config) => _controller.stream;

  Future<void> dispose() async => _controller.close();
}

class _FixedBatteryReader implements BatteryReader {
  @override
  Future<bool> isCharging() async => false;

  @override
  Future<int> levelPercent() async => 82;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Pause -> 15 menit latar -> Resume (Hiking & Jogging)', () {
    test('TrackingEngine membekukan metrik saat jeda & menolak fix pra-resume',
        () {
      final engine = TrackingEngine();
      final t0 = DateTime.utc(2026, 12, 5, 7, 0, 0);

      // Berjalan maju ~30m dalam 20 detik (~1.5 m/s)
      TrackingSnapshot? snap;
      for (var i = 0; i <= 10; i++) {
        snap = engine.onFix(
          TrackPoint(
            lat: -7.5000 + i * 0.00003,
            lon: 110.4000,
            timestampUtc: t0.add(Duration(seconds: i * 2)),
            accuracyM: 4.0,
            altitudeM: 1000.0 + i * 0.5,
            speedMps: 1.6,
          ),
        );
      }
      expect(snap, isNotNull);
      final distBeforePause = snap!.distanceM;
      final movingBeforePause = snap.movingTime.inSeconds;
      final gainBeforePause = snap.gainM;
      expect(distBeforePause, greaterThan(20.0));
      expect(movingBeforePause, greaterThanOrEqualTo(10));

      // Jeda selama 16 menit (simulasi layar mati / latar belakang)
      final pauseAt = t0.add(const Duration(seconds: 21));
      engine.pause(pauseAt);

      // Fix saat masih jeda wajib ditolak
      final duringPause = engine.onFix(
        TrackPoint(
          lat: -7.495,
          lon: 110.405,
          timestampUtc: pauseAt.add(const Duration(minutes: 5)),
          accuracyM: 4.0,
          altitudeM: 1200.0,
          speedMps: 2.0,
        ),
      );
      expect(duringPause, isNull);

      final resumeAt = pauseAt.add(const Duration(minutes: 16));
      engine.resume(resumeAt);

      // Fix cached OS ber-timestamp sebelum/selama jeda wajib ditolak
      final stalePreResume = engine.onFix(
        TrackPoint(
          lat: -7.490,
          lon: 110.410,
          timestampUtc: resumeAt.subtract(const Duration(seconds: 10)),
          accuracyM: 4.0,
          altitudeM: 1300.0,
          speedMps: 2.0,
        ),
      );
      expect(stalePreResume, isNull);

      // Titik awal pasca resume (melompat lokasi jauh saat dijeda tidak boleh menyambung garis lurus)
      final resumePoint0 = engine.onFix(
        TrackPoint(
          lat: -7.4800,
          lon: 110.4200,
          timestampUtc: resumeAt.add(const Duration(seconds: 1)),
          accuracyM: 4.0,
          altitudeM: 1005.0,
          speedMps: 0.0,
        ),
      );
      // Karena segment diputus dan speed 0, jarak tidak meloncat ratusan meter
      final latestAfterResume = engine.latestSnapshot!;
      expect(latestAfterResume.distanceM, closeTo(distBeforePause, 0.5));
      expect(latestAfterResume.movingTime.inSeconds, movingBeforePause);
      expect(latestAfterResume.gainM, closeTo(gainBeforePause, 0.5));
      expect(
        engine.activeElapsedAt(resumeAt.add(const Duration(seconds: 5))).inSeconds,
        closeTo(26, 1),
      );
      expect(resumePoint0 == null || resumePoint0.distanceM >= distBeforePause, isTrue);
    });

    test(
        'TrackingController mengunci movingTime saat jeda, membatasi drift +2s, & menjaga sinkronisasi notifikasi Jogging',
        () async {
      final t0 = DateTime.utc(2026, 12, 5, 6, 0, 0);
      final clock = FakeClock(t0);
      final repo = _InMemoryTrackingRepo();
      final loc = _StubLocationSource();
      final notifUpdates = <({String title, String text})>[];

      final backend = AndroidForegroundTrackingBackend(
        repository: repo,
        clock: clock,
        locationSource: loc,
        batteryReader: _FixedBatteryReader(),
        startForegroundServiceOverride: ({
          required String activityType,
          required String title,
          required String text,
        }) async {
          notifUpdates.add((title: title, text: text));
          return true;
        },
        updateForegroundServiceOverride: ({
          required String title,
          required String text,
        }) async {
          notifUpdates.add((title: title, text: text));
        },
        stopForegroundServiceOverride: () async {},
      );

      final ctrl = TrackingController.instance;
      await ctrl.configureForTesting(
        backend: backend,
        repository: repo,
        clock: clock,
      );

      final started = await ctrl.startBackendDirectForTesting(
        activityType: TrackingSession.activityJogging,
      );
      expect(started, isTrue);

      // Sebelum fix GPS pertama tiba, pause -> resume tetap memperbarui notifikasi
      await ctrl.pause();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(notifUpdates.last.title, 'Jogging dijeda');

      // Tunggu 16 menit selama jeda -> tick tidak boleh menambah movingSeconds atau elapsed
      clock.advance(const Duration(minutes: 16));
      ctrl.tickLiveClockForTesting();
      expect(ctrl.liveMovingSeconds, 0);
      expect(ctrl.liveElapsedSeconds, 0);

      await ctrl.resume();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(notifUpdates.last.title, 'Merekam jogging');

      // Simulasikan status bergerak engine dengan movingSeconds = 120
      ctrl.setRecordingForTesting(
        recording: true,
        status: TrackingStatus(
          sessionId: 'jog-1',
          sessionStatus: TrackingSessionStatus.active,
          startedAtUtc: t0.add(const Duration(minutes: 16)),
          distanceM: 1250,
          movingSeconds: 120,
          elapsedSeconds: 125,
          elevationGainM: 10,
          elevationLossM: 5,
          isMoving: true,
          pointCount: 30,
          profile: PowerProfile.normal,
          paceSecPerKm: 320,
          lastValidFixAtUtc: clock.nowUtc(),
          activityType: TrackingSession.activityJogging,
        ),
      );
      // Batas optimistik live clock: paling banyak +2s di atas status.movingSeconds
      for (var s = 0; s < 5; s++) {
        clock.advance(const Duration(seconds: 1));
        ctrl.tickLiveClockForTesting();
      }
      expect(ctrl.liveMovingSeconds, 122);

      // Panggil sync dengan angka sama berulang -> tidak kirim IPC duplikat ke Android
      final countBefore = notifUpdates.length;
      await backend.syncNotificationMovingTime(
        movingSeconds: 122,
        isPaused: false,
      );
      await backend.syncNotificationMovingTime(
        movingSeconds: 122,
        isPaused: false,
      );
      expect(notifUpdates.length - countBefore, lessThanOrEqualTo(1));
      expect(notifUpdates.last.text, contains('02:02'));

      await ctrl.pause();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(notifUpdates.last.title, 'Jogging dijeda');
      expect(notifUpdates.last.text, contains('02:02'));

      await loc.dispose();
      await backend.dispose();
      ctrl.setRecordingForTesting(recording: false);
    });
  });
}
