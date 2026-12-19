import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/features/history/presentation/history_page.dart';
import 'package:nama_app/features/plus/domain/annual_recap.dart';
import 'package:nama_app/features/plus/domain/hike_analytics.dart';
import 'package:nama_app/features/tracking/domain/track_point.dart';
import 'package:nama_app/features/tracking/domain/tracking_session.dart';

void main() {
  group('resolveSessionSteps', () {
    test('uses recorded pedometer steps when available', () {
      final s = TrackingSession(
        id: 's1',
        startedAtUtc: DateTime.utc(2026, 5, 1, 0, 0),
        distanceM: 5000,
        movingSeconds: 3600,
        steps: 6420,
        status: TrackingSessionStatus.completed,
      );
      final res = resolveSessionSteps(s);
      expect(res.steps, 6420);
      expect(res.isEstimated, isFalse);
    });

    test('estimates more steps on steeper climb than flat distance', () {
      final flat = TrackingSession(
        id: 's2',
        startedAtUtc: DateTime.utc(2026, 5, 1, 0, 0),
        distanceM: 3000,
        movingSeconds: 2400,
        elevationGainM: 0,
        status: TrackingSessionStatus.completed,
      );
      final steep = flat.copyWith(elevationGainM: 600);
      final flatRes = resolveSessionSteps(flat);
      final steepRes = resolveSessionSteps(steep);
      expect(flatRes.isEstimated, isTrue);
      expect(steepRes.steps, greaterThan(flatRes.steps));
    });
  });

  group('HikeAnalytics Jogging support', () {
    test('computes steps, cadence spm, and pace zones for jogging sessions', () {
      final jog = TrackingSession(
        id: 'j1',
        startedAtUtc: DateTime.utc(2026, 6, 10, 0, 0),
        distanceM: 5000,
        movingSeconds: 1800, // 30 min -> 6:00 /km (Sedang)
        activityType: TrackingSession.activityJogging,
        steps: 5100, // 170 spm
        status: TrackingSessionStatus.completed,
      );
      final report = HikeAnalytics.build(
        <HikeSample>[HikeSample(session: jog, points: const <TrackPoint>[])],
      );
      expect(report.sampleCount, 1);
      expect(report.jogging.totalSteps, 5100);
      expect(report.jogging.cadenceSpm, closeTo(170.0, 0.1));
      expect(report.jogging.usedStepEstimate, isFalse);
      expect(report.jogging.hasPaceZones, isTrue);
      expect(report.jogging.paceZones[1].seconds, 1800);
    });
  });

  group('AnnualRecap Pride metrics', () {
    test('derives archetype, vertical perspective, streak, and destinations', () {
      final s1 = TrackingSession(
        id: 'h1',
        startedAtUtc: DateTime(2026, 3, 15, 5, 30).toUtc(),
        distanceM: 12000,
        movingSeconds: 14400,
        elevationGainM: 1250,
        maxElevationM: 3142,
        mountainName: 'Gunung Merbabu',
        reachedSummit: true,
        status: TrackingSessionStatus.completed,
      );
      final s2 = TrackingSession(
        id: 'h2',
        startedAtUtc: DateTime(2026, 4, 19, 5, 45).toUtc(),
        distanceM: 10500,
        movingSeconds: 12000,
        elevationGainM: 980,
        maxElevationM: 2565,
        mountainName: 'Gunung Prau',
        reachedSummit: true,
        status: TrackingSessionStatus.completed,
      );
      final pts = <TrackPoint>[
        TrackPoint(
          timestampUtc: s1.startedAtUtc,
          lat: -7.454,
          lon: 110.440,
          altitudeM: 1900,
          accuracyM: 5.0,
        ),
        TrackPoint(
          timestampUtc: s1.startedAtUtc.add(const Duration(hours: 2)),
          lat: -7.450,
          lon: 110.438,
          altitudeM: 3142,
          accuracyM: 5.0,
        ),
      ];
      final recap = AnnualRecap.build(
        samples: <HikeSample>[
          HikeSample(session: s1, points: pts),
          HikeSample(session: s2, points: const <TrackPoint>[]),
        ],
        nowLocal: DateTime(2026, 12, 18),
      );
      expect(recap.sessionCount, 2);
      expect(recap.archetype.title, 'Pemburu Fajar');
      expect(recap.archetype.evidences.length, 3);
      expect(recap.verticalPerspective.landmarkName, 'Semeru');
      expect(recap.bestMonthStreak, 2);
      expect(recap.destinations.length, 2);
      expect(recap.hardestRouteGeoPoints.length, 2);
      expect(recap.summitCount, 2);
    });
  });
}
