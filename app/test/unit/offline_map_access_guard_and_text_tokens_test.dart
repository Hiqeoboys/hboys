import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/design/tokens.dart';
import 'package:nama_app/features/analytics/domain/sport_science_analytics.dart';
import 'package:nama_app/features/analytics/presentation/widgets/sport_science_charts.dart';
import 'package:nama_app/features/map/application/offline_map_access_guard.dart';
import 'package:nama_app/features/map/domain/mountain_pack.dart';
import 'package:nama_app/features/map/domain/mountain_pack_data.dart';
import 'package:nama_app/features/plus/application/plus_controller.dart';
import 'package:nama_app/features/plus/domain/plus_entitlement.dart';
import 'package:nama_app/features/plus/domain/plus_remote_config.dart';
import 'package:nama_app/features/plus/domain/plus_repositories.dart';
import 'package:nama_app/features/plus/infrastructure/local_plus_stores.dart';
import 'package:nama_app/features/plus/presentation/widgets/piko_plus_gateway_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubRemoteConfigRepo implements PlusRemoteConfigRepository {
  @override
  Future<PlusRemoteConfig> fetch({required DateTime fetchedAtUtc}) async =>
      throw const PlusConfigUnavailable('offline');
}

class _StubBilling implements PlusBillingRepository {
  @override
  Future<PlusBillingResult> purchase(String planId) async =>
      const PlusBillingResult.unavailable('stub');

  @override
  Future<PlusBillingResult> restore() async =>
      const PlusBillingResult.nothingToRestore();
}

class _StubVerifier implements EntitlementVerifier {
  _StubVerifier(this.payload);

  final EntitlementPayload payload;

  @override
  Future<EntitlementPayload?> verify(String token) async => payload;
}

double _relativeLuminance(Color c) {
  double linear(double channel) => channel <= 0.03928
      ? channel / 12.92
      : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b);
}

double _contrastRatio(Color a, Color b) {
  final la = _relativeLuminance(a);
  final lb = _relativeLuminance(b);
  final lighter = math.max(la, lb);
  final darker = math.min(la, lb);
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('OfflineMapAccessGuard & PlusController cross-account gating', () {
    late SharedPreferences prefs;
    late OfflineMapAccessGuard guard;

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      prefs = await SharedPreferences.getInstance();
      guard = OfflineMapAccessGuard(prefs: prefs);
    });

    test('Plus -> Anonim -> Free -> Plus menghormati aturan 1 slot first-tapped tanpa hapus file', () async {
      const downloaded = <String>{'merbabu_selo', 'gede_putri'};

      // 1. Akun Plus boleh membuka semua peta terunduh tanpa batas slot.
      const plusId = OfflineMapIdentity(
        userId: 'plus-1',
        isSignedIn: true,
        isPlus: true,
      );
      final plusOpen1 = await guard.evaluateOpen(
        routeId: 'merbabu_selo',
        routeName: 'Gunung Merbabu · Via Selo',
        identity: plusId,
        downloadedIdsOverride: downloaded,
      );
      final plusOpen2 = await guard.evaluateOpen(
        routeId: 'gede_putri',
        routeName: 'Gunung Gede · Via Putri',
        identity: plusId,
        downloadedIdsOverride: downloaded,
      );
      expect(plusOpen1.allowed, isTrue);
      expect(plusOpen2.allowed, isTrue);

      // 2. Logout ke Anonim -> reset slot, file tetap ada di disk.
      await guard.resetForAccountChange(
        nextUserId: null,
        previousUserId: 'plus-1',
      );
      const guestId = OfflineMapIdentity(
        userId: null,
        isSignedIn: false,
        isPlus: false,
      );
      expect(
        guard.isRouteLockedSync(
          routeId: 'merbabu_selo',
          isDownloaded: true,
          identity: guestId,
        ),
        isFalse,
      );
      expect(
        guard.isRouteLockedSync(
          routeId: 'gede_putri',
          isDownloaded: true,
          identity: guestId,
        ),
        isFalse,
      );

      // Ketukan pertama di mode Anonim mengunci slot ke merbabu_selo dan membukanya.
      final guestFirst = await guard.evaluateOpen(
        routeId: 'merbabu_selo',
        routeName: 'Gunung Merbabu · Via Selo',
        identity: guestId,
        downloadedIdsOverride: downloaded,
      );
      expect(guestFirst.allowed, isTrue);
      expect(guestFirst.claimedSlotNow, isTrue);
      expect(guestFirst.unlockedRouteId, 'merbabu_selo');

      // Ketukan ulang pada merbabu_selo tetap terbuka.
      final guestRepeat = await guard.evaluateOpen(
        routeId: 'merbabu_selo',
        routeName: 'Gunung Merbabu · Via Selo',
        identity: guestId,
        downloadedIdsOverride: downloaded,
      );
      expect(guestRepeat.allowed, isTrue);

      // Ketukan pada gede_putri WAJIB diblokir dan status UI terkunci.
      expect(
        guard.isRouteLockedSync(
          routeId: 'gede_putri',
          isDownloaded: true,
          identity: guestId,
        ),
        isTrue,
      );
      final guestBlocked = await guard.evaluateOpen(
        routeId: 'gede_putri',
        routeName: 'Gunung Gede · Via Putri',
        identity: guestId,
        downloadedIdsOverride: downloaded,
      );
      expect(guestBlocked.allowed, isFalse);
      expect(guestBlocked.isSignedIn, isFalse);
      expect(guestBlocked.unlockedRouteId, 'merbabu_selo');
      expect(guestBlocked.unlockedRouteName, 'Gunung Merbabu · Via Selo');

      // Unduhan baru jalur lain saat slot aktif juga wajib diblokir.
      final guestDownloadBlocked = await guard.evaluateDownload(
        routeId: 'ciremai_apuy',
        routeName: 'Gunung Ciremai · Via Apuy',
        identity: guestId,
        occupiedIdsOverride: downloaded,
      );
      expect(guestDownloadBlocked.allowed, isFalse);

      // Cek status daftar gunung: Merbabu terbuka, Gede terkunci.
      final defaultPacks = MountainPackData.createDefaultPacks(
        downloadedIds: downloaded,
      );
      final merbabuPack = defaultPacks
          .firstWhere((p) => p.id == 'merbabu')
          .copyWith(status: MountainDownloadStatus.downloaded);
      final gedePack = defaultPacks
          .firstWhere((p) => p.id == 'gede')
          .copyWith(status: MountainDownloadStatus.downloaded);
      expect(
        guard.isMountainLockedSync(pack: merbabuPack, identity: guestId),
        isFalse,
      );
      expect(
        guard.isMountainLockedSync(pack: gedePack, identity: guestId),
        isTrue,
      );

      // 3. Login akun Free -> slot terisolasi per identitas & direset saat pindah.
      await guard.resetForAccountChange(
        nextUserId: 'free-1',
        previousUserId: null,
      );
      const freeId = OfflineMapIdentity(
        userId: 'free-1',
        isSignedIn: true,
        isPlus: false,
      );
      final freeFirst = await guard.evaluateOpen(
        routeId: 'gede_putri',
        routeName: 'Gunung Gede · Via Putri',
        identity: freeId,
        downloadedIdsOverride: downloaded,
      );
      expect(freeFirst.allowed, isTrue);

      final freeSecondBlocked = await guard.evaluateOpen(
        routeId: 'merbabu_selo',
        routeName: 'Gunung Merbabu · Via Selo',
        identity: freeId,
        downloadedIdsOverride: downloaded,
      );
      expect(freeSecondBlocked.allowed, isFalse);
      expect(freeSecondBlocked.isSignedIn, isTrue);
      expect(freeSecondBlocked.unlockedRouteId, 'gede_putri');
      expect(freeSecondBlocked.unlockedRouteName, 'Gunung Gede · Via Putri');

      // 4. Login kembali ke akun Plus -> semua peta langsung terbuka lagi.
      expect(
        guard.isMountainLockedSync(pack: merbabuPack, identity: plusId),
        isFalse,
      );
      expect(
        guard.isMountainLockedSync(pack: gedePack, identity: plusId),
        isFalse,
      );
      final plusAgain = await guard.evaluateOpen(
        routeId: 'merbabu_selo',
        routeName: 'Gunung Merbabu · Via Selo',
        identity: plusId,
        downloadedIdsOverride: downloaded,
      );
      expect(plusAgain.allowed, isTrue);
    });

    test('PlusController.clearAccountPlus membersihkan accountGrant DAN token lokal', () async {
      final tokenStore = InMemoryEntitlementLocalStore(token: 'signed-tok');
      final accountStore = InMemoryAccountPlusCacheStore();
      final payload = EntitlementPayload(
        version: EntitlementPayload.currentVersion,
        subject: 'plus-1',
        planId: 'annual',
        issuedAtUtc: DateTime.utc(2026, 1, 1),
        expiresAtUtc: DateTime.utc(2027, 1, 1),
      );
      final controller = PlusController(
        configRepository: _StubRemoteConfigRepo(),
        configStore: InMemoryPlusConfigStore(),
        entitlementStore: tokenStore,
        verifier: _StubVerifier(payload),
        billing: _StubBilling(),
        accountPlusStore: accountStore,
      );

      await controller.loadCached();
      await controller.syncAccountPlus(
        userId: 'plus-1',
        isPlus: true,
        planId: 'annual',
        expiresAtUtc: DateTime.utc(2027, 1, 1),
      );
      expect(controller.hasPlus, isTrue);

      // Logout wajib menghapus BOTH accountGrant & local token.
      await controller.clearAccountPlus();
      expect(controller.hasPlus, isFalse);
      expect(tokenStore.token, isNull);
      expect(accountStore.grant, isNull);
    });

    testWidgets('Gating sheet Free menampilkan Piko Plus Gateway; Anonim menampilkan arahan login (bukan paywall Plus)', (tester) async {
      // Free user
      await tester.pumpWidget(
        MaterialApp(
          theme: hiqeoDarkTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showOfflineMapAccessGateway(
                  context,
                  decision: const OfflineMapAccessDecision(
                    allowed: false,
                    identity: OfflineMapIdentity(
                      userId: 'free-1',
                      isSignedIn: true,
                      isPlus: false,
                    ),
                    targetRouteId: 'gede_putri',
                    targetRouteName: 'Gunung Gede · Via Putri',
                    unlockedRouteId: 'merbabu_selo',
                    unlockedRouteName: 'Gunung Merbabu · Via Selo',
                  ),
                ),
                child: const Text('Trigger Free'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Trigger Free'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.textContaining('Gunung Merbabu · Via Selo'), findsWidgets);
      expect(find.text('Buka Hiqeo Plus'), findsOneWidget);
      expect(find.text('Nanti saja'), findsOneWidget);
      await tester.tap(find.text('Nanti saja'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // Anonymous user
      await tester.pumpWidget(
        MaterialApp(
          theme: hiqeoLightTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showOfflineMapAccessGateway(
                  context,
                  decision: const OfflineMapAccessDecision(
                    allowed: false,
                    identity: OfflineMapIdentity(
                      userId: null,
                      isSignedIn: false,
                      isPlus: false,
                    ),
                    targetRouteId: 'gede_putri',
                    targetRouteName: 'Gunung Gede · Via Putri',
                    unlockedRouteId: 'merbabu_selo',
                    unlockedRouteName: 'Gunung Merbabu · Via Selo',
                  ),
                ),
                child: const Text('Trigger Guest'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Trigger Guest'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Masuk / Daftar'), findsOneWidget);
      expect(find.text('Nanti saja'), findsOneWidget);
      expect(find.text('Buka Hiqeo Plus'), findsNothing);
      expect(find.text('Lihat Paket Hiqeo Plus'), findsNothing);
    });
  });

  group('HiqeoAnalyticsColors & Global Text Color Alignment', () {
    test('Seluruh token HiqeoAnalyticsColors memenuhi kontras WCAG AA (>= 4,5:1) di Dark & Light', () {
      final lightTokens = <String, Color>{
        'zoneClimb': HiqeoAnalyticsColors.light.zoneClimb,
        'zoneFlat': HiqeoAnalyticsColors.light.zoneFlat,
        'zoneDescent': HiqeoAnalyticsColors.light.zoneDescent,
        'zoneStop': HiqeoAnalyticsColors.light.zoneStop,
        'acwrRecovery': HiqeoAnalyticsColors.light.acwrRecovery,
        'acwrOptimal': HiqeoAnalyticsColors.light.acwrOptimal,
        'acwrElevated': HiqeoAnalyticsColors.light.acwrElevated,
        'acwrHighRisk': HiqeoAnalyticsColors.light.acwrHighRisk,
        'statPositive': HiqeoAnalyticsColors.light.statPositive,
        'statCaution': HiqeoAnalyticsColors.light.statCaution,
        'gapSeries': HiqeoAnalyticsColors.light.gapSeries,
        'seriesHiking': HiqeoAnalyticsColors.light.seriesHiking,
        'seriesJogging': HiqeoAnalyticsColors.light.seriesJogging,
        'weatherRain': HiqeoAnalyticsColors.light.weatherRain,
        'weatherSolar': HiqeoAnalyticsColors.light.weatherSolar,
        'weatherStorm': HiqeoAnalyticsColors.light.weatherStorm,
      };
      for (final entry in lightTokens.entries) {
        final ratioBg = _contrastRatio(entry.value, HiqeoColors.light.background);
        expect(
          ratioBg,
          greaterThanOrEqualTo(4.5),
          reason: 'Light ${entry.key} contrast vs Alpine Frost bg = $ratioBg',
        );
      }

      final darkTokens = <String, Color>{
        'zoneClimb': HiqeoAnalyticsColors.dark.zoneClimb,
        'zoneFlat': HiqeoAnalyticsColors.dark.zoneFlat,
        'zoneDescent': HiqeoAnalyticsColors.dark.zoneDescent,
        'zoneStop': HiqeoAnalyticsColors.dark.zoneStop,
        'acwrRecovery': HiqeoAnalyticsColors.dark.acwrRecovery,
        'acwrOptimal': HiqeoAnalyticsColors.dark.acwrOptimal,
        'acwrElevated': HiqeoAnalyticsColors.dark.acwrElevated,
        'acwrHighRisk': HiqeoAnalyticsColors.dark.acwrHighRisk,
        'statPositive': HiqeoAnalyticsColors.dark.statPositive,
        'statCaution': HiqeoAnalyticsColors.dark.statCaution,
        'gapSeries': HiqeoAnalyticsColors.dark.gapSeries,
        'seriesHiking': HiqeoAnalyticsColors.dark.seriesHiking,
        'seriesJogging': HiqeoAnalyticsColors.dark.seriesJogging,
        'weatherRain': HiqeoAnalyticsColors.dark.weatherRain,
        'weatherSolar': HiqeoAnalyticsColors.dark.weatherSolar,
        'weatherStorm': HiqeoAnalyticsColors.dark.weatherStorm,
      };
      for (final entry in darkTokens.entries) {
        final ratioSurface =
            _contrastRatio(entry.value, HiqeoColors.dark.surface);
        expect(
          ratioSurface,
          greaterThanOrEqualTo(4.5),
          reason: 'Dark ${entry.key} contrast vs Obsidian surface = $ratioSurface',
        );
      }
    });

    testWidgets('Label deskriptif "Medan datar · ringan" & "GAP rata-rata" netral, nilai statistik ikut token grafik', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: hiqeoLightTheme,
          home: Scaffold(
            body: ListView(
              children: const <Widget>[
                EccentricDownhillCard(
                  report: EccentricDownhillReport(
                    totalElevationLossM: 0,
                    avgDescentSpeedMPerHour: null,
                    kneeLoadLabel: 'Medan datar · ringan',
                    guidance: 'Beban eksentrik rendah.',
                    bars: <EccentricSessionBar>[],
                  ),
                ),
                KmPaceSplitCard(
                  splitReport: KmSplitReport(
                    splits: <KmSplitEntry>[
                      KmSplitEntry(
                        kmNumber: 1,
                        label: 'KM 1',
                        distanceM: 1000,
                        durationSeconds: 480,
                        paceSecondsPerKm: 480,
                        gapSecondsPerKm: 450,
                        elevationGainM: 40,
                        elevationLossM: 10,
                      ),
                    ],
                    averageGapSecondsPerKm: 450,
                    slowestGapKmNumber: 1,
                    pacingConsistencyNote: 'Stabil.',
                  ),
                ),
                AcwrLoadCard(
                  report: AcwrReport(
                    acuteLoad: 100,
                    chronicLoad: 100,
                    ratio: 1.0,
                    zone: AcwrZone.optimal,
                    zoneLabel: 'Optimal',
                    explanation: 'Beban seimbang.',
                    weeklyBuckets: <WeeklyLoadBucket>[
                      WeeklyLoadBucket(
                        label: 'M1',
                        loadScore: 100,
                        sessionCount: 1,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      final kneeText = tester.widget<Text>(find.text('Medan datar · ringan'));
      expect(kneeText.style?.color, HiqeoColors.light.textSecondary);

      final acwrRatioText = tester.widget<Text>(find.text('1,00'));
      expect(acwrRatioText.style?.color, HiqeoAnalyticsColors.light.acwrOptimal);

      final gapRich = tester.widget<Text>(
        find.byWidgetPredicate(
          (w) =>
              w is Text &&
              w.textSpan != null &&
              w.textSpan!.toPlainText().startsWith('GAP rata-rata '),
        ),
      );
      final spans = (gapRich.textSpan! as TextSpan).children!.cast<TextSpan>();
      expect(spans[0].style?.color, HiqeoColors.light.textSecondary);
      expect(spans[1].style?.color, HiqeoAnalyticsColors.light.gapSeries);
    });
  });
}
