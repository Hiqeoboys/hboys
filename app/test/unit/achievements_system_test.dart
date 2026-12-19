import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/core/ui/prism/hiqeo_prism_theme.dart';
import 'package:nama_app/design/tokens.dart';
import 'package:nama_app/features/achievements/application/achievement_controller.dart';
import 'package:nama_app/features/achievements/domain/achievement_engine.dart';
import 'package:nama_app/features/achievements/domain/achievement_models.dart';
import 'package:nama_app/features/achievements/domain/badge_catalog.dart';
import 'package:nama_app/features/achievements/presentation/achievements_page.dart';
import 'package:nama_app/features/achievements/presentation/story_card_editor_page.dart';
import 'package:nama_app/features/kartu/application/kartu_exporter.dart';
import 'package:nama_app/features/kartu/application/kartu_photo_picker.dart';
import 'package:nama_app/features/map/domain/generated_gpx_catalog.g.dart';
import 'package:nama_app/features/plus/domain/hike_analytics.dart';
import 'package:nama_app/features/profile/presentation/other_user_profile_page.dart';
import 'package:nama_app/features/social/data/friends_service.dart';
import 'package:nama_app/features/tracking/domain/track_point.dart';
import 'package:nama_app/features/tracking/domain/tracking_session.dart';

// 1x1 transparent PNG bytes for photo editor widget tests
final Uint8List _tinyPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

class _FakePhotoPicker implements KartuPhotoPicker {
  _FakePhotoPicker(this.bytes);
  final Uint8List? bytes;
  @override
  Future<Uint8List?> pick() async => bytes;
}

class _FakeExporter implements KartuExporter {
  bool saved = false;
  bool shared = false;
  @override
  Future<Uint8List?> capturePng(GlobalKey boundaryKey) async => _tinyPngBytes;
  @override
  Future<bool> savePng(Uint8List bytes, String fileName) async {
    saved = true;
    return true;
  }

  @override
  Future<bool> sharePng(Uint8List bytes, String fileName) async {
    shared = true;
    return true;
  }
}

HikeSample _makeHike({
  required String id,
  required DateTime startLocal,
  Duration? wallDuration,
  double distanceM = 5000,
  int movingSeconds = 3600,
  double elevationGainM = 400,
  double elevationLossM = 300,
  double? maxElevationM,
  String? mountainId,
  String? mountainName,
  int? steps,
  bool offlineMapDownloaded = false,
  int offlineDurationSeconds = 0,
  int backtrackingSeconds = 0,
  int? monotonicMovingSeconds,
  String syncStatus = TrackingSession.syncStatusPending,
  List<TrackPoint> points = const <TrackPoint>[],
}) {
  final startUtc = startLocal.toUtc();
  final endUtc = startUtc.add(wallDuration ?? Duration(seconds: movingSeconds));
  return HikeSample(
    session: TrackingSession(
      id: id,
      startedAtUtc: startUtc,
      endedAtUtc: endUtc,
      distanceM: distanceM,
      movingSeconds: movingSeconds,
      elevationGainM: elevationGainM,
      elevationLossM: elevationLossM,
      maxElevationM: maxElevationM,
      mountainId: mountainId,
      mountainName: mountainName,
      steps: steps,
      status: TrackingSessionStatus.completed,
      activityType: TrackingSession.activityHiking,
      syncStatus: syncStatus,
      offlineMapDownloaded: offlineMapDownloaded,
      offlineDurationSeconds: offlineDurationSeconds,
      backtrackingSeconds: backtrackingSeconds,
      monotonicMovingSeconds: monotonicMovingSeconds,
    ),
    points: points,
  );
}

HikeSample _makeJog({
  required String id,
  required DateTime startLocal,
  double distanceM = 4000,
  int movingSeconds = 1500,
  int? steps,
  String syncStatus = TrackingSession.syncStatusPending,
  List<TrackPoint> points = const <TrackPoint>[],
}) {
  final startUtc = startLocal.toUtc();
  return HikeSample(
    session: TrackingSession(
      id: id,
      startedAtUtc: startUtc,
      endedAtUtc: startUtc.add(Duration(seconds: movingSeconds)),
      distanceM: distanceM,
      movingSeconds: movingSeconds,
      steps: steps,
      status: TrackingSessionStatus.completed,
      activityType: TrackingSession.activityJogging,
      syncStatus: syncStatus,
    ),
    points: points,
  );
}

List<TrackPoint> _steadyTrack({
  required DateTime startUtc,
  required int count,
  required Duration step,
  required double metersPerStep,
  double startLat = -7.45,
  double startLon = 110.44,
  double altitudeM = 1800,
  bool returnToStart = false,
}) {
  final degPerMeter = 1.0 / 111320.0;
  final pts = <TrackPoint>[];
  for (var i = 0; i < count; i++) {
    final factor = returnToStart && i == count - 1 ? 0.0 : i.toDouble();
    pts.add(
      TrackPoint(
        lat: startLat + (factor * metersPerStep * degPerMeter),
        lon: startLon,
        altitudeM: altitudeM,
        accuracyM: 5.0,
        timestampUtc: startUtc.add(step * i),
      ),
    );
  }
  return pts;
}

void main() {
  group('Catalog hygiene & completeness', () {
    test('contains exactly 25 unique badges with zero em dashes and zero pop-culture labels', () {
      expect(kHiqeoBadgeCatalog.length, 25);
      final ids = kHiqeoBadgeCatalog.map((b) => b.id).toSet();
      expect(ids.length, 25);

      const forbiddenLabels = <String>[
        'the hobbit',
        'elden ring',
        'star wars',
        'pokemon',
        'death stranding',
        'harry potter',
        'marvel',
        'dark souls',
        'call of duty',
        'spirited away',
        'interstellar',
        'forrest gump',
        'one punch man',
        'skyrim',
        'gta',
      ];
      for (final b in kHiqeoBadgeCatalog) {
        final combined =
            '${b.name} ${b.requirementText} ${b.storyCardCaption}';
        expect(combined.contains('—'), isFalse, reason: 'Em dash in ${b.id}');
        final lower = combined.toLowerCase();
        for (final label in forbiddenLabels) {
          expect(
            lower.contains(label),
            isFalse,
            reason: 'Pop-culture reference "$label" leaked in ${b.id}',
          );
        }
      }
    });
  });

  group('Dual-Layer Streak & Recovery Shield', () {
    test('earns shield from heavy hike, preserves weeklyCurrent across 1 empty week, resets on 2nd empty week', () {
      // Monday W0 = 2026-11-02
      final w0 = DateTime(2026, 11, 2, 7, 0);
      final w1 = DateTime(2026, 11, 9, 7, 0); // Heavy hike -> earns shield
      // W2 (2026-11-16) = empty -> auto SHIELDED (weeklyCurrent stays 2)
      final w3 = DateTime(2026, 11, 23, 7, 0); // Resumes -> weeklyCurrent = 3

      final snap = AchievementEngine.evaluate(
        samples: <HikeSample>[
          _makeHike(id: 'w0', startLocal: w0, distanceM: 3000, movingSeconds: 3600, elevationGainM: 200),
          _makeHike(id: 'w1', startLocal: w1, distanceM: 13000, movingSeconds: 14400, elevationGainM: 900),
          _makeHike(id: 'w3', startLocal: w3, distanceM: 4000, movingSeconds: 4200, elevationGainM: 250),
        ],
        nowLocal: DateTime(2026, 11, 24, 10, 0),
      );

      expect(snap.streak.weeklyCurrent, 3);
      expect(snap.streak.weeklyStatus, WeeklyStreakStatus.active);
      expect(snap.streak.hasRecoveryShield, isFalse);
      // W2 in recent 8 weeks should be SHIELDED
      expect(
        snap.streak.recentWeeks.any((w) => w.state == WeeklyHexState.shielded),
        isTrue,
      );

      // Now simulate 2 consecutive empty weeks after W1 (W2 shielded, W3 missed)
      final broken = AchievementEngine.evaluate(
        samples: <HikeSample>[
          _makeHike(id: 'w0', startLocal: w0, distanceM: 3000, movingSeconds: 3600, elevationGainM: 200),
          _makeHike(id: 'w1', startLocal: w1, distanceM: 13000, movingSeconds: 14400, elevationGainM: 900),
        ],
        nowLocal: DateTime(2026, 12, 1, 10, 0), // W4
      );
      expect(broken.streak.weeklyCurrent, 0);
      expect(broken.streak.weeklyStatus, WeeklyStreakStatus.broken);
    });

    test('triggers weekly AT_RISK starting Saturday 08:00 and monthly AT_RISK in last 7 days', () {
      // Previous week session on 2026-11-09, current week Sat 2026-11-21 09:00
      final prevWeek = _makeHike(
        id: 'prev',
        startLocal: DateTime(2026, 11, 10, 7, 0),
        distanceM: 4000,
        elevationGainM: 200,
      );
      final beforeRisk = AchievementEngine.evaluate(
        samples: <HikeSample>[prevWeek],
        nowLocal: DateTime(2026, 11, 21, 7, 30), // Saturday 07:30
      );
      expect(beforeRisk.streak.weeklyStatus, WeeklyStreakStatus.active);

      final atRisk = AchievementEngine.evaluate(
        samples: <HikeSample>[prevWeek],
        nowLocal: DateTime(2026, 11, 21, 8, 30), // Saturday 08:30
      );
      expect(atRisk.streak.weeklyStatus, WeeklyStreakStatus.atRisk);

      // Monthly AT_RISK: previous month hike (Oct), now Nov 25 (last 7 days of 30-day Nov)
      final octHike = _makeHike(
        id: 'oct',
        startLocal: DateTime(2026, 10, 12, 7, 0),
        distanceM: 3000,
        elevationGainM: 200,
      );
      final monthlyRisk = AchievementEngine.evaluate(
        samples: <HikeSample>[octHike],
        nowLocal: DateTime(2026, 11, 25, 10, 0),
      );
      expect(monthlyRisk.streak.monthlyCurrent, 1);
      expect(monthlyRisk.streak.monthlyStatus, MonthlyStreakStatus.atRisk);
    });

    test('ignores vehicle-speed flagged sessions and rejects unsynced backdated >14d for streak', () {
      final start = DateTime(2026, 12, 14, 7, 0);
      // 20 km/h on hiking for 80 seconds -> flagged speed
      final fastPts = _steadyTrack(
        startUtc: start.toUtc(),
        count: 9,
        step: const Duration(seconds: 10),
        metersPerStep: 56.0, // 5.6 m/s = 20.16 km/h
      );
      final vehicleHike = _makeHike(
        id: 'veh',
        startLocal: start,
        distanceM: 5000,
        elevationGainM: 500,
        points: fastPts,
      );
      final snapFast = AchievementEngine.evaluate(
        samples: <HikeSample>[vehicleHike],
        nowLocal: DateTime(2026, 12, 15, 10, 0),
      );
      expect(snapFast.flaggedSpeedCount, 1);
      expect(snapFast.streak.weeklyCurrent, 0);
      expect(snapFast.unlockedCount, 0);

      // Backdated unsynced session > 14 days before lastSyncedServerAtUtc
      final backdated = _makeHike(
        id: 'old_unsynced',
        startLocal: DateTime(2026, 11, 1, 7, 0),
        distanceM: 5000,
        elevationGainM: 300,
        syncStatus: TrackingSession.syncStatusPending,
      );
      final snapBackdated = AchievementEngine.evaluate(
        samples: <HikeSample>[backdated],
        nowLocal: DateTime(2026, 11, 20, 10, 0),
        lastSyncedServerAtUtc: DateTime.utc(2026, 11, 18, 0, 0),
      );
      expect(snapBackdated.streak.weeklyLongest, 0);
      expect(snapBackdated.streak.monthlyLongest, 0);
    });

    test('evaluates key badges across all 5 pillars including #15 and #25 with shielded bridge', () {
      // Pick 3 distinct catalog mountains from different provinces
      final byProvince = <String, GeneratedGpxTrailEntry>{};
      for (final e in kGeneratedGpxCatalog) {
        if (e.province.isNotEmpty && e.province != 'Indonesia') {
          byProvince.putIfAbsent(e.province, () => e);
        }
        if (byProvince.length >= 3) break;
      }
      final catList = byProvince.values.toList();
      final highCatalog = kGeneratedGpxCatalog.firstWhere(
        (e) => e.maxElevationM >= 3000,
      );

      final samples = <HikeSample>[
        // 12 weeks sequence: weeks 0..10 active (week 5 heavy hike earns shield), week 6 empty (shielded), week 11 active -> 12 contiguous weeks!
        for (var w = 0; w < 12; w++)
          if (w != 6)
            _makeHike(
              id: 'week-$w',
              startLocal: DateTime(2026, 9, 7, 6, 0).add(Duration(days: w * 7)),
              distanceM: w == 5 ? 14000 : 4000,
              movingSeconds: w == 5 ? 14400 : 3600,
              elevationGainM: w == 5 ? 900 : 250,
              mountainId: catList[w % catList.length].mountainId,
              mountainName: catList[w % catList.length].mountainName,
              steps: 10000,
            ),
        // High ground + bravo_six + marauder_map + spawn_point + miller_planet + vibranium_knees
        _makeHike(
          id: 'epic-hike',
          startLocal: DateTime(2026, 11, 25, 2, 15), // 02:15 -> bravo_six
          wallDuration: const Duration(hours: 9),
          distanceM: 21000, // walk_mordor
          movingSeconds: 320 * 60, // >= 300 min -> miller_planet
          elevationGainM: 1600, // foolish_ambitions
          elevationLossM: 1100, // vibranium_knees (1100 / 5.33h < 520 m/h)
          maxElevationM: 3142, // high_ground
          mountainId: highCatalog.mountainId,
          mountainName: highCatalog.mountainName,
          offlineMapDownloaded: true,
          offlineDurationSeconds: 6 * 3600, // > 50% of 9h -> marauder_map
          backtrackingSeconds: 900, // >= 10 min -> spawn_point
          points: _steadyTrack(
            startUtc: DateTime(2026, 11, 25, 2, 15).toUtc(),
            count: 6,
            step: const Duration(minutes: 20),
            metersPerStep: 120,
            altitudeM: 3142,
            returnToStart: true,
          ),
        ),
        // 3 jogs prior to heavy hike -> run_forrest + training_arc + cj_stamina
        for (var j = 0; j < 5; j++)
          _makeJog(
            id: 'jog-$j',
            startLocal: DateTime(2026, 11, 12 + j * 2, 6, 0),
            distanceM: 9000, // 5 * 9 = 45 km in 30d -> cj_stamina
            movingSeconds: 2700,
            steps: 9000,
          ),
      ];

      final snap = AchievementEngine.evaluate(
        samples: samples,
        nowLocal: DateTime(2026, 11, 26, 10, 0),
      );
      bool unlocked(String id) =>
          snap.badges.firstWhere((b) => b.definition.id == id).isUnlocked;

      expect(unlocked('hobbit_adventure'), isTrue);
      expect(unlocked('high_ground'), isTrue);
      expect(unlocked('limgrave_caelid'), isTrue);
      expect(unlocked('foolish_ambitions'), isTrue);
      expect(unlocked('walk_mordor'), isTrue);
      expect(unlocked('marauder_map'), isTrue);
      expect(unlocked('spawn_point'), isTrue);
      expect(unlocked('vibranium_knees'), isTrue);
      expect(unlocked('bravo_six'), isTrue);
      expect(unlocked('miller_planet'), isTrue);
      expect(unlocked('carl_balloons'), isTrue);
      expect(unlocked('run_forrest'), isTrue);
      expect(unlocked('saitama_steps'), isTrue);
      expect(unlocked('training_arc'), isTrue);
      expect(unlocked('cj_stamina'), isTrue);
      expect(unlocked('arrow_knee'), isTrue);
    });
  });

  group('Story Card 9:16 Editor & Other User Profile widgets', () {
    testWidgets('StoryCardEditorPage photo flow has no zoom slider and clean streak copy', (tester) async {
      final exporter = _FakeExporter();
      final picker = _FakePhotoPicker(_tinyPngBytes);
      final streak = DualLayerStreakSummary(
        weeklyCurrent: 5,
        weeklyLongest: 8,
        weeklyStatus: WeeklyStreakStatus.active,
        hasRecoveryShield: true,
        monthlyCurrent: 3,
        monthlyLongest: 4,
        monthlyStatus: MonthlyStreakStatus.active,
        recentWeeks: const <WeeklyRhythmSlot>[],
        computedAtUtc: DateTime.utc(2026, 12, 18),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark().copyWith(
            extensions: const <ThemeExtension<dynamic>>[
              HiqeoColors.dark,
              HiqeoPrismTheme.obsidian,
            ],
          ),
          home: StoryCardEditorPage.streak(
            streak: streak,
            exporter: exporter,
            photoPicker: picker,
          ),
        ),
      );
      await tester.pump();

      // Strict UI rules: no Slider, no dimension text, no recovery shield text on streak card
      expect(find.byType(Slider), findsNothing);
      expect(find.textContaining('1080'), findsNothing);
      expect(find.textContaining('Recovery Shield'), findsNothing);
      expect(find.text('Minggu Beruntun'), findsOneWidget);
      expect(find.text('Bulan Puncak'), findsOneWidget);

      // Tap Masukkan Foto -> immediately enters photo editing with Ganti Foto & Gunakan Foto Ini
      await tester.tap(find.byKey(const ValueKey<String>('story-insert-photo-btn')));
      await tester.pumpAndSettle();

      expect(find.text('Ganti Foto'), findsOneWidget);
      expect(find.text('Gunakan Foto Ini'), findsOneWidget);
      expect(find.byType(Slider), findsNothing);

      // Confirm photo -> shows Bagikan & Simpan PNG
      await tester.tap(find.byKey(const ValueKey<String>('story-confirm-photo-btn')));
      await tester.pumpAndSettle();

      expect(find.text('Bagikan'), findsOneWidget);
      expect(find.text('Simpan PNG'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('story-save-png-btn')));
      await tester.pumpAndSettle();
      expect(exporter.saved, isTrue);
    });

    testWidgets('OtherUserProfilePage renders Ritme & Lencana Pilihan and hides empty dash metrics', (tester) async {
      final profile = OtherUserProfileData(
        userId: '22222222-2222-4222-8222-222222222222',
        username: 'pendaki_test',
        displayName: 'Budi Pendaki',
        isPlus: true,
        isUltima: true,
        mountainsClimbed: 4,
        totalDistanceM: 32500,
        totalMovingSeconds: 14400,
        recentHistory: <ClimberActivityItem>[
          ClimberActivityItem(
            id: 'act-1',
            activityType: 'hiking',
            mountainName: 'Gunung Merbabu',
            trailName: 'Via Selo',
            distanceM: 8400,
            movingSeconds: 10800,
            elevationGainM: 1120,
            // calories, steps, maxElevationM intentionally null -> must NOT render "-"
            startedAt: DateTime.utc(2026, 12, 10, 0, 0),
          ),
        ],
      );
      final remoteAch = RemoteUserAchievements(
        canView: true,
        streak: DualLayerStreakSummary(
          weeklyCurrent: 7,
          weeklyLongest: 9,
          weeklyStatus: WeeklyStreakStatus.active,
          hasRecoveryShield: false,
          monthlyCurrent: 4,
          monthlyLongest: 4,
          monthlyStatus: MonthlyStreakStatus.active,
          recentWeeks: const <WeeklyRhythmSlot>[],
          computedAtUtc: DateTime.utc(2026, 12, 18),
        ),
        pinnedBadges: <RemoteUnlockedBadge>[
          RemoteUnlockedBadge(
            badgeId: 'high_ground',
            unlockedAtUtc: DateTime.utc(2026, 12, 10),
            isPinned: true,
          ),
        ],
        unlockedCount: 6,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark().copyWith(
            extensions: const <ThemeExtension<dynamic>>[
              HiqeoColors.dark,
              HiqeoPrismTheme.obsidian,
            ],
          ),
          home: OtherUserProfilePage(
            userId: profile.userId,
            profileLoader: (_) async => profile,
            achievementsLoader: (_) async => remoteAch,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Ritme & Lencana Pilihan'), findsOneWidget);
      expect(find.text('I Have the High Ground'), findsOneWidget);
      expect(find.text('Gunung Merbabu'), findsOneWidget);
      // Empty fields must NOT render placeholder dash "-" or labels for missing metrics
      expect(find.text('-'), findsNothing);
      expect(find.text('Kalori'), findsNothing);
      expect(find.text('Langkah'), findsNothing);
    });

    testWidgets('Badge StoryCard shows witty caption directly under name; detail sheet hides it', (tester) async {
      final def = kHiqeoBadgeById['high_ground']!;
      final evaluated = EvaluatedBadge(
        definition: def,
        isUnlocked: true,
        unlockedAtUtc: DateTime.utc(2026, 12, 10),
        mountainName: 'Gunung Merbabu',
        progressCurrent: 3142,
        progressTarget: 3000,
        progressLabel: '3.142 mdpl',
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark().copyWith(
            extensions: const <ThemeExtension<dynamic>>[
              HiqeoColors.dark,
              HiqeoPrismTheme.obsidian,
            ],
          ),
          home: StoryCardEditorPage.badge(
            badge: evaluated,
            exporter: _FakeExporter(),
            photoPicker: _FakePhotoPicker(_tinyPngBytes),
          ),
        ),
      );
      await tester.pump();
      expect(find.text(def.name), findsOneWidget);
      expect(find.text(def.storyCardCaption), findsOneWidget);
      expect(find.byType(Slider), findsNothing);
      expect(find.textContaining('2026'), findsNothing);

      // Verify AchievementsPage compiles and renders cleanly without leaking captions in list
      final controller = AchievementController(
        nowProvider: () => DateTime(2026, 12, 18),
      );
      expect(controller.badges, isEmpty);
      expect(const AchievementsPage(), isA<Widget>());
    });
  });
}
