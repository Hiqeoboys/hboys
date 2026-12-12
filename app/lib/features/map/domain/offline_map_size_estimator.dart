import 'dart:math' as math;

import 'trail_geojson_registry.dart';

/// Hasil estimasi ukuran unduhan peta offline multi-layer (2D, Satelit, 3D Terrain DEM).
class OfflineMapSizeEstimate {
  const OfflineMapSizeEstimate({
    required this.totalBytes,
    required this.vector2dTiles,
    required this.satelliteTiles,
    required this.dem3dTiles,
    required this.usesGeoJson,
  });

  final int totalBytes;
  final int vector2dTiles;
  final int satelliteTiles;
  final int dem3dTiles;
  final bool usesGeoJson;

  int get totalTiles => vector2dTiles + satelliteTiles + dem3dTiles;

  int get sizeMb => math.max(1, (totalBytes / (1024 * 1024)).ceil());

  double get exactMb => totalBytes / (1024 * 1024);
}

/// Kalkulator ukuran ubin Web Mercator deterministik untuk 3 layer Mapbox Offline
/// (2D Outdoors z10-15, Satelit z10-14, Terrain DEM 3D z10-14) berbasis geometri persis.
class OfflineMapSizeEstimator {
  const OfflineMapSizeEstimator._();

  static const int outdoorsMinZoom = 10;
  static const int outdoorsMaxZoom = 15;
  static const int satelliteMaxZoomCap = 14;
  static const int terrainDemMaxZoomCap = 14;

  // Rata-rata ukuran ubin terkalibrasi di area pegunungan Indonesia:
  // Outdoors vektor pbf ~32 KB, Satelit JPEG ~38 KB, Terrain-DEM webp ~20 KB.
  static const int bytesPerOutdoorsTile = 32 * 1024;
  static const int bytesPerSatelliteTile = 38 * 1024;
  static const int bytesPerDemTile = 20 * 1024;

  // Style pack Outdoors + Satellite Streets + font glyphs & sprites + metadata GPX lokal.
  static const int styleAndGpxOverheadBytes = 5 * 1024 * 1024;

  static int satelliteMaxZoomFor(int maxZoom) =>
      math.min(maxZoom, satelliteMaxZoomCap).clamp(outdoorsMinZoom, satelliteMaxZoomCap);

  static int terrainDemMaxZoomFor(int maxZoom) =>
      math.min(maxZoom, terrainDemMaxZoomCap).clamp(outdoorsMinZoom, terrainDemMaxZoomCap);

  static OfflineMapSizeEstimate estimateForGeometry(
    ResolvedOfflineRegionGeometry geometry, {
    int minZoom = outdoorsMinZoom,
    int maxZoom = outdoorsMaxZoom,
  }) {
    final safeMin = minZoom.clamp(0, 14);
    final safeMax = math.max(safeMin, maxZoom).clamp(safeMin, 15);
    final satMax = math.min(safeMax, satelliteMaxZoomCap);
    final demMax = math.min(safeMax, terrainDemMaxZoomCap);

    var vectorTiles = 0;
    var satTiles = 0;
    var demTiles = 0;

    for (var z = safeMin; z <= safeMax; z++) {
      final count = _countIntersectingTilesAtZoom(geometry.polygonRings, z);
      vectorTiles += count;
      if (z <= satMax) satTiles += count;
      if (z <= demMax) demTiles += count;
    }

    final totalBytes = styleAndGpxOverheadBytes +
        (vectorTiles * bytesPerOutdoorsTile) +
        (satTiles * bytesPerSatelliteTile) +
        (demTiles * bytesPerDemTile);

    return OfflineMapSizeEstimate(
      totalBytes: totalBytes,
      vector2dTiles: vectorTiles,
      satelliteTiles: satTiles,
      dem3dTiles: demTiles,
      usesGeoJson: geometry.usesGeoJson,
    );
  }

  static int _lonToTileX(double lon, int zoom) {
    final n = 1 << zoom;
    final clamped = lon.clamp(-180.0, 180.0);
    return (((clamped + 180.0) / 360.0) * n).floor().clamp(0, n - 1);
  }

  static int _latToTileY(double lat, int zoom) {
    final n = 1 << zoom;
    final clampedLat = lat.clamp(-85.05112878, 85.05112878);
    final rad = clampedLat * math.pi / 180.0;
    final y =
        (1.0 - math.log(math.tan(rad) + 1.0 / math.cos(rad)) / math.pi) * 0.5 * n;
    return y.floor().clamp(0, n - 1);
  }

  static ({double south, double west, double north, double east}) _tileBounds(
    int x,
    int y,
    int zoom,
  ) {
    final n = (1 << zoom).toDouble();
    final west = (x / n) * 360.0 - 180.0;
    final east = ((x + 1) / n) * 360.0 - 180.0;
    double yToLat(int ty) {
      final t = math.pi - (2.0 * math.pi * ty) / n;
      return (180.0 / math.pi) * math.atan(0.5 * (math.exp(t) - math.exp(-t)));
    }

    return (south: yToLat(y + 1), west: west, north: yToLat(y), east: east);
  }

  static int _countIntersectingTilesAtZoom(
    List<List<List<double>>> rings,
    int zoom,
  ) {
    if (rings.isEmpty) return 1;
    final seen = <int>{};
    for (final ring in rings) {
      if (ring.length < 3) continue;
      var minLon = ring.first[0];
      var maxLon = ring.first[0];
      var minLat = ring.first[1];
      var maxLat = ring.first[1];
      for (final pt in ring) {
        if (pt[0] < minLon) minLon = pt[0];
        if (pt[0] > maxLon) maxLon = pt[0];
        if (pt[1] < minLat) minLat = pt[1];
        if (pt[1] > maxLat) maxLat = pt[1];
      }

      final x0 = _lonToTileX(minLon, zoom);
      final x1 = _lonToTileX(maxLon, zoom);
      final y0 = _latToTileY(maxLat, zoom);
      final y1 = _latToTileY(minLat, zoom);

      for (var tx = x0; tx <= x1; tx++) {
        for (var ty = y0; ty <= y1; ty++) {
          final b = _tileBounds(tx, ty, zoom);
          if (_tileIntersectsRing(b, ring)) {
            seen.add((tx << 20) | ty);
          }
        }
      }
    }
    return math.max(1, seen.length);
  }

  static bool _tileIntersectsRing(
    ({double south, double west, double north, double east}) box,
    List<List<double>> ring,
  ) {
    for (final pt in ring) {
      if (pt[0] >= box.west &&
          pt[0] <= box.east &&
          pt[1] >= box.south &&
          pt[1] <= box.north) {
        return true;
      }
    }

    final samples = <List<double>>[
      <double>[(box.west + box.east) * 0.5, (box.south + box.north) * 0.5],
      <double>[box.west, box.south],
      <double>[box.east, box.south],
      <double>[box.east, box.north],
      <double>[box.west, box.north],
    ];
    for (final s in samples) {
      if (_pointInRing(s[0], s[1], ring)) return true;
    }

    for (var i = 0; i < ring.length - 1; i++) {
      final ax = ring[i][0];
      final ay = ring[i][1];
      final bx = ring[i + 1][0];
      final by = ring[i + 1][1];
      if (math.max(ax, bx) < box.west ||
          math.min(ax, bx) > box.east ||
          math.max(ay, by) < box.south ||
          math.min(ay, by) > box.north) {
        continue;
      }
      if (_segmentsIntersect(ax, ay, bx, by, box.west, box.south, box.east, box.south) ||
          _segmentsIntersect(ax, ay, bx, by, box.east, box.south, box.east, box.north) ||
          _segmentsIntersect(ax, ay, bx, by, box.east, box.north, box.west, box.north) ||
          _segmentsIntersect(ax, ay, bx, by, box.west, box.north, box.west, box.south)) {
        return true;
      }
    }
    return false;
  }

  static bool _pointInRing(double x, double y, List<List<double>> ring) {
    var inside = false;
    for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
      final xi = ring[i][0];
      final yi = ring[i][1];
      final xj = ring[j][0];
      final yj = ring[j][1];
      final intersects = ((yi > y) != (yj > y)) &&
          (x < (xj - xi) * (y - yi) / ((yj - yi) == 0 ? 1e-12 : (yj - yi)) + xi);
      if (intersects) inside = !inside;
    }
    return inside;
  }

  static bool _segmentsIntersect(
    double ax,
    double ay,
    double bx,
    double by,
    double cx,
    double cy,
    double dx,
    double dy,
  ) {
    double orient(double px, double py, double qx, double qy, double rx, double ry) =>
        (qx - px) * (ry - py) - (qy - py) * (rx - px);
    final o1 = orient(ax, ay, bx, by, cx, cy);
    final o2 = orient(ax, ay, bx, by, dx, dy);
    final o3 = orient(cx, cy, dx, dy, ax, ay);
    final o4 = orient(cx, cy, dx, dy, bx, by);
    return (o1 > 0) != (o2 > 0) && (o3 > 0) != (o4 > 0);
  }
}
