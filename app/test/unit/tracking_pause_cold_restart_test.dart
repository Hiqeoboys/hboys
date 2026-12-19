import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/core/utils/clock.dart';
import 'package:nama_app/features/tracking/application/session_recovery.dart';
import 'package:nama_app/features/tracking/application/tracking_controller.dart';
import 'package:nama_app/features/tracking/application/tracking_runtime.dart';
import 'package:nama_app/features/tracking/application/tracking_session_checkpoint.dart';
import 'package:nama_app/features/tracking/domain/track_point.dart';
import 'package:nama_app/features/tracking/domain/tracking_session.dart';
import 'package:nama_app/infrastructure/database/database_connection.dart';
import 'package:nama_app/infrastructure/database/repositories/drift_tracking_repository.dart';
import 'package:nama_app/infrastructure/location/location_source.dart';
import 'package:nama_app/infrastructure/power/power_profile_manager.dart';
import 'package:nama_app/infrastructure/tracking/android_foreground_tracking_backend.dart';
import 'package:shared_preferences/shared_preferences.dart';

const double _metersPerDegLat = 111195.0;

class _SpyLocationSource implements LocationSource {
  final StreamController<TrackPoint> _controller =
      StreamController<TrackPoint>.broadcast();
  int subscriptions = 0;

  void emit(TrackPoint point) {
    if (!_controller.isClosed) _controller.add(point);
  }

  @override
  Future<TrackingAccess> checkAccess() async => TrackingAccess.granted;

  @override
  Stream<TrackPoint> positions(PowerProfileConfig config) {
    subscriptions++;
    return _controller.stream;
  }

  Future<void> dispose() async => _controller.close();
}

class _FixedBattery implements BatteryReader {
  @override
  Future<bool> isCharging() async => false;

  @override
  Future<int> levelPercent() async => 88;
}

TrackPoint _fix({
  required double metersNorth,
  required DateTime timestampUtc,
  double altitudeM = 500.0,
  double speedMps = 2.0,
}) =>
    TrackPoint(
      lat: -7.5000 + metersNorth / _metersPerDegLat,
      lon: 110.4000,
      timestampUtc: timestampUtc,
      accuracyM: 4.0,
      altitudeM: altitudeM,
      altitudeAccuracyM: 4.0,
      speedMps: speedMps,
    );

Future<void> _drainEvents() async {
  await Future<void>.delayed(const Duration(milliseconds: 25));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    TrackingSessionCheckpointStore.instance.clearCacheOnly();
  });

  group('TrackingSessionCheckpoint time model', () {
    test('membekukan activeDurationMs saat paused & mengakumulasi ulang saat resume',
        () {
      final t0 = DateTime.utc(2026, 12, 19, 7, 0, 0).millisecondsSinceEpoch;
      final started = TrackingSessionCheckpoint.start(
        sessionId: 'jog-cp-1',
        activityType: TrackingSession.activityJogging,
        startedAtMs: t0,
      );
      expect(started.status, TrackingSessionCheckpoint.statusRunning);
      expect(started.lastResumedAtMs, t0);
      expect(started.pausedAtMs, isNull);
      expect(started.currentActiveDurationMs(t0 + 10000), 10000);

      final paused = started.pauseAt(t0 + 10000);
      expect(paused.status, TrackingSessionCheckpoint.statusPaused);
      expect(paused.activeDurationMs, 10000);
      expect(paused.lastResumedAtMs, isNull);
      expect(paused.pausedAtMs, t0 + 10000);
      // 15 menit kemudian, durasi aktif harus tetap tepat 10.000 ms
      expect(
        paused.currentActiveDurationMs(t0 + 10000 + 15 * 60 * 1000),
        10000,
      );
      // Pause idempoten tidak boleh mengubah state
      expect(paused.pauseAt(t0 + 999999).pausedAtMs, t0 + 10000);

      // Round-trip JSON mempertahankan seluruh invariant
      final restored = TrackingSessionCheckpoint.fromJson(paused.toJson())!;
      expect(restored.status, TrackingSessionCheckpoint.statusPaused);
      expect(restored.activeDurationMs, 10000);
      expect(restored.lastResumedAtMs, isNull);
      expect(restored.pausedAtMs, t0 + 10000);
      expect(
        restored.currentActiveDurationMs(t0 + 10000 + 15 * 60 * 1000),
        10000,
      );

      final resumedAt = t0 + 10000 + 15 * 60 * 1000;
      final resumed = restored.resumeAt(resumedAt);
      expect(resumed.status, TrackingSessionCheckpoint.statusRunning);
      expect(resumed.pausedAtMs, isNull);
      expect(resumed.lastResumedAtMs, resumedAt);
      expect(resumed.totalPausedDurationMs, 15 * 60 * 1000);
      expect(resumed.currentActiveDurationMs(resumedAt + 5000), 15000);
    });
  });

  group('Pause -> 15 menit background + cold-restart + stray GPS -> Resume', () {
    test(
        'Jogging: 10s jalan -> Jeda -> 15m + cold-restart + GPS nyasar -> tetap paused 10s -> Lanjut 5s = 15s tanpa lonjakan jarak',
        () async {
      final db = openInMemoryAppDatabase();
      final repo = DriftTrackingRepository(db, enforceAccountScope: false);
      addTearDown(() async {
        repo.disposeDatabaseRegistration();
        await db.close();
      });

      final t0 = DateTime.utc(2026, 12, 19, 6, 0, 0);
      final clock = FakeClock(t0);
      final loc1 = _SpyLocationSource();
      final store1 = TrackingSessionCheckpointStore();
      final notifUpdates = <({String title, String text})>[];

      final backend1 = AndroidForegroundTrackingBackend(
        repository: repo,
        clock: clock,
        locationSource: loc1,
        batteryReader: _FixedBattery(),
        checkpointStore: store1,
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
        backend: backend1,
        repository: repo,
        clock: clock,
        checkpointStore: store1,
      );

      // 1. Mulai sesi jogging & jalan 10 detik (jarak bertambah ~20m, 6 titik)
      final started = await ctrl.startBackendDirectForTesting(
        activityType: TrackingSession.activityJogging,
      );
      expect(started, isTrue);
      await _drainEvents();

      for (var s = 0; s <= 10; s += 2) {
        if (s > 0) clock.advance(const Duration(seconds: 2));
        loc1.emit(_fix(
          metersNorth: s * 2.0,
          timestampUtc: clock.nowUtc(),
          altitudeM: 500.0,
          speedMps: 2.0,
        ));
        await _drainEvents();
      }

      final sessionId = ctrl.currentSessionId!;
      final distBeforePause = ctrl.currentDistanceM;
      final pointsBeforePause = (await repo.points(sessionId)).length;
      expect(distBeforePause, closeTo(20.0, 1.5));
      expect(pointsBeforePause, 6);
      expect(ctrl.activeDuration, const Duration(seconds: 10));
      expect(ctrl.liveElapsedSeconds, 10);
      expect(ctrl.liveMovingSeconds, 10);

      // Tekan Jeda pada t+10 detik
      await ctrl.pause();
      await _drainEvents();
      expect(ctrl.phase, TrackingPhase.paused);
      expect(ctrl.checkpointStatus, TrackingSessionCheckpoint.statusPaused);
      expect(ctrl.checkpoint?.lastResumedAtMs, isNull);
      expect(ctrl.checkpoint?.pausedAtMs, clock.nowUtc().millisecondsSinceEpoch);
      expect(ctrl.activeDuration, const Duration(seconds: 10));
      expect(notifUpdates.last.title, 'Jogging dijeda');

      // 2. Simulasikan waktu berlalu 15 menit saat terjeda + GPS nyasar + aplikasi mati
      clock.advance(const Duration(minutes: 5));
      loc1.emit(_fix(
        metersNorth: 300.0,
        timestampUtc: clock.nowUtc(),
        altitudeM: 650.0,
        speedMps: 3.0,
      ));
      await _drainEvents();
      expect(ctrl.currentDistanceM, closeTo(distBeforePause, 0.01));
      expect((await repo.points(sessionId)).length, pointsBeforePause);

      // Matikan backend & stream lama tanpa stop() (simulasi OS kill proses UI)
      await backend1.dispose();
      await loc1.dispose();

      // Waktu total selama jeda genap 15 menit
      clock.advance(const Duration(minutes: 10));
      expect(
        clock.nowUtc(),
        t0.add(const Duration(minutes: 15, seconds: 10)),
      );

      // Cold-restart: backend baru + store baru + re-init controller dari checkpoint lokal
      final loc2 = _SpyLocationSource();
      final store2 = TrackingSessionCheckpointStore();
      final notifAfterRestart = <({String title, String text})>[];
      final backend2 = AndroidForegroundTrackingBackend(
        repository: repo,
        clock: clock,
        locationSource: loc2,
        batteryReader: _FixedBattery(),
        checkpointStore: store2,
        startForegroundServiceOverride: ({
          required String activityType,
          required String title,
          required String text,
        }) async {
          notifAfterRestart.add((title: title, text: text));
          return true;
        },
        updateForegroundServiceOverride: ({
          required String title,
          required String text,
        }) async {
          notifAfterRestart.add((title: title, text: text));
        },
        stopForegroundServiceOverride: () async {},
      );

      await ctrl.reinitializeFromStorageForTesting(
        backend: backend2,
        repository: repo,
        clock: clock,
        checkpointStore: store2,
      );
      await _drainEvents();

      // Terima beberapa update GPS nyasar setelah cold-restart saat masih terjeda
      loc2.emit(_fix(
        metersNorth: 500.0,
        timestampUtc: clock.nowUtc(),
        altitudeM: 720.0,
        speedMps: 2.5,
      ));
      ctrl.tickLiveClockForTesting();
      await _drainEvents();

      // 3. Verifikasi state setelah cold-restart tetap paused & durasi membeku di 10 detik
      expect(ctrl.phase, TrackingPhase.paused);
      expect(ctrl.isPaused, isTrue);
      expect(ctrl.checkpointStatus, TrackingSessionCheckpoint.statusPaused);
      expect(ctrl.checkpoint?.lastResumedAtMs, isNull);
      expect(ctrl.currentActiveDurationMs, 10000);
      expect(ctrl.activeDuration, const Duration(seconds: 10));
      expect(ctrl.liveElapsedSeconds, 10);
      expect(ctrl.liveMovingSeconds, 10);
      expect(ctrl.currentDistanceM, closeTo(distBeforePause, 0.01));
      expect(ctrl.status?.pointCount, pointsBeforePause);
      expect((await repo.points(sessionId)).length, pointsBeforePause);
      expect(loc2.subscriptions, 0,
          reason: 'GPS stream tidak boleh aktif saat dipulihkan dalam status jeda');
      expect(notifAfterRestart.last.title, 'Jogging dijeda');

      // 4. Tekan Lanjutkan lalu jalan 5 detik dari lokasi yang berpindah 500 m saat jeda
      await ctrl.resume();
      await _drainEvents();
      expect(ctrl.phase, TrackingPhase.recording);
      expect(ctrl.isPaused, isFalse);
      expect(ctrl.checkpointStatus, TrackingSessionCheckpoint.statusRunning);
      expect(ctrl.checkpoint?.pausedAtMs, isNull);
      expect(ctrl.checkpoint?.totalPausedDurationMs, 15 * 60 * 1000);
      expect(loc2.subscriptions, 1);
      expect(notifAfterRestart.last.title, 'Merekam jogging');

      // Fix pertama pasca resume di 500 m utara (gap marker harus mencegah lonjakan 500 m)
      loc2.emit(_fix(
        metersNorth: 500.0,
        timestampUtc: clock.nowUtc(),
        altitudeM: 500.0,
        speedMps: 2.0,
      ));
      await _drainEvents();

      // Jalan 5 detik lagi (+10 m nyata)
      clock.advance(const Duration(seconds: 2));
      loc2.emit(_fix(
        metersNorth: 504.0,
        timestampUtc: clock.nowUtc(),
        altitudeM: 500.0,
        speedMps: 2.0,
      ));
      await _drainEvents();

      clock.advance(const Duration(seconds: 3));
      loc2.emit(_fix(
        metersNorth: 510.0,
        timestampUtc: clock.nowUtc(),
        altitudeM: 500.0,
        speedMps: 2.0,
      ));
      await _drainEvents();

      expect(ctrl.currentActiveDurationMs, 15000);
      expect(ctrl.activeDuration, const Duration(seconds: 15));
      expect(ctrl.liveElapsedSeconds, 15);
      expect(ctrl.liveMovingSeconds, 15);
      expect(
        ctrl.currentDistanceM,
        closeTo(distBeforePause + 10.0, 1.5),
        reason: 'Perpindahan 500m selama jeda tidak boleh menambah jarak garis lurus',
      );

      // Verifikasi pemulihan kedua (replay DB points) juga tidak menarik garis lurus lintas jeda
      final secondRecovery = await SessionRecovery(
        repo,
        checkpointStore: store2,
      ).recoverActive();
      expect(secondRecovery, isNotNull);
      expect(
        secondRecovery!.lastSnapshot!.distanceM,
        closeTo(distBeforePause + 10.0, 1.5),
      );

      await backend2.dispose();
      await loc2.dispose();
      ctrl.setRecordingForTesting(recording: false);
    });

    test(
        'Hiking: notifikasi foreground menandai jeda & cold-restart tidak auto-resume',
        () async {
      final db = openInMemoryAppDatabase();
      final repo = DriftTrackingRepository(db, enforceAccountScope: false);
      addTearDown(() async {
        repo.disposeDatabaseRegistration();
        await db.close();
      });

      final t0 = DateTime.utc(2026, 12, 19, 8, 0, 0);
      final clock = FakeClock(t0);
      final loc1 = _SpyLocationSource();
      final store1 = TrackingSessionCheckpointStore();
      final notifs = <({String title, String text})>[];

      final backend1 = AndroidForegroundTrackingBackend(
        repository: repo,
        clock: clock,
        locationSource: loc1,
        batteryReader: _FixedBattery(),
        checkpointStore: store1,
        startForegroundServiceOverride: ({
          required String activityType,
          required String title,
          required String text,
        }) async {
          notifs.add((title: title, text: text));
          return true;
        },
        updateForegroundServiceOverride: ({
          required String title,
          required String text,
        }) async {
          notifs.add((title: title, text: text));
        },
        stopForegroundServiceOverride: () async {},
      );

      final ctrl = TrackingController.instance;
      await ctrl.configureForTesting(
        backend: backend1,
        repository: repo,
        clock: clock,
        checkpointStore: store1,
      );

      await ctrl.startBackendDirectForTesting(
        activityType: TrackingSession.activityHiking,
      );
      await _drainEvents();

      loc1.emit(_fix(metersNorth: 0, timestampUtc: clock.nowUtc(), altitudeM: 1200));
      await _drainEvents();
      clock.advance(const Duration(seconds: 10));
      loc1.emit(_fix(metersNorth: 15, timestampUtc: clock.nowUtc(), altitudeM: 1205));
      await _drainEvents();

      await ctrl.pause();
      await _drainEvents();
      expect(notifs.last.title, contains('dijeda').or(contains('Dijeda')));
      expect(notifs.last.text, startsWith('Tracking dijeda'));

      await backend1.dispose();
      await loc1.dispose();

      clock.advance(const Duration(minutes: 20));
      final loc2 = _SpyLocationSource();
      final store2 = TrackingSessionCheckpointStore();
      final notifs2 = <({String title, String text})>[];
      final backend2 = AndroidForegroundTrackingBackend(
        repository: repo,
        clock: clock,
        locationSource: loc2,
        batteryReader: _FixedBattery(),
        checkpointStore: store2,
        startForegroundServiceOverride: ({
          required String activityType,
          required String title,
          required String text,
        }) async {
          notifs2.add((title: title, text: text));
          return true;
        },
        updateForegroundServiceOverride: ({
          required String title,
          required String text,
        }) async {
          notifs2.add((title: title, text: text));
        },
        stopForegroundServiceOverride: () async {},
      );

      await ctrl.reinitializeFromStorageForTesting(
        backend: backend2,
        repository: repo,
        clock: clock,
        checkpointStore: store2,
      );
      await _drainEvents();

      expect(ctrl.phase, TrackingPhase.paused);
      expect(ctrl.activeDuration, const Duration(seconds: 10));
      expect(loc2.subscriptions, 0);
      expect(notifs2.last.text, startsWith('Tracking dijeda'));

      await backend2.dispose();
      await loc2.dispose();
      ctrl.setRecordingForTesting(recording: false);
    });
  });
}

extension _MatcherOr on Matcher {
  Matcher or(Matcher other) => anyOf(this, other);
}
