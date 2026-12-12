import 'package:flutter_test/flutter_test.dart';
import 'package:geo_utils/geo_utils.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';
import 'package:nama_app/core/ui/prism/live_pace_tick_gauge.dart';
import 'package:nama_app/features/map/application/offline_pack_service.dart';
import 'package:nama_app/features/map/domain/mountain_pack.dart';
import 'package:nama_app/features/map/presentation/widgets/trail_map_bottom_panel.dart';
import 'package:nama_app/features/plus/domain/plus_format.dart';
import 'package:nama_app/features/plus/domain/route_weather.dart';
import 'package:nama_app/features/plus/infrastructure/open_meteo_route_weather.dart';
import 'package:nama_app/features/tracking/application/active_hike_session_store.dart';
import 'package:nama_app/features/tracking/application/tracking_status.dart';
import 'package:nama_app/features/tracking/domain/tracking_session.dart';
import 'package:nama_app/features/trails/domain/track_route.dart';
import 'package:nama_app/infrastructure/power/power_profile_manager.dart';
import 'package:nama_app/infrastructure/tracking/android_foreground_tracking_backend.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _sampleMultiDayPayload(DateTime nowLocal) {
  final day0 = DateTime(nowLocal.year, nowLocal.month, nowLocal.day);
  final times = <String>[];
  final temps = <double>[];
  final rains = <int>[];
  final hums = <int>[];
  final codes = <int>[];
  final winds = <double>[];
  final uvs = <double>[];

  for (var h = 0; h < 72; h++) {
    final t = day0.add(Duration(hours: h));
    times.add(t.toIso8601String());
    final dayIdx = h ~/ 24;
    final isNowHour = dayIdx == 0 && t.hour == nowLocal.hour;
    temps.add(isNowHour ? 22.0 : (dayIdx == 1 ? 18.0 : 25.0));
    rains.add(isNowHour ? 39 : (dayIdx == 1 ? 100 : 12));
    hums.add(85);
    codes.add(isNowHour ? 3 : (dayIdx == 1 ? 61 : 0));
    winds.add(10.0 + dayIdx * 4.0);
    uvs.add(isNowHour ? 0.0 : (dayIdx == 1 ? 10.1 : 11.5));
  }

  String fmtDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  return <String, dynamic>{
    'elevation': 1060.0,
    'current': <String, dynamic>{
      'temperature_2m': 27.0,
      'relative_humidity_2m': 90,
      'weather_code': 61,
      'wind_speed_10m': 12.0,
      'precipitation_probability': 100,
    },
    'hourly': <String, dynamic>{
      'time': times,
      'temperature_2m': temps,
      'precipitation_probability': rains,
      'relative_humidity_2m': hums,
      'weather_code': codes,
      'wind_speed_10m': winds,
      'uv_index': uvs,
    },
    'daily': <String, dynamic>{
      'time': <String>[
        fmtDate(day0),
        fmtDate(day0.add(const Duration(days: 1))),
        fmtDate(day0.add(const Duration(days: 2))),
      ],
      'temperature_2m_max': <double>[27.0, 20.0, 26.0],
      'temperature_2m_min': <double>[18.0, 14.0, 19.0],
      'precipitation_probability_max': <int>[100, 100, 15],
      'weather_code': <int>[61, 61, 0],
      'wind_speed_10m_max': <double>[15.0, 22.0, 18.0],
      'uv_index_max': <double>[10.0, 10.1, 11.5],
      'sunrise': <String>[
        '${fmtDate(day0)}T05:46',
        '${fmtDate(day0.add(const Duration(days: 1)))}T05:46',
        '${fmtDate(day0.add(const Duration(days: 2)))}T05:47',
      ],
      'sunset': <String>[
        '${fmtDate(day0)}T18:21',
        '${fmtDate(day0.add(const Duration(days: 1)))}T18:21',
        '${fmtDate(day0.add(const Duration(days: 2)))}T18:22',
      ],
    },
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await ActiveHikeSessionStore.instance.clear();
  });

  group('Item 1: ActiveHikeSession persistence & progress tracker', () {
    test('menyimpan dan memulihkan semua field wajib ascent dan descent',
        () async {
      final store = ActiveHikeSessionStore.instance;
      final started = DateTime.utc(2026, 12, 2, 1, 15);
      final ascent = ActiveHikeSession(
        isActiveHike: true,
        mountainId: 'merbabu',
        mountainName: 'Gunung Merbabu',
        routeId: 'merbabu_suwanting',
        trailName: 'Via Suwanting',
        mode: ActiveHikeMode.ascent,
        startedAtUtc: started,
        isRecording: true,
        sessionId: 'sesi-123',
        currentWaypointIndex: 2,
        nextWaypointName: 'Pos 2',
        progressToNextPercent: 64,
      );
      await store.save(ascent);

      final reloaded = await ActiveHikeSessionStore().load();
      expect(reloaded, isNotNull);
      expect(reloaded!.isActive, isTrue);
      expect(reloaded.trailId, 'merbabu_suwanting');
      expect(reloaded.mountainName, 'Gunung Merbabu');
      expect(reloaded.routeName, 'Via Suwanting');
      expect(reloaded.direction, 'ascent');
      expect(reloaded.startedAtUtc, started);
      expect(reloaded.currentWaypointIndex, 2);
      expect(reloaded.nextWaypointName, 'Pos 2');
      expect(reloaded.progressToNextPercent, 64);
      expect(reloaded.trackingSessionId, 'sesi-123');

      final route = TrackRoute.fromPoints(
        id: 'merbabu_suwanting',
        name: 'Via Suwanting',
        points: const <TrackRoutePoint>[
          TrackRoutePoint(lat: -7.4500, lon: 110.4200, ele: 1500),
          TrackRoutePoint(lat: -7.4550, lon: 110.4200, ele: 2100),
          TrackRoutePoint(lat: -7.4600, lon: 110.4200, ele: 2800),
        ],
        waypoints: const <TrackWaypoint>[
          TrackWaypoint(
            name: 'Pos 1',
            lat: -7.4550,
            lon: 110.4200,
            distanceFromStartM: 556,
          ),
          TrackWaypoint(
            name: 'Puncak',
            lat: -7.4600,
            lon: 110.4200,
            distanceFromStartM: 1112,
          ),
        ],
      );
      final tracker = ActiveHikeProgressTracker.instance;
      tracker.attachRoute(
        ascentRoute: route,
        isDescentMode: false,
        userPosition: const LatLng(-7.4525, 110.4200),
      );
      await Future<void>.delayed(Duration.zero);

      final expected = computeNextPostProgress(
        route: route,
        userPosition: const LatLng(-7.4525, 110.4200),
        isDescentMode: false,
      );
      expect(tracker.progressNotifier.value, expected);
      expect(store.cached?.nextWaypointName, expected.nextPostName);
      expect(store.cached?.progressToNextPercent, expected.percent);
      expect(
        store.cached?.currentWaypointIndex,
        expected.currentWaypointIndex,
      );
    });
  });

  group('Item 2: Pemisahan Notifikasi Hiking vs Jogging', () {
    test('mode hiking ascent/descent tidak pernah memuat waktu, jarak, atau pace',
        () {
      const hikeProgress = NextPostProgress(
        nextPostName: 'Pos 2',
        percent: 64,
        fraction: 0.64,
        currentWaypointIndex: 1,
      );
      final session = ActiveHikeSession(
        isActiveHike: true,
        mountainId: 'merbabu',
        mountainName: 'Gunung Merbabu',
        routeId: 'merbabu_suwanting',
        trailName: 'Via Suwanting',
        mode: ActiveHikeMode.ascent,
        startedAtUtc: DateTime.utc(2026, 12, 2, 1),
        isRecording: true,
      );
      final status = TrackingStatus(
        sessionId: 's-hike',
        sessionStatus: TrackingSessionStatus.active,
        startedAtUtc: DateTime.utc(2026, 12, 2, 1),
        distanceM: 4210,
        movingSeconds: 3600,
        elapsedSeconds: 4000,
        elevationGainM: 600,
        elevationLossM: 0,
        isMoving: true,
        pointCount: 25,
        profile: PowerProfile.normal,
        activityType: TrackingSession.activityHiking,
      );

      final ascentNotif = buildTrackingNotificationContent(
        activityType: TrackingSession.activityHiking,
        status: status,
        activeHike: session,
        progress: hikeProgress,
      );
      expect(ascentNotif.title, 'Gunung Merbabu · Via Suwanting · Naik');
      expect(ascentNotif.text, '64% menuju Pos 2');
      expect(ascentNotif.text.contains('km'), isFalse);
      expect(ascentNotif.text.contains('Waktu'), isFalse);
      expect(ascentNotif.text.contains('Pace'), isFalse);

      final descentNotif = buildTrackingNotificationContent(
        activityType: TrackingSession.activityHiking,
        activeHike: session.copyWith(mode: ActiveHikeMode.descent),
        progress: const NextPostProgress(
          nextPostName: 'Pos 1',
          percent: 40,
          fraction: 0.4,
        ),
        isDescentMode: true,
      );
      expect(descentNotif.title, 'Gunung Merbabu · Via Suwanting · Turun');
      expect(descentNotif.text, '40% menuju Pos 1');
    });

    test('mode jogging mempertahankan Waktu dan Jarak lalu menambahkan Pace',
        () {
      final status = TrackingStatus(
        sessionId: 's-jog',
        sessionStatus: TrackingSessionStatus.active,
        startedAtUtc: DateTime.utc(2026, 12, 2, 6),
        distanceM: 2150,
        movingSeconds: 12 * 60 + 34,
        elapsedSeconds: 13 * 60,
        elevationGainM: 12,
        elevationLossM: 8,
        isMoving: true,
        pointCount: 40,
        profile: PowerProfile.normal,
        paceSecPerKm: 5 * 60 + 50,
        activityType: TrackingSession.activityJogging,
      );

      final joggingNotif = buildTrackingNotificationContent(
        activityType: TrackingSession.activityJogging,
        status: status,
      );
      expect(joggingNotif.title, 'Merekam jogging');
      expect(joggingNotif.text, 'Waktu 00:12:34 · 2,15 km · Pace 5:50/km');

      final pausedNotif = buildTrackingNotificationContent(
        activityType: TrackingSession.activityJogging,
        status: status.copyWith(isPaused: true),
        isPaused: true,
      );
      expect(pausedNotif.title, 'Jogging dijeda');
      expect(
        pausedNotif.text,
        'Jeda · Waktu 00:12:34 · 2,15 km · Pace 5:50/km',
      );
    });
  });

  group('Item 4: Offline Maps Multi-Style & Terrain DEM 3D', () {
    test(
        'descriptor mencakup Outdoors, Satellite Streets, Terrain DEM v1 & deteksi paket lama',
        () async {
      final descriptors = OfflinePackService.buildOfflineTilesetDescriptors(
        minZoom: 10,
        maxZoom: 15,
      );
      expect(descriptors, hasLength(3));
      expect(descriptors[0].styleURI, MapboxStyles.OUTDOORS);
      expect(descriptors[1].styleURI, MapboxStyles.SATELLITE_STREETS);
      expect(
        descriptors[2].tilesets,
        contains(OfflinePackService.terrainDemTilesetUri),
      );
      expect(descriptors[2].maxZoom, 14);

      SharedPreferences.setMockInitialValues(<String, Object>{
        '${OfflinePackService.keyStatusPrefix}rinjani':
            MountainDownloadStatus.downloaded.name,
      });
      final service = OfflinePackService();
      expect(await service.hasFullOfflineModes('rinjani'), isFalse);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(
        '${OfflinePackService.keyModesVersionPrefix}rinjani',
        OfflinePackService.currentOfflineModesVersion,
      );
      expect(await service.hasFullOfflineModes('rinjani'), isTrue);

      await service.deletePack('rinjani');
      expect(await service.hasFullOfflineModes('rinjani'), isFalse);
    });
  });

  group('Item 6: Posisi indikator lingkaran hijau di bawah tick aktif', () {
    test('bergerak dari ujung kiri ke tengah hingga ujung kanan sesuai nilai',
        () {
      const w = 320.0;
      final leftX = LivePaceTickGauge.activeIndicatorCenterX(
        normalizedValue: 0.0,
        width: w,
      );
      final midX = LivePaceTickGauge.activeIndicatorCenterX(
        normalizedValue: 0.5,
        width: w,
      );
      final rightX = LivePaceTickGauge.activeIndicatorCenterX(
        normalizedValue: 1.0,
        width: w,
      );
      expect(leftX, closeTo(2.0, 0.01));
      expect(midX, closeTo(w / 2.0, 0.01));
      expect(rightX, closeTo(w - 2.0, 0.01));
    });
  });

  group('Item 7: Formatter UV >= 10 & Sinkronisasi Cuaca Per Pos/Hari', () {
    test('formatUvIndex tidak memotong digit puluhan pada UV >= 10', () {
      expect(formatUvIndex(0.0), '0,0');
      expect(formatUvIndex(0.1), '0,1');
      expect(formatUvIndex(9.9), '9,9');
      expect(formatUvIndex(10.0), '10,0');
      expect(formatUvIndex(10.1), '10,1');
      expect(formatUvIndex(11.5), '11,5');
    });

    test('postsForDay Day 0 sinkron dengan jam aktif dan Day 1 tanpa +5%', () {
      final nowLocal = DateTime(2026, 12, 2, 19, 45);
      final forecast = OpenMeteoRouteWeatherRepository.parseOpenMeteoForecast(
        routeName: 'Gunung Rinjani - Via Sembalun',
        json: _sampleMultiDayPayload(nowLocal),
        nowLocal: nowLocal,
        basecampElevationM: 1060.0,
        summitElevationM: 3726.0,
        posts: const <({String name, double elevationM})>[
          (name: 'Basecamp', elevationM: 1060.0),
          (name: 'Pos 2', elevationM: 1512.0),
          (name: 'Puncak Rinjani', elevationM: 3726.0),
        ],
      );

      final day0Posts = forecast.postsForDay(dayIndex: 0, nowLocal: nowLocal);
      expect(day0Posts, hasLength(3));
      for (final p in day0Posts) {
        expect(p.rainPercent, 39);
        expect(p.condition, WeatherCondition.partlyCloudy);
      }
      expect(day0Posts.first.temperatureC.round(), 22);
      expect(day0Posts.last.temperatureC.round(), 5);

      final day1Posts = forecast.postsForDay(dayIndex: 1, nowLocal: nowLocal);
      expect(day1Posts.every((p) => p.rainPercent == 100), isTrue);
      expect(forecast.days[1].uvIndexMax, 10.1);
      expect(forecast.days[2].uvIndexMax, 11.5);
    });
  });
}
