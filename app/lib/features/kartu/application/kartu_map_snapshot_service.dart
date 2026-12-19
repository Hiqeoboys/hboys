import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show Color, Colors;
import 'package:geo_utils/geo_utils.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart' as mbx;
import 'package:path_provider/path_provider.dart';

import '../../../core/config/hiqeo_api_config.dart';
import '../../../infrastructure/map/mapbox_style_cleaner.dart';
import '../../map/domain/track_geojson.dart';
import '../domain/kartu_data.dart';

/// Menghasilkan dan meng-cache snapshot peta nyata Mapbox (2D topografi & 3D satelit/DEM)
/// untuk preset `Peta 2D GPX` dan `Peta 3D GPX`.
class KartuMapSnapshotService {
  KartuMapSnapshotService._();

  static final KartuMapSnapshotService instance = KartuMapSnapshotService._();

  static const int _maxMemoryEntries = 18;
  final LinkedHashMap<String, Uint8List> _memoryCache =
      LinkedHashMap<String, Uint8List>();
  final Map<String, Future<Uint8List?>> _inFlight =
      <String, Future<Uint8List?>>{};
  Future<void> _nativeQueue = Future<void>.value();

  bool get _supportsNativeSnapshotter =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  String _cacheKey({
    required String sessionId,
    required List<KartuGeoPoint> points,
    required bool is3d,
    required bool isThumbnail,
    required bool showEndpoints,
  }) {
    final first = points.first;
    final last = points.last;
    final safeSession = sessionId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return 'snap_v3_${safeSession}_${is3d ? '3d' : '2d'}_'
        '${isThumbnail ? 'sm' : 'lg'}_${showEndpoints ? 1 : 0}_${points.length}_'
        '${first.lat.toStringAsFixed(4)}_${first.lon.toStringAsFixed(4)}_'
        '${last.lat.toStringAsFixed(4)}_${last.lon.toStringAsFixed(4)}';
  }

  /// Membaca snapshot tersimpan dari cache memori secara sinkron jika tersedia.
  Uint8List? getCachedInMemory({
    required String sessionId,
    required List<KartuGeoPoint> points,
    required bool is3d,
    required bool isThumbnail,
    required bool showEndpoints,
  }) {
    if (points.isEmpty) return null;
    final key = _cacheKey(
      sessionId: sessionId,
      points: points,
      is3d: is3d,
      isThumbnail: isThumbnail,
      showEndpoints: showEndpoints,
    );
    return _memoryCache[key];
  }

  /// Mengambil atau membuat PNG peta geografis nyata untuk rute [points].
  Future<Uint8List?> getOrCreateSnapshot({
    required String sessionId,
    required List<KartuGeoPoint> points,
    required bool is3d,
    required bool isThumbnail,
    required bool showEndpoints,
  }) async {
    if (points.isEmpty) return null;
    final token = HiqeoApiConfig.mapboxAccessToken.trim();
    if (token.isEmpty) return null;

    final key = _cacheKey(
      sessionId: sessionId,
      points: points,
      is3d: is3d,
      isThumbnail: isThumbnail,
      showEndpoints: showEndpoints,
    );

    final mem = _memoryCache[key];
    if (mem != null && mem.isNotEmpty) return mem;

    final disk = await _readDiskCache(key);
    if (disk != null && disk.isNotEmpty) {
      _putMemory(key, disk);
      return disk;
    }

    final existing = _inFlight[key];
    if (existing != null) return existing;

    final future = _generateAndCache(
      key: key,
      token: token,
      points: points,
      is3d: is3d,
      isThumbnail: isThumbnail,
      showEndpoints: showEndpoints,
    );
    _inFlight[key] = future;
    try {
      return await future;
    } finally {
      final removed = _inFlight.remove(key);
      if (removed != null) {
        unawaited(removed);
      }
    }
  }

  Future<Uint8List?> _generateAndCache({
    required String key,
    required String token,
    required List<KartuGeoPoint> points,
    required bool is3d,
    required bool isThumbnail,
    required bool showEndpoints,
  }) async {
    Uint8List? bytes;

    // Untuk thumbnail galeri & 2D: Static Images API cepat, stabil di GPU rendah,
    // serta menampilkan peta geografis aktual + rute + marker awal/akhir.
    if (!is3d || isThumbnail) {
      bytes = await _fetchStaticImageFallback(
        token: token,
        points: points,
        is3d: is3d,
        isThumbnail: isThumbnail,
        showEndpoints: showEndpoints,
      );
      if (bytes == null && _supportsNativeSnapshotter && points.length >= 2) {
        bytes = await _enqueueNativeSnapshot(
          token: token,
          points: points,
          is3d: is3d,
          isThumbnail: isThumbnail,
          showEndpoints: showEndpoints,
        );
      }
    } else {
      // Untuk 3D resolusi penuh: coba native DEM Snapshotter, lalu Static 3D Satelit.
      if (_supportsNativeSnapshotter && points.length >= 2) {
        bytes = await _enqueueNativeSnapshot(
          token: token,
          points: points,
          is3d: true,
          isThumbnail: false,
          showEndpoints: showEndpoints,
        );
      }
      bytes ??= await _fetchStaticImageFallback(
        token: token,
        points: points,
        is3d: true,
        isThumbnail: false,
        showEndpoints: showEndpoints,
      );
    }

    if (bytes != null && bytes.isNotEmpty) {
      _putMemory(key, bytes);
      unawaited(_writeDiskCache(key, bytes));
    }
    return bytes;
  }

  Future<Uint8List?> _enqueueNativeSnapshot({
    required String token,
    required List<KartuGeoPoint> points,
    required bool is3d,
    required bool isThumbnail,
    required bool showEndpoints,
  }) {
    final completer = Completer<Uint8List?>();
    _nativeQueue = _nativeQueue.then((_) async {
      try {
        final result = await _renderNativeSnapshot(
          token: token,
          points: points,
          is3d: is3d,
          isThumbnail: isThumbnail,
          showEndpoints: showEndpoints,
        );
        if (!completer.isCompleted) completer.complete(result);
      } catch (_) {
        if (!completer.isCompleted) completer.complete(null);
      }
    });
    return completer.future;
  }

  Future<Uint8List?> _renderNativeSnapshot({
    required String token,
    required List<KartuGeoPoint> points,
    required bool is3d,
    required bool isThumbnail,
    required bool showEndpoints,
  }) async {
    mbx.Snapshotter? snapshotter;
    try {
      mbx.MapboxOptions.setAccessToken(token);
      final styleCompleter = Completer<void>();
      final width = isThumbnail ? 220.0 : 360.0;
      final height = isThumbnail ? 275.0 : 450.0;
      final extraBottom = isThumbnail ? 28.0 : 42.0;
      final pixelRatio = isThumbnail ? 1.5 : 2.5;

      snapshotter = await mbx.Snapshotter.create(
        options: mbx.MapSnapshotOptions(
          size: mbx.Size(width: width, height: height + extraBottom),
          pixelRatio: pixelRatio,
          showsLogo: false,
          showsAttribution: false,
        ),
        onStyleLoadedListener: (_) {
          if (!styleCompleter.isCompleted) styleCompleter.complete();
        },
        onMapLoadErrorListener: (err) {
          if (!styleCompleter.isCompleted) {
            styleCompleter.completeError(StateError(err.message));
          }
        },
      );

      await snapshotter.setStyleURI(
        is3d ? mbx.MapboxStyles.SATELLITE_STREETS : mbx.MapboxStyles.OUTDOORS,
      );
      await styleCompleter.future.timeout(const Duration(seconds: 5));
      await hideMapboxDefaultPoiAndLabelLayers(snapshotter);

      if (is3d) {
        try {
          await snapshotter.addSource(
            mbx.RasterDemSource(
              id: 'hiqeo-snap-dem',
              url: 'mapbox://mapbox.mapbox-terrain-dem-v1',
              tileSize: 512,
              maxzoom: 14,
            ),
          );
          await snapshotter.setStyleTerrain(
            jsonEncode(<String, Object>{
              'source': 'hiqeo-snap-dem',
              'exaggeration': 1.65,
            }),
          );
        } catch (_) {}
      }

      final routeLatLngs =
          points.map((p) => LatLng(p.lat, p.lon)).toList(growable: false);
      await snapshotter.addSource(
        mbx.GeoJsonSource(
          id: 'kartu-snap-route-src',
          data: latLngsToGeoJsonLine(routeLatLngs),
        ),
      );
      await snapshotter.addLayer(
        mbx.LineLayer(
          id: 'kartu-snap-route-casing',
          sourceId: 'kartu-snap-route-src',
          lineColor: const Color(0xCC06101C).toARGB32(),
          lineWidth: isThumbnail ? 5.5 : 7.0,
          lineCap: mbx.LineCap.ROUND,
          lineJoin: mbx.LineJoin.ROUND,
        ),
      );
      await snapshotter.addLayer(
        mbx.LineLayer(
          id: 'kartu-snap-route-line',
          sourceId: 'kartu-snap-route-src',
          lineColor: (is3d ? const Color(0xFF38BDF8) : const Color(0xFF10B981))
              .toARGB32(),
          lineWidth: isThumbnail ? 3.2 : 4.2,
          lineCap: mbx.LineCap.ROUND,
          lineJoin: mbx.LineJoin.ROUND,
        ),
      );

      if (showEndpoints) {
        await snapshotter.addSource(
          mbx.GeoJsonSource(
            id: 'kartu-snap-start-src',
            data: latLngToGeoJsonPoint(routeLatLngs.first),
          ),
        );
        await snapshotter.addSource(
          mbx.GeoJsonSource(
            id: 'kartu-snap-end-src',
            data: latLngToGeoJsonPoint(routeLatLngs.last),
          ),
        );
        await snapshotter.addLayer(
          mbx.CircleLayer(
            id: 'kartu-snap-start-dot',
            sourceId: 'kartu-snap-start-src',
            circleColor: const Color(0xFF22C55E).toARGB32(),
            circleRadius: isThumbnail ? 4.0 : 5.5,
            circleStrokeColor: Colors.white.toARGB32(),
            circleStrokeWidth: 2.0,
          ),
        );
        await snapshotter.addLayer(
          mbx.CircleLayer(
            id: 'kartu-snap-end-dot',
            sourceId: 'kartu-snap-end-src',
            circleColor: const Color(0xFFF97316).toARGB32(),
            circleRadius: isThumbnail ? 4.5 : 6.0,
            circleStrokeColor: Colors.white.toARGB32(),
            circleStrokeWidth: 2.0,
          ),
        );
      }

      final mbxPoints = _paddedCameraPoints(routeLatLngs);
      final cam = await snapshotter.camera(
        coordinates: mbxPoints,
        padding: mbx.MbxEdgeInsets(
          top: isThumbnail ? 44 : 76,
          left: isThumbnail ? 28 : 44,
          bottom: (isThumbnail ? 72 : 132) + extraBottom,
          right: isThumbnail ? 28 : 44,
        ),
        bearing: is3d ? -25.0 : 0.0,
        pitch: is3d ? 58.0 : 0.0,
      );
      await snapshotter.setCamera(cam);
      final bytes = await snapshotter.start().timeout(
        const Duration(seconds: 6),
      );
      if (bytes == null || bytes.isEmpty) return null;
      return cropBottomMargin(
        bytes,
        cropBottomPx: (extraBottom * pixelRatio).round(),
      );
    } catch (_) {
      return null;
    } finally {
      try {
        await snapshotter?.dispose();
      } catch (_) {}
    }
  }

  /// Memotong margin bawah PNG secara aman agar watermark SDK yang tersisa di
  /// tepi bawah kanvas tidak masuk ke pratinjau maupun ekspor kartu.
  static Uint8List cropBottomMargin(
    Uint8List pngBytes, {
    required int cropBottomPx,
  }) {
    if (pngBytes.isEmpty || cropBottomPx <= 0) return pngBytes;
    final decoded = img.decodeImage(pngBytes);
    if (decoded == null || decoded.height <= cropBottomPx + 8) {
      return pngBytes;
    }
    final cropped = img.copyCrop(
      decoded,
      x: 0,
      y: 0,
      width: decoded.width,
      height: decoded.height - cropBottomPx,
    );
    return Uint8List.fromList(img.encodePng(cropped));
  }

  List<mbx.Point> _paddedCameraPoints(List<LatLng> routeLatLngs) {
    var minLat = routeLatLngs.first.lat;
    var maxLat = routeLatLngs.first.lat;
    var minLon = routeLatLngs.first.lon;
    var maxLon = routeLatLngs.first.lon;
    for (final p in routeLatLngs.skip(1)) {
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lon < minLon) minLon = p.lon;
      if (p.lon > maxLon) maxLon = p.lon;
    }
    if ((maxLat - minLat).abs() < 0.001 && (maxLon - minLon).abs() < 0.001) {
      return <mbx.Point>[
        mbx.Point(coordinates: mbx.Position(minLon - 0.002, minLat - 0.002)),
        mbx.Point(coordinates: mbx.Position(maxLon + 0.002, maxLat + 0.002)),
      ];
    }
    return <mbx.Point>[
      for (final p in routeLatLngs)
        mbx.Point(coordinates: mbx.Position(p.lon, p.lat)),
    ];
  }

  /// Membangun URL Mapbox Static Images API untuk peta 2D Outdoors & 3D Satelit
  /// dengan overlay garis rute GPS, pin awal/akhir, dan framing koordinat aktual.
  @visibleForTesting
  static Uri? buildStaticMapUrl({
    required String token,
    required List<KartuGeoPoint> points,
    required bool is3d,
    required bool isThumbnail,
    required bool showEndpoints,
  }) {
    final cleanToken = token.trim();
    if (cleanToken.isEmpty || points.isEmpty) return null;

    final valid = <KartuGeoPoint>[
      for (final p in points)
        if (p.lat.isFinite &&
            p.lon.isFinite &&
            p.lat.abs() <= 85.05 &&
            p.lon.abs() <= 180.0)
          p,
    ];
    if (valid.isEmpty) return null;

    var minLat = valid.first.lat;
    var maxLat = valid.first.lat;
    var minLon = valid.first.lon;
    var maxLon = valid.first.lon;
    for (final p in valid.skip(1)) {
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lon < minLon) minLon = p.lon;
      if (p.lon > maxLon) maxLon = p.lon;
    }

    final centerLat = (minLat + maxLat) * 0.5;
    final centerLon = (minLon + maxLon) * 0.5;
    final tinySpan =
        (maxLat - minLat).abs() < 0.00025 && (maxLon - minLon).abs() < 0.00025;

    final styleId = is3d ? 'satellite-streets-v12' : 'outdoors-v12';
    final colorHex = is3d ? '38bdf8' : '10b981';
    final w = isThumbnail ? 320 : 640;
    final h = isThumbnail ? 400 : 800;
    final suffix = isThumbnail ? '' : '@2x';

    final overlays = <String>[];
    if (valid.length >= 2) {
      var sampled = downsampleForUrl(valid, maxPoints: 90);
      var encodedPoly = Uri.encodeComponent(encodePolyline(sampled));
      if (encodedPoly.length > 2800) {
        sampled = downsampleForUrl(valid, maxPoints: 55);
        encodedPoly = Uri.encodeComponent(encodePolyline(sampled));
      }
      overlays.add('path-5+06101c-0.72($encodedPoly)');
      overlays.add('path-3+$colorHex-0.98($encodedPoly)');
      if (showEndpoints) {
        overlays.add(
          'pin-s+22c55e(${sampled.first.lon.toStringAsFixed(5)},${sampled.first.lat.toStringAsFixed(5)})',
        );
        overlays.add(
          'pin-s+f97316(${sampled.last.lon.toStringAsFixed(5)},${sampled.last.lat.toStringAsFixed(5)})',
        );
      }
    } else {
      overlays.add(
        'pin-s+22c55e(${valid.first.lon.toStringAsFixed(5)},${valid.first.lat.toStringAsFixed(5)})',
      );
    }

    final overlayStr = overlays.join(',');
    final padding = isThumbnail ? '42,26,72,26' : '84,48,140,48';

    final String cameraSegment;
    final String querySuffix;
    if (is3d || tinySpan) {
      final double zoom;
      if (tinySpan) {
        zoom = 15.0;
      } else {
        final rawZoom = _fitMercatorZoom(
          minLat: minLat,
          maxLat: maxLat,
          minLon: minLon,
          maxLon: maxLon,
          widthPx: w * 0.68,
          heightPx: h * 0.62,
        );
        zoom = (is3d ? rawZoom - 0.35 : rawZoom).clamp(10.0, 15.6);
      }
      final bearing = is3d ? '335' : '0';
      final pitch = is3d ? '58' : '0';
      cameraSegment =
          '${centerLon.toStringAsFixed(5)},${centerLat.toStringAsFixed(5)},${zoom.toStringAsFixed(2)},$bearing,$pitch';
      querySuffix = 'attribution=false&logo=false&access_token=$cleanToken';
    } else {
      cameraSegment = 'auto';
      querySuffix =
          'padding=$padding&attribution=false&logo=false&access_token=$cleanToken';
    }

    return Uri.parse(
      'https://api.mapbox.com/styles/v1/mapbox/$styleId/static/'
      '$overlayStr/$cameraSegment/${w}x$h$suffix?$querySuffix',
    );
  }

  static double _fitMercatorZoom({
    required double minLat,
    required double maxLat,
    required double minLon,
    required double maxLon,
    required double widthPx,
    required double heightPx,
  }) {
    double worldX(double lon) => ((lon + 180.0) / 360.0) * 512.0;
    double worldY(double lat) {
      final sinLat = math.sin(lat * math.pi / 180.0).clamp(-0.9999, 0.9999);
      return (0.5 - math.log((1.0 + sinLat) / (1.0 - sinLat)) / (4.0 * math.pi)) *
          512.0;
    }

    final dx = math.max(1e-5, (worldX(maxLon) - worldX(minLon)).abs());
    final dy = math.max(1e-5, (worldY(minLat) - worldY(maxLat)).abs());
    final zoomX = math.log(widthPx / dx) / math.ln2;
    final zoomY = math.log(heightPx / dy) / math.ln2;
    return math.min(zoomX, zoomY).clamp(10.0, 16.0);
  }

  Future<Uint8List?> _fetchStaticImageFallback({
    required String token,
    required List<KartuGeoPoint> points,
    required bool is3d,
    required bool isThumbnail,
    required bool showEndpoints,
  }) async {
    try {
      final url = buildStaticMapUrl(
        token: token,
        points: points,
        is3d: is3d,
        isThumbnail: isThumbnail,
        showEndpoints: showEndpoints,
      );
      if (url == null) return null;
      final res = await http.get(url).timeout(const Duration(seconds: 7));
      if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
        return res.bodyBytes;
      }
    } catch (_) {}
    return null;
  }

  @visibleForTesting
  static List<KartuGeoPoint> downsampleForUrl(
    List<KartuGeoPoint> pts, {
    required int maxPoints,
  }) {
    if (pts.length <= maxPoints || maxPoints <= 2) return pts;
    List<KartuGeoPoint> candidate = pts;
    for (final tol in const <double>[8.0, 15.0, 26.0, 42.0]) {
      final n = pts.length;
      final keep = List<bool>.filled(n, false);
      keep[0] = true;
      keep[n - 1] = true;
      final stack = <(int, int)>[(0, n - 1)];
      while (stack.isNotEmpty) {
        final (start, end) = stack.removeLast();
        if (end - start <= 1) continue;
        final a = LatLng(pts[start].lat, pts[start].lon);
        final b = LatLng(pts[end].lat, pts[end].lon);
        var maxDist = -1.0;
        var split = -1;
        for (var i = start + 1; i < end; i++) {
          final d = distanceToSegmentMeters(LatLng(pts[i].lat, pts[i].lon), a, b);
          if (d > maxDist) {
            maxDist = d;
            split = i;
          }
        }
        if (split != -1 && maxDist > tol) {
          keep[split] = true;
          stack.add((start, split));
          stack.add((split, end));
        }
      }
      candidate = <KartuGeoPoint>[
        for (var i = 0; i < n; i++)
          if (keep[i]) pts[i],
      ];
      if (candidate.length <= maxPoints) return candidate;
    }
    final step = (candidate.length - 1) / (maxPoints - 1);
    return <KartuGeoPoint>[
      for (var i = 0; i < maxPoints; i++)
        candidate[(i * step).round().clamp(0, candidate.length - 1)],
    ];
  }

  @visibleForTesting
  static String encodePolyline(List<KartuGeoPoint> pts) {
    final sb = StringBuffer();
    var prevLat = 0;
    var prevLon = 0;
    for (final p in pts) {
      final lat = (p.lat * 1e5).round();
      final lon = (p.lon * 1e5).round();
      _writeEncodedValue(lat - prevLat, sb);
      _writeEncodedValue(lon - prevLon, sb);
      prevLat = lat;
      prevLon = lon;
    }
    return sb.toString();
  }

  static void _writeEncodedValue(int value, StringBuffer sb) {
    var v = value < 0 ? ~(value << 1) : (value << 1);
    while (v >= 0x20) {
      sb.writeCharCode((0x20 | (v & 0x1f)) + 63);
      v >>= 5;
    }
    sb.writeCharCode(v + 63);
  }

  void _putMemory(String key, Uint8List bytes) {
    _memoryCache.remove(key);
    _memoryCache[key] = bytes;
    while (_memoryCache.length > _maxMemoryEntries) {
      _memoryCache.remove(_memoryCache.keys.first);
    }
  }

  Future<File?> _cacheFile(String key) async {
    try {
      final dir = await getTemporaryDirectory();
      final folder = Directory('${dir.path}/kartu_map_snapshots');
      if (!await folder.exists()) {
        await folder.create(recursive: true);
      }
      return File('${folder.path}/$key.png');
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> _readDiskCache(String key) async {
    try {
      final file = await _cacheFile(key);
      if (file == null || !await file.exists()) return null;
      final bytes = await file.readAsBytes();
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeDiskCache(String key, Uint8List bytes) async {
    try {
      final file = await _cacheFile(key);
      if (file == null) return;
      await file.writeAsBytes(bytes, flush: true);
    } catch (_) {}
  }
}
