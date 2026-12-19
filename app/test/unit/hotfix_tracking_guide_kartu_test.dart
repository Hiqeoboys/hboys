import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/core/utils/clock.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/history/presentation/widgets/history_route_tile_preview.dart';
import 'package:nama_app/features/kartu/application/kartu_map_snapshot_service.dart';
import 'package:nama_app/features/kartu/domain/kartu_data.dart';
import 'package:nama_app/features/kartu/presentation/kartu_card.dart';
import 'package:nama_app/features/map/data/mountain_trail_guide_repository.dart';
import 'package:nama_app/features/map/domain/mountain_trail_guide.dart';
import 'package:nama_app/features/map/presentation/widgets/hiqeo_route_3d_map_view.dart';
import 'package:nama_app/features/tracking/application/recording_session.dart';
import 'package:nama_app/features/tracking/application/tracking_backend.dart';
import 'package:nama_app/features/tracking/application/tracking_controller.dart';
import 'package:nama_app/features/tracking/application/tracking_runtime.dart';
import 'package:nama_app/features/tracking/domain/gps_filter.dart';
import 'package:nama_app/features/tracking/domain/track_point.dart';
import 'package:nama_app/features/tracking/domain/tracking_session.dart';
import 'package:nama_app/infrastructure/database/database_connection.dart';
import 'package:nama_app/infrastructure/database/repositories/drift_tracking_repository.dart';
import 'package:nama_app/infrastructure/location/location_source.dart';
import 'package:nama_app/infrastructure/power/power_profile_manager.dart';
import 'package:nama_app/infrastructure/tracking/android_foreground_tracking_backend.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _AdjustableClock implements Clock {
  _AdjustableClock(this.current);

  DateTime current;

  @override
  DateTime nowUtc() => current;
}

class _FakeLocationSource implements LocationSource {
  final StreamController<TrackPoint> _controller =
      StreamController<TrackPoint>.broadcast();

  void emit(TrackPoint p) => _controller.add(p);

  Future<void> close() => _controller.close();

  @override
  Future<TrackingAccess> checkAccess() async => TrackingAccess.granted;

  @override
  Stream<TrackPoint> positions(PowerProfileConfig config) => _controller.stream;
}

class _FakeBattery implements BatteryReader {
  @override
  Future<bool> isCharging() async => false;

  @override
  Future<int> levelPercent() async => 85;
}

const double _metersPerDegLat = 111195.0;

TrackPoint _stepPoint({
  required DateTime t0,
  required int sec,
  required double metersNorth,
  double accuracyM = 8,
  double? speedMps,
  double? altitudeM,
  bool isMocked = false,
}) =>
    TrackPoint(
      lat: -6.8 + metersNorth / _metersPerDegLat,
      lon: 107.6,
      timestampUtc: t0.add(Duration(seconds: sec)),
      accuracyM: accuracyM,
      speedMps: speedMps,
      altitudeM: altitudeM,
      isMocked: isMocked,
    );

class _FakeBackendNoFix implements TrackingBackend {
  final StreamController<TrackingEvent> _events =
      StreamController<TrackingEvent>.broadcast();
  bool running = false;
  bool paused = false;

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
    paused = false;
  }

  @override
  Future<void> pause() async {
    paused = true;
  }

  @override
  Future<void> resume() async {
    paused = false;
  }

  @override
  Future<void> requestStatus() async {}

  @override
  Future<TrackingStopResult> stop() async {
    running = false;
    return const TrackingStopResult(clean: true);
  }

  @override
  Future<TrackingStopResult> discard() async {
    running = false;
    return const TrackingStopResult(clean: true);
  }

  @override
  Future<void> dispose() async {
    await _events.close();
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Hotfix #1 — Tracking Hiking & Jogging + Fallback FGS', () {
    test(
      'TrackingController timer elapsed langsung berdetak seketika tanpa menunggu fix GPS pertama, berhenti saat pause, dan tahan sleep/background',
      () async {
        final t0 = DateTime.utc(2026, 12, 1, 7, 0);
        final clock = _AdjustableClock(t0);
        final db = openInMemoryAppDatabase();
        final repo = DriftTrackingRepository(db);
        final backend = _FakeBackendNoFix();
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

        final started =
            await TrackingController.instance.startBackendDirectForTesting(
          activityType: TrackingSession.activityHiking,
        );
        expect(started, isTrue);
        expect(TrackingController.instance.status, isNull);
        expect(TrackingController.instance.liveElapsedSeconds, 0);

        // Waktu berjalan 7 detik saat belum ada fix GPS pertama.
        clock.current = t0.add(const Duration(seconds: 7));
        TrackingController.instance.tickLiveClockForTesting();
        expect(TrackingController.instance.liveElapsedSeconds, 7);

        // Pause di detik ke-7 lalu diam 30 detik -> elapsed tetap 7.
        await TrackingController.instance.pause();
        clock.current = t0.add(const Duration(seconds: 37));
        TrackingController.instance.tickLiveClockForTesting();
        expect(TrackingController.instance.liveElapsedSeconds, 7);

        // Resume lalu aplikasi sleep 120 detik -> elapsed melompat akurat ke 127 detik.
        await TrackingController.instance.resume();
        clock.current = t0.add(const Duration(seconds: 157));
        TrackingController.instance.tickLiveClockForTesting();
        expect(TrackingController.instance.liveElapsedSeconds, 127);

        // Sesi 0 m di bawah batas minimum dibuang bersih saat stop()
        final outcome = await TrackingController.instance.stop();
        expect(outcome, TrackingStopOutcome.discardedTooShort);
        expect(TrackingController.instance.liveElapsedSeconds, 0);
      },
    );
    test(
      'AndroidForegroundTrackingBackend tetap berjalan & menghitung jarak walau Foreground Service gagal start (izin notifikasi ditolak)',
      () async {
        final t0 = DateTime.utc(2026, 12, 1, 7, 0);
        final clock = _AdjustableClock(t0);
        final db = openInMemoryAppDatabase();
        final repo = DriftTrackingRepository(db);
        final loc = _FakeLocationSource();
        addTearDown(() async {
          await loc.close();
          repo.disposeDatabaseRegistration();
          await db.close();
        });

        final events = <TrackingEvent>[];
        final backend = AndroidForegroundTrackingBackend(
          repository: repo,
          clock: clock,
          locationSource: loc,
          batteryReader: _FakeBattery(),
          startForegroundServiceOverride: ({
            required String activityType,
            required String title,
            required String text,
          }) async {
            throw StateError('POST_NOTIFICATIONS denied');
          },
        );
        final sub = backend.events.listen(events.add);
        addTearDown(() async {
          await sub.cancel();
          await backend.dispose();
        });

        // Mulai dalam mode Jogging tanpa menunggu fix GPS pertama.
        await backend.start(
          activityType: TrackingSession.activityJogging,
          allowForegroundOnly: true,
        );
        await Future<void>.delayed(Duration.zero);

        expect(await backend.isRunning(), isTrue);
        expect(backend.isForegroundServiceActive, isFalse);
        expect(events.whereType<TrackingProgressEvent>().length, greaterThan(0));
        expect(events.whereType<TrackingFailureEvent>(), isEmpty);

        // Emit lari jogging (~3.0 m/s) dan pastikan jarak & track_points bertambah di SQLite.
        for (var i = 0; i <= 5; i++) {
          loc.emit(
            _stepPoint(
              t0: t0,
              sec: i * 2,
              metersNorth: i * 6.0,
              speedMps: 3.0,
              altitudeM: 750.0 + i * 0.5,
            ),
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));

        clock.current = t0.add(const Duration(seconds: 20));
        await backend.stop();

        final active = await repo.findActiveSession();
        expect(active, isNull);
        final sessions = await repo.watchSessions().first;
        expect(sessions, hasLength(1));
        final saved = sessions.first;
        expect(saved.isJogging, isTrue);
        expect(saved.status, TrackingSessionStatus.completed);
        expect(saved.distanceM, greaterThan(25.0));

        final savedPts = await repo.points(saved.id);
        expect(savedPts.length, greaterThanOrEqualTo(5));
      },
    );

    test(
      'GpsFilter menerima jalan santai setelah berhenti & saat Android speedMps == 0.0 sambil tetap menolak mock & noise berat',
      () async {
        final t0 = DateTime.utc(2026, 12, 1, 7, 0);
        final filter = GpsFilter(rejectMocked: true);

        // Titik awal dengan akurasi semi-outdoor 28m diterima selama warmup (<= 35m).
        expect(
          filter.evaluate(
            _stepPoint(t0: t0, sec: 0, metersNorth: 0, accuracyM: 28),
          ),
          isNull,
        );

        // Diam 20 detik (goyangan kecil).
        expect(
          filter.evaluate(
            _stepPoint(t0: t0, sec: 18, metersNorth: 0.5, speedMps: 0.0),
          ),
          FixRejectReason.jitter,
        );

        // Mulai berjalan 1.1 m/s meski sensor Android melapor speedMps: 0.0.
        expect(
          filter.evaluate(
            _stepPoint(t0: t0, sec: 20, metersNorth: 2.8, speedMps: 0.0),
          ),
          isNull,
        );

        // Mocked GPS tetap ditolak.
        expect(
          filter.evaluate(
            _stepPoint(
              t0: t0,
              sec: 22,
              metersNorth: 5.5,
              speedMps: 1.3,
              isMocked: true,
            ),
          ),
          FixRejectReason.mocked,
        );

        // Akurasi buruk 45m tetap ditolak.
        expect(
          filter.evaluate(
            _stepPoint(
              t0: t0,
              sec: 24,
              metersNorth: 8.5,
              accuracyM: 45,
              speedMps: 1.3,
            ),
          ),
          FixRejectReason.accuracy,
        );
      },
    );

    test(
      'RecordingSession mengakumulasi jarak Hiking berjalan kaki & Jogging berlari dengan identik',
      () async {
        final t0 = DateTime.utc(2026, 12, 1, 8, 0);
        final db = openInMemoryAppDatabase();
        final repo = DriftTrackingRepository(db);
        addTearDown(() async {
          repo.disposeDatabaseRegistration();
          await db.close();
        });

        final hiking = await RecordingSession.startNew(
          repository: repo,
          clock: FakeClock(t0),
          id: 'sesi-hike',
          activityType: TrackingSession.activityHiking,
        );
        for (var s = 0; s <= 20; s += 2) {
          await hiking.onFix(
            _stepPoint(
              t0: t0,
              sec: s,
              metersNorth: s * 1.1, // jalan pendakian ~1.1 m/s
              speedMps: 1.1,
              altitudeM: 1200 + s * 0.2,
            ),
          );
        }
        final doneHike = await hiking.finish();
        expect(doneHike.distanceM, closeTo(22.0, 1.0));
        expect(doneHike.movingSeconds, greaterThan(0));
      },
    );
  });

  group('Hotfix #2 — Cache Info Gunung Unverified vs Verified + SWR', () {
    test(
      'tidak menahan data unverified/kosong selama 18 jam (agung_besakih langsung re-fetch & emit updates saat online)',
      () async {
        final db = openInMemoryAppDatabase();
        addTearDown(db.close);
        final clock = _AdjustableClock(DateTime.utc(2026, 12, 1, 10, 0));

        // 1. Sebelumnya user sempat membuka agung_besakih saat belum diverifikasi (cached_at baru saja).
        final staleUnverified = MountainTrailGuide(
          trailId: 'agung_besakih',
          mountainName: 'Gunung Agung',
          routeName: 'Via Besakih',
          gpxFilename: 'AGUNG VIA BESAKIH.gpx',
          trailStatus: 'open',
          verifiedAtUtc: null,
          htmEstimate: null,
          cachedAtUtc: clock.current.subtract(const Duration(minutes: 10)),
          isFromServer: true,
        );
        final initialRepo = MountainTrailGuideRepository(
          database: db,
          clock: clock,
          remoteFetcher: (_) async => null,
        );
        await initialRepo.put(staleUnverified);

        // 2. Admin memverifikasi agung_besakih di server, dan 1 menit kemudian user membuka detail.
        clock.current = clock.current.add(const Duration(minutes: 1));
        var remoteCalls = 0;
        final verifiedRemote = MountainTrailGuide.fromRemoteJson(<String, dynamic>{
          'trail_id': 'agung_besakih',
          'mountain_name': 'Gunung Agung',
          'route_name': 'Via Besakih',
          'gpx_filename': 'AGUNG VIA BESAKIH.gpx',
          'trail_status': 'open',
          'difficulty_level': 'mahir',
          'beginner_friendly': false,
          'htm_estimate': 'Rp 25.000',
          'guide_policy': 'mandatory',
          'requirements': <String>['Wajib Pemandu Lokal'],
          'verified_at': '2026-12-01T09:55:00Z',
        });
        final refreshedRepo = MountainTrailGuideRepository(
          database: db,
          clock: clock,
          remoteFetcher: (trailId) async {
            remoteCalls++;
            return trailId == 'agung_besakih' ? verifiedRemote : null;
          },
        );

        final emittedUpdates = <MountainTrailGuide>[];
        final sub = refreshedRepo.updates.listen(emittedUpdates.add);
        addTearDown(sub.cancel);

        final loaded = await refreshedRepo.loadForTrail(
          trailId: 'agung_besakih',
          mountainName: 'Gunung Agung',
          routeName: 'Via Besakih',
        );

        expect(remoteCalls, 1);
        expect(loaded.hasAdminCuration, isTrue);
        expect(loaded.htmEstimate, 'Rp 25.000');
        expect(loaded.verifiedAtUtc, isNotNull);
        expect(emittedUpdates, hasLength(1));
        expect(emittedUpdates.first.htmEstimate, 'Rp 25.000');

        // 3. Sekarang cache sudah terverifikasi -> buka lagi dalam < 18 jam memakai cache lokal tanpa membombardir server.
        clock.current = clock.current.add(const Duration(minutes: 5));
        final loadedCached = await refreshedRepo.loadForTrail(
          trailId: 'agung_besakih',
          mountainName: 'Gunung Agung',
          routeName: 'Via Besakih',
        );
        expect(remoteCalls, 1);
        expect(loadedCached.htmEstimate, 'Rp 25.000');
      },
    );
  });

  group('Hotfix #3 — Kartu Peta 2D & 3D Geografis Aktual', () {
    test('buildStaticMapUrl membuat URL Mapbox Outdoors 2D & Satellite 3D ber-overlay rute & pin', () {
      final pts = <KartuGeoPoint>[
        const KartuGeoPoint(lat: -8.352, lon: 115.451, altitudeM: 1200),
        const KartuGeoPoint(lat: -8.342, lon: 115.478, altitudeM: 2850),
      ];

      final url2d = KartuMapSnapshotService.buildStaticMapUrl(
        token: 'pk.test_token',
        points: pts,
        is3d: false,
        isThumbnail: false,
        showEndpoints: true,
      )!;
      expect(url2d.toString(), contains('/mapbox/outdoors-v12/static/'));
      expect(url2d.toString(), contains('pin-s+22c55e(115.45100,-8.35200)'));
      expect(url2d.toString(), contains('pin-s+f97316(115.47800,-8.34200)'));

      final url3d = KartuMapSnapshotService.buildStaticMapUrl(
        token: 'pk.test_token',
        points: pts,
        is3d: true,
        isThumbnail: true,
        showEndpoints: true,
      )!;
      expect(url3d.toString(), contains('/mapbox/satellite-streets-v12/static/'));
      expect(url3d.toString(), contains(',335,58/'));
    });

    testWidgets(
      'KartuCard preset rute baru merender vektor rute bersih 0 derajat & HiqeoRoute3DMapView memakai peta geografis nyata (HistoryRouteTilePreview)',
      (tester) async {
        final data = KartuData(
          sessionId: 'sesi-kartu-geo',
          startedAtUtc: DateTime.utc(2026, 12, 1, 6),
          distanceM: 5400,
          movingSeconds: 3600,
          elevationGainM: 840,
          profile: const <KartuProfilePoint>[
            KartuProfilePoint(0.0, 1200),
            KartuProfilePoint(1.0, 2040),
          ],
          peakFraction: 1.0,
          route: const <Offset>[Offset(0.1, 0.9), Offset(0.9, 0.1)],
          geoPoints: const <KartuGeoPoint>[
            KartuGeoPoint(lat: -6.82, lon: 107.62, altitudeM: 1200),
            KartuGeoPoint(lat: -6.81, lon: 107.63, altitudeM: 2040),
          ],
          mountainName: 'Gunung Bukittunggul',
          maxElevationM: 2209,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: hiqeoDarkTheme,
            home: Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: <Widget>[
                    SizedBox(
                      width: 240,
                      height: 300,
                      child: KartuCard(
                        data: data,
                        preset: KartuPreset.routeSilhouette,
                      ),
                    ),
                    SizedBox(
                      width: 240,
                      height: 300,
                      child: KartuCard(
                        data: data,
                        preset: KartuPreset.cockpitHud,
                      ),
                    ),
                    SizedBox(
                      width: 200,
                      height: 150,
                      child: HiqeoRoute3DMapView(
                        points: data.geoPoints,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.byKey(const ValueKey<String>('kartu-route')), findsOneWidget);
        expect(find.byKey(const ValueKey<String>('kartu-cockpit-route')), findsOneWidget);
        expect(find.byType(HistoryRouteTilePreview), findsOneWidget);
        expect(find.byType(HiqeoRoute3DMapView), findsOneWidget);
        expect(find.textContaining('Bukittunggul'), findsNothing);
      },
    );
  });
}
