import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geo_utils/geo_utils.dart';
import 'package:nama_app/core/utils/clock.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/auth/application/account_controller.dart';
import 'package:nama_app/features/auth/domain/auth_service.dart';
import 'package:nama_app/features/auth/domain/profile_repository.dart';
import 'package:nama_app/features/map/presentation/widgets/map_compass_card.dart';
import 'package:nama_app/features/profile/domain/profile_summary.dart';
import 'package:nama_app/features/tracking/application/active_hike_session_store.dart';
import 'package:nama_app/features/tracking/application/hike_sync_outbox_worker.dart';
import 'package:nama_app/features/tracking/application/tracking_controller.dart';
import 'package:nama_app/features/tracking/application/tracking_runtime.dart'
    show TrackingAccess;
import 'package:nama_app/features/tracking/application/tracking_status.dart';
import 'package:nama_app/features/tracking/domain/track_point.dart';
import 'package:nama_app/features/tracking/domain/tracking_session.dart';
import 'package:nama_app/features/trails/application/recovery_guidance_service.dart';
import 'package:nama_app/features/trails/domain/guidance_config.dart';
import 'package:nama_app/features/trails/domain/guidance_state.dart';
import 'package:nama_app/features/trails/domain/track_route.dart';
import 'package:nama_app/infrastructure/auth/active_account_scope.dart';
import 'package:nama_app/infrastructure/cache/offline_account_cache.dart';
import 'package:nama_app/infrastructure/database/database_connection.dart';
import 'package:nama_app/infrastructure/database/repositories/drift_tracking_repository.dart';
import 'package:nama_app/infrastructure/location/shared_location_service.dart';
import 'package:nama_app/infrastructure/power/power_profile_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/account_fakes.dart';
import '../support/location_fakes.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    ActiveAccountScope.setActiveUserId(null);
    TrackingController.instance.setRecordingForTesting(recording: false);
  });

  tearDown(() {
    ActiveAccountScope.setActiveUserId(null);
    TrackingController.instance.setRecordingForTesting(recording: false);
  });

  group('Item 1: ActiveHikeSessionStore persistence & ownership', () {
    test('save/load/clear menyimpan status pendakian dan mode turun dengan ketat',
        () async {
      final store = ActiveHikeSessionStore();
      final startedAt = DateTime.utc(2026, 11, 24, 6, 30);

      final saved = ActiveHikeSession(
        isActiveHike: true,
        mountainId: 'semeru',
        mountainName: 'Gunung Semeru',
        routeId: 'semeru_ranu_pani',
        trailName: 'Via Ranu Pani',
        gpxAssetPath: 'assets/gpx/SEMERU VIA RANU PANI.gpx',
        mode: ActiveHikeMode.ascent,
        startedAtUtc: startedAt,
        isRecording: true,
        allowStartAscent: true,
        ownerUserId: 'user-a',
      );
      await store.save(saved);

      // Re-open with a fresh instance simulating cold start / OS kill
      final coldStartStore = ActiveHikeSessionStore();
      final loaded = await coldStartStore.load(expectedOwnerUserId: 'user-a');
      expect(loaded, isNotNull);
      expect(loaded!.isActiveHike, isTrue);
      expect(loaded.mountainId, 'semeru');
      expect(loaded.routeId, 'semeru_ranu_pani');
      expect(loaded.gpxAssetPath, 'assets/gpx/SEMERU VIA RANU PANI.gpx');
      expect(loaded.mode, ActiveHikeMode.ascent);
      expect(loaded.startedAtUtc, startedAt);
      expect(loaded.isRecording, isTrue);

      // Isolasi akun: akun berbeda tidak membuka sesi milik user-a
      expect(
        await coldStartStore.load(expectedOwnerUserId: 'user-b'),
        isNull,
      );

      // Clear menghapus state aktif
      await coldStartStore.clear();
      expect(await coldStartStore.load(expectedOwnerUserId: 'user-a'), isNull);
    });
  });

  group('Item 2: Offline-first save & outbox sync worker', () {
    test('menyimpan lokal pending lalu push idempoten saat online tanpa menghapus copy lokal',
        () async {
      final db = openInMemoryAppDatabase();
      final repo = DriftTrackingRepository(db);
      addTearDown(() async {
        repo.disposeDatabaseRegistration();
        await db.close();
      });

      ActiveAccountScope.setActiveUserId('hiker-1');
      final uuid = generateLocalUuid();
      final session = TrackingSession(
        id: 'sesi-offline-1',
        startedAtUtc: DateTime.utc(2026, 11, 24, 7, 0),
        endedAtUtc: DateTime.utc(2026, 11, 24, 9, 15),
        mountainId: 'gede',
        mountainName: 'Gunung Gede',
        trailName: 'Via Putri',
        trailId: 'gede_putri',
        distanceM: 3200,
        movingSeconds: 5400,
        elevationGainM: 640,
        elevationLossM: 120,
        status: TrackingSessionStatus.completed,
        reachedSummit: true,
        localUuid: uuid,
        syncStatus: TrackingSession.syncStatusPending,
      );
      await repo.saveSession(session);
      await repo.addPoint(
        session.id,
        TrackPoint(
          lat: -6.78,
          lon: 106.98,
          timestampUtc: DateTime.utc(2026, 11, 24, 7, 1),
          accuracyM: 6,
          altitudeM: 2100,
        ),
      );

      // Terbaca langsung offline di Riwayat & Statistik Profil
      final localSessions = await repo.watchSessions().first;
      expect(localSessions, hasLength(1));
      expect(localSessions.first.effectiveLocalUuid, uuid);
      expect(localSessions.first.syncStatus, TrackingSession.syncStatusPending);
      expect(isMeaningfulCompletedSession(localSessions.first), isTrue);
      expect(ProfileSummary.fromSessions(localSessions).hikeCount, 1);

      // Saat offline: outbox tidak mengirim & tetap pending
      var isOnline = false;
      final uploadedIds = <String>[];
      var shouldFailServer = false;
      final connectivityCtrl =
          StreamController<List<ConnectivityResult>>.broadcast();
      addTearDown(connectivityCtrl.close);

      final worker = HikeSyncOutboxWorker(
        repository: repo,
        connectivityStream: connectivityCtrl.stream,
        checkConnectivity: () async => isOnline
            ? const <ConnectivityResult>[ConnectivityResult.wifi]
            : const <ConnectivityResult>[ConnectivityResult.none],
        remoteUpsert: (s, pts) async {
          if (shouldFailServer) throw StateError('server glitch');
          uploadedIds.add(s.effectiveLocalUuid);
        },
      );
      addTearDown(worker.dispose);
      worker.startConnectivityAutoSync();

      expect(await worker.flushPending(), 0);
      expect(uploadedIds, isEmpty);

      // Online tapi error server -> tetap pending
      isOnline = true;
      shouldFailServer = true;
      expect(await worker.flushPending(), 0);
      expect(await repo.pendingSyncSessions(), hasLength(1));

      // Transisi reconnect sukses -> auto push idempoten & tandai synced
      shouldFailServer = false;
      connectivityCtrl.add(const <ConnectivityResult>[ConnectivityResult.wifi]);
      await pumpEventQueue(times: 20);

      expect(uploadedIds, <String>[uuid]);
      expect(await repo.pendingSyncSessions(), isEmpty);

      // Flush ulang tidak menduplikasi push, dan copy lokal TETAP utuh
      expect(await worker.flushPending(), 0);
      expect(uploadedIds, hasLength(1));
      final retained = await repo.watchSessions().first;
      expect(retained, hasLength(1));
      expect(retained.first.syncStatus, TrackingSession.syncStatusSynced);
    });
  });

  group('Item 3: Trail Route tetap memakai fix GPS valid terakhir saat diam', () {
    test('tidak kembali ke Mencari sinyal GPS meski diam > 20 detik', () async {
      final t0 = DateTime.utc(2026, 11, 24, 8, 0);
      final clock = FakeClock(t0);
      final backend = FakeForegroundBackend(access: TrackingAccess.whileInUse);
      final feed = FakeRecordingFeed();
      final location = SharedLocationService(
        backend: backend,
        recordingFeed: feed,
        clock: clock,
        maxFixAge: const Duration(seconds: 10),
      );
      addTearDown(location.dispose);

      final route = TrackRoute.fromPoints(
        id: 'r1',
        name: 'Jalur Uji',
        points: const <TrackRoutePoint>[
          TrackRoutePoint(lat: -7.5000, lon: 110.4000, ele: 1000),
          TrackRoutePoint(lat: -7.4950, lon: 110.4050, ele: 1200),
        ],
      );
      final service = RecoveryGuidanceService(
        locationService: location,
        clock: clock,
        config: const GuidanceConfig(staleFixSeconds: 10),
      );
      addTearDown(service.dispose);

      final lease = location.acquire();
      addTearDown(lease.release);
      await pumpEventQueue();

      // Fix awal diterima pada t0 -> seed awal saat Mulai pendakian
      final initialFix = TrackPoint(
        lat: -7.5000,
        lon: 110.4000,
        timestampUtc: t0,
        accuracyM: 6,
      );
      location.seedInitialFix(initialFix);
      service.seedInitialFix(initialFix);

      // Berhenti diam selama 45 detik (melebihi staleFixSeconds=10s & maxFixAge=10s)
      clock.advance(const Duration(seconds: 45));
      service.start(route, initialFix: initialFix);
      await pumpEventQueue();

      expect(service.currentState, isA<GuidanceOnRoute>());
      expect(location.lastValidPoint, isNotNull);

      // Mulai rekaman sebelum ada titik baru -> RecordingLocationFeed returns null
      feed.update(recording: true, latest: null);
      await pumpEventQueue();

      // Posisi valid terakhir tetap dipertahankan, TIDAK berubah ke waitingGps
      expect(service.currentState, isA<GuidanceOnRoute>());

      // Jika layanan GPS benar-benar dimatikan -> baru melapor needsLocation
      backend.access = TrackingAccess.serviceDisabled;
      await location.refresh();
      await pumpEventQueue();
      expect(
        service.currentState,
        const GuidanceUnavailable(GuidanceUnavailableReason.needsLocation),
      );
    });
  });

  group('Item 4: Compass card sensor, cardinal Indonesia, & stream disposal', () {
    test('memformat cardinal Indonesia dan sudut terpendek melewati Utara', () {
      expect(normalizeCompassHeading(-10), 350);
      expect(shortestHeadingDelta(355, 5), 10);
      expect(shortestHeadingDelta(5, 355), -10);
      expect(indonesianCardinalShort(0), 'U');
      expect(indonesianCardinalShort(45), 'TL');
      expect(indonesianCardinalShort(90), 'T');
      expect(indonesianCardinalShort(135), 'TG');
      expect(indonesianCardinalShort(180), 'S');
      expect(indonesianCardinalShort(225), 'BD');
      expect(indonesianCardinalShort(270), 'B');
      expect(indonesianCardinalShort(315), 'BL');
      expect(indonesianCardinalFull(45), 'Timur Laut');
    });

    testWidgets('MapCompassCard menampilkan arah real-time & dispose stream saat ditutup',
        (tester) async {
      var cancelled = false;
      late final StreamController<CompassEvent> ctrl;
      ctrl = StreamController<CompassEvent>.broadcast(
        onCancel: () {
          cancelled = true;
        },
      );
      addTearDown(ctrl.close);

      await tester.pumpWidget(
        MaterialApp(
          theme: hiqeoLightTheme,
          home: Scaffold(
            body: MapCompassCard(
              compassEvents: ctrl.stream,
              onClose: () {},
              userPoint: TrackPoint(
                lat: -7.5000,
                lon: 110.4000,
                timestampUtc: DateTime.utc(2026, 11, 24, 8),
                accuracyM: 5,
              ),
              destinationPoint: const LatLng(-7.4900, 110.4000),
              destinationLabel: 'Puncak',
            ),
          ),
        ),
      );
      expect(find.text('Membaca sensor kompas...'), findsOneWidget);

      ctrl.add(CompassEvent.fromList(<double>[90.0, 90.0, 5.0]));
      await tester.pump();
      expect(find.text('Menghadap Timur'), findsOneWidget);
      expect(find.textContaining('Puncak 0° U'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(cancelled, isTrue);
    });
  });

  group('Item 7: Live moving timer single source of truth', () {
    test('setRecordingForTesting menyinkronkan liveMovingSecondsNotifier', () {
      final status = TrackingStatus(
        sessionId: 's-timer',
        sessionStatus: TrackingSessionStatus.active,
        startedAtUtc: DateTime.utc(2026, 11, 24, 6),
        distanceM: 1200,
        movingSeconds: 185,
        elapsedSeconds: 210,
        elevationGainM: 150,
        elevationLossM: 10,
        isMoving: true,
        pointCount: 15,
        profile: PowerProfile.normal,
      );
      TrackingController.instance.setRecordingForTesting(
        recording: true,
        status: status,
      );
      expect(TrackingController.instance.liveMovingSeconds, 185);
      expect(TrackingController.instance.liveElapsedSeconds, 210);
    });
  });

  group('Item 8: Offline account persistence & relokasi avatar', () {
    test('profil & foto lokal bertahan saat offline dan tidak memicu onboarding ulang',
        () async {
      final tempDir =
          await Directory.systemTemp.createTemp('hiqeo_offline_acc_test');
      addTearDown(() async {
        if (tempDir.existsSync()) await tempDir.delete(recursive: true);
      });
      final avatarSubDir = Directory(
        '${tempDir.path}${Platform.pathSeparator}avatar_cache',
      )..createSync(recursive: true);
      final avatarFile = File(
        '${avatarSubDir.path}${Platform.pathSeparator}u1_avatar.img',
      )..writeAsBytesSync(<int>[1, 2, 3, 4]);

      final db = openInMemoryAppDatabase();
      final cache = SqliteOfflineAccountCache(
        database: db,
        avatarDirResolver: () async => tempDir,
      );
      addTearDown(() async {
        await db.close();
      });

      final completeProfile = UserProfile(
        userId: 'u-offline-1',
        username: 'pendaki_sejati',
        fullName: 'Raka Pratama',
        avatarUrl: 'https://cdn.example.com/u1.webp',
        // Simulasikan path kontainer iOS lama yang sudah berubah UUID, namun nama filenya sama
        localAvatarPath: '/old/container/uuid/avatar_cache/u1_avatar.img',
        email: 'raka@gmail.com',
        publicKeyBase64: base64Encode(List<int>.filled(32, 7)),
        isProfileComplete: true,
      );
      await cache.writeProfile(completeProfile);

      final hydrated = await cache.readProfile('u-offline-1');
      expect(hydrated, isNotNull);
      expect(hydrated!.fullName, 'Raka Pratama');
      expect(hydrated.username, 'pendaki_sejati');
      expect(hydrated.localAvatarPath, avatarFile.path);
      expect(hydrated.isProfileComplete, isTrue);

      // Uji AccountController saat transisi online -> offline: tidak tertimpa Google fallback
      final auth = FakeAuthService(
        currentUser: const AuthUser(
          id: 'u-offline-1',
          email: 'raka@gmail.com',
          displayName: 'Google Raw Name',
          avatarUrl: 'https://lh3.googleusercontent.com/raw.jpg',
          provider: AuthProviderKind.google,
        ),
      );
      final repo = FakeProfileRepository()..current = completeProfile;
      final connectivityCtrl = StreamController<bool>.broadcast();
      addTearDown(connectivityCtrl.close);
      addTearDown(auth.close);

      final ctrl = AccountController(
        authService: auth,
        profileRepository: repo,
        keyDirectory: FakeKeyDirectory(),
        identity: FakeIdentity(Uint8List.fromList(List<int>.filled(32, 7))),
        cache: cache,
        connectivityStream: connectivityCtrl.stream,
      );
      addTearDown(ctrl.dispose);
      ctrl.initialize();
      await pumpEventQueue(times: 20);

      connectivityCtrl.add(false);
      await pumpEventQueue(times: 10);

      expect(ctrl.isOnline, isFalse);
      expect(ctrl.needsProfileOnboarding, isFalse);
      expect(ctrl.profile?.fullName, 'Raka Pratama');
      expect(ctrl.profile?.username, 'pendaki_sejati');
      expect(ctrl.profile?.avatarUrl, 'https://cdn.example.com/u1.webp');
    });
  });
}
