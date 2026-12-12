import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:geo_utils/geo_utils.dart';
import 'package:nama_app/core/utils/clock.dart';
import 'package:nama_app/features/tracking/application/recording_session.dart';
import 'package:nama_app/features/tracking/domain/track_point.dart';
import 'package:nama_app/features/trails/application/recovery_guidance_service.dart';
import 'package:nama_app/features/trails/domain/guidance_config.dart';
import 'package:nama_app/features/trails/domain/guidance_state.dart';
import 'package:nama_app/features/trails/domain/gpx_trail_parser.dart';
import 'package:nama_app/features/trails/domain/track_route.dart';
import 'package:nama_app/infrastructure/database/database_connection.dart';
import 'package:nama_app/infrastructure/database/repositories/drift_tracking_repository.dart';
import 'package:nama_app/infrastructure/location/shared_location_service.dart';

import '../support/location_fakes.dart';

const double _metersPerDegLat = 111195.0;

LatLng _offsetMeters(
  LatLng origin, {
  required double northM,
  required double eastM,
}) {
  final cosLat = math.cos(origin.lat * math.pi / 180.0).abs().clamp(0.1, 1.0);
  return LatLng(
    origin.lat + (northM / _metersPerDegLat),
    origin.lon + (eastM / (_metersPerDegLat * cosLat)),
  );
}

({double northM, double eastM}) _localVectorMeters(LatLng from, LatLng to) {
  final cosLat = math.cos(from.lat * math.pi / 180.0).abs().clamp(0.1, 1.0);
  return (
    northM: (to.lat - from.lat) * _metersPerDegLat,
    eastM: (to.lon - from.lon) * (_metersPerDegLat * cosLat),
  );
}

double _distancePointToSegmentM(LatLng p, LatLng a, LatLng b) {
  final vAB = _localVectorMeters(a, b);
  final vAP = _localVectorMeters(a, p);
  final abLenSq = vAB.northM * vAB.northM + vAB.eastM * vAB.eastM;
  if (abLenSq <= 1e-6) {
    return math.sqrt(vAP.northM * vAP.northM + vAP.eastM * vAP.eastM);
  }
  final t = ((vAP.northM * vAB.northM + vAP.eastM * vAB.eastM) / abLenSq)
      .clamp(0.0, 1.0);
  final projN = vAB.northM * t;
  final projE = vAB.eastM * t;
  final dn = vAP.northM - projN;
  final de = vAP.eastM - projE;
  return math.sqrt(dn * dn + de * de);
}

double _minDistanceToRouteM(LatLng pos, TrackRoute route) {
  var best = double.infinity;
  for (var i = 1; i < route.points.length; i++) {
    final d = _distancePointToSegmentM(
      pos,
      route.points[i - 1].position,
      route.points[i].position,
    );
    if (d < best) best = d;
  }
  return best;
}

double _minDistanceToPolylineM(LatLng pos, List<LatLng> line) {
  if (line.isEmpty) return double.infinity;
  if (line.length == 1) return distanceMeters(pos, line.first);
  var best = double.infinity;
  for (var i = 1; i < line.length; i++) {
    final d = _distancePointToSegmentM(pos, line[i - 1], line[i]);
    if (d < best) best = d;
  }
  return best;
}

TrackRoute _loadMerbabuSuwanting() {
  final xml = File('assets/gpx/MERBABU VIA SUWANTING.gpx').readAsStringSync();
  return parseGpxXmlString(xml, id: 'merbabu_suwanting');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Poin 8 — Simulasi Lapangan Nyata Merbabu Via Suwanting GPX & Backtrack', () {
    test(
        'tanjakan lambat terekam kontinu ke SQLite sementara spike & akurasi buruk tertolak',
        () async {
      final merbabu = _loadMerbabuSuwanting();
      final db = openInMemoryAppDatabase();
      final repo = DriftTrackingRepository(
        db,
        ownerUserIdProvider: () => 'u-merbabu',
      );
      final clock = FakeClock(DateTime.utc(2026, 12, 5, 6, 0));
      addTearDown(() async {
        repo.disposeDatabaseRegistration();
        await db.close();
      });

      final session = await RecordingSession.startNew(
        repository: repo,
        clock: clock,
        trailId: merbabu.id,
        ownerUserId: 'u-merbabu',
      );

      // Walk slowly along real Merbabu Suwanting coordinates (~0.35 m/s over ~12-15m intervals)
      final anchorOrigin = merbabu.points[2].position;
      final trailNext = merbabu.points[6].position;
      final vec = _localVectorMeters(anchorOrigin, trailNext);
      final vecLen =
          math.sqrt(vec.northM * vec.northM + vec.eastM * vec.eastM);
      final uNorth = vec.northM / vecLen;
      final uEast = vec.eastM / vecLen;

      var acceptedCount = 0;
      for (var step = 0; step < 6; step++) {
        final distM = step * 12.0; // 12m displacement each step
        final p = _offsetMeters(
          anchorOrigin,
          northM: uNorth * distM,
          eastM: uEast * distM,
        );
        // Simulate 35 seconds per 12m (~0.34 m/s slow steep uphill pace)
        if (step > 0) clock.advance(const Duration(seconds: 35));
        final snap = await session.onFix(
          TrackPoint(
            lat: p.lat,
            lon: p.lon,
            altitudeM: 1650.0 + step * 5.0,
            accuracyM: 8.0,
            speedMps: 0.34,
            timestampUtc: clock.nowUtc(),
          ),
        );
        if (snap != null) acceptedCount++;
      }
      expect(acceptedCount, 6);

      // Inject bad-accuracy canopy noise (65 m) -> MUST be rejected
      clock.advance(const Duration(seconds: 10));
      final badAcc = await session.onFix(
        TrackPoint(
          lat: anchorOrigin.lat + 0.0005,
          lon: anchorOrigin.lon + 0.0005,
          accuracyM: 65.0,
          speedMps: 1.0,
          timestampUtc: clock.nowUtc(),
        ),
      );
      expect(badAcc, isNull);
      expect(session.diagnostics.rejectedAccuracy, greaterThanOrEqualTo(1));

      // Inject sudden GPS teleport spike (~180 m in 4 seconds = 45 m/s) -> MUST be rejected
      final currentStored = await repo.points(session.session.id);
      final lastStored = currentStored.last;
      final spikePos = _offsetMeters(lastStored.position, northM: 180.0, eastM: 0.0);
      clock.advance(const Duration(seconds: 4));
      final jumpSpike = await session.onFix(
        TrackPoint(
          lat: spikePos.lat,
          lon: spikePos.lon,
          accuracyM: 6.0,
          speedMps: 45.0,
          timestampUtc: clock.nowUtc(),
        ),
      );
      expect(jumpSpike, isNull);
      expect(session.diagnostics.rejectedJump, greaterThanOrEqualTo(1));

      // Next legitimate slow ascent step still records seamlessly
      clock.advance(const Duration(seconds: 35));
      final resumePos = _offsetMeters(
        anchorOrigin,
        northM: uNorth * 72.0,
        eastM: uEast * 72.0,
      );
      final resumedSnap = await session.onFix(
        TrackPoint(
          lat: resumePos.lat,
          lon: resumePos.lon,
          altitudeM: 1685.0,
          accuracyM: 9.0,
          speedMps: 0.35,
          timestampUtc: clock.nowUtc(),
        ),
      );
      expect(resumedSnap, isNotNull);

      final persistedPoints = await repo.points(session.session.id);
      expect(persistedPoints.length, 7);
    });

    test(
        'keluar jalur melengkung 80 m ke hutan -> Backtrack mengikuti jejak asli tanpa mutar balik hingga GuidanceReturned',
        () async {
      final merbabu = _loadMerbabuSuwanting();
      final db = openInMemoryAppDatabase();
      final repo = DriftTrackingRepository(
        db,
        ownerUserIdProvider: () => 'u-merbabu-backtrack',
      );
      final clock = FakeClock(DateTime.utc(2026, 12, 5, 7, 0));
      final backend = FakeForegroundBackend();
      final feed = FakeRecordingFeed();
      final locationService = SharedLocationService(
        backend: backend,
        recordingFeed: feed,
        clock: clock,
      );
      final guidanceService = RecoveryGuidanceService(
        locationService: locationService,
        trailPointsProvider: () => repo.points('sesi-merbabu-field'),
        clock: clock,
        config: const GuidanceConfig(
          offRouteMinM: 40.0,
          offRouteDwell: Duration(seconds: 5),
          returnToleranceM: 20.0,
          returnDwell: Duration(seconds: 3),
          lookaheadM: 25.0,
          targetReachedM: 12.0,
          trailMaxAccuracyM: 35.0,
        ),
      );

      addTearDown(() async {
        guidanceService.dispose();
        locationService.dispose();
        repo.disposeDatabaseRegistration();
        await db.close();
      });

      final session = await RecordingSession.startNew(
        repository: repo,
        clock: clock,
        id: 'sesi-merbabu-field',
        trailId: merbabu.id,
        ownerUserId: 'u-merbabu-backtrack',
      );

      Future<void> recordStep(
        LatLng pos, {
        double accuracyM = 8.0,
        double speedMps = 1.0,
        int dtSeconds = 12,
      }) async {
        clock.advance(Duration(seconds: dtSeconds));
        final fix = TrackPoint(
          lat: pos.lat,
          lon: pos.lon,
          altitudeM: 1900.0,
          accuracyM: accuracyM,
          speedMps: speedMps,
          timestampUtc: clock.nowUtc(),
        );
        await session.onFix(fix);
        feed.update(recording: true, latest: fix);
        guidanceService.syncRecordedTrail(await repo.points(session.session.id));
      }

      // 1. Pendaki berjalan menyusuri jalur Merbabu Suwanting dari titik 8 s/d titik 18
      for (var i = 8; i <= 18; i++) {
        await recordStep(
          merbabu.points[i].position,
          dtSeconds: i == 8 ? 0 : 12,
        );
      }

      // Tentukan vektor tegak lurus menjauh dari jalur Merbabu Suwanting
      final anchorPos = merbabu.points[18].position;
      final beforePos = merbabu.points[14].position;
      final tangent = _localVectorMeters(beforePos, anchorPos);
      final tLen =
          math.sqrt(tangent.northM * tangent.northM + tangent.eastM * tangent.eastM);
      final fwdN = tangent.northM / tLen;
      final fwdE = tangent.eastM / tLen;
      // Rotate +90 deg and +90/-90 pick whichever moves cleanly away from route
      var perpN = -fwdE;
      var perpE = fwdN;
      final testPosPlus = _offsetMeters(anchorPos, northM: perpN * 80, eastM: perpE * 80);
      final testPosMinus = _offsetMeters(anchorPos, northM: -perpN * 80, eastM: -perpE * 80);
      if (_minDistanceToRouteM(testPosMinus, merbabu) >
          _minDistanceToRouteM(testPosPlus, merbabu)) {
        perpN = -perpN;
        perpE = -perpE;
      }

      // 2. Pendaki berbelok keluar jalur ~80m menyusuri lintasan melengkung (dogleg/L) ke dalam hutan:
      //    p1 -> p2 (belok samping 45m, maju 45m = sudut lengkung) -> p3 -> p4 (~85m off-route)
      LatLng detourPoint(double alongM, double awayM) => _offsetMeters(
            anchorPos,
            northM: fwdN * alongM + perpN * awayM,
            eastM: fwdE * alongM + perpE * awayM,
          );

      final d1 = detourPoint(18.0, 22.0);
      final dCorner = detourPoint(52.0, 48.0); // titik sudut lengkungan hutan
      final d3 = detourPoint(26.0, 68.0);
      final dEnd = detourPoint(8.0, 86.0); // ~85 m di luar jalur resmi

      for (final pt in <LatLng>[d1, dCorner, d3, dEnd]) {
        await recordStep(pt, dtSeconds: 18);
      }
      final offRouteEndDist = _minDistanceToRouteM(dEnd, merbabu);
      expect(offRouteEndDist, greaterThanOrEqualTo(75.0));

      // Pastikan semua titik valid sudah benar-benar tertulis ke SQLite
      final sqlitePoints = await repo.points(session.session.id);
      expect(sqlitePoints.length, greaterThanOrEqualTo(14));

      // 3. Pendaki membuka fitur Rute Jalur / Backtrack saat berada 80+ meter di hutan
      final endFix = TrackPoint(
        lat: dEnd.lat,
        lon: dEnd.lon,
        altitudeM: 1900.0,
        accuracyM: 8.0,
        speedMps: 0.9,
        timestampUtc: clock.nowUtc(),
      );
      guidanceService.start(merbabu, initialFix: endFix);
      // Tunggu pemuatan async dari Drift SQLite selesai menyinkronkan jejak
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(
        guidanceService.currentState,
        isA<GuidanceFollowingTrail>(),
        reason: 'Harus mengikuti jejak rekaman SQLite, bukan fallback garis lurus.',
      );
      final firstGuidance =
          guidanceService.currentState as GuidanceFollowingTrail;
      expect(firstGuidance.offRouteM, greaterThanOrEqualTo(75.0));

      // Bukti bahwa guidePath menyusuri lengkungan hutan (melewati dekat dCorner),
      // bukan memotong garis lurus langsung dari dEnd ke anchorPos!
      final straightShortcutDistToCorner = _distancePointToSegmentM(
        dCorner,
        dEnd,
        anchorPos,
      );
      final guideDistToCorner =
          _minDistanceToPolylineM(dCorner, firstGuidance.guidePath);
      expect(straightShortcutDistToCorner, greaterThan(25.0));
      expect(
        guideDistToCorner,
        lessThan(14.0),
        reason: 'Jalur backtrack harus melewati kelokan jejak rekaman asli di hutan.',
      );

      // 4. Simulasikan pendaki menyusuri balik langkah demi langkah: dEnd -> d3 -> dCorner -> d1 -> anchorPos
      //    sambil GPS tetap aktif merekam titik baru ke SQLite!
      var prevRemainingM = firstGuidance.remainingTrailM;
      var prevProgress = firstGuidance.progress;

      for (final stepBack in <LatLng>[d3, dCorner, d1]) {
        await recordStep(stepBack, dtSeconds: 18);
        final state = guidanceService.currentState;
        expect(state, isA<GuidanceFollowingTrail>());
        final following = state as GuidanceFollowingTrail;

        // Sisa jarak harus terus berkurang & progress naik monoton (tidak pernah mutar balik ke dEnd!)
        expect(
          following.remainingTrailM,
          lessThan(prevRemainingM),
          reason: 'Sisa jarak backtrack harus menurun monoton saat berjalan pulang.',
        );
        expect(following.progress, greaterThanOrEqualTo(prevProgress));
        prevRemainingM = following.remainingTrailM;
        prevProgress = following.progress;
      }

      // 5. Tiba kembali ke titik anchor pada jalur GPX resmi Merbabu Suwanting dan bertahan >= returnDwell (3 detik)
      await recordStep(anchorPos, dtSeconds: 15);
      await recordStep(anchorPos, dtSeconds: 4);
      expect(guidanceService.currentState, isA<GuidanceReturned>());
    });
  });
}
