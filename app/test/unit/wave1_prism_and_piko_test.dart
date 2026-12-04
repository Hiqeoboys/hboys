import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/core/ui/prism/prism.dart';
import 'package:nama_app/core/utils/clock.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/design/theme_mode_controller.dart';
import 'package:nama_app/features/auth/application/account_controller.dart';
import 'package:nama_app/features/auth/domain/auth_service.dart';
import 'package:nama_app/features/auth/presentation/account_page.dart';
import 'package:nama_app/features/plus/application/plus_scope.dart';
import 'package:nama_app/infrastructure/cache/offline_account_cache.dart';

import '../support/account_fakes.dart';
import '../support/plus_fixtures.dart';

final Uint8List _testKey =
    Uint8List.fromList(List<int>.generate(32, (i) => i + 1));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Wave 1 Theme & Guardrails', () {
    test('Default app theme is Alpine Frost (Light) with exact Prism tokens',
        () async {
      final controller = ThemeModeController(store: InMemoryThemeModeStore());
      await controller.load();
      expect(controller.mode, ThemeMode.light);

      expect(HiqeoPrismTheme.alpineFrost.canvasColor, const Color(0xFFEEF2F7));
      expect(HiqeoPrismTheme.alpineFrost.cardSurface, const Color(0xDBFFFFFF));
      expect(HiqeoPrismTheme.alpineFrost.textPrimary, const Color(0xFF111827));
      expect(
        HiqeoPrismTheme.alpineFrost.ctaBackground,
        const Color(0xFF182032),
      );
      expect(
        HiqeoPrismTheme.alpineFrost.ctaForeground,
        const Color(0xFFF8FAFC),
      );

      expect(HiqeoPrismTheme.obsidian.canvasColor, const Color(0xFF080B12));
      expect(HiqeoPrismTheme.obsidian.cardSurface, const Color(0xC7161B27));
      expect(HiqeoPrismTheme.obsidian.textPrimary, const Color(0xFFF5F7FA));
      expect(HiqeoPrismTheme.obsidian.ctaBackground, const Color(0xFFF4F1EA));
      expect(HiqeoPrismTheme.obsidian.ctaForeground, const Color(0xFF121622));
    });

    testWidgets(
        'HiqeoTelemetrySurface & all HiqeoGradientCard presets render without BackdropFilter',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: hiqeoLightTheme,
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: <Widget>[
                  const HiqeoTelemetrySurface(
                    child: Text('Telemetry'),
                  ),
                  for (final palette in HiqeoMeshPaletteId.values)
                    HiqeoGradientCard(
                      palette: palette,
                      child: Text(palette.name),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(BackdropFilter), findsNothing);
      for (final palette in HiqeoMeshPaletteId.values) {
        expect(find.text(palette.name), findsOneWidget);
      }
    });
  });

  group('Wave 1 Shared Prism Widgets', () {
    testWidgets(
        'DotMatrixText, ClockwiseRadialTicks, LivePaceTickGauge, DoubleHelixWave, MountainTerrain3DView, SwipeToStartSlider & FloatingPrismDock render cleanly',
        (tester) async {
      final paceNotifier = ValueNotifier<double>(0.62);
      var dockTapped = -1;
      var sliderDone = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: hiqeoLightTheme,
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: <Widget>[
                  const DotMatrixText('12:34,5-0'),
                  const ClockwiseRadialTicks(
                    progress: 0.75,
                    centerChild: Text('75%'),
                  ),
                  LivePaceTickGauge(valueListenable: paceNotifier),
                  const DoubleHelixWave(color: Color(0xFF1E564F)),
                  MountainTerrain3DView(
                    key: const ValueKey<String>('terrain-3d'),
                    recordedRoutePoints: TerrainRoutePoint.fromGeoCoordinates(
                      const <({double lat, double lng, double? eleMeters})>[
                        (lat: -6.78, lng: 106.98, eleMeters: 1500),
                        (lat: -6.77, lng: 106.99, eleMeters: 2100),
                        (lat: -6.76, lng: 107.00, eleMeters: 2958),
                      ],
                    ),
                  ),
                  SwipeToStartSlider(
                    key: const ValueKey<String>('swipe-slider'),
                    onCompleted: () => sliderDone = true,
                  ),
                  FloatingPrismDock(
                    currentIndex: 2,
                    onTap: (idx) => dockTapped = idx,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(DotMatrixText), findsOneWidget);
      expect(find.byType(ClockwiseRadialTicks), findsOneWidget);
      expect(find.byType(LivePaceTickGauge), findsOneWidget);
      expect(find.byType(DoubleHelixWave), findsOneWidget);
      expect(find.byType(MountainTerrain3DView), findsOneWidget);
      expect(find.byType(FloatingPrismDock), findsOneWidget);
      expect(find.text('Track'), findsOneWidget);
      expect(find.textContaining('Ketuk'), findsNothing);

      await tester.drag(
        find.byKey(const ValueKey<String>('terrain-3d')),
        const Offset(120, 0),
      );
      await tester.pump();

      await tester.drag(
        find.byKey(const ValueKey<String>('swipe-slider')),
        const Offset(360, 0),
      );
      await tester.pump(const Duration(milliseconds: 420));
      expect(sliderDone, isTrue);

      await tester.tap(find.text('Track'));
      await tester.pump();
      expect(dockTapped, 2);

      paceNotifier.dispose();
    });
  });

  group('Wave 1 Coloured Plus Rim', () {
    testWidgets(
        'HiqeoUserAvatar shows 2dp rim ONLY for Student & Annual Plus, NEVER Starter or Free',
        (tester) async {
      Future<void> pumpForPlan(String? planId, {bool isPlus = true}) async {
        final payload =
            isPlus && planId != null ? plusPayload(planId: planId) : null;
        final ctrl = await buildPlusController(
          token: payload != null ? 'tok' : null,
          payload: payload,
        );
        await tester.pumpWidget(
          PlusScope(
            controller: ctrl,
            child: MaterialApp(
              theme: hiqeoLightTheme,
              home: const Scaffold(
                body: Center(
                  child: HiqeoUserAvatar(
                    userId: 'u-1',
                    displayName: 'Raka',
                    resolveFromCurrentUser: true,
                    size: 56,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
      }

      await pumpForPlan('student_annual', isPlus: true);
      expect(
        find.byKey(const ValueKey<String>('hiqeo-avatar-plus-rim')),
        findsOneWidget,
      );

      await pumpForPlan('annual', isPlus: true);
      expect(
        find.byKey(const ValueKey<String>('hiqeo-avatar-plus-rim')),
        findsOneWidget,
      );

      await pumpForPlan('starter', isPlus: true);
      expect(
        find.byKey(const ValueKey<String>('hiqeo-avatar-plus-rim')),
        findsNothing,
      );

      await pumpForPlan(null, isPlus: false);
      expect(
        find.byKey(const ValueKey<String>('hiqeo-avatar-plus-rim')),
        findsNothing,
      );
    });
  });

  group('Wave 1 Piko AccountSetupPage & birth_date', () {
    testWidgets(
        'AccountSetupPage validates invalid username with space, enters shy mode on DOB, saves birth_date and shows on AccountPage',
        (tester) async {
      final auth = FakeAuthService(
        currentUser: const AuthUser(
          id: 'u-piko',
          email: 'nina@example.com',
          displayName: 'Nina',
          provider: AuthProviderKind.google,
        ),
      );
      final repo = FakeProfileRepository();
      final cache = InMemoryOfflineAccountCache();
      final ctrl = AccountController(
        authService: auth,
        profileRepository: repo,
        keyDirectory: FakeKeyDirectory(),
        identity: FakeIdentity(_testKey),
        cache: cache,
        clock: FakeClock(DateTime.utc(2026, 11, 28)),
      );
      ctrl.initialize();
      await tester.pump();

      var completed = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: hiqeoLightTheme,
          home: AccountSetupPage(
            controller: ctrl,
            onCompleted: () => completed = true,
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const ValueKey<String>('piko-username-input')),
          findsOneWidget);
      expect(find.byKey(const ValueKey<String>('piko-fullname-input')),
          findsOneWidget);
      expect(find.byKey(const ValueKey<String>('piko-birthdate-field')),
          findsOneWidget);
      expect(find.text('Mulai jelajah'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey<String>('piko-username-input')),
        'raka spasi',
      );
      await tester.pump();
      expect(
        find.text('Username tidak boleh mengandung spasi.'),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const ValueKey<String>('piko-username-input')),
        'nina_trail',
      );
      await tester.pump(const Duration(milliseconds: 420));
      await tester.enterText(
        find.byKey(const ValueKey<String>('piko-fullname-input')),
        'Nina Lestari',
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('piko-birthdate-field')),
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        find.byKey(const ValueKey<String>('piko-birthdate-picker')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey<String>('piko-birthdate-done')));
      await tester.pump(const Duration(milliseconds: 250));

      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('piko-submit-button')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('piko-submit-button')),
      );
      await tester.pump(const Duration(milliseconds: 1000));

      expect(completed, isTrue);
      expect(repo.current?.username, 'nina_trail');
      expect(repo.current?.fullName, 'Nina Lestari');
      expect(repo.current?.birthDate, isNotNull);
      expect(repo.updateBirthDateCalls, hasLength(1));
      final cachedProfile = await cache.readProfile('u-piko');
      expect(cachedProfile?.birthDate, repo.current?.birthDate);

      await tester.pumpWidget(
        MaterialApp(
          theme: hiqeoLightTheme,
          home: AccountPage(controller: ctrl),
        ),
      );
      await tester.pump();

      expect(
        find.byKey(const ValueKey<String>('account-birth-date-card')),
        findsOneWidget,
      );
      expect(find.text('14 Mei 2001'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      ctrl.dispose();
      await auth.close();
    });
  });
}
