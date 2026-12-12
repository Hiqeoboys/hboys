import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/core/utils/clock.dart';
import 'package:nama_app/features/kartu/domain/kartu_data.dart';
import 'package:nama_app/features/map/application/offline_pack_service.dart';
import 'package:nama_app/features/strava/domain/strava_file_parser.dart';
import 'package:nama_app/features/tracking/application/hike_sync_outbox_worker.dart';
import 'package:nama_app/features/tracking/application/recording_session.dart';
import 'package:nama_app/features/tracking/application/tracking_runtime.dart';
import 'package:nama_app/features/tracking/domain/leaderboard_eligibility.dart';
import 'package:nama_app/features/tracking/domain/track_point.dart';
import 'package:nama_app/features/tracking/domain/tracking_engine.dart';
import 'package:nama_app/features/tracking/domain/tracking_repository.dart';
import 'package:nama_app/features/tracking/domain/tracking_session.dart';
import 'package:nama_app/infrastructure/database/database_connection.dart';
import 'package:nama_app/infrastructure/database/repositories/drift_tracking_repository.dart';
import 'package:nama_app/infrastructure/location/location_source.dart';
import 'package:nama_app/infrastructure/power/power_profile_manager.dart';
import 'package:nama_app/infrastructure/tracking/android_foreground_tracking_backend.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _InMemoryRepo implements TrackingRepository {
  final Map<String, TrackingSession> sessions = <String, TrackingSession>{};
  final Map<String, List<TrackPoint>> pts = <String, List<TrackPoint>>{};

  @override
  Future<void> addPoint(String sessionId, TrackPoint point) async {
    pts.putIfAbsent(sessionId, () => <TrackPoint>[]).add(point);
  }

  @override
  Future<void> clearPoints(String sessionId) async {
    pts[sessionId]?.clear();
  }

  @override
  Future<void> deleteSession(String id) async {
    sessions.remove(id);
    pts.remove(id);
  }

  @override
  Future<TrackingSession?> findActiveSession() async {
    for (final s in sessions.values) {
      if (s.status == TrackingSessionStatus.active) return s;
    }
    return null;
  }

  @override
  Future<TrackingSession?> findSession(String id) async => sessions[id];

  @override
  Future<TrackPoint?> latestPoint(String sessionId) async {
    final list = pts[sessionId];
    return (list == null || list.isEmpty) ? null : list.last;
  }

  @override
  Future<List<TrackPoint>> points(String sessionId) async =>
      List<TrackPoint>.unmodifiable(pts[sessionId] ?? const <TrackPoint>[]);

  @override
  Future<void> saveSession(TrackingSession session) async {
    sessions[session.id] = session;
  }

  @override
  Stream<List<TrackingSession>> watchSessions() =>
      Stream<List<TrackingSession>>.value(
        sessions.values.toList(growable: false),
      );
}

class _FakeLocationSource implements LocationSource {
  final StreamController<TrackPoint> controller =
      StreamController<TrackPoint>.broadcast();

  @override
  Future<TrackingAccess> checkAccess() async => TrackingAccess.granted;

  @override
  Stream<TrackPoint> positions(PowerProfileConfig config) => controller.stream;
}

class _FakeBattery implements BatteryReader {
  @override
  Future<bool> isCharging() async => false;

  @override
  Future<int> levelPercent() async => 85;
}

TrackPoint _movingPoint(DateTime ts, double latOffsetDeg, double ele) =>
    TrackPoint(
      lat: -6.9 + latOffsetDeg,
      lon: 107.6,
      timestampUtc: ts,
      accuracyM: 5.0,
      altitudeM: ele,
      altitudeAccuracyM: 4.0,
      speedMps: 1.5,
    );

Uint8List _buildMinimalValidFitBytes() {
  final body = BytesBuilder();

  void writeDefMsg({
    required int localType,
    required int globalMsgNum,
    required List<({int num, int size, int baseType})> fields,
  }) {
    body.addByte(0x40 | (localType & 0x0F));
    body.addByte(0); // reserved
    body.addByte(0); // little-endian architecture
    final hdr = ByteData(2)..setUint16(0, globalMsgNum, Endian.little);
    body.add(hdr.buffer.asUint8List());
    body.addByte(fields.length);
    for (final f in fields) {
      body.addByte(f.num);
      body.addByte(f.size);
      body.addByte(f.baseType);
    }
  }

  // Local 0 = Record (global 20): timestamp(253:u32), lat(0:s32), lon(1:s32), alt(2:u16)
  writeDefMsg(
    localType: 0,
    globalMsgNum: 20,
    fields: const <({int num, int size, int baseType})>[
      (num: 253, size: 4, baseType: 0x86),
      (num: 0, size: 4, baseType: 0x85),
      (num: 1, size: 4, baseType: 0x85),
      (num: 2, size: 2, baseType: 0x84),
    ],
  );

  const int fitBaseTs = 1100000000;
  for (var i = 0; i < 3; i++) {
    final rec = ByteData(15);
    rec.setUint8(0, 0x00); // data msg local 0
    rec.setUint32(1, fitBaseTs + i * 30, Endian.little);
    final latSemi = ((-6.9 + i * 0.0005) * (2147483648.0 / 180.0)).round();
    final lonSemi = (107.6 * (2147483648.0 / 180.0)).round();
    rec.setInt32(5, latSemi, Endian.little);
    rec.setInt32(9, lonSemi, Endian.little);
    rec.setUint16(13, ((1500.0 + i * 10.0 + 500.0) * 5.0).round(), Endian.little);
    body.add(rec.buffer.asUint8List());
  }

  // Local 1 = Session (global 18): sport(5:u8), total_timer_time(8:u32), total_distance(9:u32)
  writeDefMsg(
    localType: 1,
    globalMsgNum: 18,
    fields: const <({int num, int size, int baseType})>[
      (num: 5, size: 1, baseType: 0x00),
      (num: 8, size: 4, baseType: 0x86),
      (num: 9, size: 4, baseType: 0x86),
    ],
  );
  final sess = ByteData(10);
  sess.setUint8(0, 0x01); // data msg local 1
  sess.setUint8(1, 17); // hiking
  sess.setUint32(2, 1200 * 1000, Endian.little); // 1200s
  sess.setUint32(6, 5000 * 100, Endian.little); // 5000m
  body.add(sess.buffer.asUint8List());

  final payload = body.toBytes();
  final header = ByteData(14);
  header.setUint8(0, 14);
  header.setUint8(1, 0x10);
  header.setUint16(2, 2100, Endian.little);
  header.setUint32(4, payload.length, Endian.little);
  header.setUint8(8, '.'.codeUnitAt(0));
  header.setUint8(9, 'F'.codeUnitAt(0));
  header.setUint8(10, 'I'.codeUnitAt(0));
  header.setUint8(11, 'T'.codeUnitAt(0));
  header.setUint16(12, 0, Endian.little);

  final out = BytesBuilder()
    ..add(header.buffer.asUint8List())
    ..add(payload)
    ..add(const <int>[0, 0]);
  return out.toBytes();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('Poin 1: konstanta auto-complete finish mendaki & turun tepat 10 meter',
      () {
    expect(kHikeFinishAutoCompleteRadiusM, 10.0);
  });

  test('Poin 3: Pause (<=60s dan >60s) membekukan movingTime & activeElapsed',
      () async {
    final t0 = DateTime.utc(2026, 12, 1, 6, 0, 0);
    final clock = FakeClock(t0);
    final engine = TrackingEngine();

    engine.onFix(_movingPoint(t0, 0.0, 1000));
    engine.onFix(_movingPoint(t0.add(const Duration(seconds: 20)), 0.0003, 1008));
    final beforePause =
        engine.onFix(_movingPoint(t0.add(const Duration(seconds: 40)), 0.0006, 1015));

    expect(beforePause, isNotNull);
    expect(beforePause!.movingTime.inSeconds, 40);
    expect(beforePause.elapsed.inSeconds, 40);

    // Pause singkat 30 detik (<= 60s): fix yang masuk saat jeda ditolak dan durasi tidak bertambah.
    final pauseStart = t0.add(const Duration(seconds: 40));
    engine.pause(pauseStart);
    expect(engine.isManuallyPaused, isTrue);
    expect(
      engine.onFix(
        _movingPoint(t0.add(const Duration(seconds: 55)), 0.002, 1100),
      ),
      isNull,
    );
    expect(
      engine.activeElapsedAt(t0.add(const Duration(seconds: 70))).inSeconds,
      40,
    );

    // Resume di t+70s lalu kirim fix bergerak di t+80s
    engine.resume(t0.add(const Duration(seconds: 70)));
    final afterShortResume = engine.onFix(
      _movingPoint(t0.add(const Duration(seconds: 80)), 0.0008, 1020),
    );
    expect(afterShortResume, isNotNull);
    expect(afterShortResume!.movingTime.inSeconds, lessThanOrEqualTo(55));
    expect(afterShortResume.elapsed.inSeconds, 50);

    // Verifikasi TrackingRuntime memblokir stream GPS saat jeda panjang (> 60s)
    final repo = _InMemoryRepo();
    final location = _FakeLocationSource();
    final recording = await RecordingSession.startNew(
      repository: repo,
      clock: clock,
      activityType: TrackingSession.activityJogging,
    );
    TrackingRuntimeUpdate? latest;
    final runtime = TrackingRuntime(
      recording: recording,
      location: location,
      battery: _FakeBattery(),
      clock: clock,
      onUpdate: (u) => latest = u,
      onError: (_) {},
    );
    await runtime.start();
    location.controller.add(_movingPoint(clock.nowUtc(), 0.0, 50));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    clock.advance(const Duration(seconds: 15));
    location.controller.add(_movingPoint(clock.nowUtc(), 0.0003, 52));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final countBeforePause = latest?.pointCount ?? 0;

    await runtime.pause();
    clock.advance(const Duration(minutes: 3));
    location.controller.add(_movingPoint(clock.nowUtc(), 0.005, 80));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(latest?.isPaused, isTrue);
    expect(latest?.pointCount, countBeforePause);
    expect(latest?.snapshot?.movingTime.inSeconds, 15);

    await runtime.resume();
    clock.advance(const Duration(seconds: 10));
    location.controller.add(_movingPoint(clock.nowUtc(), 0.0005, 55));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(latest?.isPaused, isFalse);
    expect(latest?.snapshot?.movingTime.inSeconds, lessThan(40));

    await runtime.stop();
    await location.controller.close();
  });

  test('Poin 2: Notifikasi jogging memakai movingSecondsOverride yang sinkron',
      () async {
    final repo = _InMemoryRepo();
    String? lastTitle;
    String? lastText;
    final backend = AndroidForegroundTrackingBackend(
      repository: repo,
      clock: FakeClock(DateTime.utc(2026, 12, 1, 7)),
      locationSource: _FakeLocationSource(),
      batteryReader: _FakeBattery(),
      startForegroundServiceOverride: ({
        required String activityType,
        required String title,
        required String text,
      }) async {
        lastTitle = title;
        lastText = text;
        return true;
      },
      updateForegroundServiceOverride: ({
        required String title,
        required String text,
      }) async {
        lastTitle = title;
        lastText = text;
      },
      stopForegroundServiceOverride: () async {},
    );

    await backend.start(
      activityType: TrackingSession.activityJogging,
      allowForegroundOnly: true,
    );
    await backend.syncNotificationMovingTime(
      movingSeconds: 125,
      isPaused: false,
    );
    expect(lastTitle, 'Merekam jogging');
    expect(lastText, contains('Waktu 02:05'));

    await backend.syncNotificationMovingTime(
      movingSeconds: 125,
      isPaused: true,
    );
    expect(lastTitle, 'Jogging dijeda');
    expect(lastText, startsWith('Jeda · Waktu 02:05'));

    await backend.dispose();
  });

  test('Poin 8: Pengguna Free dibatasi maksimal 1 peta offline & pulih setelah dihapus',
      () async {
    final prefs = await SharedPreferences.getInstance();
    final service = OfflinePackService(prefs: prefs);

    expect(
      await service.canDownloadMoreForPlan(hasPlus: false, packId: 'merbabu'),
      isTrue,
    );

    await prefs.setStringList(
      OfflinePackService.keyDownloadedIds,
      <String>['merbabu'],
    );
    await prefs.setString('${OfflinePackService.keyStatusPrefix}merbabu', 'downloaded');

    expect(
      await service.canDownloadMoreForPlan(hasPlus: false, packId: 'semeru'),
      isFalse,
    );
    expect(
      await service.canDownloadMoreForPlan(hasPlus: false, packId: 'merbabu'),
      isTrue,
      reason: 'Memperbarui peta yang sama tetap diizinkan',
    );
    expect(
      await service.canDownloadMoreForPlan(hasPlus: true, packId: 'semeru'),
      isTrue,
    );

    await service.deletePack('merbabu');
    expect(
      await service.canDownloadMoreForPlan(hasPlus: false, packId: 'semeru'),
      isTrue,
    );
  });

  test('Poin 9: StravaFileParser mendukung .gpx, .tcx, dan .fit + kompatibel KartuData',
      () {
    const gpxText = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="StravaGPX">
  <trk>
    <name>Sunrise Merbabu Trail</name>
    <type>hiking</type>
    <trkseg>
      <trkpt lat="-7.4500" lon="110.4300"><ele>1800</ele><time>2026-12-01T05:00:00Z</time></trkpt>
      <trkpt lat="-7.4450" lon="110.4320"><ele>2050</ele><time>2026-12-01T05:25:00Z</time></trkpt>
      <trkpt lat="-7.4400" lon="110.4340"><ele>2400</ele><time>2026-12-01T06:00:00Z</time></trkpt>
    </trkseg>
  </trk>
</gpx>''';

    final parsedGpx = StravaFileParser.parseBytes(
      fileName: 'sunrise.gpx',
      bytes: Uint8List.fromList(utf8.encode(gpxText)),
      ownerUserId: 'u1',
    );
    expect(parsedGpx.sourceFormat, StravaSourceFormat.gpx);
    expect(parsedGpx.session.source, TrackingSession.sourceStrava);
    expect(parsedGpx.session.leaderboardEligible, isFalse);
    expect(parsedGpx.points, hasLength(3));
    expect(parsedGpx.session.elevationGainM, greaterThan(500));

    final gpxCard = KartuData.fromSession(
      parsedGpx.session,
      parsedGpx.points,
      ensureFallback: true,
    );
    expect(gpxCard, isNotNull);
    expect(gpxCard!.mountainName, 'Sunrise Merbabu Trail');
    expect(gpxCard.route, isNotNull);

    const tcxText = '''<?xml version="1.0" encoding="UTF-8"?>
<TrainingCenterDatabase>
  <Activities>
    <Activity Sport="Running">
      <Id>2026-12-01T05:00:00Z</Id>
      <Notes>Tempo Lari Pagi</Notes>
      <Track>
        <Trackpoint>
          <Time>2026-12-01T05:00:00Z</Time>
          <Position><LatitudeDegrees>-6.9000</LatitudeDegrees><LongitudeDegrees>107.6000</LongitudeDegrees></Position>
          <AltitudeMeters>720</AltitudeMeters>
        </Trackpoint>
        <Trackpoint>
          <Time>2026-12-01T05:10:00Z</Time>
          <Position><LatitudeDegrees>-6.8900</LatitudeDegrees><LongitudeDegrees>107.6050</LongitudeDegrees></Position>
          <AltitudeMeters>750</AltitudeMeters>
        </Trackpoint>
      </Track>
    </Activity>
  </Activities>
</TrainingCenterDatabase>''';

    final parsedTcx = StravaFileParser.parseBytes(
      fileName: 'tempo.tcx',
      bytes: Uint8List.fromList(utf8.encode(tcxText)),
      ownerUserId: 'u1',
    );
    expect(parsedTcx.sourceFormat, StravaSourceFormat.tcx);
    expect(parsedTcx.session.source, TrackingSession.sourceStrava);
    expect(parsedTcx.session.isJogging, isTrue);
    expect(parsedTcx.session.leaderboardEligible, isFalse);
    final tcxCard = KartuData.fromSession(
      parsedTcx.session,
      parsedTcx.points,
      ensureFallback: true,
    );
    expect(tcxCard?.mountainName, 'Tempo Lari Pagi');

    final parsedFit = StravaFileParser.parseBytes(
      fileName: 'pendakian.fit',
      bytes: _buildMinimalValidFitBytes(),
      ownerUserId: 'u1',
    );
    expect(parsedFit.sourceFormat, StravaSourceFormat.fit);
    expect(parsedFit.session.source, TrackingSession.sourceStrava);
    expect(parsedFit.session.distanceM, 5000.0);
    expect(parsedFit.session.movingSeconds, 1200);
    expect(parsedFit.session.leaderboardEligible, isFalse);
    expect(parsedFit.points, hasLength(3));
  });

  test('Poin 9 & 10: Strava dikecualikan dari outbox, retry memulihkan sesi failed',
      () async {
    final db = openInMemoryAppDatabase();
    var owner = 'u-ultima';
    final repo = DriftTrackingRepository(
      db,
      ownerUserIdProvider: () => owner,
    );
    addTearDown(() async {
      repo.disposeDatabaseRegistration();
      await db.close();
    });

    final now = DateTime.utc(2026, 12, 1, 8);
    await repo.saveImportedSession(
      TrackingSession(
        id: 'strava-jog-1',
        startedAtUtc: now,
        endedAtUtc: now.add(const Duration(minutes: 30)),
        distanceM: 5200,
        movingSeconds: 1800,
        status: TrackingSessionStatus.completed,
        trailName: 'Strava Easy Run',
        activityType: TrackingSession.activityJogging,
        source: TrackingSession.sourceStrava,
        ownerUserId: owner,
        syncStatus: TrackingSession.syncStatusPending,
        leaderboardEligible: false,
      ),
      <TrackPoint>[
        _movingPoint(now, 0.0, 700),
        _movingPoint(now.add(const Duration(minutes: 30)), 0.01, 710),
      ],
    );

    final failedHike = TrackingSession(
      id: 'offline-ultima-failed',
      startedAtUtc: now.subtract(const Duration(days: 2)),
      endedAtUtc: now.subtract(const Duration(days: 2, hours: -3)),
      mountainId: 'merbabu',
      mountainName: 'Gunung Merbabu',
      distanceM: 8400,
      movingSeconds: 9500,
      elevationGainM: 1200,
      maxElevationM: 3145,
      reachedSummit: true,
      leaderboardEligible: true,
      status: TrackingSessionStatus.completed,
      ownerUserId: owner,
      syncStatus: TrackingSession.syncStatusFailed,
    );
    await repo.saveSession(failedHike);

    final defaultPending = await repo.pendingSyncSessions();
    expect(defaultPending, isEmpty);

    final allWithFailed = await repo.pendingSyncSessions(includeFailed: true);
    expect(allWithFailed.map((s) => s.id), <String>['offline-ultima-failed']);

    final pushedIds = <String>[];
    final worker = HikeSyncOutboxWorker(
      repository: repo,
      remoteUpsert: (s, _) async {
        pushedIds.add(s.id);
      },
    );

    final result = await worker.retryAllPendingAndFailed(repositoryOverride: repo);
    expect(result.syncedCount, 1);
    expect(result.hasFailure, isFalse);
    expect(pushedIds, <String>['offline-ultima-failed']);

    final loadedAfter = await repo.findSession('offline-ultima-failed');
    expect(loadedAfter?.syncStatus, TrackingSession.syncStatusSynced);

    final stravaLoaded = await repo.findSession('strava-jog-1');
    expect(stravaLoaded?.source, TrackingSession.sourceStrava);
    expect(stravaLoaded?.trailName, 'Strava Easy Run');
  });
}
