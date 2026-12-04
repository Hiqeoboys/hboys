import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nama_app/config/plans.dart';
import 'package:nama_app/core/platform/phone_dialer.dart';
import 'package:nama_app/core/ui/prism/prism.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/auth/application/account_controller.dart';
import 'package:nama_app/features/home/beranda_page.dart';
import 'package:nama_app/features/home/home_route_weather_card.dart';
import 'package:nama_app/features/home/last_trip_summary_card.dart';
import 'package:nama_app/features/onboarding/permission_service.dart';
import 'package:nama_app/features/plus/domain/route_weather.dart';
import 'package:nama_app/features/plus/presentation/paywall_page.dart';
import 'package:nama_app/features/plus/presentation/widgets/plus_widgets.dart';
import 'package:nama_app/features/preparation/presentation/siap_naik_page.dart';
import 'package:nama_app/features/safety/application/sos_action_service.dart';
import 'package:nama_app/features/safety/application/sos_location.dart';
import 'package:nama_app/features/safety/domain/emergency_contact.dart';
import 'package:nama_app/features/safety/domain/safety_repository.dart';
import 'package:nama_app/features/safety/domain/sos_category.dart';
import 'package:nama_app/features/safety/domain/sos_event.dart';
import 'package:nama_app/features/safety/presentation/sos_page.dart';
import 'package:nama_app/features/tracking/domain/track_point.dart';
import 'package:nama_app/features/tracking/domain/tracking_repository.dart';
import 'package:nama_app/features/tracking/domain/tracking_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/account_fakes.dart';
import '../support/plus_fixtures.dart';
import '../support/plus_widget_harness.dart';

class _StubTrackingRepo implements TrackingRepository {
  _StubTrackingRepo({
    this.sessions = const <TrackingSession>[],
    this.trackPoints = const <TrackPoint>[],
  });

  final List<TrackingSession> sessions;
  final List<TrackPoint> trackPoints;

  @override
  Stream<List<TrackingSession>> watchSessions() =>
      Stream<List<TrackingSession>>.value(sessions);

  @override
  Future<List<TrackPoint>> points(String sessionId) async => trackPoints;

  @override
  Future<TrackingSession?> findSession(String id) async {
    for (final s in sessions) {
      if (s.id == id) return s;
    }
    return null;
  }

  @override
  Future<TrackingSession?> findActiveSession() async => null;

  @override
  Future<void> saveSession(TrackingSession session) async {}

  @override
  Future<void> deleteSession(String id) async {}

  @override
  Future<void> addPoint(String sessionId, TrackPoint point) async {}

  @override
  Future<void> clearPoints(String sessionId) async {}

  @override
  Future<TrackPoint?> latestPoint(String sessionId) async => null;
}

class _StubSafetyRepo implements SafetyRepository {
  @override
  Future<List<EmergencyContact>> contactsOf(String userId) async =>
      const <EmergencyContact>[];

  @override
  Future<void> saveContact(EmergencyContact contact) async {}

  @override
  Stream<List<EmergencyContact>> watchContacts(String userId) =>
      Stream<List<EmergencyContact>>.value(const <EmergencyContact>[]);

  @override
  Future<void> deleteContact(String id) async {}

  @override
  Future<void> saveSosEvent(SosEvent event) async {}

  @override
  Future<SosEvent?> findSosEvent(String id) async => null;

  @override
  Future<List<SosEvent>> activeSosEvents() async => const <SosEvent>[];

  @override
  Stream<List<SosEvent>> watchSosEvents() =>
      const Stream<List<SosEvent>>.empty();

  @override
  Future<bool> cancelSosEvent(String id, DateTime nowUtc) async => false;
}

class _StubSosLocation implements SosLocationProvider {
  const _StubSosLocation(this.fix);
  final SosFix? fix;

  @override
  Future<SosFix?> locate() async => fix;
}

class _StubPhoneDialer implements PhoneDialer {
  @override
  Future<bool> dial(String number) async => true;
}

class _StubSosActionRunner implements SosActionRunner {
  @override
  Future<SosDispatchOutcome> activate({
    required String sosUuid,
    required SosFix? fix,
    required SosCategory category,
    required DateTime triggeredAtUtc,
    SafetyRepository? safetyRepository,
  }) async =>
      const SosDispatchOutcome(
        savedRemoteUpsert: true,
        isOnline: true,
      );

  @override
  Future<void> deactivate({String? remoteSosId}) async {}
}

AccountController _guestAccount() => AccountController(
      authService: FakeAuthService(isConfigured: false),
      profileRepository: FakeProfileRepository(),
      keyDirectory: FakeKeyDirectory(),
      identity: FakeIdentity(Uint8List(32)),
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Beranda Wave 2', () {
    test('aturan sapaan jam lokal tidak berganti di tengah malam 00:00', () {
      for (final h in <int>[18, 20, 23, 0, 1, 2]) {
        expect(greetingForHour(h), 'Selamat malam');
      }
      for (final h in <int>[3, 6, 10]) {
        expect(greetingForHour(h), 'Selamat pagi');
      }
      for (final h in <int>[11, 12, 14]) {
        expect(greetingForHour(h), 'Selamat siang');
      }
      for (final h in <int>[15, 16, 17]) {
        expect(greetingForHour(h), 'Selamat sore');
      }
    });

    testWidgets(
      'header bersih, tanpa RINGKASAN UTAMA / Plus Aktif, dropdown tertutup awal, dan hanya Lihat Kartu membuka /kartu',
      (tester) async {
        tester.view.physicalSize = const Size(412, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final account = _guestAccount();
        addTearDown(account.dispose);

        final session = completedSession(
          id: 'sesi-w2',
          startedAtUtc: DateTime.utc(2026, 10, 30, 7),
          distanceM: 8800,
          movingSeconds: 20538,
          elevationGainM: 1200,
        );
        final pts = samplePoints(count: 6, startAltitudeM: 1945, stepAltitudeM: 240);
        final router = GoRouter(
          initialLocation: '/beranda',
          routes: <RouteBase>[
            GoRoute(
              path: '/beranda',
              builder: (_, __) => BerandaPage(
                accountController: account,
                repository: _StubTrackingRepo(
                  sessions: <TrackingSession>[session],
                  trackPoints: pts,
                ),
                safetyRepository: _StubSafetyRepo(),
                now: () => DateTime(2026, 10, 30, 1),
              ),
            ),
            GoRoute(
              path: '/kartu',
              builder: (_, state) =>
                  Scaffold(body: Text('kartu:${state.uri.query}')),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          MaterialApp.router(
            theme: hiqeoLightTheme,
            routerConfig: router,
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));

        expect(find.text('Selamat malam'), findsOneWidget);
        expect(find.text('RINGKASAN UTAMA'), findsNothing);
        expect(find.text('Plus Aktif'), findsNothing);
        expect(find.text('Plus aktif'), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('beranda-notif-button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('beranda-sos-button')),
          findsNothing,
        );

        final maxEleCard = tester.widget<HiqeoGradientCard>(
          find.byKey(const ValueKey<String>('beranda-max-elevation-card')),
        );
        final lastHikeCard = tester.widget<HiqeoGradientCard>(
          find.byKey(const ValueKey<String>('beranda-last-hike-card')),
        );
        expect(maxEleCard.onTap, isNull);
        expect(lastHikeCard.onTap, isNull);

        expect(find.text('Fitur Utama'), findsOneWidget);
        expect(find.text('Kontak Darurat'), findsNothing);

        await tester.ensureVisible(find.text('Fitur Utama'));
        await tester.tap(find.text('Fitur Utama'));
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('Hiqeo Plus'), findsOneWidget);
        expect(find.text('Kontak Darurat'), findsOneWidget);
        expect(find.text('Panduan Keselamatan'), findsOneWidget);
        expect(find.text('SOS Darurat'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(BerandaPage),
            matching: find.byType(BackdropFilter),
          ),
          findsNothing,
        );

        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('beranda-view-kartu-card')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('beranda-view-kartu-card')),
        );
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.textContaining('kartu:sesi=sesi-w2'), findsOneWidget);
      },
    );

    testWidgets(
      'HomeViewKartuCard memicu onViewKartu dan melukis CustomPaint',
      (tester) async {
        var tapped = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: hiqeoLightTheme,
            home: Scaffold(
              body: SizedBox(
                width: 180,
                height: 200,
                child: HomeViewKartuCard(
                  data: null,
                  mountain: 'Gunung Merbabu',
                  onViewKartu: () => tapped++,
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        await tester.tap(
          find.byKey(const ValueKey<String>('beranda-view-kartu-card')),
        );
        expect(tapped, 1);
      },
    );
  });

  group('HomeRouteWeatherCard Wave 2', () {
    test('memetakan kondisi cuaca ke 3 preset gradien dinamis', () {
      const rain = HomeMountainWeatherSnapshot(
        mountainId: 'm1',
        mountainName: 'Gunung Cikuray',
        shortLabel: 'Cikuray',
        elevationM: 2821,
        temperatureC: 14,
        rainPercent: 100,
        condition: WeatherCondition.lightRain,
      );
      const fog = HomeMountainWeatherSnapshot(
        mountainId: 'm2',
        mountainName: 'Gunung Merbabu',
        shortLabel: 'Merbabu',
        elevationM: 3145,
        temperatureC: 11,
        rainPercent: 30,
        condition: WeatherCondition.partlyCloudy,
      );
      const sunny = HomeMountainWeatherSnapshot(
        mountainId: 'm3',
        mountainName: 'Gunung Rinjani',
        shortLabel: 'Rinjani',
        elevationM: 3726,
        temperatureC: 9,
        rainPercent: 10,
        condition: WeatherCondition.clear,
      );

      expect(rain.palette, HiqeoMeshPaletteId.alpineMonsoon);
      expect(fog.palette, HiqeoMeshPaletteId.alpineCloudMist);
      expect(sunny.palette, HiqeoMeshPaletteId.alpineSky);
    });

    testWidgets(
      'diam tepat 3 detik lalu berpindah halus ke gunung berikutnya',
      (tester) async {
        const snapshots = <HomeMountainWeatherSnapshot>[
          HomeMountainWeatherSnapshot(
            mountainId: 'm1',
            mountainName: 'Gunung Cikuray',
            shortLabel: 'Cikuray',
            elevationM: 2821,
            temperatureC: 14,
            rainPercent: 100,
            condition: WeatherCondition.lightRain,
          ),
          HomeMountainWeatherSnapshot(
            mountainId: 'm2',
            mountainName: 'Gunung Rinjani',
            shortLabel: 'Rinjani',
            elevationM: 3726,
            temperatureC: 9,
            rainPercent: 10,
            condition: WeatherCondition.clear,
          ),
        ];

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: Padding(
                padding: EdgeInsets.all(16),
                child: HomeRouteWeatherCard(
                  disableNetworkFetch: true,
                  initialSnapshots: snapshots,
                ),
              ),
            ),
          ),
        );
        expect(find.text('CUACA RUTE · CIKURAY'), findsOneWidget);

        await tester.pump(const Duration(seconds: 3));
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text('CUACA RUTE · RINJANI'), findsOneWidget);
      },
    );
  });

  group('Siapkan Pendakian Wave 2', () {
    testWidgets(
      'tanpa Persiapan jalur & tombol Grup kanan atas serta slider mulai pendakian',
      (tester) async {
        tester.view.physicalSize = const Size(412, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final account = _guestAccount();
        addTearDown(account.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: hiqeoLightTheme,
            home: SiapNaikPage(
              contactLoader: (_) async => const <EmergencyContact>[],
              offlineMapCheck: (_) async => false,
              permissionCheck: () async => const PermissionReport(
                notificationGranted: true,
                locationWhileInUse: true,
                locationAlways: true,
                locationServiceEnabled: true,
                preciseLocation: true,
                ignoringBatteryOptimizations: true,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));

        expect(find.text('Persiapan jalur'), findsNothing);
        expect(find.text('GPX Siap'), findsNothing);
        expect(find.text('3 jalur tersedia'), findsNothing);
        expect(find.text('Pilih gunung yang ingin didaki'), findsOneWidget);
        expect(find.text('Solo'), findsNothing);
        expect(find.text('Beregu (Grup)'), findsNothing);
        expect(find.text('Geser untuk mulai pendakian'), findsOneWidget);
      },
    );
  });

  group('SOS Darurat Wave 2', () {
    test('status pengiriman bersyarat mengikuti kondisi online/kontak/offline', () {
      expect(buildWave2SosStatusBanners(null), isEmpty);

      final nearbyAndContacts = buildWave2SosStatusBanners(
        const SosDispatchOutcome(
          sosMode: SosDispatchMode.nearbyHome,
          isOnline: true,
          savedRemoteUpsert: true,
          hasPhoneEmergencyContacts: true,
          notifiedEmergencyContacts: true,
        ),
      );
      expect(
        nearbyAndContacts.map((e) => e.text).toList(),
        <String>[
          'SOS berhasil dikirim ke pendaki sekitar (radius 5 km)',
          'SOS berhasil dikirim ke kontak darurat',
        ],
      );

      final nearbyOnline = buildWave2SosStatusBanners(
        const SosDispatchOutcome(
          sosMode: SosDispatchMode.nearbyHome,
          isOnline: true,
          savedRemoteUpsert: true,
        ),
      );
      expect(
        nearbyOnline.map((e) => e.text).toList(),
        <String>['SOS berhasil dikirim ke pendaki sekitar (radius 5 km)'],
      );

      final offlineQueued = buildWave2SosStatusBanners(
        const SosDispatchOutcome(
          sosMode: SosDispatchMode.nearbyHome,
          isOnline: false,
          queuedForServerSync: true,
        ),
      );
      expect(
        offlineQueued.map((e) => e.text).toList(),
        <String>[
          'Sedang offline · Sinyal masuk antrean kirim otomatis saat sinyal kembali',
        ],
      );
    });

    testWidgets(
      'tanpa Protokol Penyelamatan & SAR Offline, memakai 42 ClockwiseRadialTicks & slider kirim SOS',
      (tester) async {
        tester.view.physicalSize = const Size(412, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            theme: hiqeoLightTheme,
            home: SosPage(
              repository: _StubSafetyRepo(),
              locationProvider: const _StubSosLocation(
                SosFix(lat: -7.454, lon: 110.44, accuracyM: 4, altitudeM: 2840),
              ),
              dialer: _StubPhoneDialer(),
              actionRunner: _StubSosActionRunner(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));

        expect(find.text('Protokol Penyelamatan'), findsNothing);
        expect(find.text('Alat Bantu SAR Offline'), findsNothing);
        expect(find.text('Geser untuk kirim SOS'), findsOneWidget);
        expect(find.byType(ClockwiseRadialTicks), findsOneWidget);
        final ticks =
            tester.widget<ClockwiseRadialTicks>(find.byType(ClockwiseRadialTicks));
        expect(ClockwiseRadialTicks.tickCount, 42);
        expect(ticks.progressListenable, isNotNull);
        expect(ticks.progressListenable!.value, 0.0);

        // Menggeser slider mengirim progres 0..1 ke cincin 42 detik searah jarum jam
        final sliderFinder = find.byKey(const ValueKey<String>('sos-swipe-slider'));
        final sliderBox = tester.getRect(sliderFinder);
        final gesture = await tester.startGesture(
          Offset(sliderBox.left + 28, sliderBox.center.dy),
        );
        await gesture.moveBy(const Offset(90, 0));
        await tester.pump();
        expect(ticks.progressListenable!.value, greaterThan(0.15));
        await gesture.up();
        await tester.pump(const Duration(milliseconds: 250));
      },
    );
  });

  group('Hiqeo Plus Wave 2', () {
    test('tautan kelola langganan membedakan Google Play package ID dan App Store', () {
      expect(
        plusStoreSubscriptionsUrl(isIosOverride: false),
        'https://play.google.com/store/account/subscriptions?package=id.nama.nama_app',
      );
      expect(
        plusStoreSubscriptionsUrl(isIosOverride: true),
        'https://apps.apple.com/account/subscriptions',
      );
    });

    testWidgets(
      'PlusCard tidak menyisipkan BackdropFilter di dalam daftar gulir',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: hiqeoLightTheme,
            home: const Scaffold(
              body: PlusCard(child: Text('Konten Plus')),
            ),
          ),
        );
        expect(find.text('Konten Plus'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(PlusCard),
            matching: find.byType(BackdropFilter),
          ),
          findsNothing,
        );
      },
    );

    testWidgets(
      'mode FREE menampilkan tab Starter/Pelajar/Tahunan, DotMatrixText harga, dan benefit per paket',
      (tester) async {
        final billing = FakePlusBilling();
        final controller = await buildPlusController(
          billing: billing,
          config: plusConfig(
            fetchedAtUtc: DateTime.utc(2026, 11, 1),
            plans: buildDefaultPlusPlans(),
            leaderboard: true,
          ),
        );
        addTearDown(controller.dispose);

        final router = GoRouter(
          initialLocation: '/plus',
          routes: <RouteBase>[
            GoRoute(
              path: '/plus',
              builder: (_, __) => const PaywallPage(isSignedInOverride: true),
            ),
          ],
        );
        addTearDown(router.dispose);

        await pumpPlusRouter(tester, router, controller: controller);

        expect(find.byKey(const ValueKey<String>('paywall-plans')), findsOneWidget);
        expect(find.text('Starter'), findsOneWidget);
        expect(find.text('Pelajar'), findsOneWidget);
        expect(find.text('Tahunan'), findsOneWidget);
        expect(find.byType(DotMatrixText), findsOneWidget);
        expect(find.text('Langganan Sekarang'), findsOneWidget);
        expect(find.text('KEUNTUNGAN PAKET STARTER'), findsOneWidget);
        expect(find.text('Durasi Hiqeo Plus 3 Hari'), findsOneWidget);
        expect(find.text('Analitik Lanjutan'), findsNothing);

        await tester.tap(find.text('Pelajar'));
        await tester.pumpAndSettle();

        expect(find.text('KEUNTUNGAN PAKET PELAJAR'), findsOneWidget);
        expect(find.text('Durasi Hiqeo Plus 1 Tahun'), findsOneWidget);
        expect(find.text('Analitik Lanjutan'), findsOneWidget);
        expect(find.text('Masuk ke Papan Leaderboard'), findsOneWidget);
      },
    );

    testWidgets(
      'mode SUBSCRIBED menyembunyikan tab pilihan dan membuka tautan toko aplikasi lewat Kelola Langganan',
      (tester) async {
        String? launchedUrl;
        final controller = await buildPlusController(
          token: 'starter-token',
          payload: plusPayload(
            planId: 'trip_pass_3d',
            expiresAtUtc: DateTime.utc(2027, 1, 10),
          ),
        );
        addTearDown(controller.dispose);

        final router = GoRouter(
          initialLocation: '/plus',
          routes: <RouteBase>[
            GoRoute(
              path: '/plus',
              builder: (_, __) => PaywallPage(
                isSignedInOverride: true,
                onOpenExternalUrl: (url) async {
                  launchedUrl = url;
                  return true;
                },
              ),
            ),
          ],
        );
        addTearDown(router.dispose);

        await pumpPlusRouter(tester, router, controller: controller);

        expect(find.byKey(const ValueKey<String>('paywall-plans')), findsNothing);
        expect(find.text('PAKET AKTIF'), findsOneWidget);
        expect(find.text('Durasi Hiqeo Plus 3 Hari'), findsOneWidget);
        expect(find.text('Analitik Lanjutan'), findsNothing);
        expect(find.text('Kelola Langganan'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(SingleChildScrollView),
            matching: find.byType(BackdropFilter),
          ),
          findsNothing,
        );

        await tester.tap(find.byKey(const ValueKey<String>('paywall-cta')));
        await tester.pump();

        expect(launchedUrl, plusStoreSubscriptionsUrl());
      },
    );
  });
}
