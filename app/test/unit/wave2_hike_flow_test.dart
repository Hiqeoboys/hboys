import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/map/application/map_track_source.dart';
import 'package:nama_app/features/map/application/offline_map_service.dart';
import 'package:nama_app/features/map/domain/map_package.dart';
import 'package:nama_app/features/map/domain/mountain_pack_data.dart';
import 'package:nama_app/features/map/domain/track_geojson.dart';
import 'package:nama_app/features/map/presentation/map_page.dart';
import 'package:nama_app/features/map/presentation/widgets/trail_map_bottom_panel.dart';
import 'package:nama_app/features/onboarding/permission_service.dart';
import 'package:nama_app/features/preparation/application/packing_list_store.dart';
import 'package:nama_app/features/preparation/presentation/siap_naik_page.dart';
import 'package:nama_app/features/tracking/application/tracking_controller.dart';
import 'package:nama_app/features/tracking/application/tracking_runtime.dart'
    show TrackingAccess;
import 'package:nama_app/features/tracking/domain/track_point.dart';
import 'package:nama_app/features/trails/domain/track_route.dart';
import 'package:nama_app/infrastructure/location/shared_location_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestPermissionService extends PermissionService {
  _TestPermissionService({
    this.gpsEnabled = true,
    this.whileInUse = true,
    this.always = true,
  });

  bool gpsEnabled;
  bool whileInUse;
  bool always;
  int requestCoreCalls = 0;
  int openLocationSettingsCalls = 0;

  @override
  Future<PermissionReport> check() async => PermissionReport(
        notificationGranted: true,
        locationWhileInUse: whileInUse,
        locationAlways: always,
        locationServiceEnabled: gpsEnabled,
        preciseLocation: whileInUse || always,
        ignoringBatteryOptimizations: true,
      );

  @override
  Future<PermissionReport> requestCore() async {
    requestCoreCalls++;
    whileInUse = true;
    return check();
  }

  @override
  Future<bool> openLocationSettings() async {
    openLocationSettingsCalls++;
    gpsEnabled = true;
    return true;
  }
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

class _InMemoryForegroundBackend implements ForegroundLocationBackend {
  final StreamController<TrackPoint> _ctrl =
      StreamController<TrackPoint>.broadcast();

  @override
  Future<TrackingAccess> checkAccess() async => TrackingAccess.whileInUse;

  @override
  Future<TrackingAccess> requestAccess() async => TrackingAccess.whileInUse;

  @override
  Stream<TrackPoint> positions() => _ctrl.stream;

  @override
  Future<bool> openLocationSettings() async => true;

  @override
  Future<bool> openAppSettings() async => true;

  void dispose() => unawaited(_ctrl.close());
}

class _NoopRecordingFeed implements RecordingLocationFeed {
  @override
  bool get isRecording => false;

  @override
  Listenable get changes => ValueNotifier<int>(0);

  @override
  Future<TrackPoint?> latestPoint() async => null;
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
    GroupHikePlanStore.setInstanceForTesting(null);
  });

  testWidgets(
      'Req #1: SiapNaikPage menolak masuk ke peta jalur jika peta gunung belum terunduh & tampilkan dialog Unduh peta',
      (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final planStore = GroupHikePlanStore();
    await planStore.setSoloPlan(
      const SoloHikePlan(
        mountainId: 'prau',
        mountainName: 'Gunung Prau',
        trailId: 'prau_patak_banteng',
        trailName: 'Via Patak Banteng',
      ),
    );

    var routePushedToMap = false;
    final router = GoRouter(
      initialLocation: '/siap-naik',
      routes: <RouteBase>[
        GoRoute(
          path: '/siap-naik',
          builder: (_, __) => SiapNaikPage(
            groupHikePlanStore: planStore,
            offlineMapCheck: (_) async => false,
          ),
        ),
        GoRoute(
          path: '/peta/jalur',
          builder: (_, __) {
            routePushedToMap = true;
            return const Scaffold(body: Text('MapOpened'));
          },
        ),
        GoRoute(
          path: '/peta',
          builder: (_, __) {
            routePushedToMap = true;
            return const Scaffold(body: Text('MapList'));
          },
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp.router(
        theme: hiqeoLightTheme,
        routerConfig: router,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Gunung Prau'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('siap-naik-mulai')));
    await tester.pumpAndSettle();

    expect(routePushedToMap, isFalse);
    expect(
      find.byKey(const ValueKey('siap-naik-download-required-dialog')),
      findsOneWidget,
    );
    expect(find.text('Unduh peta gunung dulu'), findsOneWidget);
    expect(find.byKey(const ValueKey('siap-naik-go-download')), findsOneWidget);
  });

  test('Req #2: GeoJSON jalur GPX mengikuti titik asli tanpa garis lurus sintetis',
      () {
    final gpxRoute = TrackRoute.fromPoints(
      id: 'merbabu_selo',
      name: 'Via Selo',
      points: const <TrackRoutePoint>[
        TrackRoutePoint(lat: -7.4836, lon: 110.4594, ele: 1850),
        TrackRoutePoint(lat: -7.4750, lon: 110.4550, ele: 2100),
        TrackRoutePoint(lat: -7.4680, lon: 110.4500, ele: 2550),
        TrackRoutePoint(lat: -7.4537, lon: 110.4406, ele: 3145),
      ],
    );
    final decoded = jsonDecode(trackRouteLineToGeoJson(gpxRoute)) as Map;
    final features = decoded['features'] as List;
    expect(features.length, 1);
    final coords =
        ((features.first as Map)['geometry'] as Map)['coordinates'] as List;
    expect(coords.length, 4);
  });

  testWidgets(
      'Req #4: MapPage dari tab Peta (allowStartAscent: false) hanya menampilkan Mulai turun + pilih jalur, tanpa Mulai pendakian',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final backend = _InMemoryForegroundBackend();
    addTearDown(backend.dispose);
    final loc = SharedLocationService(
      backend: backend,
      recordingFeed: _NoopRecordingFeed(),
    );
    addTearDown(loc.dispose);

    final merbabu = MountainPackData.createDefaultPacks()
        .firstWhere((p) => p.id == 'merbabu')
        .package;

    await tester.pumpWidget(
      MaterialApp(
        theme: hiqeoLightTheme,
        home: MapPage(
          initialPackage: merbabu,
          initialTrail: merbabu.trails.first,
          allowStartAscent: false,
          mapboxToken: '',
          locationService: loc,
          catalogLoader: () async => MapPackageCatalog(<MountainMapPackage>[merbabu]),
          offlineService: _FakeOfflineMapService(),
          trackSource: _EmptyTrackSource(),
          permissionService: _TestPermissionService(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('map-start-tracking-button')),
      findsNothing,
    );
    expect(find.text('Mulai tracking'), findsNothing);
    expect(find.text('Mulai pendakian'), findsNothing);
    expect(
      find.byKey(const ValueKey('map-start-descent-button')),
      findsOneWidget,
    );
    expect(find.text('Mulai turun'), findsOneWidget);
    // Merbabu punya 2 jalur -> pemilih jalur tetap tampil di panel bawah
    expect(
      find.descendant(
        of: find.byType(TrailMapBottomPanel),
        matching: find.text('Via Selo'),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
      'Req #5: Auto-start dengan izin/GPS kurang menampilkan overlay non-dismissible di tempat lalu otomatis mulai tracking saat aktif',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var startedCalls = 0;
    TrackingController.instance.startOverride = () async {
      startedCalls++;
      TrackingController.instance.setRecordingForTesting(recording: true);
      return true;
    };

    final backend = _InMemoryForegroundBackend();
    addTearDown(backend.dispose);
    final loc = SharedLocationService(
      backend: backend,
      recordingFeed: _NoopRecordingFeed(),
    );
    addTearDown(loc.dispose);

    final perm = _TestPermissionService(
      gpsEnabled: false,
      whileInUse: false,
      always: false,
    );
    final pack = MountainPackData.createDefaultPacks().first.package;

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
          catalogLoader: () async => MapPackageCatalog(<MountainMapPackage>[pack]),
          offlineService: _FakeOfflineMapService(),
          trackSource: _EmptyTrackSource(),
          permissionService: perm,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Pengguna tetap berada di MapPage dengan kartu peringatan non-dismissible
    expect(
      find.byKey(const ValueKey('map-inplace-permission-overlay')),
      findsOneWidget,
    );
    expect(find.text('Izin lokasi diperlukan untuk tracking'), findsOneWidget);
    expect(startedCalls, 0);

    // Simulasikan izin & GPS diberikan -> poller 1.4s langsung menghilangkan
    // kartu dan memulai perekaman tracking otomatis.
    perm.whileInUse = true;
    perm.gpsEnabled = true;
    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pump(const Duration(milliseconds: 200));

    expect(
      find.byKey(const ValueKey('map-inplace-permission-overlay')),
      findsNothing,
    );
    expect(startedCalls, 1);
    expect(TrackingController.instance.isRecording, isTrue);
  });
}
