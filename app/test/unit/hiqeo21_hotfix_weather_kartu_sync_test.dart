import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geo_utils/geo_utils.dart';
import 'package:image/image.dart' as img;
import 'package:nama_app/core/ui/prism/dot_matrix_text.dart';
import 'package:nama_app/core/utils/clock.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/home/home_route_weather_card.dart';
import 'package:nama_app/features/kartu/application/kartu_map_snapshot_service.dart';
import 'package:nama_app/features/kartu/domain/kartu_data.dart';
import 'package:nama_app/features/kartu/presentation/kartu_card.dart';
import 'package:nama_app/features/map/data/mountain_catalog_repository.dart';
import 'package:nama_app/features/map/data/mountain_trail_guide_repository.dart';
import 'package:nama_app/features/map/domain/map_package.dart';
import 'package:nama_app/features/map/domain/mountain_pack.dart';
import 'package:nama_app/features/map/domain/mountain_pack_data.dart';
import 'package:nama_app/features/map/domain/mountain_trail_guide.dart';
import 'package:nama_app/features/map/presentation/mountain_detail_page.dart';
import 'package:nama_app/features/map/presentation/widgets/hiqeo_route_3d_map_view.dart';
import 'package:nama_app/features/plus/application/plus_navigation.dart';
import 'package:nama_app/features/plus/domain/route_weather.dart';
import 'package:nama_app/features/plus/infrastructure/open_meteo_route_weather.dart';
import 'package:nama_app/features/plus/infrastructure/plus_local_caches.dart';
import 'package:nama_app/features/plus/presentation/route_weather_page.dart';
import 'package:nama_app/features/tracking/domain/track_point.dart';
import 'package:nama_app/features/tracking/domain/tracking_session.dart';
import 'package:nama_app/features/trails/domain/track_route.dart';
import 'package:nama_app/infrastructure/database/database_connection.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/plus_fixtures.dart';
import '../support/plus_widget_harness.dart';

class _AdjustableClock implements Clock {
  _AdjustableClock(this.current);

  DateTime current;

  @override
  DateTime nowUtc() => current;
}

class _SinglePackCatalogRepository extends MountainCatalogRepository {
  _SinglePackCatalogRepository(this._singlePack) : super(mockOnline: false);

  final MountainPack _singlePack;

  @override
  List<MountainPack> get packs => List<MountainPack>.unmodifiable(<MountainPack>[_singlePack]);
}

Map<String, dynamic> _welirangOpenMeteoPayload(DateTime nowLocal) {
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
    final isNowHour =
        t.year == nowLocal.year &&
        t.month == nowLocal.month &&
        t.day == nowLocal.day &&
        t.hour == nowLocal.hour;
    // At basecamp/model elevation 2001 m -> summit 3136 m drops by 7.38 C.
    // 13.4 C - 7.38 C = 6.02 C (6 C), overcast (2), 17% rain.
    // Day 1 (besok): active hiking hours (06:00-17:00) are mild 28% Berawan (13 C summit),
    // while 22:00 spikes to 100% thunderstorm (daily max 95% should NOT mislead hikers).
    // Day 2 (lusa): active hiking hours are 35% Berawan (12 C summit) with 98% midnight spike.
    final isNightSpike = t.hour == 22;
    if (h < 24) {
      temps.add(isNowHour ? 13.4 : 14.0);
      rains.add(isNowHour ? 17 : 14);
      codes.add(2);
    } else if (h < 48) {
      temps.add(isNightSpike ? 16.0 : 20.4);
      rains.add(isNightSpike ? 100 : 28);
      codes.add(isNightSpike ? 95 : 2);
    } else {
      temps.add(isNightSpike ? 15.0 : 19.4);
      rains.add(isNightSpike ? 98 : 35);
      codes.add(isNightSpike ? 95 : 2);
    }
    hums.add(94);
    winds.add(1.0);
    uvs.add(0.0);
  }

  String fmtDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  final day1 = day0.add(const Duration(days: 1));
  final day2 = day0.add(const Duration(days: 2));
  return <String, dynamic>{
    'elevation': 2001.0,
    // Intentionally set different raw `current` and `daily` max values to prove
    // hero card, Puncak chip, 24h strip[0], Home card, tomorrow, and Per pos stay locked to hiking hours.
    'current': <String, dynamic>{
      'temperature_2m': 20.4,
      'relative_humidity_2m': 94,
      'weather_code': 61,
      'wind_speed_10m': 1.0,
      'precipitation_probability': 16,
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
      'time': <String>[fmtDate(day0), fmtDate(day1), fmtDate(day2)],
      'temperature_2m_max': <double>[20.4, 21.4, 20.4],
      'temperature_2m_min': <double>[13.4, 14.4, 13.4],
      'precipitation_probability_max': <int>[100, 95, 98],
      'weather_code': <int>[61, 95, 95],
      'wind_speed_10m_max': <double>[12.0, 15.0, 14.0],
      'uv_index_max': <double>[5.0, 4.0, 4.0],
      'sunrise': <String>[
        '${fmtDate(day0)}T05:02',
        '${fmtDate(day1)}T05:02',
        '${fmtDate(day2)}T05:02',
      ],
      'sunset': <String>[
        '${fmtDate(day0)}T17:35',
        '${fmtDate(day1)}T17:35',
        '${fmtDate(day2)}T17:35',
      ],
    },
  };
}

Uint8List _encodeSolidPng({required int width, required int height}) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(18, 32, 48));
  return Uint8List.fromList(img.encodePng(image));
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    MountainCatalogRepository.setMockInstance(null);
  });

  group('Fix 1 — Home Card & Route Weather Single Source of Truth', () {
    test(
      'canonical weatherCacheKey is identical across Home, Detail, and SiapNaik & SharedPreferences cache round-trips by key',
      () async {
        const homeCtx = PlusRouteContext(
          name: 'Gunung Welirang - Via Sumber Brantas',
          mountainId: 'welirang',
          trailId: 'welirang_sumber_brantas',
          summitElevationM: 3136,
          summitCoord: LatLng(-7.734, 112.574),
        );
        const detailCtx = PlusRouteContext(
          name: 'Gunung Welirang',
          mountainId: 'welirang',
          trailId: 'welirang_sumber_brantas',
          summitElevationM: 3136,
          summitCoord: LatLng(-7.734, 112.574),
        );
        const siapNaikCtx = PlusRouteContext(
          name: 'Gunung Welirang · Via Sumber Brantas',
          mountainId: 'welirang',
          trailId: 'welirang_sumber_brantas',
          summitElevationM: 3136,
          summitCoord: LatLng(-7.734, 112.574),
        );

        expect(homeCtx.weatherCacheKey, 'trail:welirang_sumber_brantas');
        expect(detailCtx.weatherCacheKey, homeCtx.weatherCacheKey);
        expect(siapNaikCtx.weatherCacheKey, homeCtx.weatherCacheKey);

        final nowLocal = DateTime(2026, 12, 2, 0, 15);
        final forecast = OpenMeteoRouteWeatherRepository.parseOpenMeteoForecast(
          routeName: homeCtx.name,
          cacheKey: homeCtx.weatherCacheKey,
          json: _welirangOpenMeteoPayload(nowLocal),
          nowLocal: nowLocal,
          basecampElevationM: 2001,
          summitElevationM: 3136,
          posts: const <({String name, double elevationM})>[
            (name: 'Basecamp', elevationM: 2001),
            (name: 'Puncak', elevationM: 3136),
          ],
        );

        const spCache = SharedPreferencesRouteWeatherCache();
        await spCache.write(forecast);
        final readBack = await spCache.read(detailCtx.weatherCacheKey);
        expect(readBack, isNotNull);
        expect(readBack!.effectiveCacheKey, 'trail:welirang_sumber_brantas');
        expect(readBack.currentSummitTempC, 6.0);
        expect(readBack.currentRainPercent, 17);
        expect(readBack.currentCondition, WeatherCondition.partlyCloudy);
      },
    );

    testWidgets(
      'RouteWeatherPage Hero Card, Puncak chip, 24h strip[0], and HomeRouteWeatherCard match 100% (Welirang 6 C / Berawan / 17%)',
      (tester) async {
        final nowLocal = DateTime(2026, 12, 2, 0, 0);
        final nowUtc = nowLocal.toUtc();
        const routeCtx = PlusRouteContext(
          name: 'Gunung Welirang - Via Sumber Brantas',
          mountainId: 'welirang',
          trailId: 'welirang_sumber_brantas',
          trailName: 'Via Sumber Brantas',
          basecampElevationM: 2001,
          summitElevationM: 3136,
          summitCoord: LatLng(-7.734, 112.574),
        );

        final forecast = OpenMeteoRouteWeatherRepository.parseOpenMeteoForecast(
          routeName: routeCtx.name,
          cacheKey: routeCtx.weatherCacheKey,
          json: _welirangOpenMeteoPayload(nowLocal),
          nowLocal: nowLocal,
          basecampElevationM: 2001,
          summitElevationM: 3136,
          posts: const <({String name, double elevationM})>[
            (name: 'Basecamp', elevationM: 2001),
            (name: 'Puncak', elevationM: 3136),
          ],
        );

        final summary = forecast.currentSummaryAt(nowLocal);
        expect(summary.summitTemperatureC.round(), 6);
        expect(summary.rainPercent, 17);
        expect(summary.condition, WeatherCondition.partlyCloudy);
        expect(forecast.next24Hours.first.temperatureC.round(), 6);
        expect(forecast.next24Hours.first.rainPercent, 17);

        final cache = InMemoryRouteWeatherCache();
        final repo = FakeRouteWeatherRepository(forecast: forecast);

        // 1. Verify HomeRouteWeatherCard receives the identical synced values.
        final welirangTrail = MapTrail(
          id: 'welirang_sumber_brantas',
          name: 'Via Sumber Brantas',
          source: 'gpx',
          verified: true,
          points: const <LatLng>[
            LatLng(-7.75, 112.55),
            LatLng(-7.734, 112.574),
          ],
          distanceM: 7200,
          elevationGainM: 1135,
          maxElevationM: 3136,
        );
        final welirangPack = MountainPack(
          id: 'welirang',
          name: 'Gunung Welirang',
          province: 'Jawa Timur',
          elevationM: 3136,
          trailCount: 1,
          sizeMb: 32,
          status: MountainDownloadStatus.notDownloaded,
          package: MountainMapPackage(
            id: 'welirang',
            name: 'Gunung Welirang',
            province: 'Jawa Timur',
            version: 1,
            dataDateUtc: DateTime.utc(2026, 12, 1),
            verified: true,
            elevationM: 3136,
            offline: const OfflineConfig(
              bounds: GeoBounds(
                south: -7.78,
                west: 112.53,
                north: -7.71,
                east: 112.60,
              ),
              minZoom: 10,
              maxZoom: 15,
              maxAreaKm2: 64,
              maxTiles: 400,
            ),
            trails: <MapTrail>[welirangTrail],
          ),
        );
        MountainCatalogRepository.setMockInstance(
          _SinglePackCatalogRepository(welirangPack),
        );

        // Render HomeRouteWeatherCard + RouteWeatherPage -> writes canonical cache & notifies HomeRouteWeatherCard.
        await pumpPlusPage(
          tester,
          Column(
            children: <Widget>[
              SizedBox(
                height: 110,
                child: HomeRouteWeatherCard(
                  isActive: false,
                  disableNetworkFetch: true,
                  clock: FakeClock(nowUtc),
                ),
              ),
              Expanded(
                child: RouteWeatherPage(
                  routeName: routeCtx.name,
                  routeContext: routeCtx,
                  repository: repo,
                  cache: cache,
                  nowUtc: nowUtc,
                ),
              ),
            ],
          ),
        );

        // Cache was keyed by canonical `trail:welirang_sumber_brantas`.
        expect(cache.entries['trail:welirang_sumber_brantas'], isNotNull);

        // Home card displays 6 C · Berawan · Peluang 17%.
        final homeCard = find.byKey(const ValueKey<String>('home-route-weather-card'));
        expect(homeCard, findsOneWidget);
        expect(
          find.descendant(
            of: homeCard,
            matching: find.text('Berawan · Peluang 17%'),
          ),
          findsOneWidget,
        );
        final homeDot = tester.widget<DotMatrixText>(
          find.descendant(of: homeCard, matching: find.byType(DotMatrixText)),
        );
        expect(homeDot.text, '6');

        // Hero card on RouteWeatherPage matches Home card 100% (NOT 13 C / Hujan ringan / 100%).
        final heroCard = find.byKey(const ValueKey<String>('weather-hero-card'));
        expect(heroCard, findsOneWidget);
        final heroDot = tester.widget<DotMatrixText>(
          find.descendant(of: heroCard, matching: find.byType(DotMatrixText)),
        );
        expect(heroDot.text, '6');
        expect(
          find.descendant(of: heroCard, matching: find.text('Berawan')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: heroCard, matching: find.text('17%')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: heroCard, matching: find.text('Hujan ringan')),
          findsNothing,
        );
        expect(
          find.descendant(of: heroCard, matching: find.text('100%')),
          findsNothing,
        );

        // Puncak (3136 mdpl) chip and 24h strip[0] also match 6°C / 17%.
        final summitChip =
            find.byKey(const ValueKey<String>('weather-summit-temp'));
        expect(
          find.descendant(
            of: summitChip,
            matching: find.text('Puncak (3136 mdpl)'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: summitChip, matching: find.text('6°C')),
          findsOneWidget,
        );

        final strip24h = find.byKey(const ValueKey<String>('weather-24h-card'));
        expect(
          find.descendant(of: strip24h, matching: find.text('17% hujan')),
          findsOneWidget,
        );

        // Switching to Day 1 (Kamis) shows hiking-window summary (13 C / 28% / Berawan), NOT daily max 95% or 100%!
        await tester.tap(find.text('Kamis'));
        await tester.pumpAndSettle();
        final day1Hero =
            find.byKey(const ValueKey<String>('weather-hero-card'));
        final day1Dot = tester.widget<DotMatrixText>(
          find.descendant(of: day1Hero, matching: find.byType(DotMatrixText)),
        );
        expect(day1Dot.text, '13');
        expect(
          find.descendant(of: day1Hero, matching: find.text('28%')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: day1Hero, matching: find.text('95%')),
          findsNothing,
        );
        // Per-pos on Day 1 stays 100% synchronized with Day 1's valid mountain hiking-window summary.
        expect(find.text('Berawan · 28%'), findsNWidgets(2));
        expect(find.text('20°C'), findsWidgets); // Basecamp (13.0 + 7.38 lapse = 20.4 C -> 20°C)

        // Switching to Day 2 (Jumat) shows hiking-window 35% Berawan, NOT 98% daily max!
        await tester.tap(find.text('Jumat'));
        await tester.pumpAndSettle();
        final day2Hero =
            find.byKey(const ValueKey<String>('weather-hero-card'));
        final day2Dot = tester.widget<DotMatrixText>(
          find.descendant(of: day2Hero, matching: find.byType(DotMatrixText)),
        );
        expect(day2Dot.text, '12');
        expect(
          find.descendant(of: day2Hero, matching: find.text('35%')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: day2Hero, matching: find.text('98%')),
          findsNothing,
        );
        expect(find.text('Berawan · 35%'), findsNWidgets(2));
      },
    );

    test(
      'summarizeHikingWindow weights 06:00-17:00 hiking hours, resists midnight/late-night 100% spike, and keeps postsForDay synchronized',
      () {
        final nowLocal = DateTime(2026, 12, 2, 8, 0);
        final forecast = OpenMeteoRouteWeatherRepository.parseOpenMeteoForecast(
          routeName: 'Gunung Merbabu - Via Suwanting',
          cacheKey: 'trail:merbabu_suwanting',
          json: _welirangOpenMeteoPayload(nowLocal),
          nowLocal: nowLocal,
          basecampElevationM: 2001,
          summitElevationM: 3136,
          posts: const <({String name, double elevationM})>[
            (name: 'Basecamp', elevationM: 2001),
            (name: 'Pos 2', elevationM: 2568),
            (name: 'Puncak', elevationM: 3136),
          ],
        );

        final day1Summary = forecast.daySummaryAt(dayIndex: 1, nowLocal: nowLocal);
        expect(day1Summary.rainPercent, 28);
        expect(day1Summary.condition, WeatherCondition.partlyCloudy);
        expect(day1Summary.summitTemperatureC, 13.0);

        final day1Posts = forecast.postsForDay(dayIndex: 1, nowLocal: nowLocal);
        expect(day1Posts, hasLength(3));
        for (final post in day1Posts) {
          expect(post.rainPercent, day1Summary.rainPercent);
          expect(post.condition, day1Summary.condition);
          expect(post.weatherCode, day1Summary.weatherCode);
        }
        // Elevation temperature gradient: Basecamp > Pos 2 > Puncak.
        expect(day1Posts[0].temperatureC, greaterThan(day1Posts[1].temperatureC));
        expect(day1Posts[1].temperatureC, greaterThan(day1Posts[2].temperatureC));
        expect(day1Posts[2].temperatureC, closeTo(day1Summary.summitTemperatureC, 0.1));
      },
    );
  });

  group('Fix 2 — Kartu Max Elevation Purely From User GPS Recording', () {
    test(
      'KartuData.fromSession never falls back maxElevationM to catalog GPX summit when session elevation is missing',
      () {
        final session = TrackingSession(
          id: 'sesi-0km',
          startedAtUtc: DateTime.utc(2026, 12, 1, 6, 0),
          endedAtUtc: DateTime.utc(2026, 12, 1, 6, 5),
          distanceM: 0.0,
          movingSeconds: 120,
          elevationGainM: 0.0,
          status: TrackingSessionStatus.completed,
          mountainName: 'Gunung Pangrango',
          trailId: 'pangrango_cibodas',
          maxElevationM: null,
        );
        const fallbackGpx = <TrackRoutePoint>[
          TrackRoutePoint(lat: -6.742, lon: 107.005, ele: 1350),
          TrackRoutePoint(lat: -6.769, lon: 106.966, ele: 3014),
        ];

        final data = KartuData.fromSession(
          session,
          const <TrackPoint>[],
          fallbackRoutePoints: fallbackGpx,
          ensureFallback: true,
        )!;

        expect(data.maxElevationM, isNull);
        expect(data.maxElevationLabel, '–');
        // Visual map preview fallback still works without faking stats.
        expect(data.route, isNotNull);
        expect(data.geoPoints, hasLength(2));
      },
    );

    testWidgets(
      'All 10 KartuCard presets show dash instead of 3.014/0 when maxElevationM is null, and show actual GPS max elevation when present',
      (tester) async {
        final emptyEleData = KartuData.fromSession(
          TrackingSession(
            id: 'sesi-no-ele',
            startedAtUtc: DateTime.utc(2026, 12, 1, 6, 0),
            endedAtUtc: DateTime.utc(2026, 12, 1, 6, 5),
            distanceM: 0.0,
            movingSeconds: 60,
            elevationGainM: 0.0,
            status: TrackingSessionStatus.completed,
            mountainName: 'Gunung Pangrango',
            maxElevationM: null,
          ),
          const <TrackPoint>[],
          fallbackRoutePoints: const <TrackRoutePoint>[
            TrackRoutePoint(lat: -6.742, lon: 107.005, ele: 1350),
            TrackRoutePoint(lat: -6.769, lon: 106.966, ele: 3014),
          ],
          ensureFallback: true,
        )!;

        for (final preset in KartuPreset.values) {
          await tester.pumpWidget(
            MaterialApp(
              theme: hiqeoDarkTheme,
              home: Scaffold(
                body: SizedBox(
                  width: 320,
                  height: 400,
                  child: KartuCard(data: emptyEleData, preset: preset),
                ),
              ),
            ),
          );
          await tester.pump();
          expect(find.textContaining('3.014'), findsNothing, reason: preset.name);
          expect(find.textContaining('3014'), findsNothing, reason: preset.name);
          if (preset == KartuPreset.alpenglowDot) {
            final dot = tester.widget<DotMatrixText>(find.byType(DotMatrixText));
            expect(dot.text, '–');
          }
          if (preset == KartuPreset.map2d ||
              preset == KartuPreset.map3d ||
              preset == KartuPreset.alpinePolaroid ||
              preset == KartuPreset.clearStoryStamp) {
            expect(find.text('0,0 km · –'), findsOneWidget, reason: preset.name);
          }
        }

        // Now verify actual GPS elevation recording IS shown cleanly.
        final gpsEleData = KartuData.fromSession(
          TrackingSession(
            id: 'sesi-real-ele',
            startedAtUtc: DateTime.utc(2026, 12, 1, 6, 0),
            endedAtUtc: DateTime.utc(2026, 12, 1, 8, 0),
            distanceM: 3200.0,
            movingSeconds: 3600,
            elevationGainM: 650.0,
            status: TrackingSessionStatus.completed,
            mountainName: 'Gunung Pangrango',
            maxElevationM: null,
          ),
          <TrackPoint>[
            TrackPoint(
              lat: -6.742,
              lon: 107.005,
              altitudeM: 1800,
              accuracyM: 6,
              timestampUtc: DateTime.utc(2026, 12, 1, 6, 0),
            ),
            TrackPoint(
              lat: -6.755,
              lon: 106.985,
              altitudeM: 2450,
              accuracyM: 6,
              timestampUtc: DateTime.utc(2026, 12, 1, 8, 0),
            ),
          ],
          fallbackRoutePoints: const <TrackRoutePoint>[
            TrackRoutePoint(lat: -6.742, lon: 107.005, ele: 1350),
            TrackRoutePoint(lat: -6.769, lon: 106.966, ele: 3014),
          ],
        )!;
        expect(gpsEleData.maxElevationM, 2450);
        expect(gpsEleData.maxElevationLabel, '2.450 mdpl');
      },
    );
  });

  group('Fix 3 — Remove Mapbox Watermark From 3D/2D Kartu Snapshots', () {
    test(
      'KartuMapSnapshotService.cropBottomMargin removes bottom watermark strip cleanly',
      () {
        final rawPng = _encodeSolidPng(width: 360, height: 492);
        final croppedPng = KartuMapSnapshotService.cropBottomMargin(
          rawPng,
          cropBottomPx: 42,
        );
        final decoded = img.decodePng(croppedPng);
        expect(decoded, isNotNull);
        expect(decoded!.width, 360);
        expect(decoded.height, 450);

        // No-op on zero crop or empty bytes.
        expect(
          KartuMapSnapshotService.cropBottomMargin(rawPng, cropBottomPx: 0),
          same(rawPng),
        );
        expect(
          KartuMapSnapshotService.cropBottomMargin(Uint8List(0), cropBottomPx: 40),
          isEmpty,
        );
      },
    );

    test(
      'buildStaticMapUrl keeps logo=false & attribution=false for 2D and 3D',
      () {
        const pts = <KartuGeoPoint>[
          KartuGeoPoint(lat: -7.75, lon: 112.55, altitudeM: 2001),
          KartuGeoPoint(lat: -7.734, lon: 112.574, altitudeM: 3136),
        ];
        final url3d = KartuMapSnapshotService.buildStaticMapUrl(
          token: 'pk.test_token',
          points: pts,
          is3d: true,
          isThumbnail: false,
          showEndpoints: true,
        )!;
        final url2d = KartuMapSnapshotService.buildStaticMapUrl(
          token: 'pk.test_token',
          points: pts,
          is3d: false,
          isThumbnail: false,
          showEndpoints: true,
        )!;
        expect(url3d.queryParameters['logo'], 'false');
        expect(url3d.queryParameters['attribution'], 'false');
        expect(url2d.queryParameters['logo'], 'false');
        expect(url2d.queryParameters['attribution'], 'false');
      },
    );

    testWidgets(
      'HiqeoRoute3DMapView renders cleanly with hideMapWatermark enabled',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 320,
                height: 400,
                child: HiqeoRoute3DMapView(
                  hideMapWatermark: true,
                  interactive: false,
                  showControls: false,
                  points: <KartuGeoPoint>[
                    KartuGeoPoint(lat: -7.75, lon: 112.55, altitudeM: 2001),
                    KartuGeoPoint(lat: -7.734, lon: 112.574, altitudeM: 3136),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byType(HiqeoRoute3DMapView), findsOneWidget);
      },
    );
  });

  group('Fix 4 — Incremental Delta Sync & Pull-to-Refresh', () {
    test(
      'MountainTrailGuideRepository.syncDelta uses updated_at cursor, throttles 45s, upserts Drift, and emits updates to listeners',
      () async {
        final db = openInMemoryAppDatabase();
        addTearDown(db.close);

        final t0 = DateTime.utc(2026, 12, 1, 10, 0);
        final t1 = DateTime.utc(2026, 12, 1, 10, 5);
        final clock = _AdjustableClock(t0);

        final seenCursors = <DateTime?>[];
        var serverRows = <MountainTrailGuide>[];

        final repo = MountainTrailGuideRepository(
          database: db,
          clock: clock,
          remoteFetcher: (_) async => null,
          deltaFetcher: (sinceUtc) async {
            seenCursors.add(sinceUtc);
            return serverRows;
          },
        );

        await repo.put(
          MountainTrailGuide.fromRemoteJson(<String, dynamic>{
            'trail_id': 'welirang_sumber_brantas',
            'mountain_name': 'Gunung Welirang',
            'route_name': 'Via Sumber Brantas',
            'gpx_filename': 'WELIRANG VIA SUMBER BRANTAS.gpx',
            'trail_status': 'open',
            'htm_estimate': 'Rp 25.000',
            'verified_at': t0.toIso8601String(),
            'updated_at': t0.toIso8601String(),
          }),
        );

        final emitted = <MountainTrailGuide>[];
        final sub = repo.updates.listen(emitted.add);
        addTearDown(sub.cancel);

        // 1. First sync passes T0 and gets 0 rows.
        final firstCount = await repo.syncDelta();
        expect(firstCount, 0);
        expect(seenCursors, <DateTime?>[t0]);

        // 2. Call within 45s throttle window -> 0 network calls.
        clock.current = clock.current.add(const Duration(seconds: 20));
        expect(await repo.syncDelta(), 0);
        expect(seenCursors, hasLength(1));

        // 3. Advance past 45s; admin edited Welirang on web -> delta returns 1 row.
        clock.current = clock.current.add(const Duration(seconds: 40));
        serverRows = <MountainTrailGuide>[
          MountainTrailGuide.fromRemoteJson(<String, dynamic>{
            'trail_id': 'welirang_sumber_brantas',
            'mountain_name': 'Gunung Welirang',
            'route_name': 'Via Sumber Brantas',
            'gpx_filename': 'WELIRANG VIA SUMBER BRANTAS.gpx',
            'trail_status': 'closed',
            'trail_status_note': 'Jalur ditutup sementara karena badai.',
            'htm_estimate': 'Rp 40.000',
            'verified_at': t1.toIso8601String(),
            'updated_at': t1.toIso8601String(),
          }),
        ];

        final secondCount = await repo.syncDelta();
        expect(secondCount, 1);
        expect(seenCursors, <DateTime?>[t0, t0]);
        expect(emitted, hasLength(1));
        expect(emitted.first.trailStatus, 'closed');
        expect(emitted.first.htmEstimate, 'Rp 40.000');

        // Verify persisted in Drift SQLite across a fresh repo instance.
        final coldRepo = MountainTrailGuideRepository(
          database: db,
          clock: clock,
          remoteFetcher: (_) async => null,
          deltaFetcher: (sinceUtc) async {
            seenCursors.add(sinceUtc);
            return const <MountainTrailGuide>[];
          },
        );
        final fromDisk = await coldRepo.getCached('welirang_sumber_brantas');
        expect(fromDisk, isNotNull);
        expect(fromDisk!.trailStatus, 'closed');
        expect(fromDisk.htmEstimate, 'Rp 40.000');

        // Fresh repo resolves persisted cursor T1 on next delta sync.
        clock.current = clock.current.add(const Duration(seconds: 60));
        await coldRepo.syncDelta();
        expect(seenCursors.last, t1);
      },
    );

    testWidgets(
      'MountainDetailPage updates immediately on delta sync and supports Pull-to-Refresh forceRefresh',
      (tester) async {
        tester.view.physicalSize = const Size(390, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final db = openInMemoryAppDatabase();
        addTearDown(db.close);

        final t0 = DateTime.utc(2026, 12, 1, 10, 0);
        final t1 = DateTime.utc(2026, 12, 1, 10, 2);
        final t2 = DateTime.utc(2026, 12, 1, 10, 3);
        final clock = _AdjustableClock(t0);

        final ciremaiPack = MountainPackData.createDefaultPacks()
            .firstWhere((p) => p.id == 'ciremai');

        var remoteCurrent = MountainTrailGuide.fromRemoteJson(<String, dynamic>{
          'trail_id': 'ciremai_apuy',
          'mountain_name': 'Gunung Ciremai',
          'route_name': 'Via Apuy',
          'gpx_filename': 'CIREMAI VIA APUY.gpx',
          'trail_status': 'open',
          'htm_estimate': 'Rp 30.000',
          'verified_at': t0.toIso8601String(),
          'updated_at': t0.toIso8601String(),
        });
        var deltaRows = <MountainTrailGuide>[];
        var remoteFetchCalls = 0;

        final guideRepo = MountainTrailGuideRepository(
          database: db,
          clock: clock,
          remoteFetcher: (_) async {
            remoteFetchCalls++;
            return remoteCurrent;
          },
          deltaFetcher: (_) async => deltaRows,
        );

        await guideRepo.put(remoteCurrent);

        final dummyRoute = TrackRoute.fromPoints(
          id: 'ciremai_apuy',
          name: 'Via Apuy',
          points: const <TrackRoutePoint>[
            TrackRoutePoint(lat: -6.9149, lon: 108.3709, ele: 1480),
            TrackRoutePoint(lat: -6.8974, lon: 108.4050, ele: 3078),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: hiqeoDarkTheme,
            home: MountainDetailPage(
              pack: ciremaiPack,
              trailGuideRepository: guideRepo,
              gpxRouteLoader: (_) async => dummyRoute,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Rp 30.000'), findsOneWidget);
        expect(find.text('Jalur Buka'), findsOneWidget);

        // 1. Live delta sync pushes updated HTM & status while Detail page is open.
        clock.current = clock.current.add(const Duration(seconds: 60));
        deltaRows = <MountainTrailGuide>[
          MountainTrailGuide.fromRemoteJson(<String, dynamic>{
            'trail_id': 'ciremai_apuy',
            'mountain_name': 'Gunung Ciremai',
            'route_name': 'Via Apuy',
            'gpx_filename': 'CIREMAI VIA APUY.gpx',
            'trail_status': 'restricted',
            'htm_estimate': 'Rp 55.000',
            'verified_at': t1.toIso8601String(),
            'updated_at': t1.toIso8601String(),
          }),
        ];
        await guideRepo.syncDelta();
        await tester.pumpAndSettle();

        expect(find.text('Rp 55.000'), findsOneWidget);
        expect(find.text('Terbatas'), findsOneWidget);

        // 2. Pull-to-refresh bypasses throttle and immediately fetches latest server row.
        remoteCurrent = MountainTrailGuide.fromRemoteJson(<String, dynamic>{
          'trail_id': 'ciremai_apuy',
          'mountain_name': 'Gunung Ciremai',
          'route_name': 'Via Apuy',
          'gpx_filename': 'CIREMAI VIA APUY.gpx',
          'trail_status': 'closed',
          'htm_estimate': 'Rp 65.000',
          'verified_at': t2.toIso8601String(),
          'updated_at': t2.toIso8601String(),
        });

        await tester.fling(
          find.byType(ListView),
          const Offset(0, 400),
          1000,
        );
        await tester.pumpAndSettle();

        expect(remoteFetchCalls, 1);
        expect(find.text('Rp 65.000'), findsOneWidget);
        expect(find.text('Tutup'), findsOneWidget);
      },
    );
  });
}
