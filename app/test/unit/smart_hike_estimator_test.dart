import 'package:flutter_test/flutter_test.dart';
import 'package:geo_utils/geo_utils.dart' show LatLng;
import 'package:nama_app/features/map/domain/indonesia_region_resolver.dart';
import 'package:nama_app/features/plus/domain/route_estimate.dart';
import 'package:nama_app/features/trails/domain/track_route.dart';

void main() {
  group('Logika Estimasi Waktu Pendakian Cerdas (Naismith/Tobler, 20m Pos, Camp/Sunrise)', () {
    test('Gunung tektok (jarak pendek & mdpl rendah) tidak menyisipkan camp rest, memberi jeda 20 mnt per pos', () {
      final est = HikingPlanEstimate.calculate(
        routeName: 'Gunung Manglayang',
        trailName: 'Via Batu Kuda',
        distanceM: 3400,
        elevationGainM: 640,
        basecampElevationM: 1178,
        summitElevationM: 1818,
        startLocal: DateTime(2026, 6, 15, 7, 0),
        pace: HikingPace.normal,
        load: CarrierLoad.ringan,
        centerCoord: const LatLng(-6.87, 107.74),
        waypoints: const <TrackWaypoint>[
          TrackWaypoint(
            name: 'Pos 1 Batu Kuda',
            lat: -6.875,
            lon: 107.742,
            elevationM: 1480,
            distanceFromStartM: 1700,
          ),
        ],
      );

      expect(est.isCampMountain, isFalse);
      expect(est.campRest, Duration.zero);
      expect(est.summitAttackDepartLocal, isNull);
      expect(est.intermediatePostCount, 1);
      expect(est.ascentBreaks, const Duration(minutes: 20));
      expect(est.summitRest, const Duration(minutes: 45));
      expect(est.timeZoneLabel, 'WIB');
      expect(est.descentMoving.inSeconds, lessThan(est.ascentMoving.inSeconds));
    });

    test('Gunung camp/tinggi tiba di pos terakhir sekitar jam 21:00 menyisipkan istirahat camp dinamis lalu summit attack menuju sunrise ~05:30', () {
      // Simulasikan mulai 15:00 sehingga tiba di Pos Camp Sabana sekitar 20:30-21:30 WIB.
      final est = HikingPlanEstimate.calculate(
        routeName: 'Gunung Merbabu',
        trailName: 'Via Suwanting',
        distanceM: 9200,
        elevationGainM: 1560,
        basecampElevationM: 1585,
        summitElevationM: 3145,
        startLocal: DateTime(2026, 6, 20, 14, 30),
        pace: HikingPace.normal,
        load: CarrierLoad.sedang,
        centerCoord: const LatLng(-7.455, 110.438),
        waypoints: const <TrackWaypoint>[
          TrackWaypoint(
            name: 'Pos 1 Lembah',
            lat: -7.45,
            lon: 110.42,
            elevationM: 2020,
            distanceFromStartM: 2600,
          ),
          TrackWaypoint(
            name: 'Pos 2 Dampo',
            lat: -7.452,
            lon: 110.426,
            elevationM: 2450,
            distanceFromStartM: 4900,
          ),
          TrackWaypoint(
            name: 'Pos 3 Sabana Camp',
            lat: -7.454,
            lon: 110.432,
            elevationM: 2780,
            distanceFromStartM: 6800,
          ),
        ],
      );

      expect(est.isCampMountain, isTrue);
      expect(est.campRest.inMinutes, greaterThanOrEqualTo(90));
      expect(est.summitAttackDepartLocal, isNotNull);
      expect(est.ascentBreaks, const Duration(minutes: 40)); // Pos 1 (20m) + Pos 2 (20m)
      expect(est.summitArrivalLocal.hour, 5); // Tiba puncak ~05:30-05:40 WIB
      expect(est.timeZoneLabel, 'WIB');

      final campNode = est.postEtas.firstWhere((e) => e.isCampPoint);
      expect(campNode.departLocal, est.summitAttackDepartLocal);
      expect(
        est.gear.any((g) => g.toLowerCase().contains('tenda')),
        isTrue,
      );
      expect(est.summaryText, contains('Camp'));
      expect(est.summaryText, contains('summit attack'));
    });

    test('Zona waktu Indonesia memetakan WIB (+7), WITA (+8), dan WIT (+9) akurat', () {
      expect(
        IndonesiaRegionResolver.resolveTimeZone(longitude: 107.0, latitude: -6.7),
        IndonesiaTimeZone.wib,
      );
      expect(
        IndonesiaRegionResolver.resolveTimeZone(longitude: 115.5, latitude: -8.34),
        IndonesiaTimeZone.wita,
      );
      expect(
        IndonesiaRegionResolver.resolveTimeZone(longitude: 137.1, latitude: -4.08),
        IndonesiaTimeZone.wit,
      );
    });
  });
}
