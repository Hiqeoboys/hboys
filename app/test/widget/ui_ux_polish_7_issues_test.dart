import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/achievements/application/achievement_controller.dart';
import 'package:nama_app/features/achievements/presentation/achievements_page.dart';
import 'package:nama_app/features/history/presentation/history_page.dart';
import 'package:nama_app/features/plus/presentation/advanced_analytics_page.dart';
import 'package:nama_app/features/tracking/domain/track_point.dart';
import 'package:nama_app/features/tracking/domain/tracking_session.dart';

import '../support/plus_fixtures.dart';

List<TrackPoint> _buildRoutePoints({
  required DateTime startUtc,
  int count = 48,
  double stepDeg = 0.00055,
  int stepSec = 45,
}) {
  return <TrackPoint>[
    for (var i = 0; i < count; i++)
      TrackPoint(
        lat: -6.770 + i * stepDeg,
        lon: 106.980 + i * stepDeg * 0.6,
        accuracyM: 6.0,
        altitudeM: 1450.0 + i * 16.0 + (i % 6) * 4.0,
        timestampUtc: startUtc.add(Duration(seconds: i * stepSec)),
      ),
  ];
}

TrackingSession _makeHikeSession({
  required String id,
  required DateTime startUtc,
  required List<TrackPoint> points,
  int movingSeconds = 2160,
  double distanceM = 3400,
  double elevationGainM = 760,
  String mountainName = 'Gunung Uji',
  String trailName = 'Jalur Selatan',
}) {
  return TrackingSession(
    id: id,
    startedAtUtc: startUtc,
    endedAtUtc: points.last.timestampUtc,
    mountainName: mountainName,
    trailName: trailName,
    distanceM: distanceM,
    movingSeconds: movingSeconds,
    elevationGainM: elevationGainM,
    elevationLossM: 220,
    maxElevationM: 2240,
    status: TrackingSessionStatus.completed,
    reachedSummit: true,
  );
}

void _setPhoneViewport(WidgetTester tester, {Size size = const Size(360, 800)}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _settleFrames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 600));
}

void main() {
  testWidgets(
    'Detail Riwayat: ref.mp4 scrubber, isolasi segmen, & Split Pace GAP bebas overflow di 360px (Dark & Light)',
    (tester) async {
      final start = DateTime.utc(2026, 12, 10, 1);
      final pts = _buildRoutePoints(startUtc: start);
      final session = _makeHikeSession(
        id: 'hike-detail-1',
        startUtc: start,
        points: pts,
      );
      final repo = FakeTrackingRepository(
        sessions: <TrackingSession>[session],
        pointsBySession: <String, List<TrackPoint>>{session.id: pts},
      );

      for (final theme in <ThemeData>[hiqeoDarkTheme, hiqeoLightTheme]) {
        _setPhoneViewport(tester);
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey<Brightness>(theme.brightness),
            theme: theme,
            home: HistoryDetailPage(session: session, repository: repo),
          ),
        );
        await _settleFrames(tester);

        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey<String>('history-detail-elevation-scrubber')),
          findsOneWidget,
        );
        expect(find.text('ELEVASI'), findsOneWidget);
        expect(find.text('GRADIEN'), findsOneWidget);
        expect(find.text('PACE'), findsOneWidget);
        expect(find.text('JARAK'), findsOneWidget);

        // Tap segmen pertama untuk mengisolasi, lalu tap lagi untuk lepas (ref.mp4)
        final seg0 = find.byKey(const ValueKey<String>('history-segment-pill-0'));
        await tester.ensureVisible(seg0);
        await _settleFrames(tester);
        await tester.tap(seg0);
        await _settleFrames(tester);
        expect(tester.takeException(), isNull);
        await tester.tap(seg0);
        await _settleFrames(tester);

        // Scrubbing pada grafik elevasi memunculkan tombol Reset tanpa galat
        final scrubber = find.byKey(
          const ValueKey<String>('history-detail-elevation-scrubber'),
        );
        await tester.ensureVisible(scrubber);
        await _settleFrames(tester);
        await tester.tapAt(tester.getCenter(scrubber));
        await _settleFrames(tester);
        final resetBtn = find.byKey(
          const ValueKey<String>('history-detail-replay-reset'),
        );
        expect(resetBtn, findsOneWidget);
        await tester.ensureVisible(resetBtn);
        await _settleFrames(tester);
        await tester.tap(resetBtn);
        await _settleFrames(tester);

        // Split Pace & GAP + Energi & Hidrasi terbaca utuh tanpa overflow/clipping
        final splitCard = find.byKey(const ValueKey<String>('history-km-split-card'));
        await tester.scrollUntilVisible(
          splitCard,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await _settleFrames(tester);
        expect(splitCard, findsOneWidget);
        final recoveryCard = find.byKey(
          const ValueKey<String>('history-recovery-card'),
        );
        await tester.scrollUntilVisible(
          recoveryCard,
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await _settleFrames(tester);
        expect(recoveryCard, findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'Analitik Lanjutan: filter ganda berhierarki, tanpa disclaimer kecepatan/ikon info/tombol catatan, ketuk modul buka sheet, Bandingkan Segmen 2 sesi di 360px (Dark & Light)',
    (tester) async {
      final start1 = DateTime.utc(2026, 12, 15, 1);
      final pts1 = _buildRoutePoints(startUtc: start1, stepSec: 40);
      final s1 = _makeHikeSession(
        id: 'hike-a',
        startUtc: start1,
        points: pts1,
        movingSeconds: 1920,
      );

      final start2 = DateTime.utc(2026, 12, 8, 1);
      final pts2 = _buildRoutePoints(startUtc: start2, stepSec: 50);
      final s2 = _makeHikeSession(
        id: 'hike-b',
        startUtc: start2,
        points: pts2,
        movingSeconds: 2400,
      );

      final repo = FakeTrackingRepository(
        sessions: <TrackingSession>[s1, s2],
        pointsBySession: <String, List<TrackPoint>>{
          s1.id: pts1,
          s2.id: pts2,
        },
      );

      for (final theme in <ThemeData>[hiqeoDarkTheme, hiqeoLightTheme]) {
        _setPhoneViewport(tester);
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: AdvancedAnalyticsPage(
              repository: repo,
              nowLocal: DateTime(2026, 12, 18, 9),
            ),
          ),
        );
        await _settleFrames(tester);

        expect(tester.takeException(), isNull);

        // Filter ganda tersedia dan interaktif
        expect(find.byKey(const ValueKey('analytics-range-tabs')), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('analytics-activity-filter')),
          findsOneWidget,
        );

        // 3 elemen mengganggu benar-benar hilang
        expect(
          find.textContaining('Tidak ada peringkat kecepatan'),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('analytics-note-chip-acwr')),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('analytics-acwr-card')),
            matching: find.byIcon(LucideIcons.info),
          ),
          findsNothing,
        );

        // Ketuk kartu ACWR langsung membuka bottom sheet catatan modul
        final acwrCard = find.byKey(const ValueKey<String>('analytics-acwr-card'));
        await tester.ensureVisible(acwrCard);
        await _settleFrames(tester);
        await tester.tap(acwrCard);
        await _settleFrames(tester);
        expect(
          find.byKey(const ValueKey<String>('analytics-module-note-sheet')),
          findsOneWidget,
        );
        await tester.tap(find.text('Mengerti'));
        await _settleFrames(tester);

        // Buka Bandingkan segmen jalur & tukar Sesi A <-> Sesi B tanpa overflow
        final compareBtn = find.byKey(
          const ValueKey<String>('analytics-segment-compare-btn'),
        );
        await tester.scrollUntilVisible(compareBtn, 300);
        await _settleFrames(tester);
        await tester.tap(compareBtn);
        await _settleFrames(tester);

        expect(
          find.byKey(const ValueKey<String>('segment-comparison-sheet')),
          findsOneWidget,
        );
        expect(find.text('SESI A'), findsOneWidget);
        expect(find.text('SESI B'), findsOneWidget);
        expect(find.text('WAKTU'), findsOneWidget);
        expect(find.text('PACE / GAP'), findsOneWidget);
        expect(find.text('ELEVASI'), findsOneWidget);
        expect(find.text('DELTA'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('segment-compare-swap-btn')),
        );
        await _settleFrames(tester);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('Tutup'));
        await _settleFrames(tester);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'Pencapaian & Streak: filter ganda underline tabs + status segmented toggle bebas overflow di 360px (Dark & Light)',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final start = DateTime.utc(2026, 12, 15, 1);
      final pts = _buildRoutePoints(startUtc: start);
      final s1 = _makeHikeSession(id: 'ach-1', startUtc: start, points: pts);
      final repo = FakeTrackingRepository(
        sessions: <TrackingSession>[s1],
        pointsBySession: <String, List<TrackPoint>>{s1.id: pts},
      );

      for (final theme in <ThemeData>[hiqeoDarkTheme, hiqeoLightTheme]) {
        _setPhoneViewport(tester);
        final controller = AchievementController(
          repository: repo,
          nowProvider: () => DateTime(2026, 12, 18, 9),
        );
        await tester.runAsync(() => controller.recompute(syncIfOnline: false));

        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: AchievementsPage(controller: controller),
          ),
        );
        await _settleFrames(tester);

        final koleksi = find.text('Koleksi Lencana');
        await tester.scrollUntilVisible(
          koleksi,
          280,
          scrollable: find.byType(Scrollable).first,
        );
        await _settleFrames(tester);

        final statusUnlocked = find.byKey(
          const ValueKey<String>('badge-status-unlocked'),
        );
        await tester.ensureVisible(statusUnlocked);
        await _settleFrames(tester);
        await tester.tap(statusUnlocked);
        await _settleFrames(tester);

        final statusAll = find.byKey(const ValueKey<String>('badge-status-all'));
        await tester.tap(statusAll);
        await _settleFrames(tester);

        final pillarAll = find.byKey(const ValueKey<String>('badge-pillar-all'));
        expect(pillarAll, findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );
}
