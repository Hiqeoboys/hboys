import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nama_app/core/ui/prism/dot_matrix_text.dart';
import 'package:nama_app/core/ui/prism/hiqeo_prism_theme.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/onboarding/permission_service.dart';
import 'package:nama_app/features/plus/infrastructure/open_meteo_route_weather.dart';
import 'package:nama_app/features/plus/infrastructure/plus_local_caches.dart';
import 'package:nama_app/features/plus/presentation/route_weather_page.dart';
import 'package:nama_app/features/preparation/application/packing_list_store.dart';
import 'package:nama_app/features/preparation/presentation/siap_naik_page.dart';
import 'package:nama_app/features/safety/domain/emergency_contact.dart';
import 'package:nama_app/features/tracking/application/tracking_controller.dart';
import 'package:nama_app/features/tracking/application/tracking_status.dart';
import 'package:nama_app/features/tracking/domain/tracking_session.dart';
import 'package:nama_app/features/tracking/presentation/tracking_page.dart';
import 'package:nama_app/infrastructure/power/power_profile_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/plus_fixtures.dart';
import '../support/plus_widget_harness.dart';

void _setPhone(WidgetTester tester, [Size size = const Size(360, 800)]) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    PackingListStore.setInstanceForTesting(PackingListStore());
    GroupHikePlanStore.setInstanceForTesting(GroupHikePlanStore());
    TrackingController.instance.startOverride = null;
    TrackingController.instance.setRecordingForTesting(recording: false);
  });

  tearDown(() {
    TrackingController.instance.startOverride = null;
    TrackingController.instance.setRecordingForTesting(recording: false);
    PackingListStore.setInstanceForTesting(null);
    GroupHikePlanStore.setInstanceForTesting(null);
  });

  group('Item 3: Tombol Mulai Hiking -> Siapkan Pendakian', () {
    testWidgets(
      'menekan Mulai pada Tracking Hiking menavigasi ke /siap-naik tanpa langsung merekam',
      (tester) async {
        _setPhone(tester, const Size(390, 844));
        var directStartCalled = 0;
        TrackingController.instance.startOverride = () async {
          directStartCalled++;
          return true;
        };

        final router = GoRouter(
          initialLocation: '/lacak/hiking',
          routes: <RouteBase>[
            GoRoute(
              path: '/lacak/hiking',
              builder: (_, __) => const TrackingPage(
                initialActivityType: TrackingSession.activityHiking,
              ),
            ),
            GoRoute(
              path: '/siap-naik',
              builder: (_, __) =>
                  const Scaffold(body: Text('Halaman Siapkan Pendakian')),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          MaterialApp.router(
            theme: hiqeoDarkTheme,
            routerConfig: router,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        await tester.tap(
          find.byKey(const ValueKey<String>('tracking-start-button')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('Halaman Siapkan Pendakian'), findsOneWidget);
        expect(directStartCalled, 0);
        expect(TrackingController.instance.isRecording, isFalse);
      },
    );
  });

  group('Item 5 & 6: Moving Time, GPS Lock Overlay Jogging, & Animasi Gauge',
      () {
    testWidgets(
      'WAKTU BERGERAK memakai movingSeconds, GPS overlay memblokir sentuhan kecuali Back, dan hilang saat fix datang',
      (tester) async {
        _setPhone(tester, const Size(390, 844));
        var pausedClicks = 0;
        var cancelGpsClicks = 0;
        final t0 = DateTime.utc(2026, 12, 2, 7, 0);

        // 1. Sebelum fix GPS valid pada Jogging -> overlay GPS tampil + memblokir sentuhan + timer 00:00:00 walau elapsed 45 detik.
        await tester.pumpWidget(
          MaterialApp(
            theme: hiqeoDarkTheme,
            home: TrackingView(
              phase: TrackingPhase.recording,
              profile: PowerProfile.normal,
              activityType: TrackingSession.activityJogging,
              initialActivityType: TrackingSession.activityJogging,
              permissionReady: true,
              status: TrackingStatus(
                sessionId: 's-jog-gps',
                sessionStatus: TrackingSessionStatus.active,
                startedAtUtc: t0,
                distanceM: 0,
                movingSeconds: 0,
                elapsedSeconds: 45,
                elevationGainM: 0,
                elevationLossM: 0,
                isMoving: false,
                pointCount: 0,
                profile: PowerProfile.normal,
                activityType: TrackingSession.activityJogging,
                lastValidFixAtUtc: null,
              ),
              onPause: () => pausedClicks++,
              onCancelGpsSearch: () => cancelGpsClicks++,
            ),
          ),
        );
        await tester.pump();

        final gpsOverlayFinder =
            find.byKey(const ValueKey<String>('tracking-jogging-gps-overlay'));
        expect(gpsOverlayFinder, findsOneWidget);
        expect(
          find.descendant(
            of: gpsOverlayFinder,
            matching: find.text('Mencari sinyal GPS...'),
          ),
          findsOneWidget,
        );
        final timerCard0 = tester.widget<HiqeoGradientCard>(
          find.byKey(const ValueKey<String>('tracking-timer-hero')),
        );
        expect(timerCard0.semanticLabel, 'Waktu bergerak 00:00:00');
        final dotText0 = tester.widget<DotMatrixText>(
          find.descendant(
            of: find.byKey(const ValueKey<String>('tracking-timer-hero')),
            matching: find.byType(DotMatrixText),
          ),
        );
        expect(dotText0.text, '00:00:00');

        // Tombol Jeda di bawah overlay tidak boleh bisa ditekan.
        await tester.tap(
          find.byKey(const ValueKey<String>('tracking-pause-resume-button')),
          warnIfMissed: false,
        );
        expect(pausedClicks, 0);

        // Tombol Kembali di atas overlay tetap aktif membatalkan pencarian GPS.
        await tester.tap(
          find.byKey(const ValueKey<String>('tracking-gps-overlay-back')),
        );
        expect(cancelGpsClicks, 1);

        // 2. Setelah GPS fix valid masuk & pace berubah -> overlay hilang, movingSeconds tampil, indikator gauge bergeser.
        await tester.pumpWidget(
          MaterialApp(
            theme: hiqeoDarkTheme,
            home: TrackingView(
              phase: TrackingPhase.recording,
              profile: PowerProfile.normal,
              activityType: TrackingSession.activityJogging,
              initialActivityType: TrackingSession.activityJogging,
              permissionReady: true,
              nowUtc: t0.add(const Duration(seconds: 90)),
              status: TrackingStatus(
                sessionId: 's-jog-gps',
                sessionStatus: TrackingSessionStatus.active,
                startedAtUtc: t0,
                distanceM: 420,
                movingSeconds: 83,
                elapsedSeconds: 120,
                elevationGainM: 0,
                elevationLossM: 0,
                isMoving: true,
                pointCount: 15,
                profile: PowerProfile.normal,
                paceSecPerKm: 560, // 09:20 /km -> mendekati kiri
                activityType: TrackingSession.activityJogging,
                lastValidFixAtUtc: t0.add(const Duration(seconds: 89)),
                lastLat: -7.75,
                lastLon: 112.55,
                lastAccuracyM: 6,
                lastPointTimestampUtc: t0.add(const Duration(seconds: 89)),
              ),
              onPause: () => pausedClicks++,
              onCancelGpsSearch: () => cancelGpsClicks++,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));

        expect(
          find.byKey(const ValueKey<String>('tracking-jogging-gps-overlay')),
          findsNothing,
        );
        final timerCard1 = tester.widget<HiqeoGradientCard>(
          find.byKey(const ValueKey<String>('tracking-timer-hero')),
        );
        expect(timerCard1.semanticLabel, 'Waktu bergerak 00:01:23');
        final dotText1 = tester.widget<DotMatrixText>(
          find.descendant(
            of: find.byKey(const ValueKey<String>('tracking-timer-hero')),
            matching: find.byType(DotMatrixText),
          ),
        );
        expect(dotText1.text, '00:01:23');
        final indicatorLeftSlow = tester
            .getTopLeft(
              find.byKey(const ValueKey<String>('tracking-gauge-active-indicator')),
            )
            .dx;

        // Percepat pace ke 05:30 /km -> lingkaran hijau bergeser ke kanan.
        await tester.pumpWidget(
          MaterialApp(
            theme: hiqeoDarkTheme,
            home: TrackingView(
              phase: TrackingPhase.recording,
              profile: PowerProfile.normal,
              activityType: TrackingSession.activityJogging,
              initialActivityType: TrackingSession.activityJogging,
              permissionReady: true,
              nowUtc: t0.add(const Duration(seconds: 95)),
              status: TrackingStatus(
                sessionId: 's-jog-gps',
                sessionStatus: TrackingSessionStatus.active,
                startedAtUtc: t0,
                distanceM: 600,
                movingSeconds: 88,
                elapsedSeconds: 125,
                elevationGainM: 0,
                elevationLossM: 0,
                isMoving: true,
                pointCount: 20,
                profile: PowerProfile.normal,
                paceSecPerKm: 330,
                activityType: TrackingSession.activityJogging,
                lastValidFixAtUtc: t0.add(const Duration(seconds: 94)),
                lastLat: -7.749,
                lastLon: 112.55,
                lastAccuracyM: 6,
                lastPointTimestampUtc: t0.add(const Duration(seconds: 94)),
              ),
              onPause: () => pausedClicks++,
              onCancelGpsSearch: () => cancelGpsClicks++,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 700));
        final indicatorLeftFast = tester
            .getTopLeft(
              find.byKey(const ValueKey<String>('tracking-gauge-active-indicator')),
            )
            .dx;

        expect(indicatorLeftFast, greaterThan(indicatorLeftSlow + 40.0));
        // Indikator terletak di track tersendiri di atas baris label (tidak bertabrakan).
        final indicatorBottom = tester
            .getBottomLeft(
              find.byKey(const ValueKey<String>('tracking-gauge-active-indicator')),
            )
            .dy;
        final labelTop = tester
            .getTopLeft(
              find.byKey(const ValueKey<String>('tracking-gauge-left-label')),
            )
            .dy;
        expect(indicatorBottom, lessThanOrEqualTo(labelTop + 1.0));
      },
    );
  });

  group('Item 7: Cuaca Gunung Per-Pos, Multi-Hari & UV >= 10 UI', () {
    testWidgets(
      'Per-pos Day 0 konsisten 39%, teks 100% tidak terpotong 1..., Day 1/2 ganti slice & UV 10,1/11,5 tampil penuh',
      (tester) async {
        _setPhone(tester, const Size(360, 820));
        final nowLocal = DateTime(2026, 12, 2, 19, 0);
        final nowUtc = nowLocal.toUtc();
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
          final d = h ~/ 24;
          temps.add(d == 0 && t.hour == 19 ? 22.0 : (d == 1 ? 19.0 : 24.0));
          rains.add(d == 0 && t.hour == 19 ? 39 : (d == 1 ? 100 : 20));
          hums.add(80);
          codes.add(d == 0 && t.hour == 19 ? 3 : (d == 1 ? 61 : 0));
          winds.add(6.0 + d * 3);
          uvs.add(d == 0 && t.hour == 19 ? 0.0 : (d == 1 ? 10.1 : 11.5));
        }
        String fmtD(DateTime d) =>
            '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

        final forecast = OpenMeteoRouteWeatherRepository.parseOpenMeteoForecast(
          routeName: 'Gunung Rinjani - Via Sembalun',
          json: <String, dynamic>{
            'elevation': 1060.0,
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
                fmtD(day0),
                fmtD(day0.add(const Duration(days: 1))),
                fmtD(day0.add(const Duration(days: 2))),
              ],
              'temperature_2m_max': <double>[27.0, 20.0, 25.0],
              'temperature_2m_min': <double>[18.0, 14.0, 17.0],
              'precipitation_probability_max': <int>[100, 100, 20],
              'weather_code': <int>[61, 61, 0],
              'wind_speed_10m_max': <double>[12.0, 15.0, 11.0],
              'uv_index_max': <double>[10.0, 10.1, 11.5],
              'sunrise': <String>[
                '${fmtD(day0)}T05:46',
                '${fmtD(day0.add(const Duration(days: 1)))}T05:46',
                '${fmtD(day0.add(const Duration(days: 2)))}T05:47',
              ],
              'sunset': <String>[
                '${fmtD(day0)}T18:21',
                '${fmtD(day0.add(const Duration(days: 1)))}T18:21',
                '${fmtD(day0.add(const Duration(days: 2)))}T18:22',
              ],
            },
          },
          nowLocal: nowLocal,
          basecampElevationM: 1060.0,
          summitElevationM: 3726.0,
          posts: const <({String name, double elevationM})>[
            (name: 'Basecamp', elevationM: 1060.0),
            (name: 'Pelawangan Sembalun', elevationM: 2613.0),
            (name: 'Puncak Rinjani', elevationM: 3726.0),
          ],
        );

        await pumpPlusPage(
          tester,
          RouteWeatherPage(
            routeName: 'Gunung Rinjani - Via Sembalun',
            repository: FakeRouteWeatherRepository(forecast: forecast),
            cache: InMemoryRouteWeatherCache(),
            nowUtc: nowUtc,
          ),
        );

        expect(tester.takeException(), isNull);
        expect(find.text('Berawan · 39%'), findsNWidgets(3));
        expect(find.text('Hujan ringan · 1...'), findsNothing);
        expect(find.text('0,0'), findsOneWidget);
        expect(find.text('10,0'), findsOneWidget);

        // Tab hari ke-2 (100% hujan ringan & UV 10,1)
        await tester.tap(find.text('Kamis'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Hujan ringan · 100%'), findsNWidgets(3));
        expect(find.text('10,1'), findsOneWidget);

        // Tab hari ke-3 (20% cerah & UV 11,5)
        await tester.tap(find.text('Jumat'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Cerah · 20%'), findsNWidgets(3));
        expect(find.text('11,5'), findsOneWidget);
      },
    );
  });

  group('Item 8: Siapkan Pendakian Validasi Packing & Non-Sticky Slider', () {
    Future<GoRouter> pumpSiapNaik(
      WidgetTester tester, {
      required GroupHikePlanStore planStore,
    }) async {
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
            path: '/peta/jalur',
            builder: (_, __) => const Scaffold(body: Text('MapTargetRoute')),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        MaterialApp.router(
          theme: hiqeoDarkTheme,
          routerConfig: router,
        ),
      );
      await tester.pumpAndSettle();
      return router;
    }

    testWidgets(
      'slider berada di dalam ListView, dialog muncul untuk kondisi 1 & 2 (Oke tetap, Tetap Lanjut masuk peta), kondisi 3 langsung masuk peta',
      (tester) async {
        _setPhone(tester, const Size(390, 844));
        final planStore = GroupHikePlanStore();
        await planStore.setSoloPlan(
          const SoloHikePlan(
            mountainId: 'prau',
            mountainName: 'Gunung Prau',
            trailId: 'prau_patak_banteng',
            trailName: 'Via Patak Banteng',
          ),
        );

        // Kondisi 2: daftar perlengkapan kosong sama sekali.
        await pumpSiapNaik(tester, planStore: planStore);
        final sliderFinder = find.byKey(const ValueKey<String>('siap-naik-mulai'));
        expect(
          find.ancestor(of: sliderFinder, matching: find.byType(ListView)),
          findsWidgets,
        );
        expect(
          find.ancestor(of: sliderFinder, matching: find.byType(Positioned)),
          findsNothing,
        );

        await tester.ensureVisible(sliderFinder);
        await tester.pumpAndSettle();
        await tester.drag(sliderFinder, const Offset(340, 0));
        await tester.pumpAndSettle();
        expect(find.text('Daftar perlengkapan belum diisi'), findsOneWidget);
        expect(find.text('Oke'), findsOneWidget);
        expect(find.text('Tetap Lanjut'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey<String>('siap-naik-packing-ok')));
        await tester.pumpAndSettle();
        expect(find.text('MapTargetRoute'), findsNothing);
        expect(sliderFinder, findsOneWidget);

        // Kondisi 1: ada barang dipilih, tahap 2 belum diceklis semua.
        await PackingListStore.instance.toggleSelectItem('down_jacket');
        await PackingListStore.instance.finishStage1();
        await tester.pumpAndSettle();
        await tester.ensureVisible(sliderFinder);
        await tester.pumpAndSettle();
        await tester.drag(sliderFinder, const Offset(340, 0));
        await tester.pumpAndSettle();
        expect(find.text('Perlengkapan belum diceklis semua'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey<String>('siap-naik-packing-ok')));
        await tester.pumpAndSettle();
        expect(find.text('MapTargetRoute'), findsNothing);

        // Kondisi 3: semua item tahap 2 diceklis -> langsung masuk peta tanpa dialog!
        await PackingListStore.instance.togglePackedItem('down_jacket');
        await tester.pumpAndSettle();
        await tester.ensureVisible(sliderFinder);
        await tester.pumpAndSettle();
        await tester.drag(sliderFinder, const Offset(340, 0));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('MapTargetRoute'), findsOneWidget);
      },
    );
  });
}
