import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/core/platform/phone_dialer.dart';
import 'package:nama_app/core/ui/prism/hiqeo_prism_theme.dart';
import 'package:nama_app/core/ui/prism/swipe_to_start_slider.dart';
import 'package:nama_app/core/utils/clock.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/design/theme_mode_controller.dart';
import 'package:nama_app/features/safety/application/sos_action_service.dart';
import 'package:nama_app/features/safety/application/sos_location.dart';
import 'package:nama_app/features/safety/application/sos_offline_queue_service.dart';
import 'package:nama_app/features/safety/domain/safety_repository.dart';
import 'package:nama_app/features/safety/domain/sos_category.dart';
import 'package:nama_app/features/safety/presentation/sos_page.dart';
import 'package:nama_app/features/social/presentation/social_leaderboard_tab.dart';
import 'package:nama_app/features/strava/presentation/strava_import_sheet.dart';
import 'package:nama_app/infrastructure/database/repositories/drift_tracking_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubLocation implements SosLocationProvider {
  @override
  Future<SosFix?> locate() async =>
      const SosFix(lat: -7.454, lon: 110.440, accuracyM: 7, altitudeM: 3100);
}

class _StubDialer implements PhoneDialer {
  @override
  Future<bool> dial(String number) async => true;
}

class _StubRunner implements SosActionRunner {
  @override
  Future<SosDispatchOutcome> activate({
    required String sosUuid,
    required SosFix? fix,
    required SosCategory category,
    required DateTime triggeredAtUtc,
    SafetyRepository? safetyRepository,
  }) async =>
      const SosDispatchOutcome();

  @override
  Future<void> deactivate({String? remoteSosId}) async {}
}

double _contrastRatio(Color a, Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  final light = l1 > l2 ? l1 : l2;
  final dark = l1 > l2 ? l2 : l1;
  return (light + 0.05) / (dark + 0.05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    DriftTrackingRepository.historyRevision.value = 0;
  });

  group('Tema Obsidian Default, Kesamaan Gradien Alpine Frost & Kontras WCAG AA',
      () {
    test('default instalasi baru adalah tema Obsidian (ThemeMode.dark)',
        () async {
      final controller = ThemeModeController(
        store: const SharedPreferencesThemeModeStore(),
      );
      expect(controller.mode, ThemeMode.dark);
      await controller.load();
      expect(controller.mode, ThemeMode.dark);
    });

    test(
        'seluruh palet HiqeoMeshPaletteId identik antara Obsidian & Alpine Frost dengan kontras AA+',
        () {
      for (final id in HiqeoMeshPaletteId.values) {
        final darkSpec = HiqeoMeshPaletteSpec.resolveId(id, Brightness.dark);
        final lightSpec = HiqeoMeshPaletteSpec.resolveId(id, Brightness.light);

        expect(darkSpec.colors, lightSpec.colors, reason: id.name);
        expect(darkSpec.glowColor, lightSpec.glowColor, reason: id.name);
        expect(
          darkSpec.secondaryGlowColor,
          lightSpec.secondaryGlowColor,
          reason: id.name,
        );
        expect(darkSpec.foregroundColor, lightSpec.foregroundColor, reason: id.name);
        expect(darkSpec.isBrightSurface, isTrue, reason: id.name);

        for (final stop in lightSpec.colors) {
          final lifted = HiqeoMeshPaletteSpec.ensureBrightGradientStopContrast(
            stop,
          );
          final ratio = _contrastRatio(
            lifted,
            HiqeoMeshPaletteSpec.gradientPrimaryInk,
          );
          expect(
            ratio,
            greaterThanOrEqualTo(4.5),
            reason: 'Kontras AA gagal pada ${id.name} stop $stop -> $lifted',
          );
        }
      }
    });
  });

  group('UI Responsif Viewport Sempit (320dp & 360dp) @ 1.3x-1.5x TextScale',
      () {
    Future<void> pumpAt(
      WidgetTester tester, {
      required Size size,
      required double scale,
      required Widget child,
      required ThemeData theme,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(scale),
            ),
            child: child,
          ),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump();
      expect(
        tester.takeException(),
        isNull,
        reason: 'Overflow/Exception di ${size.width}x${size.height} @ ${scale}x',
      );
    }

    testWidgets(
        'SwipeToStartSlider, SosPage, SocialLeaderboardTab & StravaImportSheet bebas overflow di 320dp & 360dp',
        (tester) async {
      for (final cfg in <(Size, double, ThemeData)>[
        (const Size(320, 640), 1.5, hiqeoDarkTheme),
        (const Size(360, 780), 1.3, hiqeoLightTheme),
      ]) {
        final size = cfg.$1;
        final scale = cfg.$2;
        final theme = cfg.$3;

        // 1. Slider mulai & Slider SOS
        await pumpAt(
          tester,
          size: size,
          scale: scale,
          theme: theme,
          child: Scaffold(
            body: Column(
              children: <Widget>[
                SwipeToStartSlider(
                  label: 'Geser untuk mulai mendaki sekarang',
                  onCompleted: () {},
                ),
                const SizedBox(height: 12),
                SwipeToStartSlider(
                  label: 'Geser untuk kirim SOS',
                  thumbChild: const Text('SOS'),
                  onCompleted: () {},
                ),
              ],
            ),
          ),
        );

        // 2. SosPage
        final queue = SosOfflineQueueService.forTesting();
        await pumpAt(
          tester,
          size: size,
          scale: scale,
          theme: theme,
          child: SosPage(
            locationProvider: _StubLocation(),
            dialer: _StubDialer(),
            actionRunner: _StubRunner(),
            offlineQueue: queue,
            clock: FakeClock(DateTime.utc(2026, 12, 6, 10)),
            isHikeSessionActiveOverride: false,
          ),
        );
        await queue.disposeListener();

        // 3. Leaderboard Tab — pastikan HANYA Rank #1 (index 0) yang pakai card gradien
        await pumpAt(
          tester,
          size: size,
          scale: scale,
          theme: theme,
          child: Scaffold(
            body: SocialLeaderboardTab(
              key: ValueKey<String>('lb-${size.width.toInt()}-$scale'),
              isOnlineChecker: () async => true,
              pendingHikingCountOverride: () async => 2,
              fetchRankingsOverride: (_, __) async => const <LeaderboardRowEntry>[
                LeaderboardRowEntry(
                  rank: 1,
                  userId: 'u-1',
                  username: 'juara_gunung_panjang',
                  displayName: 'Pendaki Juara Nusantara',
                  mountainsCount: 18,
                  distanceM: 215400,
                  maxElevationM: 3676,
                ),
                LeaderboardRowEntry(
                  rank: 1,
                  userId: 'u-tie',
                  username: 'duplikat_rank_lain',
                  displayName: 'Baris Kedua Tidak Boleh Crown',
                  mountainsCount: 14,
                  distanceM: 120000,
                  maxElevationM: 3142,
                ),
                LeaderboardRowEntry(
                  rank: 3,
                  userId: 'u-3',
                  username: 'pendaki_tiga',
                  displayName: 'Pendaki Ketiga',
                  mountainsCount: 9,
                  distanceM: 75000,
                  maxElevationM: 2800,
                ),
              ],
            ),
          ),
        );
        final listFinder = find.byType(ListView);
        if (listFinder.evaluate().isNotEmpty) {
          await tester.drag(listFinder.first, const Offset(0, -180));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(
            const ValueKey<String>('leaderboard-rank-1-card'),
            skipOffstage: false,
          ),
          findsOneWidget,
        );

        // 4. StravaImportSheet (uji tombol & banner kuota pada viewport sempit)
        await pumpAt(
          tester,
          size: size,
          scale: scale,
          theme: theme,
          child: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  key: const ValueKey('open-strava-sheet-test'),
                  onPressed: () => showStravaImportSheet(ctx),
                  child: const Text('Buka'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const ValueKey('open-strava-sheet-test')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        expect(tester.takeException(), isNull);
        Navigator.of(tester.element(find.byType(Scaffold))).pop();
        await tester.pump();
      }
    });
  });
}
