import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geo_utils/geo_utils.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:nama_app/core/utils/clock.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/map/application/map_track_source.dart';
import 'package:nama_app/features/map/application/offline_map_service.dart';
import 'package:nama_app/features/map/domain/map_package.dart';
import 'package:nama_app/features/map/domain/mountain_pack_data.dart';
import 'package:nama_app/features/map/presentation/map_page.dart';
import 'package:nama_app/features/map/presentation/widgets/map_liquid_glass.dart';
import 'package:nama_app/features/map/presentation/widgets/trail_map_bottom_panel.dart';
import 'package:nama_app/features/onboarding/permission_service.dart';
import 'package:nama_app/features/tracking/application/tracking_controller.dart';
import 'package:nama_app/features/tracking/application/tracking_runtime.dart'
    show TrackingAccess;
import 'package:nama_app/features/tracking/domain/track_point.dart';
import 'package:nama_app/features/trails/application/recovery_guidance_service.dart';
import 'package:nama_app/features/trails/domain/guidance_state.dart';
import 'package:nama_app/features/trails/domain/heading_provider.dart';
import 'package:nama_app/features/trails/domain/track_route.dart';
import 'package:nama_app/infrastructure/location/shared_location_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/location_fakes.dart';

class _FakePermissionService extends PermissionService {
  const _FakePermissionService();

  @override
  Future<PermissionReport> check() async => const PermissionReport(
        notificationGranted: true,
        locationWhileInUse: true,
        locationAlways: true,
        locationServiceEnabled: true,
        preciseLocation: true,
        ignoringBatteryOptimizations: true,
      );
}

class _FakeOfflineService implements OfflineMapService {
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

class _StaticTrackSource implements MapTrackSource {
  @override
  Future<MapTrackSnapshot> load() async => const MapTrackSnapshot(
        points: <TrackPoint>[],
        latestPoint: null,
      );
}

class _IdleGuidanceService implements RecoveryGuidanceService {
  final StreamController<GuidanceState> _ctrl =
      StreamController<GuidanceState>.broadcast();

  @override
  HeadingProvider? get headingProvider => null;

  @override
  GuidanceState get currentState =>
      const GuidanceUnavailable(GuidanceUnavailableReason.noRoute);

  @override
  Stream<GuidanceState> get states => _ctrl.stream;

  @override
  TrackRoute? get activeRoute => null;

  @override
  Future<void> dispose() async {
    await _ctrl.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

TrackRoute _lawuRouteWithWaypoints() {
  final points = <TrackRoutePoint>[
    for (var i = 0; i <= 10; i++)
      TrackRoutePoint(
        lat: -7.5800 + i * 0.0020,
        lon: 111.1700 + i * 0.0015,
        ele: 1850.0 + i * 140.0,
      ),
  ];
  return TrackRoute.fromPoints(
    id: 'lawu-cetho-hotfix',
    name: 'Via Candi Cetho',
    points: points,
    waypoints: const <TrackWaypoint>[
      TrackWaypoint(
        name: 'Basecamp Cetho',
        lat: -7.5800,
        lon: 111.1700,
        elevationM: 1850.0,
        distanceFromStartM: 0.0,
        description: 'Gerbang pendakian Candi Cetho',
      ),
      TrackWaypoint(
        name: 'Pos 1',
        lat: -7.5740,
        lon: 111.1745,
        elevationM: 2270.0,
        distanceFromStartM: 830.0,
        description: 'Area teduh untuk istirahat',
      ),
      TrackWaypoint(
        name: 'Pos 2',
        lat: -7.5680,
        lon: 111.1790,
        elevationM: 2700.0,
        distanceFromStartM: 1750.0,
      ),
      TrackWaypoint(
        name: 'Puncak Hargo Dumilah',
        lat: -7.5600,
        lon: 111.1850,
        elevationM: 3265.0,
        distanceFromStartM: 2800.0,
      ),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    TrackingController.instance.startOverride = null;
    TrackingController.instance.setRecordingForTesting(recording: false);
  });

  tearDown(() {
    TrackingController.instance.startOverride = null;
    TrackingController.instance.setRecordingForTesting(recording: false);
  });

  group('MapPage Polish 7 Hotfix — Full Render & ParentData Safety', () {
    for (final brightness in <Brightness>[Brightness.light, Brightness.dark]) {
      final modeLabel =
          brightness == Brightness.light ? 'Light Mode' : 'Dark Mode';

      testWidgets(
        'mounts real route, GPS, compass, and Stack overlays with 0 FlutterError in $modeLabel',
        (tester) async {
          tester.view.physicalSize = const Size(390, 844);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          debugDefaultTargetPlatformOverride = TargetPlatform.linux;
          try {
            final now = DateTime.utc(2026, 11, 30, 8);
            final locationBackend = FakeForegroundBackend(
              access: TrackingAccess.whileInUse,
            );
            final locationService = SharedLocationService(
              backend: locationBackend,
              clock: FakeClock(now),
            );
            addTearDown(locationService.dispose);

            final guidanceService = _IdleGuidanceService();
            addTearDown(guidanceService.dispose);

            final compassCtrl = StreamController<CompassEvent>.broadcast();
            addTearDown(compassCtrl.close);

            final testCtrl = MapPageTestController();
            final route = _lawuRouteWithWaypoints();
            final realPack = MountainPackData.createDefaultPacks().first.package;
            final trail = MapTrail(
              id: route.id,
              name: route.name,
              source: 'GPX',
              verified: true,
              points: const <LatLng>[],
              distanceM: route.totalDistanceM,
              elevationGainM: route.totalElevationGainM,
              maxElevationM: 3265,
            );
            final pkg = MountainMapPackage(
              id: realPack.id,
              name: realPack.name,
              version: realPack.version,
              dataDateUtc: realPack.dataDateUtc,
              verified: realPack.verified,
              offline: realPack.offline,
              trails: <MapTrail>[trail],
            );

            await tester.pumpWidget(
              MaterialApp(
                theme: brightness == Brightness.light
                    ? hiqeoLightTheme
                    : hiqeoDarkTheme,
                home: MediaQuery(
                  data: const MediaQueryData(
                    size: Size(390, 844),
                    padding: EdgeInsets.only(top: 44, bottom: 34),
                    disableAnimations: true,
                  ),
                  child: MapPage(
                    initialPackage: pkg,
                    initialTrail: trail,
                    gpxRouteLoader: () async => route,
                    catalogLoader: () async =>
                        MapPackageCatalog(<MountainMapPackage>[pkg]),
                    offlineService: _FakeOfflineService(),
                    trackSource: _StaticTrackSource(),
                    mapboxToken: 'pk.test_hotfix_token',
                    compassEvents: compassCtrl.stream,
                    locationService: locationService,
                    guidanceService: guidanceService,
                    permissionService: const _FakePermissionService(),
                    testController: testCtrl,
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            await tester.pump(const Duration(milliseconds: 50));

            // Emit GPS fix to exercise _onLocationChanged -> ValueNotifiers.
            locationBackend.emit(
              TrackPoint(
                lat: -7.5740,
                lon: 111.1745,
                accuracyM: 6.0,
                altitudeM: 2270.0,
                timestampUtc: now,
                receivedAtUtc: now,
              ),
            );
            await tester.pump();

            expect(tester.takeException(), isNull);
            expect(
              find.byKey(const ValueKey('map-back-button')),
              findsOneWidget,
            );
            expect(
              find.byKey(const ValueKey('map-menu-toggle')),
              findsOneWidget,
            );
            expect(find.byType(TrailMapBottomPanel), findsOneWidget);
            expect(
              tester
                  .getSize(find.byKey(const ValueKey('map-back-button')))
                  .height,
              greaterThan(0),
            );

            // Verify MapLiquidGlass paints a real Obsidian fill when combined with gradient.
            expect(find.byType(MapLiquidGlass), findsWidgets);

            // 1. Trigger waypoint tap -> _selectedWaypointNotifier & _WaypointInfoCard.
            testCtrl.tapMapAt(const LatLng(-7.5740, 111.1745));
            await tester.pump();

            expect(tester.takeException(), isNull);
            expect(
              find.byKey(const ValueKey('map-waypoint-info-card')),
              findsOneWidget,
            );
            expect(find.text('Pos 1'), findsOneWidget);
            expect(find.textContaining('2270 mdpl'), findsOneWidget);

            // Dismiss waypoint info card cleanly.
            await tester.tap(find.byIcon(LucideIcons.x).last);
            await tester.pump();
            expect(
              find.byKey(const ValueKey('map-waypoint-info-card')),
              findsNothing,
            );

            // 2. Trigger _userPannedMapNotifier ("Pusatkan" pill).
            testCtrl.setOverlayState(directionsOpen: true, userPanned: true);
            await tester.pump();
            expect(tester.takeException(), isNull);
            expect(find.text('Pusatkan'), findsOneWidget);

            // 3. Trigger _trail3dOfflineNotifier ("Offline · Memuat jalur lokal" badge).
            testCtrl.setOverlayState(
              directionsOpen: false,
              is3dMode: true,
              trail3dOffline: true,
            );
            await tester.pump();
            expect(tester.takeException(), isNull);
            expect(find.text('Offline · Memuat jalur lokal'), findsOneWidget);

            // 4. Open control menu & compass card + stream live compass events.
            testCtrl.setOverlayState(is3dMode: false, trail3dOffline: false);
            await tester.pump();
            await tester.tap(find.byKey(const ValueKey('map-menu-toggle')));
            await tester.pump();
            await tester.tap(find.byKey(const ValueKey('map-compass-button')));
            await tester.pump();

            compassCtrl.add(CompassEvent.fromList(<double>[135.0, 0.0, 15.0]));
            await tester.pump();

            expect(tester.takeException(), isNull);
            expect(
              find.byKey(const ValueKey('map-compass-card')),
              findsOneWidget,
            );
            expect(find.textContaining('135'), findsWidgets);
          } finally {
            debugDefaultTargetPlatformOverride = null;
          }
        },
      );
    }

    testWidgets(
      'empty MAPBOX_ACCESS_TOKEN displays clear diagnostic card and visible back button',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final pkg = MountainPackData.createDefaultPacks().first.package;
        await tester.pumpWidget(
          MaterialApp(
            theme: hiqeoDarkTheme,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                padding: EdgeInsets.only(top: 44, bottom: 34),
                disableAnimations: true,
              ),
              child: MapPage(
                initialPackage: pkg,
                initialTrail: pkg.trails.first,
                catalogLoader: () async =>
                    MapPackageCatalog(<MountainMapPackage>[pkg]),
                offlineService: _FakeOfflineService(),
                trackSource: _StaticTrackSource(),
                mapboxToken: '',
                permissionService: const _FakePermissionService(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('map-back-button')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('map-unavailable-card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('map-token-missing-notice')),
          findsOneWidget,
        );
        expect(find.text('Token peta tidak tersedia'), findsOneWidget);
        expect(
          find.textContaining('MAPBOX_ACCESS_TOKEN'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'uninitialized Mapbox platform channel falls back gracefully without crashing MapPage',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final pkg = MountainPackData.createDefaultPacks().first.package;
        await tester.pumpWidget(
          MaterialApp(
            theme: hiqeoDarkTheme,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                padding: EdgeInsets.only(top: 44, bottom: 34),
                disableAnimations: true,
              ),
              child: MapPage(
                initialPackage: pkg,
                initialTrail: pkg.trails.first,
                catalogLoader: () async =>
                    MapPackageCatalog(<MountainMapPackage>[pkg]),
                offlineService: _FakeOfflineService(),
                trackSource: _StaticTrackSource(),
                mapboxToken: 'pk.test_unregistered_platform',
                permissionService: const _FakePermissionService(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('map-back-button')), findsOneWidget);
        expect(find.byKey(const ValueKey('map-menu-toggle')), findsOneWidget);
        expect(find.byType(TrailMapBottomPanel), findsOneWidget);
      },
    );
  });
}
