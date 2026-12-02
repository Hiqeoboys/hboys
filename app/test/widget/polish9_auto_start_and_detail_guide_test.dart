import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geo_utils/geo_utils.dart';
import 'package:go_router/go_router.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/map/application/map_track_source.dart';
import 'package:nama_app/features/map/application/offline_map_service.dart';
import 'package:nama_app/features/map/domain/map_package.dart';
import 'package:nama_app/features/map/domain/mountain_pack_data.dart';
import 'package:nama_app/features/map/presentation/map_page.dart';
import 'package:nama_app/features/map/presentation/widgets/trail_map_bottom_panel.dart';
import 'package:nama_app/features/onboarding/permission_service.dart';
import 'package:nama_app/features/preparation/application/packing_list_store.dart';
import 'package:nama_app/features/preparation/presentation/siap_naik_page.dart';
import 'package:nama_app/features/safety/domain/emergency_contact.dart';
import 'package:nama_app/features/tracking/application/active_hike_session_store.dart';
import 'package:nama_app/features/tracking/application/tracking_controller.dart';
import 'package:nama_app/features/tracking/domain/track_point.dart';
import 'package:nama_app/features/trails/domain/gpx_trail_parser.dart';
import 'package:nama_app/infrastructure/location/shared_location_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/location_fakes.dart';

class _TestPermissionService extends PermissionService {
  _TestPermissionService({
    this.gpsEnabled = true,
    this.whileInUse = true,
    this.always = true,
  });

  bool gpsEnabled;
  bool whileInUse;
  bool always;

  @override
  Future<PermissionReport> check() async => PermissionReport(
        notificationGranted: true,
        locationWhileInUse: whileInUse,
        locationAlways: always,
        locationServiceEnabled: gpsEnabled,
        preciseLocation: whileInUse || always,
        ignoringBatteryOptimizations: true,
      );
}

class _FakeOfflineMapService implements OfflineMapService {
  @override
  Future<OfflineRegionStatus> regionStatus(MountainMapPackage package) async =>
      OfflineRegionStatus.missing;

  @override
  Future<OfflineEstimate> estimate(MountainMapPackage package) async =>
      const OfflineEstimate(
        transferBytes: 1024,
        storageBytes: 2048,
        errorMargin: 0.1,
      );

  @override
  Future<void> download(
    MountainMapPackage package, {
    required void Function(OfflineProgress progress) onProgress,
  }) async {}
}

class _EmptyTrackSource implements MapTrackSource {
  @override
  Future<MapTrackSnapshot> load() async => const MapTrackSnapshot(
        points: <TrackPoint>[],
        latestPoint: null,
      );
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

  testWidgets(
    'SiapNaikPage slider mengirim autoStartTracking=true, allowStartAscent=true, dan initialDirection=ascent ke /peta/jalur',
    (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final planStore = GroupHikePlanStore();
      await planStore.setSoloPlan(
        const SoloHikePlan(
          mountainId: 'ciremai',
          mountainName: 'Gunung Ciremai',
          trailId: 'ciremai_apuy',
          trailName: 'Via Apuy',
        ),
      );

      Map<String, dynamic>? capturedExtra;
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
            builder: (_, state) {
              capturedExtra = state.extra as Map<String, dynamic>?;
              return const Scaffold(body: Text('MapRouteTarget'));
            },
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp.router(
          theme: hiqeoDarkTheme,
          routerConfig: router,
        ),
      );
      await tester.pumpAndSettle();

      final sliderFinder = find.byKey(const ValueKey<String>('siap-naik-mulai'));
      await tester.scrollUntilVisible(
        sliderFinder,
        250.0,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(sliderFinder);
      await tester.pumpAndSettle();
      await tester.drag(sliderFinder, const Offset(340, 0));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('siap-naik-packing-continue')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      expect(find.text('MapRouteTarget'), findsOneWidget);
      expect(capturedExtra, isNotNull);
      expect(capturedExtra!['autoStartTracking'], isTrue);
      expect(capturedExtra!['allowStartAscent'], isTrue);
      expect(capturedExtra!['initialDirection'], ActiveHikeMode.ascent);
    },
  );

  testWidgets(
    'MapPage(autoStartTracking: true) langsung masuk mode tracking aktif tanpa tombol Naik/Turun atau Info Gunung di menu',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var startCalls = 0;
      TrackingController.instance.startOverride = () async {
        startCalls++;
        TrackingController.instance.setRecordingForTesting(recording: true);
        return true;
      };

      final backend = FakeForegroundBackend();
      final loc = SharedLocationService(
        backend: backend,
        recordingFeed: FakeRecordingFeed(),
      );
      addTearDown(loc.dispose);

      final basePack = MountainPackData.createDefaultPacks()
          .firstWhere((p) => p.id == 'ciremai')
          .package;
      final baseTrail = basePack.trails.first;
      final trail = MapTrail(
        id: baseTrail.id,
        name: baseTrail.name,
        source: baseTrail.source,
        verified: baseTrail.verified,
        points: const <LatLng>[],
        distanceM: baseTrail.distanceM,
        elevationGainM: baseTrail.elevationGainM,
        maxElevationM: baseTrail.maxElevationM,
        gpxAssetPath: null,
      );
      final pack = MountainMapPackage(
        id: basePack.id,
        name: basePack.name,
        version: basePack.version,
        dataDateUtc: basePack.dataDateUtc,
        verified: basePack.verified,
        offline: basePack.offline,
        trails: <MapTrail>[trail],
        province: basePack.province,
        elevationM: basePack.elevationM,
        sizeMb: basePack.sizeMb,
        gpxAssetPath: null,
      );
      final xml = File('assets/gpx/CIREMAI VIA APUY.gpx').readAsStringSync();
      final gpxRoute = parseGpxXmlString(
        xml,
        id: trail.id,
        defaultName: trail.name,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: hiqeoDarkTheme,
          home: MapPage(
            initialPackage: pack,
            initialTrail: trail,
            allowStartAscent: true,
            autoStartTracking: true,
            mapboxToken: '',
            locationService: loc,
            catalogLoader: () async =>
                MapPackageCatalog(<MountainMapPackage>[pack]),
            gpxRouteLoader: () async => gpxRoute,
            offlineService: _FakeOfflineMapService(),
            trackSource: _EmptyTrackSource(),
            permissionService: _TestPermissionService(),
          ),
        ),
      );

      // Bahkan pada frame awal sebelum post-frame async selesai, panel Naik/Turun
      // tidak boleh berkedip muncul saat autoStartTracking == true.
      expect(
        find.byKey(const ValueKey<String>('map-active-hud-card')),
        findsOneWidget,
      );
      expect(find.byType(TrailMapBottomPanel), findsNothing);
      expect(find.byKey(const ValueKey<String>('map-ascent-button')), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('map-descent-button')),
        findsNothing,
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(startCalls, 1);
      expect(TrackingController.instance.isRecording, isTrue);
      expect(
        find.byKey(const ValueKey<String>('map-active-hud-card')),
        findsOneWidget,
      );
      expect(find.text('Next: Pos 1'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('map-ascent-button')), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('map-descent-button')),
        findsNothing,
      );

      // Buka menu kontrol kanan -> tombol (i) Info Gunung sudah dihapus.
      await tester.tap(
        find.byKey(const ValueKey<String>('map-menu-toggle')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      expect(
        find.byKey(const ValueKey<String>('map-compass-button')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('map-directions-button')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('map-mountain-info-menu-button')),
        findsNothing,
      );
      expect(find.bySemanticsLabel('Info Gunung'), findsNothing);
    },
  );

  testWidgets(
    'MapPage(autoStartTracking: true) menangani izin GPS ditolak tanpa crash dan tanpa menampilkan tombol Naik/Turun',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      TrackingController.instance.startOverride = () async {
        TrackingController.instance.setRecordingForTesting(recording: true);
        return true;
      };

      final backend = FakeForegroundBackend();
      final loc = SharedLocationService(
        backend: backend,
        recordingFeed: FakeRecordingFeed(),
      );
      addTearDown(loc.dispose);

      final pack = MountainPackData.createDefaultPacks()
          .firstWhere((p) => p.id == 'ciremai')
          .package;

      final perm = _TestPermissionService(
        gpsEnabled: false,
        whileInUse: false,
        always: false,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: hiqeoLightTheme,
          home: MapPage(
            initialPackage: pack,
            initialTrail: pack.trails.first,
            allowStartAscent: true,
            autoStartTracking: true,
            mapboxToken: '',
            locationService: loc,
            catalogLoader: () async =>
                MapPackageCatalog(<MountainMapPackage>[pack]),
            gpxRouteLoader: () async => null,
            offlineService: _FakeOfflineMapService(),
            trackSource: _EmptyTrackSource(),
            permissionService: perm,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey<String>('map-inplace-permission-overlay')),
        findsOneWidget,
      );
      expect(find.byType(TrailMapBottomPanel), findsNothing);
      expect(find.byKey(const ValueKey<String>('map-ascent-button')), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('map-descent-button')),
        findsNothing,
      );

      // Saat izin & GPS diberikan, tracking otomatis dimulai.
      perm.whileInUse = true;
      perm.gpsEnabled = true;
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        find.byKey(const ValueKey<String>('map-inplace-permission-overlay')),
        findsNothing,
      );
      expect(TrackingController.instance.isRecording, isTrue);
      expect(
        find.byKey(const ValueKey<String>('map-active-hud-card')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'MapPage(autoStartTracking: false) tetap menampilkan kartu pra-tracking Naik & Turun tanpa Info Gunung',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final backend = FakeForegroundBackend();
      final loc = SharedLocationService(
        backend: backend,
        recordingFeed: FakeRecordingFeed(),
      );
      addTearDown(loc.dispose);

      final basePack = MountainPackData.createDefaultPacks()
          .firstWhere((p) => p.id == 'ciremai')
          .package;
      final pack = MountainMapPackage(
        id: 'agung',
        name: 'Gunung Agung',
        province: 'Bali',
        version: basePack.version,
        dataDateUtc: basePack.dataDateUtc,
        verified: basePack.verified,
        trails: basePack.trails,
        offline: basePack.offline,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: hiqeoDarkTheme,
          home: MapPage(
            initialPackage: pack,
            initialTrail: pack.trails.first,
            allowStartAscent: true,
            autoStartTracking: false,
            mapboxToken: '',
            locationService: loc,
            catalogLoader: () async =>
                MapPackageCatalog(<MountainMapPackage>[pack]),
            gpxRouteLoader: () async => null,
            offlineService: _FakeOfflineMapService(),
            trackSource: _EmptyTrackSource(),
            permissionService: _TestPermissionService(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.byType(TrailMapBottomPanel), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('map-ascent-button')), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('map-descent-button')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('map-mountain-info-button')),
        findsNothing,
      );
      expect(find.text('Gunung Agung'), findsOneWidget);
    },
  );
}
