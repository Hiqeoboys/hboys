import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geo_utils/geo_utils.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/map/application/offline_pack_service.dart';
import 'package:nama_app/features/map/domain/map_package.dart';
import 'package:nama_app/features/map/domain/mountain_pack.dart';
import 'package:nama_app/features/map/domain/mountain_pack_data.dart';
import 'package:nama_app/features/map/domain/offline_map_size_estimator.dart';
import 'package:nama_app/features/map/domain/trail_geojson_registry.dart';
import 'package:nama_app/features/plus/presentation/widgets/piko_plus_gateway_sheet.dart';
import 'package:nama_app/features/trails/data/gpx_loader.dart';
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

const String _sampleGpx = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="HiqeoTest">
  <trk><name>Test Trail</name><trkseg>
    <trkpt lat="-8.340" lon="115.450"><ele>1100</ele></trkpt>
    <trkpt lat="-8.342" lon="115.480"><ele>2200</ele></trkpt>
    <trkpt lat="-8.342" lon="115.507"><ele>3031</ele></trkpt>
  </trkseg></trk>
</gpx>''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Item 9-12: Remote GPX Cache, 37 GeoJSON, Akurasi Ukuran & Batas Anonim 1 Peta', () {
    late Directory tempCacheDir;

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      GpxLoader.clearCacheForTesting();
      tempCacheDir = await Directory.systemTemp.createTemp('hiqeo_gpx_test_');
      GpxLoader.cacheDirectoryProviderForTesting = () async => tempCacheDir;
      GpxLoader.remoteFetcherForTesting = null;
    });

    tearDown(() async {
      GpxLoader.cacheDirectoryProviderForTesting = null;
      GpxLoader.remoteFetcherForTesting = null;
      GpxLoader.clearCacheForTesting();
      if (await tempCacheDir.exists()) {
        await tempCacheDir.delete(recursive: true);
      }
    });

    test('GpxLoader mengunduh dari API AWS lalu tetap berjalan 100% offline dari cache disk', () async {
      var networkCalls = 0;
      GpxLoader.remoteFetcherForTesting = (trailId, ifNoneMatch) async {
        networkCalls++;
        expect(trailId, 'agung_besakih');
        return (
          statusCode: 200,
          bytes: Uint8List.fromList(_sampleGpx.codeUnits),
          etag: '"etag-agung-v1"',
        );
      };

      final route1 = await GpxLoader.downloadAndCacheTrailGpx('agung_besakih');
      expect(route1.points, hasLength(3));
      expect(networkCalls, 1);

      // Putus jaringan + kosongkan memory cache -> wajib tetap sukses dari disk cache!
      GpxLoader.clearCacheForTesting();
      GpxLoader.remoteFetcherForTesting = (_, __) async =>
          throw const SocketException('offline');

      final offlineRoute =
          await GpxLoader.loadAsset('assets/gpx/AGUNG VIA BESAKIH.gpx');
      expect(offlineRoute.points, hasLength(3));
    });

    test('Seluruh 37 file GeoJSON gunung terpetakan dan valid di assets/geojson/', () async {
      expect(TrailGeoJsonRegistry.kTrailGeoJsonAssets, hasLength(37));
      for (final entry in TrailGeoJsonRegistry.kTrailGeoJsonAssets.entries) {
        final f = File(entry.value);
        expect(f.existsSync(), isTrue, reason: 'Missing GeoJSON: ${entry.value}');
        final rings =
            TrailGeoJsonRegistry.parseGeoJsonPolygonRings(f.readAsStringSync());
        expect(rings, isNotEmpty, reason: 'Invalid Polygon in ${entry.value}');
      }

      final packs = MountainPackData.createDefaultPacks();
      final gede = packs.firstWhere((p) => p.id == 'gede');
      final gedeGeom = await TrailGeoJsonRegistry.resolveGeometryForPack(
        gede,
        bundle: _DiskAssetBundle(),
      );
      expect(gedeGeom.usesGeoJson, isTrue);
      expect(
        gedeGeom.matchedGeoJsonPaths,
        contains('assets/geojson/gede via putri.geojson'),
      );

      final agung = packs.firstWhere((p) => p.id == 'agung');
      final agungGeom = await TrailGeoJsonRegistry.resolveGeometryForPack(
        agung,
        bundle: _DiskAssetBundle(),
      );
      expect(agungGeom.usesGeoJson, isTrue);
      expect(
        agungGeom.matchedGeoJsonPaths,
        contains('assets/geojson/agung via besakih.geojson'),
      );

      final merbabu = packs.firstWhere((p) => p.id == 'merbabu');
      final merbabuGeom = await TrailGeoJsonRegistry.resolveGeometryForPack(
        merbabu,
        bundle: _DiskAssetBundle(),
      );
      expect(merbabuGeom.usesGeoJson, isTrue);
      expect(
        merbabuGeom.matchedGeoJsonPaths,
        containsAll(<String>[
          'assets/geojson/merbabu via selo.geojson',
          'assets/geojson/merbabu via suwanting.geojson',
          'assets/geojson/merbabu via thekelan.geojson',
        ]),
      );

      // Pastikan 3 jalur yang nama berkas GeoJSON-nya berbeda dari trail_id tetap tersambung.
      for (final expected in <String, String>{
        'argopuro': 'assets/geojson/argopuro via baderan.geojson',
        'semeru': 'assets/geojson/semeru via ranu pane.geojson',
        'talang': 'assets/geojson/talang via batumbuk.geojson',
      }.entries) {
        final pack = packs.firstWhere((p) => p.id == expected.key);
        final geom = await TrailGeoJsonRegistry.resolveGeometryForPack(
          pack,
          bundle: _DiskAssetBundle(),
        );
        expect(geom.usesGeoJson, isTrue, reason: 'Expected GeoJSON for ${expected.key}');
        expect(geom.matchedGeoJsonPaths, contains(expected.value));
      }

      // Jalur tanpa berkas GeoJSON memakai fallback koridor GPX ketat.
      final syntheticNoGeoJson = MountainPack(
        id: 'synthetic_no_geojson',
        name: 'Gunung Uji Fallback',
        province: 'Jawa Timur',
        elevationM: 2500,
        trailCount: 1,
        sizeMb: 10,
        package: MountainMapPackage(
          id: 'synthetic_no_geojson',
          name: 'Gunung Uji Fallback',
          version: 1,
          dataDateUtc: DateTime.utc(2026, 1, 1),
          verified: false,
          offline: const OfflineConfig(
            bounds: GeoBounds(south: -8.0, west: 112.0, north: -7.95, east: 112.05),
            minZoom: 10,
            maxZoom: 15,
            maxAreaKm2: 50,
            maxTiles: 2000,
          ),
          trails: <MapTrail>[
            MapTrail(
              id: 'synthetic_trail_only',
              name: 'Via Uji',
              source: 'synthetic',
              verified: false,
              points: const <LatLng>[
                LatLng(-7.99, 112.01),
                LatLng(-7.97, 112.03),
              ],
            ),
          ],
        ),
      );
      final fallbackGeom = await TrailGeoJsonRegistry.resolveGeometryForPack(
        syntheticNoGeoJson,
        bundle: _DiskAssetBundle(),
      );
      expect(fallbackGeom.usesGeoJson, isFalse);

      final sizeEst = OfflineMapSizeEstimator.estimateForGeometry(agungGeom);
      expect(sizeEst.vector2dTiles, greaterThan(0));
      expect(sizeEst.satelliteTiles, greaterThan(0));
      expect(sizeEst.dem3dTiles, greaterThan(0));
      expect(sizeEst.sizeMb, greaterThanOrEqualTo(5));

      final descriptors = OfflinePackService.buildOfflineTilesetDescriptors(
        minZoom: 10,
        maxZoom: 15,
      );
      expect(descriptors[0].styleURI, MapboxStyles.OUTDOORS);
      expect(descriptors[1].styleURI, MapboxStyles.SATELLITE_STREETS);
      expect(descriptors[1].maxZoom, 14);
      expect(descriptors[2].maxZoom, 14);
    });

    test('User anonim dibatasi maks 1 peta offline dan bisa mengunduh lagi setelah hapus', () async {
      final packs = MountainPackData.createDefaultPacks();
      final first = packs[0];
      final second = packs[1];
      final service = OfflinePackService();

      GpxLoader.remoteFetcherForTesting = (trailId, _) async => (
            statusCode: 200,
            bytes: Uint8List.fromList(_sampleGpx.codeUnits),
            etag: '"v1"',
          );

      // Peta ke-1 berhasil untuk anonim (hasPlus: false bawaan)
      await service.startDownload(first, ignoreMobileData: true);
      expect(
        await service.canDownloadMoreForPlan(hasPlus: false, packId: second.id),
        isFalse,
      );

      // Peta ke-2 wajib ditolak dengan OfflineMapLimitReachedException
      await expectLater(
        () => service.startDownload(second, ignoreMobileData: true),
        throwsA(isA<OfflineMapLimitReachedException>()),
      );

      // Setelah hapus peta ke-1 -> anonim boleh mengunduh 1 peta lain
      await service.deletePack(first.id);
      expect(
        await service.canDownloadMoreForPlan(hasPlus: false, packId: second.id),
        isTrue,
      );
      await service.startDownload(second, ignoreMobileData: true);
      expect(await service.getDownloadedPackIds(), contains(second.id));
    });

    testWidgets('PikoPlusGatewaySheet menampilkan panduan login + Hiqeo Plus untuk user anonim', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: hiqeoLightTheme,
          home: const Scaffold(
            body: PikoPlusGatewaySheet(
              isSignedIn: false,
              mountainName: 'Gunung Merbabu',
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Batas 1 Peta Offline Tercapai'), findsOneWidget);
      expect(find.text('Masuk Akun Hiqeo'), findsOneWidget);
      expect(find.text('Lihat Paket Hiqeo Plus'), findsOneWidget);
      expect(find.textContaining('Gunung Merbabu'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: hiqeoLightTheme,
          home: const Scaffold(
            body: PikoPlusGatewaySheet(
              isSignedIn: true,
              mountainName: 'Gunung Merbabu',
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Tingkatkan ke Hiqeo Plus'), findsOneWidget);
    });
  });
}
