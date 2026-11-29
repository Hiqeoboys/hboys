import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geo_utils/geo_utils.dart';
import 'package:nama_app/core/ui/prism/prism.dart';
import 'package:nama_app/core/utils/clock.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/history/presentation/history_page.dart';
import 'package:nama_app/features/kartu/application/kartu_exporter.dart';
import 'package:nama_app/features/kartu/application/kartu_photo_picker.dart';
import 'package:nama_app/features/kartu/domain/kartu_data.dart';
import 'package:nama_app/features/kartu/presentation/kartu_card.dart';
import 'package:nama_app/features/kartu/presentation/kartu_page.dart';
import 'package:nama_app/features/map/application/map_track_source.dart';
import 'package:nama_app/features/map/application/offline_map_service.dart';
import 'package:nama_app/features/map/application/offline_pack_service.dart';
import 'package:nama_app/features/map/data/mountain_catalog_repository.dart';
import 'package:nama_app/features/map/domain/map_package.dart';
import 'package:nama_app/features/map/domain/mountain_pack.dart';
import 'package:nama_app/features/map/domain/mountain_pack_data.dart';
import 'package:nama_app/features/map/presentation/map_page.dart';
import 'package:nama_app/features/map/presentation/mountain_detail_page.dart';
import 'package:nama_app/features/map/presentation/mountain_list_page.dart';
import 'package:nama_app/features/map/presentation/widgets/trail_map_bottom_panel.dart';
import 'package:nama_app/features/onboarding/permission_service.dart';
import 'package:nama_app/features/tracking/application/tracking_controller.dart';
import 'package:nama_app/features/tracking/application/tracking_runtime.dart'
    show TrackingAccess;
import 'package:nama_app/features/tracking/application/tracking_status.dart';
import 'package:nama_app/features/tracking/domain/track_point.dart';
import 'package:nama_app/features/tracking/domain/tracking_repository.dart';
import 'package:nama_app/features/tracking/domain/tracking_session.dart';
import 'package:nama_app/features/tracking/presentation/tracking_page.dart';
import 'package:nama_app/features/tracking/presentation/tracking_picker_page.dart';
import 'package:nama_app/features/trails/domain/track_route.dart';
import 'package:nama_app/infrastructure/location/shared_location_service.dart';
import 'package:nama_app/infrastructure/power/power_profile_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/location_fakes.dart';
import '../support/plus_fixtures.dart';

final Uint8List _valid1x1Png = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);

class _StubTrackingRepo implements TrackingRepository {
  _StubTrackingRepo({
    this.sessions = const <TrackingSession>[],
    this.pointsBySession = const <String, List<TrackPoint>>{},
  });

  final List<TrackingSession> sessions;
  final Map<String, List<TrackPoint>> pointsBySession;

  @override
  Stream<List<TrackingSession>> watchSessions() =>
      Stream<List<TrackingSession>>.value(sessions);

  @override
  Future<List<TrackPoint>> points(String sessionId) async =>
      pointsBySession[sessionId] ?? const <TrackPoint>[];

  @override
  Future<TrackingSession?> findSession(String id) async {
    for (final s in sessions) {
      if (s.id == id) return s;
    }
    return null;
  }

  @override
  Future<TrackingSession?> findActiveSession() async => null;

  @override
  Future<void> saveSession(TrackingSession session) async {}

  @override
  Future<void> deleteSession(String id) async {}

  @override
  Future<void> addPoint(String sessionId, TrackPoint point) async {}

  @override
  Future<void> clearPoints(String sessionId) async {}

  @override
  Future<TrackPoint?> latestPoint(String sessionId) async => null;
}

class _FakeKartuPhotoPicker implements KartuPhotoPicker {
  _FakeKartuPhotoPicker(this.bytes);

  final Uint8List? bytes;
  int pickCalls = 0;

  @override
  Future<Uint8List?> pick() async {
    pickCalls++;
    return bytes;
  }
}

class _FakeKartuExporter implements KartuExporter {
  final List<String> savedFiles = <String>[];
  final List<String> sharedFiles = <String>[];
  int captureCalls = 0;

  @override
  Future<Uint8List?> capturePng(GlobalKey boundaryKey) async {
    captureCalls++;
    return _valid1x1Png;
  }

  @override
  Future<bool> savePng(Uint8List bytes, String fileName) async {
    savedFiles.add(fileName);
    return true;
  }

  @override
  Future<bool> sharePng(Uint8List bytes, String fileName) async {
    sharedFiles.add(fileName);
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

class _StaticTrackSource implements MapTrackSource {
  @override
  Future<MapTrackSnapshot> load() async => const MapTrackSnapshot(
        points: <TrackPoint>[],
        latestPoint: null,
      );
}

class _GrantedPermissionService extends PermissionService {
  const _GrantedPermissionService();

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

Widget _wrapPhone(WidgetTester tester, Widget child, {Size size = const Size(412, 920)}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  return MaterialApp(
    theme: hiqeoLightTheme,
    home: MediaQuery(
      data: MediaQueryData(
        size: size,
        padding: const EdgeInsets.only(top: 24, bottom: 24),
        disableAnimations: true,
      ),
      child: child,
    ),
  );
}

Future<void> _pumpFrames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    MountainCatalogRepository.setMockInstance(null);
    TrackingController.instance.startOverride = null;
    TrackingController.instance.setRecordingForTesting(recording: false);
  });

  tearDown(() {
    TrackingController.instance.startOverride = null;
    TrackingController.instance.setRecordingForTesting(recording: false);
  });

  group('Map List & Mountain Detail Wave 3', () {
    testWidgets(
      'MountainListPage menampilkan Peta Gunung, filter provinsi tanpa Terunduh, dan pencarian',
      (tester) async {
        final repo = MountainCatalogRepository(mockOnline: true);
        await tester.runAsync(() async {
          await repo.isOnline();
          await repo.loadPacks();
        });
        MountainPack? opened;

        await tester.pumpWidget(
          _wrapPhone(
            tester,
            Scaffold(
              body: MountainListPage(
                repository: repo,
                onOpenMountain: (pack) => opened = pack,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Peta Gunung'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('mountain-search-input')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('mountain-filter-Semua')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('mountain-filter-Jawa Barat')),
          findsOneWidget,
        );
        final horizontalChipScrollable = find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        );
        final jawaTengahChip = find.byKey(
          const ValueKey<String>('mountain-filter-Jawa Tengah'),
        );
        await tester.scrollUntilVisible(
          jawaTengahChip,
          120,
          scrollable: horizontalChipScrollable,
        );
        await _pumpFrames(tester);
        expect(jawaTengahChip, findsOneWidget);
        expect(find.text('Terunduh'), findsNothing);
        expect(find.text('Gunung Ciremai'), findsOneWidget);

        await tester.tap(jawaTengahChip);
        await _pumpFrames(tester);
        expect(find.text('Gunung Prau'), findsOneWidget);
        expect(find.text('Gunung Ciremai'), findsNothing);

        final semuaChip = find.byKey(
          const ValueKey<String>('mountain-filter-Semua'),
        );
        await tester.scrollUntilVisible(
          semuaChip,
          -120,
          scrollable: horizontalChipScrollable,
        );
        await _pumpFrames(tester);
        await tester.tap(semuaChip);
        await _pumpFrames(tester);

        await tester.enterText(
          find.byKey(const ValueKey<String>('mountain-search-input')),
          'ciremai',
        );
        await _pumpFrames(tester);
        expect(find.text('Gunung Ciremai'), findsOneWidget);
        expect(find.text('Gunung Prau'), findsNothing);

        await tester.tap(
          find.byKey(const ValueKey<String>('mountain-card-ciremai')),
        );
        await _pumpFrames(tester);
        expect(opened?.id, 'ciremai');
      },
    );

    testWidgets(
      'MountainDetailPage menampilkan hero summit, Cuaca Rute, Estimasi, dan tombol Unduh / Buka Peta',
      (tester) async {
        final basePack = MountainPackData.createDefaultPacks(
          downloadedIds: <String>{},
        ).firstWhere((p) => p.id == 'ciremai');
        final firstTrailId = basePack.package.trails.first.id;
        final prefs = await SharedPreferences.getInstance();
        final offlineService = OfflinePackService(prefs: prefs);

        await tester.pumpWidget(
          _wrapPhone(
            tester,
            MountainDetailPage(
              pack: basePack.copyWith(status: MountainDownloadStatus.notDownloaded),
              offlineService: offlineService,
            ),
          ),
        );
        await _pumpFrames(tester);

        expect(
          find.byKey(const ValueKey<String>('mountain-detail-hero')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('mountain-weather-card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('mountain-estimate-card')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('mountain-download-$firstTrailId')),
          findsOneWidget,
        );
        expect(find.text('Unduh'), findsWidgets);

        SharedPreferences.setMockInitialValues(<String, Object>{
          'hiqeo_offline_status_ciremai': MountainDownloadStatus.downloaded.name,
        });
        final prefsDownloaded = await SharedPreferences.getInstance();
        final offlineDownloaded = OfflinePackService(prefs: prefsDownloaded);

        await tester.pumpWidget(
          _wrapPhone(
            tester,
            MountainDetailPage(
              key: const ValueKey<String>('detail-downloaded'),
              pack: basePack.copyWith(status: MountainDownloadStatus.downloaded),
              offlineService: offlineDownloaded,
            ),
          ),
        );
        await _pumpFrames(tester);

        expect(
          find.byKey(ValueKey<String>('mountain-open-map-$firstTrailId')),
          findsOneWidget,
        );
        expect(find.text('Buka Peta'), findsWidgets);
      },
    );
  });

  group('Mountain Trail Map HUD & Progress Wave 3', () {
    test('computeNextPostProgress menghitung naik, turun, dan posisi null dengan akurat', () {
      const p0 = TrackRoutePoint(lat: -7.5000, lon: 110.4000, ele: 1500);
      const p1 = TrackRoutePoint(lat: -7.4950, lon: 110.4000, ele: 2000);
      const p2 = TrackRoutePoint(lat: -7.4900, lon: 110.4000, ele: 2600);
      final route = TrackRoute.fromPoints(
        id: 'r1',
        name: 'Jalur Uji',
        points: const <TrackRoutePoint>[p0, p1, p2],
        waypoints: const <TrackWaypoint>[
          TrackWaypoint(
            name: 'Pos 1',
            lat: -7.4950,
            lon: 110.4000,
            distanceFromStartM: 556,
          ),
          TrackWaypoint(
            name: 'Puncak',
            lat: -7.4900,
            lon: 110.4000,
            distanceFromStartM: 1112,
          ),
        ],
      );

      final atNull = computeNextPostProgress(
        route: route,
        userPosition: null,
        isDescentMode: false,
      );
      expect(atNull.percent, 0);
      expect(atNull.nextPostName, 'Pos 1');

      final midAscent = computeNextPostProgress(
        route: route,
        userPosition: const LatLng(-7.4975, 110.4000),
        isDescentMode: false,
      );
      expect(midAscent.nextPostName, 'Pos 1');
      expect(midAscent.percent, inInclusiveRange(40, 60));

      final descentRoute = TrackRoute.fromPoints(
        id: 'r1-desc',
        name: 'Jalur Uji Turun',
        points: const <TrackRoutePoint>[p2, p1, p0],
      );
      final descent = computeNextPostProgress(
        route: descentRoute,
        userPosition: const LatLng(-7.4925, 110.4000),
        isDescentMode: true,
        ascentWaypoints: route.waypoints,
      );
      expect(descent.nextPostName, 'Pos 1');
      expect(descent.percent, greaterThan(0));
    });

    testWidgets(
      'TrailMapBottomPanel dan ActiveTrailHudCard menampilkan elemen Liquid Glass dan callback',
      (tester) async {
        final ciremai = MountainPackData.createDefaultPacks()
            .firstWhere((p) => p.id == 'ciremai')
            .package;
        var ascentTapped = false;
        var descentTapped = false;

        await tester.pumpWidget(
          _wrapPhone(
            tester,
            Scaffold(
              body: Center(
                child: TrailMapBottomPanel(
                  mountainName: 'Semeru',
                  trails: ciremai.trails,
                  selectedTrail: ciremai.trails.first,
                  onSelectTrail: (_) {},
                  onStartTracking: () => ascentTapped = true,
                  onStartDescent: () => descentTapped = true,
                ),
              ),
            ),
          ),
        );
        await _pumpFrames(tester);

        expect(find.text('ELEVASI'), findsOneWidget);
        expect(find.text('JARAK'), findsOneWidget);
        expect(find.text('TANJAKAN'), findsOneWidget);
        expect(find.text('Naik'), findsOneWidget);
        expect(find.text('Turun'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('map-ascent-button')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('map-descent-button')),
        );
        await tester.pump();
        expect(ascentTapped, isTrue);
        expect(descentTapped, isTrue);

        var openTrackingTapped = false;
        await tester.pumpWidget(
          _wrapPhone(
            tester,
            Scaffold(
              body: Center(
                child: ActiveTrailHudCard(
                  mountainName: 'Semeru',
                  progress: const NextPostProgress(
                    nextPostName: 'Pos 1',
                    percent: 80,
                    fraction: 0.8,
                  ),
                  onOpenTracking: () => openTrackingTapped = true,
                ),
              ),
            ),
          ),
        );
        await _pumpFrames(tester);

        expect(find.text('Semeru'), findsOneWidget);
        expect(find.text('Next: Pos 1'), findsOneWidget);
        expect(find.text('80'), findsOneWidget);
        expect(find.text('%'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('map-go-tracking-button')),
        );
        await tester.pump();
        expect(openTrackingTapped, isTrue);
      },
    );

    testWidgets(
      'MapPage hamburger membuka 5 tombol kontrol vertikal dan toggle 3D menampilkan MountainTerrain3DView fallback',
      (tester) async {
        final now = DateTime.utc(2026, 11, 20, 8);
        final ciremai = MountainPackData.createDefaultPacks()
            .firstWhere((p) => p.id == 'ciremai')
            .package;
        final locationService = SharedLocationService(
          backend: FakeForegroundBackend(access: TrackingAccess.whileInUse),
          recordingFeed: FakeRecordingFeed(),
          clock: FakeClock(now),
        );
        addTearDown(locationService.dispose);

        await tester.pumpWidget(
          _wrapPhone(
            tester,
            MapPage(
              initialPackage: ciremai,
              initialTrail: ciremai.trails.first,
              allowStartAscent: false,
              mapboxToken: '',
              catalogLoader: () async => MapPackageCatalog(<MountainMapPackage>[ciremai]),
              offlineService: _FakeOfflineMapService(),
              trackSource: _StaticTrackSource(),
              permissionService: const _GrantedPermissionService(),
              locationService: locationService,
            ),
          ),
        );
        await _pumpFrames(tester);

        expect(
          find.byKey(const ValueKey<String>('map-back-button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('map-menu-toggle')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('map-compass-button')),
          findsNothing,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('map-menu-toggle')),
        );
        await _pumpFrames(tester);

        expect(
          find.byKey(const ValueKey<String>('map-compass-button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('map-recenter-button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('map-style-toggle-button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('map-directions-button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('map-3d-toggle-button')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('map-3d-toggle-button')),
        );
        await _pumpFrames(tester);

        expect(
          find.byKey(const ValueKey<String>('map-3d-relief-fallback')),
          findsOneWidget,
        );
      },
    );
  });

  group('Tracking Picker & Live Tracking Wave 3', () {
    testWidgets(
      'TrackingPickerPage menampilkan opsi Hiking, Jogging, Analitik, dan Rekap',
      (tester) async {
        final selected = <String>[];
        await tester.pumpWidget(
          _wrapPhone(
            tester,
            Scaffold(
              body: TrackingPickerPage(
                onSelectActivity: selected.add,
              ),
            ),
          ),
        );
        await _pumpFrames(tester);

        expect(find.text('Mau aktivitas apa\nhari ini?'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('picker-hiking-card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('picker-jogging-card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('picker-analytics-card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('picker-recap-card')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('picker-hiking-card')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('picker-jogging-card')),
        );
        await tester.pump();
        expect(
          selected,
          <String>[
            TrackingSession.activityHiking,
            TrackingSession.activityJogging,
          ],
        );
      },
    );

    testWidgets(
      'TrackingView Hiking menampilkan Elevasi Maks, DoubleHelixWave, LivePaceTickGauge, dan tombol kontrol',
      (tester) async {
        await tester.pumpWidget(
          _wrapPhone(
            tester,
            Scaffold(
              body: TrackingView(
                phase: TrackingPhase.idle,
                profile: PowerProfile.normal,
                activityType: TrackingSession.activityHiking,
                initialActivityType: TrackingSession.activityHiking,
                permissionReady: true,
                onStart: () {},
              ),
            ),
          ),
        );
        await _pumpFrames(tester);

        expect(find.text('Tracking Hiking'), findsOneWidget);
        expect(find.text('WAKTU BERGERAK'), findsOneWidget);
        expect(find.text('Elevasi Maks'), findsOneWidget);
        expect(find.text('mdpl'), findsOneWidget);
        expect(find.byType(LivePaceTickGauge), findsOneWidget);
        expect(find.byType(DoubleHelixWave), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('tracking-start-button')),
          findsOneWidget,
        );
        expect(find.text('Mulai'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('tracking-pause-resume-button')),
          findsNothing,
        );

        await tester.pumpWidget(
          _wrapPhone(
            tester,
            Scaffold(
              body: TrackingView(
                phase: TrackingPhase.recording,
                profile: PowerProfile.normal,
                activityType: TrackingSession.activityHiking,
                initialActivityType: TrackingSession.activityHiking,
                permissionReady: true,
                status: TrackingStatus(
                  sessionId: 's-hike',
                  sessionStatus: TrackingSessionStatus.active,
                  startedAtUtc: DateTime.utc(2026, 11, 20, 6),
                  distanceM: 3200,
                  movingSeconds: 4200,
                  elapsedSeconds: 4300,
                  elevationGainM: 510,
                  elevationLossM: 40,
                  isMoving: true,
                  pointCount: 18,
                  profile: PowerProfile.normal,
                  paceSecPerKm: 920,
                ),
                onPause: () {},
                onFinish: () {},
              ),
            ),
          ),
        );
        await _pumpFrames(tester);

        expect(
          find.byKey(const ValueKey<String>('tracking-start-button')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('tracking-pause-resume-button')),
          findsOneWidget,
        );
        expect(find.text('Jeda'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('tracking-finish-button')),
          findsOneWidget,
        );
        expect(find.text('Selesai'), findsOneWidget);
      },
    );

    testWidgets(
      'TrackingView Jogging menampilkan Jarak km dan tombol Lanjut saat dijeda',
      (tester) async {
        await tester.pumpWidget(
          _wrapPhone(
            tester,
            Scaffold(
              body: TrackingView(
                phase: TrackingPhase.paused,
                profile: PowerProfile.normal,
                activityType: TrackingSession.activityJogging,
                initialActivityType: TrackingSession.activityJogging,
                permissionReady: true,
                status: TrackingStatus(
                  sessionId: 's-jog',
                  sessionStatus: TrackingSessionStatus.active,
                  startedAtUtc: DateTime.utc(2026, 11, 20, 6),
                  distanceM: 4500,
                  movingSeconds: 1500,
                  elapsedSeconds: 1560,
                  elevationGainM: 30,
                  elevationLossM: 25,
                  isMoving: false,
                  pointCount: 25,
                  profile: PowerProfile.normal,
                  activityType: TrackingSession.activityJogging,
                  paceSecPerKm: 333,
                  isPaused: true,
                ),
                onResume: () {},
                onFinish: () {},
              ),
            ),
          ),
        );
        await _pumpFrames(tester);

        expect(find.text('Tracking Jogging'), findsOneWidget);
        expect(find.text('Jarak'), findsOneWidget);
        expect(find.text('km'), findsOneWidget);
        expect(find.text('Lanjut'), findsOneWidget);
        expect(find.text('Selesai'), findsOneWidget);
      },
    );
  });

  group('Kartu 10 Preset & History Wave 3', () {
    final hikeSession = TrackingSession(
      id: 'hike-w3',
      startedAtUtc: DateTime.utc(2026, 10, 30, 1),
      endedAtUtc: DateTime.utc(2026, 10, 30, 7),
      distanceM: 8800,
      movingSeconds: 20538,
      elevationGainM: 1200,
      elevationLossM: 900,
      status: TrackingSessionStatus.completed,
      mountainName: 'Gunung Merbabu',
      trailName: 'Via Suwanting',
      activityType: TrackingSession.activityHiking,
      maxElevationM: 3145,
    );

    final jogSession = TrackingSession(
      id: 'jog-w3',
      startedAtUtc: DateTime.utc(2026, 11, 10, 6),
      endedAtUtc: DateTime.utc(2026, 11, 10, 6, 35),
      distanceM: 5400,
      movingSeconds: 1800,
      elevationGainM: 42,
      elevationLossM: 40,
      status: TrackingSessionStatus.completed,
      activityType: TrackingSession.activityJogging,
    );

    final samplePts = samplePoints(
      count: 6,
      startAltitudeM: 1945,
      stepAltitudeM: 240,
    );

    testWidgets(
      'KartuPage menampilkan 10 preset, skip crop untuk 2D/3D, serta alur pilih foto dan crop untuk preset foto',
      (tester) async {
        final picker = _FakeKartuPhotoPicker(_valid1x1Png);
        final exporter = _FakeKartuExporter();

        await tester.pumpWidget(
          _wrapPhone(
            tester,
            KartuPage(
              sessionId: hikeSession.id,
              repository: _StubTrackingRepo(
                sessions: <TrackingSession>[hikeSession],
                pointsBySession: <String, List<TrackPoint>>{
                  hikeSession.id: samplePts,
                },
              ),
              photoPicker: picker,
              exporter: exporter,
            ),
            size: const Size(412, 1100),
          ),
        );
        await _pumpFrames(tester);

        expect(
          find.byKey(const ValueKey<String>('kartu-preset-grid')),
          findsOneWidget,
        );
        for (final preset in KartuPreset.values) {
          final finder = find.byKey(
            ValueKey<String>('kartu-preset-${preset.name}'),
          );
          await tester.scrollUntilVisible(
            finder,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await _pumpFrames(tester);
          expect(finder, findsOneWidget);
        }
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey<String>('kartu-preset-map2d')),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await _pumpFrames(tester);
        expect(find.text('Ganti foto'), findsNothing);
        expect(find.text('Ubah foto'), findsNothing);
        expect(find.text('Profil'), findsNothing);
        expect(find.text('Tengah'), findsNothing);

        // 1. Tap 2D GPX -> skips crop directly to finalPreview.
        await tester.tap(
          find.byKey(const ValueKey<String>('kartu-preset-map2d')),
        );
        await _pumpFrames(tester);

        expect(picker.pickCalls, 0);
        expect(
          find.byKey(const ValueKey<String>('kartu-save')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('kartu-share')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey<String>('kartu-save')));
        await _pumpFrames(tester);
        expect(exporter.savedFiles, isNotEmpty);
        ScaffoldMessenger.of(
          tester.element(find.byType(KartuPage)),
        ).clearSnackBars();
        await _pumpFrames(tester);

        // Back to preset grid.
        await tester.tap(
          find.byKey(const ValueKey<String>('kartu-back-button')),
        );
        await _pumpFrames(tester);

        // 2. Tap 3D GPX -> skips crop directly to finalPreview + renders MountainTerrain3DView.
        await tester.tap(
          find.byKey(const ValueKey<String>('kartu-preset-map3d')),
        );
        await _pumpFrames(tester);

        expect(picker.pickCalls, 0);
        expect(find.byType(MountainTerrain3DView), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('kartu-save')),
          findsOneWidget,
        );

        // Back to preset grid.
        await tester.tap(
          find.byKey(const ValueKey<String>('kartu-back-button')),
        );
        await _pumpFrames(tester);

        // 3. Tap photo preset -> picks photo -> interactive crop -> finalPreview.
        final photoPresetFinder = find.byKey(
          const ValueKey<String>('kartu-preset-alpenglowDot'),
        );
        await tester.scrollUntilVisible(
          photoPresetFinder,
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(photoPresetFinder);
        await tester.tap(photoPresetFinder);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await _pumpFrames(tester);

        expect(picker.pickCalls, 1);
        expect(
          find.byKey(const ValueKey<String>('kartu-crop-viewer')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('kartu-crop-confirm')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('kartu-crop-confirm')),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await _pumpFrames(tester);

        expect(
          find.byKey(const ValueKey<String>('kartu-save')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('kartu-share')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'KartuCard mode Jogging menghilangkan tanggal pada preset 2D dan preset foto',
      (tester) async {
        final jogData = KartuData.fromSession(jogSession, samplePts)!;

        for (final preset in const <KartuPreset>[
          KartuPreset.map2d,
          KartuPreset.alpenglowDot,
        ]) {
          await tester.pumpWidget(
            _wrapPhone(
              tester,
              Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 340,
                    height: 425,
                    child: KartuCard(
                      data: jogData,
                      preset: preset,
                      photoBytes: preset.requiresPhoto ? _valid1x1Png : null,
                    ),
                  ),
                ),
              ),
            ),
          );
          await _pumpFrames(tester);

          expect(find.text(jogData.dateText), findsNothing);
          expect(find.text(jogData.dateLabel), findsNothing);
          expect(find.textContaining('2026'), findsNothing);
        }
      },
    );

    testWidgets(
      'HistoryPage menyaring Pendakian & Jogging dan HistoryDetailPage menampilkan Peta 3D & Rute',
      (tester) async {
        final repo = _StubTrackingRepo(
          sessions: <TrackingSession>[hikeSession, jogSession],
          pointsBySession: <String, List<TrackPoint>>{
            hikeSession.id: samplePts,
            jogSession.id: samplePts,
          },
        );

        await tester.pumpWidget(
          _wrapPhone(
            tester,
            Scaffold(body: HistoryPage(repository: repo)),
          ),
        );
        await _pumpFrames(tester);

        expect(
          find.byKey(ValueKey<String>('history-item-${hikeSession.id}')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('history-item-${jogSession.id}')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('history-tab-jogging')),
        );
        await _pumpFrames(tester);

        expect(
          find.byKey(ValueKey<String>('history-item-${hikeSession.id}')),
          findsNothing,
        );
        expect(
          find.byKey(ValueKey<String>('history-item-${jogSession.id}')),
          findsOneWidget,
        );

        await tester.pumpWidget(
          _wrapPhone(
            tester,
            HistoryDetailPage(session: hikeSession, repository: repo),
            size: const Size(412, 1400),
          ),
        );
        await _pumpFrames(tester);

        expect(
          find.byKey(const ValueKey<String>('history-detail-3d-card')),
          findsOneWidget,
        );
        expect(find.byType(MountainTerrain3DView), findsOneWidget);
        final makeCardFinder = find.byKey(
          const ValueKey<String>('history-detail-make-card'),
        );
        await tester.scrollUntilVisible(
          makeCardFinder,
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await _pumpFrames(tester);
        expect(makeCardFinder, findsOneWidget);
      },
    );
  });
}
