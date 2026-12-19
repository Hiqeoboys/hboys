import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/core/utils/clock.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/achievements/domain/achievement_engine.dart';
import 'package:nama_app/features/plus/domain/hike_analytics.dart';
import 'package:nama_app/features/profile/domain/profile_summary.dart';
import 'package:nama_app/features/strava/application/strava_import_service.dart';
import 'package:nama_app/features/tracking/application/active_hike_session_store.dart';
import 'package:nama_app/features/tracking/application/hike_sync_outbox_worker.dart';
import 'package:nama_app/features/tracking/application/tracking_backend.dart';
import 'package:nama_app/features/tracking/application/tracking_controller.dart';
import 'package:nama_app/features/tracking/application/tracking_status.dart';
import 'package:nama_app/features/tracking/domain/leaderboard_eligibility.dart';
import 'package:nama_app/features/tracking/domain/session_distance_validator.dart';
import 'package:nama_app/features/tracking/domain/track_point.dart';
import 'package:nama_app/features/tracking/domain/tracking_session.dart';
import 'package:nama_app/features/tracking/presentation/widgets/short_session_confirm_sheet.dart';
import 'package:nama_app/features/trails/domain/track_route.dart';
import 'package:nama_app/infrastructure/api/hiqeo_api_client.dart';
import 'package:nama_app/infrastructure/auth/active_account_scope.dart';
import 'package:nama_app/infrastructure/database/database_connection.dart';
import 'package:nama_app/infrastructure/database/repositories/drift_tracking_repository.dart';
import 'package:nama_app/infrastructure/power/power_profile_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestClock implements Clock {
  _TestClock(this.now);
  DateTime now;
  @override
  DateTime nowUtc() => now;
}

class _StubTrackingBackend implements TrackingBackend {
  final StreamController<TrackingEvent> _events =
      StreamController<TrackingEvent>.broadcast();
  bool running = false;
  int stopCalls = 0;
  int discardCalls = 0;

  @override
  Stream<TrackingEvent> get events => _events.stream;

  @override
  Future<bool> isRunning() async => running;

  @override
  Future<void> start({
    String activityType = TrackingSession.activityHiking,
    bool allowForegroundOnly = false,
  }) async {
    running = true;
  }

  @override
  Future<TrackingStopResult> stop() async {
    stopCalls++;
    running = false;
    return const TrackingStopResult(clean: true);
  }

  @override
  Future<TrackingStopResult> discard() async {
    discardCalls++;
    running = false;
    return const TrackingStopResult(clean: true);
  }

  @override
  Future<void> pause() async {}

  @override
  Future<void> resume() async {}

  @override
  Future<void> requestStatus() async {}

  @override
  Future<void> dispose() async {
    await _events.close();
  }
}

Uint8List _gpxWithDistanceMeters({
  required String name,
  required String type,
  required double metersNorth,
}) {
  const metersPerDegLat = 111195.0;
  final endLat = -6.8 + metersNorth / metersPerDegLat;
  final xml = '''
<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="Strava">
  <trk>
    <name>$name</name>
    <type>$type</type>
    <trkseg>
      <trkpt lat="-6.800000" lon="107.600000"><ele>1000</ele><time>2026-12-10T06:00:00Z</time></trkpt>
      <trkpt lat="${endLat.toStringAsFixed(6)}" lon="107.600000"><ele>1080</ele><time>2026-12-10T06:20:00Z</time></trkpt>
    </trkseg>
  </trk>
</gpx>
''';
  return Uint8List.fromList(utf8.encode(xml));
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    ActiveAccountScope.setActiveUserId('u-min-dist-test');
  });

  tearDown(() {
    ActiveAccountScope.setActiveUserId(null);
  });

  group('Validator jarak minimum terpusat', () {
    test('Pendakian (hiking): 999 m invalid, 1000 m invalid, 1001 m valid', () {
      expect(
        isValidSessionDistance(
          activityType: TrackingSession.activityHiking,
          distanceM: 999,
        ),
        isFalse,
      );
      expect(
        isValidSessionDistance(
          activityType: TrackingSession.activityHiking,
          distanceM: 1000,
        ),
        isFalse,
      );
      expect(
        isValidSessionDistance(
          activityType: TrackingSession.activityHiking,
          distanceM: 1001,
        ),
        isTrue,
      );
      expect(
        isValidSessionDistance(
          activityType: TrackingSession.activityHiking,
          distanceM: 0,
        ),
        isFalse,
      );
      expect(
        isValidSessionDistance(
          activityType: TrackingSession.activityHiking,
          distanceM: double.nan,
        ),
        isFalse,
      );
    });

    test('Jogging: 499 m invalid, 500 m valid, 501 m valid', () {
      expect(
        isValidSessionDistance(
          activityType: TrackingSession.activityJogging,
          distanceM: 499,
        ),
        isFalse,
      );
      expect(
        isValidSessionDistance(
          activityType: TrackingSession.activityJogging,
          distanceM: 500,
        ),
        isTrue,
      );
      expect(
        isValidSessionDistance(
          activityType: TrackingSession.activityJogging,
          distanceM: 501,
        ),
        isTrue,
      );
      expect(
        isValidSessionDistance(
          activityType: TrackingSession.activityJogging,
          distanceM: -10,
        ),
        isFalse,
      );
    });
  });

  group('Pembuangan bersih TrackingController & isolasi Riwayat/Sync/Streak', () {
    test(
      'Pendakian 1000 m dan Jogging 499 m tidak disimpan ke Riwayat, tidak masuk antrean sync, dan tidak memicu historyRevision',
      () async {
        final t0 = DateTime.utc(2026, 12, 10, 6, 0);
        final clock = _TestClock(t0);
        final db = openInMemoryAppDatabase();
        final repo = DriftTrackingRepository(db);
        final backend = _StubTrackingBackend();
        addTearDown(() async {
          await backend.dispose();
          repo.disposeDatabaseRegistration();
          await db.close();
        });

        await TrackingController.instance.configureForTesting(
          backend: backend,
          repository: repo,
          clock: clock,
        );

        // 1. Sesi pendakian aktif tepat 1000 m (di bawah batas > 1000 m)
        await repo.saveSession(
          TrackingSession(
            id: 'hike-short-1000',
            startedAtUtc: t0,
            distanceM: 1000,
            movingSeconds: 900,
            status: TrackingSessionStatus.active,
            activityType: TrackingSession.activityHiking,
            mountainName: 'Gunung Manglayang',
          ),
        );
        await ActiveHikeSessionStore.instance.save(
          ActiveHikeSession(
            isActiveHike: true,
            mountainId: 'manglayang',
            mountainName: 'Gunung Manglayang',
            mode: ActiveHikeMode.ascent,
            startedAtUtc: t0,
            isRecording: true,
            ownerUserId: 'u-min-dist-test',
          ),
        );
        TrackingController.instance.setRecordingForTesting(
          recording: true,
          status: TrackingStatus(
            sessionId: 'hike-short-1000',
            sessionStatus: TrackingSessionStatus.active,
            startedAtUtc: t0,
            distanceM: 1000,
            movingSeconds: 900,
            elapsedSeconds: 920,
            elevationGainM: 120,
            elevationLossM: 10,
            isMoving: true,
            pointCount: 12,
            profile: PowerProfile.normal,
            activityType: TrackingSession.activityHiking,
          ),
        );

        final revBeforeHikeStop = DriftTrackingRepository.historyRevision.value;
        final hikeOutcome = await TrackingController.instance.stop(
          reachedSummit: true,
        );

        expect(hikeOutcome, TrackingStopOutcome.discardedTooShort);
        expect(backend.discardCalls, 1);
        expect(backend.stopCalls, 0);
        expect(TrackingController.instance.phase, TrackingPhase.idle);
        expect(await repo.watchSessions().first, isEmpty);
        expect(await repo.pendingSyncSessions(includeFailed: true), isEmpty);
        expect(
          DriftTrackingRepository.historyRevision.value,
          revBeforeHikeStop,
        );
        expect(
          await ActiveHikeSessionStore.instance.load(
            expectedOwnerUserId: 'u-min-dist-test',
          ),
          isNull,
        );

        // 2. Sesi jogging aktif 499 m dibuang eksplisit via discardActiveSession()
        await repo.saveSession(
          TrackingSession(
            id: 'jog-short-499',
            startedAtUtc: t0.add(const Duration(hours: 1)),
            distanceM: 499,
            movingSeconds: 210,
            status: TrackingSessionStatus.active,
            activityType: TrackingSession.activityJogging,
          ),
        );
        TrackingController.instance.setRecordingForTesting(
          recording: true,
          status: TrackingStatus(
            sessionId: 'jog-short-499',
            sessionStatus: TrackingSessionStatus.active,
            startedAtUtc: t0.add(const Duration(hours: 1)),
            distanceM: 499,
            movingSeconds: 210,
            elapsedSeconds: 220,
            elevationGainM: 5,
            elevationLossM: 5,
            isMoving: true,
            pointCount: 8,
            profile: PowerProfile.normal,
            activityType: TrackingSession.activityJogging,
          ),
        );

        final revBeforeJogDiscard =
            DriftTrackingRepository.historyRevision.value;
        await TrackingController.instance.discardActiveSession();

        expect(backend.discardCalls, 2);
        expect(TrackingController.instance.phase, TrackingPhase.idle);
        expect(await repo.watchSessions().first, isEmpty);
        expect(await repo.pendingSyncSessions(includeFailed: true), isEmpty);
        expect(
          DriftTrackingRepository.historyRevision.value,
          revBeforeJogDiscard,
        );
      },
    );

    test(
      'Pendakian 1001 m dan Jogging 500 m tersimpan ke Riwayat & masuk antrean sync',
      () async {
        final t0 = DateTime.utc(2026, 12, 10, 8, 0);
        final clock = _TestClock(t0);
        final db = openInMemoryAppDatabase();
        final repo = DriftTrackingRepository(db);
        final backend = _StubTrackingBackend();
        addTearDown(() async {
          await backend.dispose();
          repo.disposeDatabaseRegistration();
          await db.close();
        });

        await TrackingController.instance.configureForTesting(
          backend: backend,
          repository: repo,
          clock: clock,
        );

        // Jogging tepat 500 m -> valid
        await repo.saveSession(
          TrackingSession(
            id: 'jog-valid-500',
            startedAtUtc: t0,
            distanceM: 500,
            movingSeconds: 180,
            status: TrackingSessionStatus.active,
            activityType: TrackingSession.activityJogging,
          ),
        );
        TrackingController.instance.setRecordingForTesting(
          recording: true,
          status: TrackingStatus(
            sessionId: 'jog-valid-500',
            sessionStatus: TrackingSessionStatus.active,
            startedAtUtc: t0,
            distanceM: 500,
            movingSeconds: 180,
            elapsedSeconds: 190,
            elevationGainM: 4,
            elevationLossM: 4,
            isMoving: true,
            pointCount: 10,
            profile: PowerProfile.normal,
            activityType: TrackingSession.activityJogging,
          ),
        );

        final jogOutcome = await TrackingController.instance.stop();
        expect(jogOutcome, TrackingStopOutcome.saved);

        // Hiking 1001 m -> valid
        await repo.saveSession(
          TrackingSession(
            id: 'hike-valid-1001',
            startedAtUtc: t0.add(const Duration(hours: 2)),
            distanceM: 1001,
            movingSeconds: 1200,
            status: TrackingSessionStatus.active,
            activityType: TrackingSession.activityHiking,
            mountainName: 'Gunung Prau',
          ),
        );
        TrackingController.instance.setRecordingForTesting(
          recording: true,
          status: TrackingStatus(
            sessionId: 'hike-valid-1001',
            sessionStatus: TrackingSessionStatus.active,
            startedAtUtc: t0.add(const Duration(hours: 2)),
            distanceM: 1001,
            movingSeconds: 1200,
            elapsedSeconds: 1220,
            elevationGainM: 210,
            elevationLossM: 20,
            isMoving: true,
            pointCount: 25,
            profile: PowerProfile.normal,
            activityType: TrackingSession.activityHiking,
          ),
        );

        final hikeOutcome = await TrackingController.instance.stop();
        expect(hikeOutcome, TrackingStopOutcome.saved);

        final saved = await repo.watchSessions().first;
        final pending = await repo.pendingSyncSessions();
        expect(saved.map((s) => s.id), containsAll(<String>['jog-valid-500', 'hike-valid-1001']));
        expect(pending.map((s) => s.id), containsAll(<String>['jog-valid-500', 'hike-valid-1001']));
      },
    );
  });

  group('Outbox sync, Strava GPX import, Leaderboard, & Achievement guards', () {
    test(
      'HikeSyncOutboxWorker mengabaikan sesi terlalu pendek dan menghentikan retry loop saat server menolak SESSION_DISTANCE_TOO_SHORT',
      () async {
        final db = openInMemoryAppDatabase();
        final repo = DriftTrackingRepository(db);
        addTearDown(() async {
          repo.disposeDatabaseRegistration();
          await db.close();
        });

        final t0 = DateTime.utc(2026, 12, 10, 6, 0);
        // Sesi pendek yang mungkin tersisa dari versi lama tidak boleh masuk pendingSyncSessions
        await repo.saveSession(
          TrackingSession(
            id: 'legacy-short-hike',
            startedAtUtc: t0,
            endedAtUtc: t0.add(const Duration(minutes: 10)),
            distanceM: 800,
            movingSeconds: 500,
            status: TrackingSessionStatus.completed,
            activityType: TrackingSession.activityHiking,
            syncStatus: TrackingSession.syncStatusPending,
          ),
        );
        expect(await repo.pendingSyncSessions(includeFailed: true), isEmpty);

        // Sesi valid lokal yang ditolak server dengan SESSION_DISTANCE_TOO_SHORT -> dibuang permanen, tanpa retry loop
        await repo.saveSession(
          TrackingSession(
            id: 'server-rejected-short',
            startedAtUtc: t0.add(const Duration(hours: 1)),
            endedAtUtc: t0.add(const Duration(hours: 2)),
            distanceM: 1050,
            movingSeconds: 900,
            status: TrackingSessionStatus.completed,
            activityType: TrackingSession.activityHiking,
            syncStatus: TrackingSession.syncStatusPending,
          ),
        );

        var upsertCalls = 0;
        final worker = HikeSyncOutboxWorker(
          repository: repo,
          checkConnectivity: () async =>
              const <ConnectivityResult>[ConnectivityResult.wifi],
          remoteUpsert: (_, __) async {
            upsertCalls++;
            throw const HiqeoApiException(
              statusCode: 400,
              code: kSessionDistanceTooShortCode,
              message: 'Jarak sesi pendakian minimal melebihi 1 km.',
            );
          },
        );
        addTearDown(worker.dispose);

        final first = await worker.flushPendingDetailed();
        expect(upsertCalls, 1);
        expect(first.pendingCount, 0);
        expect(first.failedCount, 0);
        expect(await repo.pendingSyncSessions(includeFailed: true), isEmpty);

        // Flush kedua tidak boleh mengirim ulang (0 retry loop)
        final second = await worker.retryAllPendingAndFailed();
        expect(upsertCalls, 1);
        expect(second.pendingCount, 0);
        expect(second.failedCount, 0);
      },
    );

    test(
      'Impor GPX Strava menolak pendakian <= 1000 m dan jogging < 500 m tanpa menyimpan ke Riwayat, serta menerima jogging >= 500 m',
      () async {
        final db = openInMemoryAppDatabase();
        final repo = DriftTrackingRepository(db);
        addTearDown(() async {
          repo.disposeDatabaseRegistration();
          await db.close();
        });

        final shortHike = await StravaImportService.instance.importParsedBytes(
          fileName: 'hike_short.gpx',
          bytes: _gpxWithDistanceMeters(
            name: 'Pendakian Singkat',
            type: 'hiking',
            metersNorth: 950,
          ),
          hasPlus: true,
          repositoryOverride: repo,
        );
        expect(shortHike, isA<StravaImportError>());
        expect(await repo.watchSessions().first, isEmpty);

        final shortJog = await StravaImportService.instance.importParsedBytes(
          fileName: 'jog_short.gpx',
          bytes: _gpxWithDistanceMeters(
            name: 'Lari Pagi Singkat',
            type: 'running',
            metersNorth: 450,
          ),
          hasPlus: true,
          repositoryOverride: repo,
        );
        expect(shortJog, isA<StravaImportError>());
        expect(await repo.watchSessions().first, isEmpty);

        final validJog = await StravaImportService.instance.importParsedBytes(
          fileName: 'jog_valid.gpx',
          bytes: _gpxWithDistanceMeters(
            name: 'Lari Pagi Valid',
            type: 'running',
            metersNorth: 550,
          ),
          hasPlus: true,
          repositoryOverride: repo,
        );
        expect(validJog, isA<StravaImportSuccess>());
        expect(await repo.watchSessions().first, hasLength(1));
      },
    );

    test(
      'Leaderboard eligibility, ProfileSummary, & AchievementEngine menolak sesi di bawah batas minimum',
      () {
        final route = TrackRoute.fromPoints(
          id: 'short-hill',
          name: 'Bukit Pendek',
          points: const <TrackRoutePoint>[
            TrackRoutePoint(lat: -6.8000, lon: 107.6000, ele: 1000),
            TrackRoutePoint(lat: -6.7910, lon: 107.6000, ele: 1120),
          ],
        );
        final t0 = DateTime.utc(2026, 12, 10, 6, 0);
        final pts = <TrackPoint>[
          TrackPoint(
            lat: -6.8000,
            lon: 107.6000,
            timestampUtc: t0,
            accuracyM: 5,
          ),
          TrackPoint(
            lat: -6.7910,
            lon: 107.6000,
            timestampUtc: t0.add(const Duration(minutes: 20)),
            accuracyM: 5,
          ),
        ];

        final atBoundary = evaluateLeaderboardEligibility(
          route: route,
          recordedPoints: pts,
          trackedDistanceM: 1000,
        );
        expect(atBoundary.isEligible, isFalse);
        expect(atBoundary.minimumDistanceSatisfied, isFalse);

        final aboveBoundary = evaluateLeaderboardEligibility(
          route: route,
          recordedPoints: pts,
          trackedDistanceM: 1001,
        );
        expect(aboveBoundary.isEligible, isTrue);
        expect(aboveBoundary.minimumDistanceSatisfied, isTrue);

        final shortHike = TrackingSession(
          id: 'h-1000',
          startedAtUtc: t0,
          endedAtUtc: t0.add(const Duration(minutes: 25)),
          distanceM: 1000,
          movingSeconds: 1500,
          elevationGainM: 120,
          status: TrackingSessionStatus.completed,
          activityType: TrackingSession.activityHiking,
        );
        final shortJog = TrackingSession(
          id: 'j-499',
          startedAtUtc: t0,
          endedAtUtc: t0.add(const Duration(minutes: 5)),
          distanceM: 499,
          movingSeconds: 250,
          status: TrackingSessionStatus.completed,
          activityType: TrackingSession.activityJogging,
        );
        expect(isMeaningfulCompletedSession(shortHike), isFalse);
        expect(isMeaningfulCompletedSession(shortJog), isFalse);
        expect(ProfileSummary.fromSessions(<TrackingSession>[shortHike]).hikeCount, 0);

        final achSnap = AchievementEngine.evaluate(
          samples: <HikeSample>[
            HikeSample(session: shortHike, points: pts),
            HikeSample(session: shortJog, points: pts),
          ],
          nowLocal: DateTime(2026, 12, 10, 12, 0),
        );
        expect(achSnap.streak.weeklyCurrent, 0);
        expect(achSnap.unlockedCount, 0);
      },
    );
  });

  group('ShortSessionConfirmSheet UI (Obsidian & Alpine Frost)', () {
    testWidgets(
      'merender konfirmasi tanpa overflow di 360x640 (Dark & Light) serta tombol Lanjutkan sesi & Akhiri & buang bekerja',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        for (final theme in <ThemeData>[hiqeoLightTheme, hiqeoDarkTheme]) {
          bool? chosen;
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: Builder(
                  builder: (context) => ElevatedButton(
                    onPressed: () async {
                      chosen = await showShortSessionConfirmSheet(
                        context,
                        activityType: TrackingSession.activityHiking,
                        distanceM: 640,
                      );
                    },
                    child: const Text('Buka'),
                  ),
                ),
              ),
            ),
          );

          await tester.tap(find.text('Buka'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('Jarak belum memenuhi syarat'), findsOneWidget);
          expect(find.textContaining('640 m'), findsOneWidget);
          expect(
            find.textContaining('Pendakian minimal melebihi 1 km'),
            findsOneWidget,
          );
          expect(
            find.textContaining('tidak akan disimpan ke riwayat'),
            findsOneWidget,
          );

          await tester.tap(
            find.byKey(const ValueKey<String>('short-session-continue-button')),
          );
          await tester.pumpAndSettle();
          expect(chosen, isFalse);

          await tester.tap(find.text('Buka'));
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(const ValueKey<String>('short-session-discard-button')),
          );
          await tester.pumpAndSettle();
          expect(chosen, isTrue);
        }
      },
    );
  });
}
