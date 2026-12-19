import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geo_utils/geo_utils.dart';
import 'package:go_router/go_router.dart';
import 'package:nama_app/core/ui/prism/piko_companion.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/onboarding/permission_service.dart';
import 'package:nama_app/features/plus/application/plus_controller.dart';
import 'package:nama_app/features/plus/application/plus_navigation.dart';
import 'package:nama_app/features/plus/application/plus_scope.dart';
import 'package:nama_app/features/plus/domain/plus_entitlement.dart';
import 'package:nama_app/features/plus/domain/route_weather.dart';
import 'package:nama_app/features/plus/infrastructure/local_plus_stores.dart';
import 'package:nama_app/features/plus/infrastructure/plus_local_caches.dart';
import 'package:nama_app/features/plus/presentation/route_estimate_page.dart';
import 'package:nama_app/features/plus/presentation/route_weather_page.dart';
import 'package:nama_app/features/plus/presentation/widgets/piko_plus_gateway_sheet.dart';
import 'package:nama_app/features/preparation/application/packing_list_store.dart';
import 'package:nama_app/features/preparation/presentation/siap_naik_page.dart';
import 'package:nama_app/features/safety/domain/emergency_contact.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/plus_fixtures.dart';
import '../support/real_font.dart';

Future<PlusController> _makePlusController({required bool isPlus}) async {
  final now = DateTime.utc(2026, 11, 21, 5, 0);
  const store = SharedPreferencesEntitlementLocalStore();
  final verifier = FakePlusVerifier(<String, EntitlementPayload>{
    'tok-plus': plusPayload(
      planId: 'annual',
      issuedAtUtc: now.subtract(const Duration(days: 10)),
      expiresAtUtc: now.add(const Duration(days: 300)),
    ),
  });
  if (isPlus) {
    await store.writeToken('tok-plus');
  } else {
    await store.clearToken();
  }
  final controller = PlusController(
    configRepository: FakePlusConfigRepository(
      plusConfig(fetchedAtUtc: now),
    ),
    configStore: InMemoryPlusConfigStore(plusConfig(fetchedAtUtc: now)),
    entitlementStore: store,
    verifier: verifier,
    billing: FakePlusBilling(),
  );
  await controller.loadCached();
  return controller;
}

RouteWeatherForecast _sampleWeather(DateTime nowUtc) {
  final baseLocal = nowUtc.toLocal();
  final day0 = DateTime(baseLocal.year, baseLocal.month, baseLocal.day);
  return RouteWeatherForecast(
    routeName: 'Gunung Gede · Via Putri',
    source: openMeteoSource,
    fetchedAtUtc: nowUtc.subtract(const Duration(minutes: 25)),
    basecampElevationM: 1548,
    summitElevationM: 2958,
    currentBasecampTempC: 19.0,
    currentSummitTempC: 7.0,
    currentRainPercent: 80,
    currentWindSpeedKmh: 28.0,
    currentHumidityPercent: 86,
    currentUvIndex: 9.2,
    next24Hours: <RouteWeatherHour>[
      RouteWeatherHour(
        timeLocal: day0.add(const Duration(hours: 6)),
        temperatureC: 6.0,
        rainPercent: 35,
        condition: WeatherCondition.partlyCloudy,
        windSpeedKmh: 22.0,
      ),
      RouteWeatherHour(
        timeLocal: day0.add(const Duration(hours: 12)),
        temperatureC: 7.0,
        rainPercent: 80,
        condition: WeatherCondition.rain,
        windSpeedKmh: 28.0,
      ),
      RouteWeatherHour(
        timeLocal: day0.add(const Duration(hours: 18)),
        temperatureC: 5.5,
        rainPercent: 60,
        condition: WeatherCondition.lightRain,
        windSpeedKmh: 24.0,
      ),
    ],
    days: <RouteWeatherDay>[
      for (var i = 0; i < 3; i++)
        RouteWeatherDay(
          dateLocal: day0.add(Duration(days: i)),
          peakTemperatureC: 7.0 + i,
          minTemperatureC: 6.0,
          basecampTemperatureC: 19.0,
          peakRainPercent: 80,
          windSpeedKmh: 28.0,
          humidityPercent: 86,
          uvIndexMax: 9.2,
          sunriseLocal: day0.add(Duration(days: i, hours: 5, minutes: 45)),
          sunsetLocal: day0.add(Duration(days: i, hours: 17, minutes: 50)),
          condition: WeatherCondition.rain,
          hours: <RouteWeatherHour>[
            RouteWeatherHour(
              timeLocal: day0.add(Duration(days: i, hours: 6)),
              temperatureC: 7.0,
              rainPercent: 35,
              condition: WeatherCondition.partlyCloudy,
            ),
            RouteWeatherHour(
              timeLocal: day0.add(Duration(days: i, hours: 12)),
              temperatureC: 11.0,
              rainPercent: 80,
              condition: WeatherCondition.rain,
            ),
          ],
          posts: const <RouteWeatherPost>[
            RouteWeatherPost(
              name: 'Basecamp Putri',
              altitudeM: 1548,
              temperatureC: 19.0,
              rainPercent: 80,
              condition: WeatherCondition.rain,
            ),
            RouteWeatherPost(
              name: 'Alun-alun Suryakencana',
              altitudeM: 2750,
              temperatureC: 8.5,
              rainPercent: 80,
              condition: WeatherCondition.rain,
            ),
            RouteWeatherPost(
              name: 'Puncak Sejati',
              altitudeM: 2958,
              temperatureC: 7.0,
              rainPercent: 80,
              condition: WeatherCondition.rain,
            ),
          ],
        ),
    ],
  );
}

Future<void> _setPhone(WidgetTester tester, Size size) async {
  await loadPlusJakartaSans(tester);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    PackingListStore.setInstanceForTesting(PackingListStore());
    GroupHikePlanStore.setInstanceForTesting(GroupHikePlanStore());
  });

  testWidgets(
      'Cuaca rute: rel ketinggian, sinyal interaktif, grafik terpadu, Solar Arc & detail pos tanpa overflow (Dark & Light 360px)',
      (tester) async {
    await _setPhone(tester, const Size(360, 820));
    final nowUtc = DateTime.utc(2026, 11, 21, 5, 0);
    final forecast = _sampleWeather(nowUtc);

    for (final theme in <ThemeData>[hiqeoDarkTheme, hiqeoLightTheme]) {
      final cache = InMemoryRouteWeatherCache();
      cache.entries['Gunung Gede · Via Putri'] = forecast;
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: RouteWeatherPage(
            key: ValueKey<Brightness>(theme.brightness),
            routeName: 'Gunung Gede · Via Putri',
            repository: FakeRouteWeatherRepository(forecast: forecast),
            cache: cache,
            nowUtc: nowUtc,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(tester.takeException(), isNull);

      // Hero & rel elevasi Basecamp -> Puncak dengan delta suhu
      expect(find.byKey(const ValueKey<String>('weather-hero-card')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('weather-basecamp-temp')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('weather-summit-temp')), findsOneWidget);
      expect(find.text('−12°C'), findsOneWidget);

      // Sinyal keselamatan ringkas interaktif: ketuk Hipotermia membuka 1 baris aksi
      final hypoSignal = find.byKey(const ValueKey<String>('weather-warning-hypothermia'));
      expect(hypoSignal, findsOneWidget);
      expect(find.textContaining('selimut darurat'), findsNothing);
      await tester.tap(hypoSignal);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.textContaining('selimut darurat'), findsOneWidget);

      // Grafik terpadu & Solar Arc
      expect(find.byKey(const ValueKey<String>('weather-24h-card')), findsOneWidget);
      expect(find.text('05.45'), findsOneWidget);
      expect(find.text('17.50'), findsOneWidget);

      // Ketuk pos untuk melihat detail terasa/angin
      final postFinder = find.text('Puncak Sejati');
      await tester.ensureVisible(postFinder);
      await tester.pump();
      await tester.tap(postFinder);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.textContaining('Terasa '), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
      'Estimasi & itinerary: pita siang-gelap, sinyal gelap 1-ketuk, grid 2 kolom & matriks perlengkapan (Dark & Light 360px)',
      (tester) async {
    await _setPhone(tester, const Size(360, 820));
    const route = PlusRouteContext(
      name: 'Gunung Gede · Via Putri',
      mountainId: 'gede',
      trailId: 'gede_putri',
      trailName: 'Via Putri',
      distanceM: 6400,
      elevationGainM: 1410,
      basecampElevationM: 1548,
      summitElevationM: 2958,
      points: <LatLng>[
        LatLng(-6.7556, 107.0100),
        LatLng(-6.7899, 106.9831),
      ],
    );

    for (final theme in <ThemeData>[hiqeoDarkTheme, hiqeoLightTheme]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: RouteEstimatePage(
            key: ValueKey<Brightness>(theme.brightness),
            route: route,
            nowLocal: DateTime(2026, 11, 21, 9, 30),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);

      expect(find.byKey(const ValueKey<String>('estimate-hero-card')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('estimate-total-value')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('estimate-water-value')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('estimate-calories-value')), findsOneWidget);

      // Aksi 1-ketuk sinyal gelap mengubah jam mulai otomatis agar turun sebelum terbenam
      final autoBtn = find.byKey(const ValueKey<String>('estimate-auto-start-btn'));
      if (autoBtn.evaluate().isNotEmpty) {
        await tester.ensureVisible(autoBtn);
        await tester.pump();
        await tester.tap(autoBtn);
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.byKey(const ValueKey<String>('estimate-auto-start-btn')), findsNothing);
      }

      // Matriks perlengkapan 2 kolom dapat dicentang langsung
      final waterGear = find.byKey(const ValueKey<String>('estimate-gear-water'));
      await tester.ensureVisible(waterGear);
      await tester.pump();
      await tester.tap(waterGear);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('1/'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
      'Siapkan Pendakian Free: tanpa Live Glance & ketuk Cuaca/Estimasi membuka PikoPlusGatewaySheet dengan daftar paket',
      (tester) async {
    await _setPhone(tester, const Size(360, 820));
    final plusController = await _makePlusController(isPlus: false);
    final planStore = GroupHikePlanStore();
    await planStore.setSoloPlan(
      const SoloHikePlan(
        mountainId: 'prau',
        mountainName: 'Gunung Prau',
        trailId: 'prau_patak_banteng',
        trailName: 'Via Patak Banteng',
      ),
    );

    final router = GoRouter(
      initialLocation: '/siap-naik',
      routes: <RouteBase>[
        GoRoute(
          path: '/siap-naik',
          builder: (_, __) => SiapNaikPage(
            groupHikePlanStore: planStore,
            offlineMapCheck: (_) async => true,
            permissionCheck: () async => const PermissionReport(
              notificationGranted: true,
              locationWhileInUse: true,
              locationAlways: true,
              locationServiceEnabled: true,
              preciseLocation: true,
              ignoringBatteryOptimizations: true,
            ),
            contactLoader: (_) async => const <EmergencyContact>[],
          ),
        ),
        GoRoute(
          path: PlusRoutes.weather,
          builder: (_, __) => const Scaffold(body: Text('Halaman Cuaca')),
        ),
        GoRoute(
          path: PlusRoutes.estimate,
          builder: (_, __) => const Scaffold(body: Text('Halaman Estimasi')),
        ),
        GoRoute(
          path: PlusRoutes.paywall,
          builder: (_, __) => const Scaffold(body: Text('Halaman Paywall')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      PlusScope(
        controller: plusController,
        child: MaterialApp.router(
          theme: hiqeoDarkTheme,
          routerConfig: router,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);

    // Hero badge status peta offline tampil
    expect(find.byKey(const ValueKey<String>('siap-naik-offline-badge')), findsOneWidget);
    expect(find.text('Peta offline siap'), findsOneWidget);

    // Free user: TIDAK boleh ada Live Glance
    expect(find.byKey(const ValueKey<String>('siap-naik-cuaca-glance')), findsNothing);
    expect(find.byKey(const ValueKey<String>('siap-naik-estimasi-glance')), findsNothing);
    expect(find.text('Cuaca rute'), findsOneWidget);
    expect(find.text('Estimasi'), findsOneWidget);

    // Ketuk Cuaca rute -> buka PikoPlusGatewaySheet dengan PikoCompanion & daftar paket
    await tester.tap(find.byKey(const ValueKey<String>('siap-naik-cuaca')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(PikoPlusGatewaySheet), findsOneWidget);
    expect(find.byType(PikoCompanion), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('piko-gateway-plan-annual')), findsOneWidget);
    expect(find.text('Halaman Cuaca'), findsNothing);
  });

  testWidgets(
      'Siapkan Pendakian Plus: tampilkan Live Glance, Paket Cepat 1-ketuk, Ceklis semua & langsung buka halaman tujuan',
      (tester) async {
    await _setPhone(tester, const Size(430, 860));
    final plusController = await _makePlusController(isPlus: true);
    final planStore = GroupHikePlanStore();
    await planStore.setSoloPlan(
      const SoloHikePlan(
        mountainId: 'prau',
        mountainName: 'Gunung Prau',
        trailId: 'prau_patak_banteng',
        trailName: 'Via Patak Banteng',
      ),
    );

    final router = GoRouter(
      initialLocation: '/siap-naik',
      routes: <RouteBase>[
        GoRoute(
          path: '/siap-naik',
          builder: (_, __) => SiapNaikPage(
            groupHikePlanStore: planStore,
            offlineMapCheck: (_) async => false,
            permissionCheck: () async => const PermissionReport(
              notificationGranted: true,
              locationWhileInUse: true,
              locationAlways: true,
              locationServiceEnabled: true,
              preciseLocation: true,
              ignoringBatteryOptimizations: true,
            ),
            contactLoader: (_) async => const <EmergencyContact>[],
          ),
        ),
        GoRoute(
          path: PlusRoutes.estimate,
          builder: (_, __) => const Scaffold(body: Text('Halaman Estimasi')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      PlusScope(
        controller: plusController,
        child: MaterialApp.router(
          theme: hiqeoLightTheme,
          routerConfig: router,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);

    // Badge belum diunduh & Live Glance tampil untuk pengguna Plus
    expect(find.text('Belum diunduh'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('siap-naik-cuaca-glance')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('siap-naik-estimasi-glance')), findsOneWidget);

    // Paket Cepat 1-ketuk mengisi Tahap 1 -> Selesai -> Tahap 2 Ceklis semua
    await tester.tap(find.byKey(const ValueKey<String>('packing-preset-tektok')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(PackingListStore.instance.selectedIds.isNotEmpty, isTrue);

    await tester.tap(find.byKey(const ValueKey<String>('packing-stage1-done')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(PackingListStore.instance.stage1Done, isTrue);

    await tester.tap(find.byKey(const ValueKey<String>('packing-check-all')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(PackingListStore.instance.allPacked, isTrue);

    // Sticky bottom slider tetap terlihat
    expect(find.byKey(const ValueKey<String>('siap-naik-sticky-bar')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('siap-naik-mulai')), findsOneWidget);

    // Ketuk Estimasi langsung membuka rute Estimasi (bukan Piko gateway)
    await tester.tap(find.byKey(const ValueKey<String>('siap-naik-estimasi')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Halaman Estimasi'), findsOneWidget);
    expect(find.byType(PikoPlusGatewaySheet), findsNothing);
  });
}
