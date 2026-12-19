import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/history/presentation/history_page.dart';
import 'package:nama_app/features/kartu/domain/kartu_data.dart';
import 'package:nama_app/features/map/application/offline_pack_service.dart';
import 'package:nama_app/features/map/data/mountain_catalog_repository.dart';
import 'package:nama_app/features/map/domain/mountain_pack.dart';
import 'package:nama_app/features/map/domain/mountain_pack_data.dart';
import 'package:nama_app/features/map/domain/trail_geojson_registry.dart';
import 'package:nama_app/features/map/presentation/mountain_detail_page.dart';
import 'package:nama_app/features/map/presentation/widgets/hiqeo_route_3d_map_view.dart';
import 'package:nama_app/features/plus/domain/annual_recap.dart';
import 'package:nama_app/features/plus/presentation/widgets/annual_recap_card.dart';
import 'package:nama_app/features/tracking/domain/track_point.dart';
import 'package:nama_app/features/tracking/domain/tracking_repository.dart';
import 'package:nama_app/features/tracking/domain/tracking_session.dart';
import 'package:nama_app/infrastructure/map/mapbox_style_cleaner.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _DiskAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    final file = File(key);
    if (!await file.exists()) {
      throw FlutterError('Asset not found: $key');
    }
    final bytes = await file.readAsBytes();
    return ByteData.sublistView(bytes);
  }
}

class _AlwaysWifiConnectivity implements Connectivity {
  @override
  Future<List<ConnectivityResult>> checkConnectivity() async =>
      const <ConnectivityResult>[ConnectivityResult.wifi];

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      Stream<List<ConnectivityResult>>.value(
        const <ConnectivityResult>[ConnectivityResult.wifi],
      );
}

/// Subclass controllable untuk mensimulasikan unduhan yang sedang berjalan
/// di service global (termasuk saat halaman di-dispose lalu dibuka ulang).
class _ControllableOfflinePackService extends OfflinePackService {
  _ControllableOfflinePackService({required super.prefs})
      : super(connectivity: _AlwaysWifiConnectivity());

  final Map<String, Completer<void>> _pendingGates =
      <String, Completer<void>>{};
  final Map<String, OfflineTrailDownloadState> _controlledStates =
      <String, OfflineTrailDownloadState>{};
  final List<String> startedKeys = <String>[];

  @override
  OfflineTrailDownloadState? getTaskState(String downloadKey) =>
      _controlledStates[downloadKey] ?? super.getTaskState(downloadKey);

  @override
  bool isActivelyDownloading(String downloadKey) {
    final st = _controlledStates[downloadKey];
    if (st != null) return st.isActive;
    return super.isActivelyDownloading(downloadKey);
  }

  @override
  bool isPaused(String downloadKey) {
    final st = _controlledStates[downloadKey];
    if (st != null) return st.isPaused;
    return super.isPaused(downloadKey);
  }

  @override
  Future<void> startDownload(
    MountainPack pack, {
    String? trailId,
    bool ignoreMobileData = false,
    bool hasPlus = false,
    void Function(OfflineDownloadProgress progress)? onProgress,
  }) async {
    final key = OfflinePackService.downloadKeyFor(
      mountainId: pack.id,
      trailId: trailId,
    );
    final existing = _pendingGates[key];
    if (existing != null && !existing.isCompleted) {
      return existing.future;
    }

    startedKeys.add(key);
    final gate = Completer<void>();
    _pendingGates[key] = gate;

    final prev = _controlledStates[key];
    final frac = (prev != null && prev.fraction > 0 && prev.fraction < 1.0)
        ? prev.fraction
        : 0.45;
    final totalBytes = 12 * 1024 * 1024;
    _controlledStates[key] = OfflineTrailDownloadState(
      downloadKey: key,
      mountainId: pack.id,
      trailId: trailId,
      status: MountainDownloadStatus.downloading,
      isPaused: false,
      fraction: frac,
      completedBytes: (frac * totalBytes).round(),
      totalBytes: totalBytes,
      statusMessage: 'Mengunduh ubin peta…',
    );
    notifyListeners();

    await gate.future;
  }

  Future<void> completeControlledDownload(String downloadKey) async {
    final prev = _controlledStates[downloadKey];
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      '${OfflinePackService.keyStatusPrefix}$downloadKey',
      MountainDownloadStatus.downloaded.name,
    );
    await prefs.setDouble(
      '${OfflinePackService.keyProgressPrefix}$downloadKey',
      1.0,
    );
    final ids =
        (prefs.getStringList(OfflinePackService.keyDownloadedIds) ?? <String>[])
            .toSet()
          ..add(downloadKey);
    await prefs.setStringList(
      OfflinePackService.keyDownloadedIds,
      ids.toList(),
    );

    _controlledStates[downloadKey] = OfflineTrailDownloadState(
      downloadKey: downloadKey,
      mountainId: prev?.mountainId ?? downloadKey,
      trailId: prev?.trailId,
      status: MountainDownloadStatus.downloaded,
      isPaused: false,
      fraction: 1.0,
      completedBytes: prev?.totalBytes ?? (12 * 1024 * 1024),
      totalBytes: prev?.totalBytes ?? (12 * 1024 * 1024),
      statusMessage: 'Selesai diunduh',
    );
    final gate = _pendingGates.remove(downloadKey);
    if (gate != null && !gate.isCompleted) {
      gate.complete();
    }
    notifyListeners();
  }

  @override
  Future<void> pauseDownload(String packId) async {
    final prev = _controlledStates[packId];
    if (prev != null) {
      _controlledStates[packId] = prev.copyWith(
        status: MountainDownloadStatus.downloading,
        isPaused: true,
        statusMessage: 'Unduhan terjeda',
      );
    }
    final gate = _pendingGates.remove(packId);
    if (gate != null && !gate.isCompleted) {
      gate.complete();
    }
    await super.pauseDownload(packId);
  }

  @override
  Future<void> cancelDownload(String packId) async {
    _controlledStates.remove(packId);
    final gate = _pendingGates.remove(packId);
    if (gate != null && !gate.isCompleted) {
      gate.complete();
    }
    await super.cancelDownload(packId);
  }
}

class _StubHistoryRepo implements TrackingRepository {
  _StubHistoryRepo(this.pts);

  final List<TrackPoint> pts;

  @override
  Stream<List<TrackingSession>> watchSessions() =>
      const Stream<List<TrackingSession>>.empty();

  @override
  Future<List<TrackPoint>> points(String sessionId) async => pts;

  @override
  Future<TrackingSession?> findSession(String id) async => null;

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

Widget _wrapPhone(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(412, 860),
}) {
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Isu 1: Pembersih Layer POI & Label Bawaan Mapbox', () {
    test('Menyembunyikan semua layer symbol/POI/place/settlement/road-label bawaan Mapbox', () {
      expect(shouldHideMapboxBaseLayer('poi-label', 'symbol'), isTrue);
      expect(shouldHideMapboxBaseLayer('place-label', 'symbol'), isTrue);
      expect(shouldHideMapboxBaseLayer('natural-point-label', 'symbol'), isTrue);
      expect(shouldHideMapboxBaseLayer('settlement-major-label', 'symbol'), isTrue);
      expect(
        shouldHideMapboxBaseLayer('settlement-subdivision-label', 'symbol'),
        isTrue,
      );
      expect(shouldHideMapboxBaseLayer('road-label', 'symbol'), isTrue);
      expect(shouldHideMapboxBaseLayer('mountain-peak-label', 'symbol'), isTrue);
      expect(shouldHideMapboxBaseLayer('landmark-icons', 'circle'), isTrue);
      expect(shouldHideMapboxBaseLayer('settlement-dots', 'circle'), isTrue);
    });

    test('Mempertahankan kontur/satelit/peta dasar dan seluruh layer kustom Hiqeo', () {
      expect(shouldHideMapboxBaseLayer('contour', 'line'), isFalse);
      expect(shouldHideMapboxBaseLayer('hillshade', 'hillshade'), isFalse);
      expect(shouldHideMapboxBaseLayer('satellite', 'raster'), isFalse);
      expect(shouldHideMapboxBaseLayer('water', 'fill'), isFalse);
      expect(shouldHideMapboxBaseLayer('land', 'background'), isFalse);

      // Layer rute, titik Start, Pos, dan Puncak milik Hiqeo wajib tetap tampil
      expect(shouldHideMapboxBaseLayer('nama-gpx-route-line', 'line'), isFalse);
      expect(shouldHideMapboxBaseLayer('nama-gpx-start-label', 'symbol'), isFalse);
      expect(
        shouldHideMapboxBaseLayer('nama-gpx-waypoints-label', 'symbol'),
        isFalse,
      );
      expect(shouldHideMapboxBaseLayer('nama-gpx-end-label', 'symbol'), isFalse);
      expect(shouldHideMapboxBaseLayer('hiqeo-route-3d-line', 'line'), isFalse);
      expect(shouldHideMapboxBaseLayer('kartu-snap-route-line', 'line'), isFalse);
    });
  });

  group('Isu 2 & 3: Mode 2D Saja, Tanpa Watermark, Default 2D & Persistensi Scroll', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      MountainCatalogRepository.setMockInstance(null);
    });

    testWidgets(
      'MountainDetailPage terbuka sebagai Peta Default 2D tanpa watermark/3D dan tidak reset saat scroll',
      (tester) async {
        final lawu = MountainPackData.createDefaultPacks()
            .firstWhere((p) => p.id == 'lawu');
        final prefs = await SharedPreferences.getInstance();
        final offlineService = _ControllableOfflinePackService(prefs: prefs);
        final repo = MountainCatalogRepository(
          prefs: prefs,
          offlineService: offlineService,
          mockOnline: true,
        );

        await tester.pumpWidget(
          _wrapPhone(
            tester,
            MountainDetailPage(
              pack: lawu,
              repository: repo,
              offlineService: offlineService,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        // Label judul tidak lagi menyebut 2D / 3D
        expect(find.text('PRATINJAU JALUR'), findsOneWidget);
        expect(find.text('PRATINJAU JALUR 2D / 3D'), findsNothing);

        // Konfigurasi peta murni 2D & watermark tersembunyi
        final mapView = tester.widget<HiqeoRoute3DMapView>(
          find.byType(HiqeoRoute3DMapView),
        );
        expect(mapView.initialSatellite, isFalse);
        expect(mapView.initial3D, isFalse);
        expect(mapView.allow3D, isFalse);
        expect(mapView.show2D3DToggle, isFalse);
        expect(mapView.hideMapWatermark, isTrue);
        expect(mapView.initialPitchDeg, 0.0);
        expect(mapView.keepAlive, isTrue);

        // Hanya tombol gaya peta (Default <-> Satelit), tanpa tombol 2D/3D
        expect(
          find.byKey(const ValueKey<String>('mapbox-2d3d-toggle')),
          findsNothing,
        );
        final styleBtn = find.byKey(const ValueKey<String>('mapbox-style-toggle'));
        expect(styleBtn, findsOneWidget);
        expect(
          find.descendant(of: styleBtn, matching: find.text('Default')),
          findsOneWidget,
        );

        // Ganti ke Satelit 2D, lalu scroll jauh ke bawah sampai pratinjau keluar layar,
        // kemudian scroll kembali ke atas -> mode harus tetap Satelit (tidak reset!).
        await tester.tap(styleBtn);
        await tester.pump();
        expect(
          find.descendant(of: styleBtn, matching: find.text('Satelit')),
          findsOneWidget,
        );

        final listView = find.byType(ListView).first;
        await tester.drag(listView, const Offset(0, -900));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.drag(listView, const Offset(0, 900));
        await tester.pump(const Duration(milliseconds: 100));

        final styleBtnAfterScroll =
            find.byKey(const ValueKey<String>('mapbox-style-toggle'));
        expect(styleBtnAfterScroll, findsOneWidget);
        expect(
          find.descendant(
            of: styleBtnAfterScroll,
            matching: find.text('Satelit'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'HistoryDetailPage dan AnnualRecapCard mengunci mode 2D tanpa watermark dan tanpa tombol 2D/3D',
      (tester) async {
        final now = DateTime.utc(2026, 8, 17, 6, 0);
        final session = TrackingSession(
          id: 'sess-lawu-1',
          startedAtUtc: now,
          endedAtUtc: now.add(const Duration(hours: 4)),
          status: TrackingSessionStatus.completed,
          activityType: TrackingSession.activityHiking,
          mountainName: 'Gunung Uji 2D',
          trailName: 'Via Uji',
          distanceM: 9400,
          movingSeconds: 12000,
          maxElevationM: 3265,
        );
        final pts = <TrackPoint>[
          TrackPoint(
            lat: -7.600,
            lon: 111.160,
            altitudeM: 1500,
            accuracyM: 5,
            timestampUtc: now,
          ),
          TrackPoint(
            lat: -7.625,
            lon: 111.192,
            altitudeM: 3265,
            accuracyM: 5,
            timestampUtc: now.add(const Duration(hours: 2)),
          ),
        ];

        await tester.pumpWidget(
          _wrapPhone(
            tester,
            HistoryDetailPage(
              session: session,
              repository: _StubHistoryRepo(pts),
            ),
            size: const Size(720, 960),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        final historyMap = tester.widget<HiqeoRoute3DMapView>(
          find.byType(HiqeoRoute3DMapView),
        );
        expect(historyMap.allow3D, isFalse);
        expect(historyMap.initial3D, isFalse);
        expect(historyMap.show2D3DToggle, isFalse);
        expect(historyMap.hideMapWatermark, isTrue);
        expect(historyMap.initialPitchDeg, 0.0);
        expect(
          find.byKey(const ValueKey<String>('mapbox-2d3d-toggle')),
          findsNothing,
        );

        final recap = AnnualRecap(
          year: 2026,
          comparisonEndLocal: DateTime(2026, 8, 17),
          sessionCount: 2,
          distanceM: 18000,
          movingSeconds: 24000,
          elevationGainM: 2200,
          previousSessionCount: 1,
          previousDistanceM: 9000,
          summitCount: 1,
          highestAltitudeM: 3265,
          hardestTitle: 'Gunung Lawu',
          hardestDistanceM: 9400,
          hardestElevationGainM: 1765,
          hardestRouteGeoPoints: const <KartuGeoPoint>[
            KartuGeoPoint(lat: -7.600, lon: 111.160, altitudeM: 1500),
            KartuGeoPoint(lat: -7.625, lon: 111.192, altitudeM: 3265),
          ],
          monthlySessionCounts: const <int>[0, 0, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0],
        );

        await tester.pumpWidget(
          _wrapPhone(
            tester,
            Scaffold(
              body: SingleChildScrollView(
                child: AnnualRecapCard(
                  recap: recap,
                  hideLocations: false,
                  peakBadgesEnabled: false,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final recapMap = tester.widget<HiqeoRoute3DMapView>(
          find.byType(HiqeoRoute3DMapView),
        );
        expect(recapMap.allow3D, isFalse);
        expect(recapMap.initial3D, isFalse);
        expect(recapMap.initialSatellite, isFalse);
        expect(recapMap.show2D3DToggle, isFalse);
        expect(recapMap.hideMapWatermark, isTrue);
        expect(recapMap.initialPitchDeg, 0.0);
        expect(
          find.byKey(const ValueKey<String>('mapbox-2d3d-toggle')),
          findsNothing,
        );
      },
    );
  });

  group('Isu 4: Isolasi Unduhan Per Jalur & Kelangsungan Unduhan Latar Belakang', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      MountainCatalogRepository.setMockInstance(null);
    });

    test('TrailGeoJsonRegistry & tileRegionId terisolasi unik per trailId', () async {
      final lawu = MountainPackData.createDefaultPacks()
          .firstWhere((p) => p.id == 'lawu');
      final bundle = _DiskAssetBundle();

      final cethoGeom = await TrailGeoJsonRegistry.resolveGeometryForPack(
        lawu,
        trailId: 'lawu_candi_cetho',
        bundle: bundle,
      );
      final sewuGeom = await TrailGeoJsonRegistry.resolveGeometryForPack(
        lawu,
        trailId: 'lawu_cemoro_sewu',
        bundle: bundle,
      );

      expect(
        cethoGeom.matchedGeoJsonPaths,
        equals(<String>['assets/geojson/lawu via candi cetho.geojson']),
      );
      expect(
        sewuGeom.matchedGeoJsonPaths,
        equals(<String>['assets/geojson/lawu via cemoro sewu.geojson']),
      );
      expect(
        OfflinePackService.tileRegionIdFor(
          OfflinePackService.downloadKeyFor(
            mountainId: 'lawu',
            trailId: 'lawu_candi_cetho',
          ),
        ),
        'pack_lawu_candi_cetho',
      );
      expect(
        OfflinePackService.tileRegionIdFor(
          OfflinePackService.downloadKeyFor(
            mountainId: 'lawu',
            trailId: 'lawu_cemoro_sewu',
          ),
        ),
        'pack_lawu_cemoro_sewu',
      );
    });

    testWidgets(
      'Bug A & Bug B: Unduh/Jeda 1 jalur tidak mempengaruhi jalur lain dan tetap jalan saat keluar-masuk halaman',
      (tester) async {
        final lawu = MountainPackData.createDefaultPacks()
            .firstWhere((p) => p.id == 'lawu');
        expect(lawu.package.trails.length, greaterThanOrEqualTo(2));
        final cethoId = lawu.package.trails[0].id;
        final sewuId = lawu.package.trails[1].id;

        final prefs = await SharedPreferences.getInstance();
        final globalService = _ControllableOfflinePackService(prefs: prefs);
        final repo = MountainCatalogRepository(
          prefs: prefs,
          offlineService: globalService,
          mockOnline: true,
        );

        await tester.pumpWidget(
          _wrapPhone(
            tester,
            MountainDetailPage(
              key: const ValueKey<String>('detail-visit-1'),
              pack: lawu,
              repository: repo,
              offlineService: globalService,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        final cethoDownloadBtn =
            find.byKey(ValueKey<String>('mountain-download-$cethoId'));
        final sewuDownloadBtn =
            find.byKey(ValueKey<String>('mountain-download-$sewuId'));
        expect(cethoDownloadBtn, findsOneWidget);
        expect(sewuDownloadBtn, findsOneWidget);

        // 1. Unduh HANYA jalur pertama (Candi Cetho)
        await tester.ensureVisible(cethoDownloadBtn);
        await tester.tap(cethoDownloadBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Bug A: HANYA Candi Cetho yang menampilkan Jeda/Batal; Cemoro Sewu tetap Unduh!
        expect(
          find.byKey(ValueKey<String>('mountain-pause-resume-$cethoId')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('mountain-cancel-$cethoId')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('mountain-pause-resume-$sewuId')),
          findsNothing,
        );
        expect(sewuDownloadBtn, findsOneWidget);
        expect(globalService.startedKeys, equals(<String>[cethoId]));

        // 2. Bug A (Jeda): Menjeda Candi Cetho tidak mengubah Cemoro Sewu
        await tester.tap(
          find.byKey(ValueKey<String>('mountain-pause-resume-$cethoId')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('Lanjut'), findsOneWidget);
        expect(sewuDownloadBtn, findsOneWidget);

        // Lanjutkan kembali Candi Cetho agar sedang aktif berjalan di background
        await tester.tap(
          find.byKey(ValueKey<String>('mountain-pause-resume-$cethoId')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(globalService.isActivelyDownloading(cethoId), isTrue);
        expect(find.text('Jeda'), findsOneWidget);

        // 3. Bug B: Keluar dari halaman MountainDetailPage (dispose) saat unduhan berjalan
        await tester.pumpWidget(
          _wrapPhone(tester, const Scaffold(body: Text('Halaman Lain'))),
        );
        await tester.pump();

        // Unduhan di service global tetap hidup & tidak gagal!
        expect(globalService.isActivelyDownloading(cethoId), isTrue);
        expect(globalService.getTaskState(cethoId)?.isFailed, isFalse);

        // 4. Masuk kembali ke MountainDetailPage -> otomatis menyambung ke progres aktif
        await tester.pumpWidget(
          _wrapPhone(
            tester,
            MountainDetailPage(
              key: const ValueKey<String>('detail-visit-2'),
              pack: lawu,
              repository: repo,
              offlineService: globalService,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));

        expect(
          find.byKey(ValueKey<String>('mountain-pause-resume-$cethoId')),
          findsOneWidget,
        );
        expect(find.text('Jeda'), findsOneWidget);
        expect(find.text('Lanjut'), findsNothing);
        expect(
          find.byKey(ValueKey<String>('mountain-download-$sewuId')),
          findsOneWidget,
        );

        // 5. Selesaikan unduhan Candi Cetho -> HANYA Candi Cetho yang jadi Buka Peta
        await globalService.completeControlledDownload(cethoId);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          find.byKey(ValueKey<String>('mountain-open-map-$cethoId')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('mountain-download-$sewuId')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('mountain-open-map-$sewuId')),
          findsNothing,
        );
      },
    );
  });
}
