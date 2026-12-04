import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;
import 'package:geo_utils/geo_utils.dart';

import '../../plus/domain/cloud_backup_bundle.dart';
import '../../tracking/domain/track_point.dart';
import '../../trails/domain/track_route.dart';
import 'map_package.dart';

/// Kategori titik pos pada peta jalur 2D Mapbox.
enum Map2dWaypointKind { basecamp, pos, summit }

/// Item pos / basecamp / puncak siap-render untuk layer GeoJSON 2D & kartu info.
@immutable
class Map2dWaypointItem {
  const Map2dWaypointItem({
    required this.name,
    required this.lat,
    required this.lon,
    required this.kind,
    this.elevationM,
    this.distanceFromStartM = 0.0,
    this.symbol,
    this.description,
  });

  final String name;
  final double lat;
  final double lon;
  final Map2dWaypointKind kind;
  final double? elevationM;
  final double distanceFromStartM;
  final String? symbol;
  final String? description;

  LatLng get position => LatLng(lat, lon);

  String get categoryLabel {
    if (kind == Map2dWaypointKind.basecamp) return 'Basecamp';
    if (kind == Map2dWaypointKind.summit) return 'Puncak';
    final raw = '${name.toLowerCase()} ${(symbol ?? '').toLowerCase()}';
    if (raw.contains('air') || raw.contains('water') || raw.contains('mata air')) {
      return 'Sumber Air';
    }
    if (raw.contains('shelter') || raw.contains('camp') || raw.contains('pondok')) {
      return 'Pos & Shelter';
    }
    if (raw.contains('pos')) return 'Pos Pendakian';
    return 'Titik Jalur';
  }
}

/// Menyusun daftar Basecamp, pos perantara, dan Puncak dari [route] dengan
/// penggabungan metadata GPX terdekat dan tanpa duplikasi titik awal/akhir.
List<Map2dWaypointItem> buildRouteWaypointItems(TrackRoute? route) {
  if (route == null || route.points.isEmpty) {
    return const <Map2dWaypointItem>[];
  }

  final items = <Map2dWaypointItem>[];
  final startPt = route.startPoint;
  final endPt = route.summitPoint ?? route.endPoint;

  TrackWaypoint? nearestWptTo(LatLng anchor, double maxMeters) {
    TrackWaypoint? best;
    var bestDist = double.infinity;
    for (final w in route.waypoints) {
      if (!w.lat.isFinite || !w.lon.isFinite || w.name.trim().isEmpty) {
        continue;
      }
      final d = distanceMeters(w.position, anchor);
      if (d <= maxMeters && d < bestDist) {
        bestDist = d;
        best = w;
      }
    }
    return best;
  }

  TrackWaypoint? matchedStart;
  if (startPt != null && startPt.lat.isFinite && startPt.lon.isFinite) {
    matchedStart = nearestWptTo(startPt.position, 45.0);
    items.add(
      Map2dWaypointItem(
        name: matchedStart?.name.trim().isNotEmpty == true
            ? matchedStart!.name.trim()
            : 'Basecamp',
        lat: startPt.lat,
        lon: startPt.lon,
        kind: Map2dWaypointKind.basecamp,
        elevationM: matchedStart?.elevationM ?? startPt.ele,
        distanceFromStartM: 0.0,
        symbol: matchedStart?.symbol,
        description: matchedStart?.description,
      ),
    );
  }

  TrackWaypoint? matchedEnd;
  if (endPt != null && endPt.lat.isFinite && endPt.lon.isFinite) {
    matchedEnd = nearestWptTo(endPt.position, 45.0);
  }

  for (final w in route.waypoints) {
    if (!w.lat.isFinite || !w.lon.isFinite || w.name.trim().isEmpty) {
      continue;
    }
    if (identical(w, matchedStart) || identical(w, matchedEnd)) continue;
    if (startPt != null && distanceMeters(w.position, startPt.position) < 45.0) {
      continue;
    }
    if (endPt != null && distanceMeters(w.position, endPt.position) < 45.0) {
      continue;
    }
    items.add(
      Map2dWaypointItem(
        name: w.name.trim(),
        lat: w.lat,
        lon: w.lon,
        kind: Map2dWaypointKind.pos,
        elevationM: w.elevationM,
        distanceFromStartM: w.distanceFromStartM,
        symbol: w.symbol,
        description: w.description,
      ),
    );
  }

  if (endPt != null && endPt.lat.isFinite && endPt.lon.isFinite) {
    items.add(
      Map2dWaypointItem(
        name: matchedEnd?.name.trim().isNotEmpty == true
            ? matchedEnd!.name.trim()
            : 'Puncak',
        lat: endPt.lat,
        lon: endPt.lon,
        kind: Map2dWaypointKind.summit,
        elevationM: matchedEnd?.elevationM ?? endPt.ele,
        distanceFromStartM: route.totalDistanceM,
        symbol: matchedEnd?.symbol,
        description: matchedEnd?.description,
      ),
    );
  }

  return List<Map2dWaypointItem>.unmodifiable(items);
}

/// Menentukan waypoint terdekat yang diketuk pengguna sesuai level zoom peta.
Map2dWaypointItem? findTappedWaypoint({
  required LatLng tapPoint,
  required List<Map2dWaypointItem> waypoints,
  required double zoom,
}) {
  if (waypoints.isEmpty || !tapPoint.lat.isFinite || !tapPoint.lon.isFinite) {
    return null;
  }
  final clampedZoom = zoom.isFinite ? zoom.clamp(2.0, 20.0) : 13.5;
  final cosLat = math.cos(tapPoint.lat * math.pi / 180.0).abs().clamp(0.1, 1.0);
  final metersPerPixel =
      156543.03392 * cosLat / math.pow(2.0, clampedZoom).toDouble();
  final hitRadiusM = (38.0 * metersPerPixel).clamp(30.0, 2400.0);

  Map2dWaypointItem? best;
  var bestDist = double.infinity;
  for (final item in waypoints) {
    final distM = distanceMeters(tapPoint, item.position);
    if (distM.isFinite && distM <= hitRadiusM && distM < bestDist) {
      bestDist = distM;
      best = item;
    }
  }
  return best;
}

String trackRouteWaypointsToGeoJson(List<Map2dWaypointItem> waypoints) {
  final intermediate = waypoints
      .where((w) => w.kind == Map2dWaypointKind.pos)
      .toList(growable: false);
  if (intermediate.isEmpty) {
    return jsonEncode({
      'type': 'FeatureCollection',
      'features': <Object?>[],
    });
  }
  return jsonEncode({
    'type': 'FeatureCollection',
    'features': [
      for (final w in intermediate)
        {
          'type': 'Feature',
          'properties': <String, Object?>{
            'name': w.name,
            'kind': w.kind.name,
            if (w.elevationM != null) 'ele': w.elevationM,
          },
          'geometry': {
            'type': 'Point',
            'coordinates': [w.lon, w.lat],
          },
        },
    ],
  });
}

String trailsToGeoJson(List<MapTrail> trails) {
  return jsonEncode({
    'type': 'FeatureCollection',
    'features': [
      for (final trail in trails) trail.toGeoJsonFeature(),
    ],
  });
}

/// Titik terakhir rekaman sebagai Point, atau koleksi kosong bila belum ada
/// titik. Mapbox menolak geometri Point tanpa koordinat.
String trackPointToGeoJson(TrackPoint? point) {
  if (point == null) {
    return jsonEncode({
      'type': 'FeatureCollection',
      'features': <Object?>[],
    });
  }
  return jsonEncode({
    'type': 'FeatureCollection',
    'features': [
      {
        'type': 'Feature',
        'properties': <String, Object?>{},
        'geometry': {
          'type': 'Point',
          'coordinates': [point.lon, point.lat],
        },
      },
    ],
  });
}

/// Jejak rekaman sebagai satu LineString. Kurang dari dua titik menghasilkan
/// koleksi kosong agar Mapbox tidak menerima geometri tidak valid.
/// Disimplifikasi adaptif bila titik melebihi 800 agar belokan tetap halus & GPU ringan.
String trackPointsToGeoJson(List<TrackPoint> points) {
  if (points.length < 2) {
    return jsonEncode({
      'type': 'FeatureCollection',
      'features': <Object?>[],
    });
  }
  final drawPoints = points.length > 800
      ? simplifyTrackPoints(points, epsilonMeters: 4.5, maxPoints: 1200)
      : points;
  return jsonEncode({
    'type': 'FeatureCollection',
    'features': [
      {
        'type': 'Feature',
        'properties': {'point_count': drawPoints.length},
        'geometry': {
          'type': 'LineString',
          'coordinates': [
            for (final point in drawPoints) [point.lon, point.lat],
          ],
        },
      },
    ],
  });
}

/// Rute GPX sebagai GeoJSON `LineString` (1 segmen) atau `MultiLineString`
/// (> 1 `<trkseg>`) agar tidak menarik garis lurus lompatan antarsegmen.
String trackRouteLineToGeoJson(TrackRoute? route) {
  if (route == null) {
    return jsonEncode({
      'type': 'FeatureCollection',
      'features': <Object?>[],
    });
  }

  final rawSegs = route.simplifiedSegments.isNotEmpty
      ? route.simplifiedSegments
      : route.segments;
  var drawSegments = <List<TrackRoutePoint>>[
    for (final seg in rawSegs)
      if (seg.length >= 2) seg,
  ];
  if (drawSegments.isEmpty) {
    final fallback =
        route.simplifiedPoints.length >= 2 ? route.simplifiedPoints : route.points;
    if (fallback.length >= 2) {
      drawSegments = <List<TrackRoutePoint>>[fallback];
    }
  }
  if (drawSegments.isEmpty) {
    return jsonEncode({
      'type': 'FeatureCollection',
      'features': <Object?>[],
    });
  }

  const maxTotalPoints = 2500;
  var totalCount =
      drawSegments.fold<int>(0, (sum, seg) => sum + seg.length);
  if (totalCount > maxTotalPoints) {
    for (final tol in const <double>[7.0, 10.0]) {
      if (totalCount <= maxTotalPoints) break;
      drawSegments = <List<TrackRoutePoint>>[
        for (final seg in drawSegments) simplifyDouglasPeucker(seg, toleranceM: tol),
      ];
      totalCount = drawSegments.fold<int>(0, (sum, seg) => sum + seg.length);
    }
  }

  final geometry = drawSegments.length == 1
      ? <String, Object?>{
          'type': 'LineString',
          'coordinates': [
            for (final point in drawSegments.first) [point.lon, point.lat],
          ],
        }
      : <String, Object?>{
          'type': 'MultiLineString',
          'coordinates': [
            for (final seg in drawSegments)
              [
                for (final point in seg) [point.lon, point.lat],
              ],
          ],
        };

  return jsonEncode({
    'type': 'FeatureCollection',
    'features': [
      {
        'type': 'Feature',
        'properties': {
          'id': route.id,
          'name': route.name,
          'point_count': totalCount,
        },
        'geometry': geometry,
      },
    ],
  });
}

/// Titik penanda awal atau akhir jalur GPX sebagai GeoJSON `Point`.
String trackRouteMarkerToGeoJson(
  TrackRoutePoint? point, {
  required String role,
  String? name,
}) {
  if (point == null) {
    return jsonEncode({
      'type': 'FeatureCollection',
      'features': <Object?>[],
    });
  }
  final resolvedName = (name != null && name.trim().isNotEmpty)
      ? name.trim()
      : (role == 'start' ? 'Basecamp' : 'Puncak');
  return jsonEncode({
    'type': 'FeatureCollection',
    'features': [
      {
        'type': 'Feature',
        'properties': {
          'role': role,
          'name': resolvedName,
          if (point.ele != null) 'ele': point.ele,
        },
        'geometry': {
          'type': 'Point',
          'coordinates': [point.lon, point.lat],
        },
      },
    ],
  });
}

/// Daftar LatLng sebagai GeoJSON LineString untuk lintasan panduan dan garis lurus.
String latLngsToGeoJsonLine(List<LatLng>? points) {
  if (points == null || points.length < 2) {
    return jsonEncode({
      'type': 'FeatureCollection',
      'features': <Object?>[],
    });
  }
  return jsonEncode({
    'type': 'FeatureCollection',
    'features': [
      {
        'type': 'Feature',
        'properties': <String, Object?>{},
        'geometry': {
          'type': 'LineString',
          'coordinates': [
            for (final p in points) [p.lon, p.lat],
          ],
        },
      },
    ],
  });
}

/// Titik koordinat LatLng tunggal sebagai GeoJSON Point untuk penanda target.
String latLngToGeoJsonPoint(LatLng? point) {
  if (point == null) {
    return jsonEncode({
      'type': 'FeatureCollection',
      'features': <Object?>[],
    });
  }
  return jsonEncode({
    'type': 'FeatureCollection',
    'features': [
      {
        'type': 'Feature',
        'properties': <String, Object?>{},
        'geometry': {
          'type': 'Point',
          'coordinates': [point.lon, point.lat],
        },
      },
    ],
  });
}
