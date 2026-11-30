import 'dart:math' as math;

import 'package:geo_utils/geo_utils.dart';
import 'package:gpx/gpx.dart';

import 'track_route.dart';

/// Hasil parsing nama berkas GPX berformat `"NAMA GUNUNG VIA RUTE.gpx"`.
class ParsedGpxFileName {
  const ParsedGpxFileName({
    required this.mountainId,
    required this.mountainName,
    required this.trailId,
    required this.trailName,
  });

  final String mountainId;
  final String mountainName;
  final String trailId;
  final String trailName;
}

/// Menormalkan fragmen nama gunung atau jalur menjadi slug snake_case huruf kecil.
String slugifyTrailToken(String value, {String fallback = 'jalur'}) {
  final normalized = value
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return normalized.isEmpty ? fallback : normalized;
}

/// Mengubah teks menjadi Title Case rapi.
String toTitleCaseLabel(String value) {
  final words = value
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList(growable: false);
  if (words.isEmpty) return '';
  return words
      .map(
        (w) => w.length == 1
            ? w.toUpperCase()
            : '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}',
      )
      .join(' ');
}

/// Mem-parsing nama berkas GPX berformat `"NAMA GUNUNG VIA RUTE.gpx"` atau `.gpx.gz`.
/// Pemisahan kata `VIA` bersifat case-insensitive dan identik di app maupun skrip sync.
ParsedGpxFileName parseGpxTrailFilename(String assetPath) {
  final decoded = Uri.decodeFull(assetPath);
  final slash = math.max(decoded.lastIndexOf('/'), decoded.lastIndexOf('\\'));
  final fileName = slash >= 0 ? decoded.substring(slash + 1) : decoded;
  final stem = fileName
      .replaceFirst(RegExp(r'\.gpx(?:\.gz)?$', caseSensitive: false), '')
      .replaceAll(RegExp(r'[-_—–]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  final viaMatch = RegExp(r'\s+via\s+', caseSensitive: false).firstMatch(stem);
  final String rawMountain;
  final String? rawTrail;
  if (viaMatch != null) {
    rawMountain = stem.substring(0, viaMatch.start).trim();
    rawTrail = stem.substring(viaMatch.end).trim();
  } else {
    rawMountain = stem;
    rawTrail = null;
  }

  final bareMountain = rawMountain
      .replaceFirst(
        RegExp(r'^(?:gunung|gn\.?|mt\.?)\s+', caseSensitive: false),
        '',
      )
      .trim();
  final safeMountain = bareMountain.isEmpty ? stem : bareMountain;
  final mountainId = slugifyTrailToken(safeMountain, fallback: 'gunung');
  final mountainName = 'Gunung ${toTitleCaseLabel(safeMountain)}';

  final String trailName;
  final String trailSlugPart;
  if (rawTrail == null || rawTrail.isEmpty) {
    trailName = 'Jalur Utama';
    trailSlugPart = 'utama';
  } else {
    final bareTrail = rawTrail
        .replaceFirst(RegExp(r'^(?:via|jalur)\s+', caseSensitive: false), '')
        .trim();
    final safeTrail = bareTrail.isEmpty ? rawTrail : bareTrail;
    trailName = 'Via ${toTitleCaseLabel(safeTrail)}';
    trailSlugPart = slugifyTrailToken(safeTrail);
  }

  return ParsedGpxFileName(
    mountainId: mountainId,
    mountainName: mountainName,
    trailId: '${mountainId}_$trailSlugPart',
    trailName: trailName,
  );
}

final RegExp _regionTagRegex = RegExp(
  r'<\s*(?:[a-zA-Z0-9_-]+:)?region\s*>\s*([^<]+?)\s*<\s*/\s*(?:[a-zA-Z0-9_-]+:)?region\s*>',
  caseSensitive: false,
);

String? _extractRegionTag(String xml) {
  final match = _regionTagRegex.firstMatch(xml);
  final raw = match?.group(1)?.trim();
  if (raw == null || raw.isEmpty) return null;
  return raw;
}

TrackRoutePoint? _convertWpt(Wpt wpt) {
  final lat = wpt.lat;
  final lon = wpt.lon;
  if (lat == null || lon == null || !lat.isFinite || !lon.isFinite) {
    return null;
  }
  if (lat < -90 || lat > 90 || lon < -180 || lon > 180) {
    return null;
  }
  final ele = (wpt.ele != null && wpt.ele!.isFinite) ? wpt.ele : null;
  final time = wpt.time?.toUtc();
  return TrackRoutePoint(
    lat: lat,
    lon: lon,
    ele: ele,
    time: time,
  );
}

List<TrackWaypoint> _extractWaypoints(
  List<Wpt> rawWpts,
  List<TrackRoutePoint> points,
) {
  if (rawWpts.isEmpty) return const <TrackWaypoint>[];
  final cumulative = <double>[0.0];
  for (var i = 1; i < points.length; i++) {
    cumulative.add(
      cumulative.last +
          distanceMeters(points[i - 1].position, points[i].position),
    );
  }

  final result = <TrackWaypoint>[];
  for (final wpt in rawWpts) {
    final lat = wpt.lat;
    final lon = wpt.lon;
    final name = wpt.name?.trim();
    if (lat == null ||
        lon == null ||
        !lat.isFinite ||
        !lon.isFinite ||
        name == null ||
        name.isEmpty) {
      continue;
    }
    if (lat < -90 || lat > 90 || lon < -180 || lon > 180) continue;

    double? ele = (wpt.ele != null && wpt.ele!.isFinite) ? wpt.ele : null;
    var distFromStart = 0.0;
    if (points.isNotEmpty) {
      final wptPos = LatLng(lat, lon);
      var bestIdx = 0;
      var bestDist = double.infinity;
      for (var i = 0; i < points.length; i++) {
        final d = distanceMeters(wptPos, points[i].position);
        if (d < bestDist) {
          bestDist = d;
          bestIdx = i;
        }
      }
      distFromStart = cumulative[bestIdx];
      ele ??= points[bestIdx].ele;
    }

    final descTrimmed = wpt.desc?.trim();
    final cmtTrimmed = wpt.cmt?.trim();
    final resolvedDesc = (descTrimmed != null && descTrimmed.isNotEmpty)
        ? descTrimmed
        : ((cmtTrimmed != null && cmtTrimmed.isNotEmpty) ? cmtTrimmed : null);

    result.add(
      TrackWaypoint(
        name: name,
        lat: lat,
        lon: lon,
        elevationM: ele,
        distanceFromStartM: distFromStart,
        symbol: wpt.sym?.trim(),
        description: resolvedDesc,
      ),
    );
  }
  result.sort(
    (a, b) => a.distanceFromStartM.compareTo(b.distanceFromStartM),
  );
  return List<TrackWaypoint>.unmodifiable(result);
}

/// Mem-parsing string XML GPX menjadi [TrackRoute] secara sinkron tanpa ketergantungan Flutter.
TrackRoute parseGpxXmlString(
  String xmlString, {
  String id = 'gpx_route',
  String defaultName = 'Jalur GPX',
  double simplifyToleranceM = 5.0,
  double elevationThresholdM = 2.5,
}) {
  final gpx = GpxReader().fromString(xmlString);
  final points = <TrackRoutePoint>[];
  String? resolvedName;
  String? resolvedDescription = gpx.metadata?.desc?.trim();

  for (final trk in gpx.trks) {
    if (resolvedName == null && (trk.name?.trim().isNotEmpty ?? false)) {
      resolvedName = trk.name!.trim();
    }
    if ((resolvedDescription == null || resolvedDescription.isEmpty) &&
        (trk.desc?.trim().isNotEmpty ?? false)) {
      resolvedDescription = trk.desc!.trim();
    }
    for (final seg in trk.trksegs) {
      for (final pt in seg.trkpts) {
        final converted = _convertWpt(pt);
        if (converted != null) {
          points.add(converted);
        }
      }
    }
  }

  if (points.isEmpty) {
    for (final rte in gpx.rtes) {
      if (resolvedName == null && (rte.name?.trim().isNotEmpty ?? false)) {
        resolvedName = rte.name!.trim();
      }
      for (final pt in rte.rtepts) {
        final converted = _convertWpt(pt);
        if (converted != null) {
          points.add(converted);
        }
      }
    }
  } else if (resolvedName == null) {
    for (final rte in gpx.rtes) {
      if (rte.name?.trim().isNotEmpty ?? false) {
        resolvedName = rte.name!.trim();
        break;
      }
    }
  }

  if (points.isEmpty) {
    for (final wpt in gpx.wpts) {
      final converted = _convertWpt(wpt);
      if (converted != null) {
        points.add(converted);
      }
    }
  }

  if (resolvedName == null || resolvedName.isEmpty) {
    final metaName = gpx.metadata?.name?.trim();
    resolvedName =
        (metaName != null && metaName.isNotEmpty) ? metaName : defaultName;
  }

  final waypoints = _extractWaypoints(gpx.wpts, points);
  double? maxWptElevation;
  for (final wpt in waypoints) {
    final ele = wpt.elevationM;
    if (ele != null &&
        ele.isFinite &&
        (maxWptElevation == null || ele > maxWptElevation)) {
      maxWptElevation = ele;
    }
  }
  final regionHint = _extractRegionTag(xmlString);

  return TrackRoute.fromPoints(
    id: id,
    name: resolvedName,
    points: points,
    waypoints: waypoints,
    simplifyToleranceM: simplifyToleranceM,
    elevationThresholdM: elevationThresholdM,
    description:
        (resolvedDescription != null && resolvedDescription.isNotEmpty)
            ? resolvedDescription
            : null,
    regionHint: regionHint,
    maxElevationOverrideM: maxWptElevation,
  );
}

/// Estimasi durasi naik & turun menggunakan Naismith's Rule dari jarak + tanjakan.
({int ascentMinutes, int descentMinutes}) estimateTrailDurationsNaismith({
  required double distanceM,
  required double elevationGainM,
}) {
  final safeDistanceM =
      distanceM.isFinite && distanceM > 0 ? distanceM : 100.0;
  final safeGainM =
      elevationGainM.isFinite && elevationGainM > 0 ? elevationGainM : 0.0;
  final distanceKm = math.max(0.1, safeDistanceM / 1000.0);
  final ascentHours = (distanceKm / 5.0) + (safeGainM / 600.0);
  final ascentMinutes = (ascentHours * 60.0).round().clamp(30, 1440);
  final descentMinutes = (ascentMinutes * 0.65).round().clamp(20, 1200);
  return (ascentMinutes: ascentMinutes, descentMinutes: descentMinutes);
}

/// Daftar nama pos/waypoint berurutan dari [route] tanpa duplikasi atau string kosong.
List<String> extractOrderedWaypointNames(TrackRoute route) {
  final seen = <String>{};
  final out = <String>[];
  for (final wpt in route.waypoints) {
    final clean = wpt.name.trim();
    if (clean.isEmpty) continue;
    if (seen.add(clean.toLowerCase())) {
      out.add(clean);
    }
  }
  return List<String>.unmodifiable(out);
}
