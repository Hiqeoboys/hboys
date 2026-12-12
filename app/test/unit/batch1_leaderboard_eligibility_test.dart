import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/features/tracking/domain/leaderboard_eligibility.dart';
import 'package:nama_app/features/tracking/domain/track_point.dart';
import 'package:nama_app/features/tracking/domain/tracking_session.dart';
import 'package:nama_app/features/trails/domain/gpx_trail_parser.dart';
import 'package:nama_app/features/trails/domain/track_route.dart';
import 'package:nama_app/infrastructure/database/database_connection.dart';
import 'package:nama_app/infrastructure/database/repositories/drift_tracking_repository.dart';

TrackRoute _loadGpx(String fileName) {
  final xml = File('assets/gpx/$fileName').readAsStringSync();
  return parseGpxXmlString(xml, id: fileName);
}

List<TrackPoint> _trackPointsFromRoute(
  TrackRoute route, {
  int startIndex = 0,
  int? endIndexInclusive,
  double latShiftDeg = 0.0,
}) {
  final endIdx = endIndexInclusive ?? (route.points.length - 1);
  final t0 = DateTime.utc(2026, 12, 5, 5, 0);
  final out = <TrackPoint>[];
  for (var i = startIndex; i <= endIdx && i < route.points.length; i++) {
    final p = route.points[i];
    out.add(
      TrackPoint(
        lat: p.lat + (i == startIndex ? latShiftDeg : 0.0),
        lon: p.lon,
        altitudeM: p.ele,
        accuracyM: 8.0,
        speedMps: 1.1,
        timestampUtc: t0.add(Duration(seconds: i * 10)),
      ),
    );
  }
  return out;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Poin 7 — Toleransi Dinamis Start-to-Summit pada GPX Gunung Nyata', () {
    test('Manglayang (jarak pendek), Merbabu (menengah), & Argopuro (jarak jauh)', () {
      final manglayang = _loadGpx('MANGLAYANG VIA BATU KUDA.gpx');
      final merbabu = _loadGpx('MERBABU VIA SUWANTING.gpx');
      final argopuro = _loadGpx('ARGOPURO VIA BADERAN - BERMI.gpx');

      final tolShort = computeLeaderboardTolerance(1200.0);
      expect(tolShort.startToleranceM, 150.0);
      expect(tolShort.summitToleranceM, 100.0);

      final tolManglayang = computeLeaderboardTolerance(manglayang.totalDistanceM);
      expect(tolManglayang.startToleranceM, greaterThanOrEqualTo(150.0));
      expect(tolManglayang.startToleranceM, lessThan(1000.0));
      expect(tolManglayang.summitToleranceM, lessThanOrEqualTo(350.0));

      final tolMerbabu = computeLeaderboardTolerance(merbabu.totalDistanceM);
      expect(tolMerbabu.startToleranceM, inInclusiveRange(150.0, 1000.0));
      expect(tolMerbabu.summitToleranceM, inInclusiveRange(100.0, 350.0));

      final tolArgopuro = computeLeaderboardTolerance(argopuro.totalDistanceM);
      expect(argopuro.totalDistanceM, greaterThan(10000.0));
      expect(tolArgopuro.startToleranceM, 1000.0);
      expect(tolArgopuro.summitToleranceM, 350.0);
    });

    test('Lolos leaderboard hanya bila mulai dekat titik awal DAN mencapai puncak akhir', () {
      final merbabu = _loadGpx('MERBABU VIA SUWANTING.gpx');
      final manglayang = _loadGpx('MANGLAYANG VIA BATU KUDA.gpx');

      // 1. Pendakian sah start-to-summit di Merbabu -> eligible
      final validPoints = _trackPointsFromRoute(merbabu);
      final ok = evaluateLeaderboardEligibility(
        route: merbabu,
        recordedPoints: validPoints,
        trackedDistanceM: merbabu.totalDistanceM,
      );
      expect(ok.isEligible, isTrue);
      expect(ok.startedNearTrailhead, isTrue);
      expect(ok.reachedFinalSummit, isTrue);
      expect(ok.minimumDistanceSatisfied, isTrue);

      // 2. Mulai dari luar jalur (geser ~2.2 km) meskipun sampai puncak -> ditolak leaderboard
      final farStartPoints = _trackPointsFromRoute(
        manglayang,
        latShiftDeg: 0.02, // ~2.22 km > toleransi maksimal 1000 m
      );
      final farStart = evaluateLeaderboardEligibility(
        route: manglayang,
        recordedPoints: farStartPoints,
        trackedDistanceM: manglayang.totalDistanceM,
      );
      expect(farStart.isEligible, isFalse);
      expect(farStart.startedNearTrailhead, isFalse);

      // 3. Mulai di basecamp tapi berhenti setengah jalan (belum puncak) -> ditolak leaderboard
      final halfwayPoints = _trackPointsFromRoute(
        manglayang,
        endIndexInclusive: (manglayang.points.length * 0.45).round(),
      );
      final halfway = evaluateLeaderboardEligibility(
        route: manglayang,
        recordedPoints: halfwayPoints,
        trackedDistanceM: manglayang.totalDistanceM * 0.45,
      );
      expect(halfway.isEligible, isFalse);
      expect(halfway.startedNearTrailhead, isTrue);
      expect(halfway.reachedFinalSummit, isFalse);

      // 4. Teleport 2 titik (awal & puncak) tanpa jarak tempuh minimum -> ditolak leaderboard
      final teleport = evaluateLeaderboardEligibility(
        route: manglayang,
        recordedPoints: <TrackPoint>[validPoints.first, validPoints.last],
        trackedDistanceM: 80.0,
      );
      expect(teleport.isEligible, isFalse);
      expect(teleport.minimumDistanceSatisfied, isFalse);
    });

    test('Drift SQLite tetap menyimpan riwayat pribadi sesi ineligible dengan leaderboardEligible=false', () async {
      final db = openInMemoryAppDatabase();
      final repo = DriftTrackingRepository(
        db,
        ownerUserIdProvider: () => 'u-hiker-1',
      );
      addTearDown(() async {
        repo.disposeDatabaseRegistration();
        await db.close();
      });

      final eligibleSession = TrackingSession(
        id: 'sesi-eligible',
        startedAtUtc: DateTime.utc(2026, 12, 5, 4, 0),
        endedAtUtc: DateTime.utc(2026, 12, 5, 9, 0),
        mountainId: 'merbabu',
        mountainName: 'Gunung Merbabu',
        trailId: 'suwanting',
        trailName: 'Via Suwanting',
        distanceM: 5400,
        movingSeconds: 14400,
        status: TrackingSessionStatus.completed,
        reachedSummit: true,
        ownerUserId: 'u-hiker-1',
        trailDistanceM: 5400,
        startDistanceM: 42,
        summitDistanceM: 18,
        startToleranceM: 648,
        summitToleranceM: 350,
        leaderboardEligible: true,
      );

      final ineligibleSession = TrackingSession(
        id: 'sesi-ineligible',
        startedAtUtc: DateTime.utc(2026, 12, 4, 7, 0),
        endedAtUtc: DateTime.utc(2026, 12, 4, 8, 30),
        mountainId: 'manglayang',
        mountainName: 'Gunung Manglayang',
        trailId: 'batu_kuda',
        trailName: 'Via Batu Kuda',
        distanceM: 1800,
        movingSeconds: 3600,
        status: TrackingSessionStatus.completed,
        reachedSummit: false,
        ownerUserId: 'u-hiker-1',
        trailDistanceM: 2800,
        startDistanceM: 2100,
        summitDistanceM: 1200,
        startToleranceM: 336,
        summitToleranceM: 224,
        leaderboardEligible: false,
      );

      await repo.saveSession(eligibleSession);
      await repo.saveSession(ineligibleSession);

      final loadedEligible = await repo.findSession('sesi-eligible');
      final loadedIneligible = await repo.findSession('sesi-ineligible');
      final history = await repo.watchSessions().first;

      expect(history.length, 2);
      expect(loadedEligible?.leaderboardEligible, isTrue);
      expect(loadedEligible?.startToleranceM, closeTo(648, 0.1));
      expect(loadedEligible?.summitDistanceM, closeTo(18, 0.1));
      expect(loadedIneligible, isNotNull);
      expect(loadedIneligible?.leaderboardEligible, isFalse);
      expect(loadedIneligible?.startDistanceM, closeTo(2100, 0.1));
    });
  });
}
