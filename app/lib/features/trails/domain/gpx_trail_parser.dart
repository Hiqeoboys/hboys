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
    // Pertahankan pemisah lintas jalur (mis. "Baderan - Bermi") pada nama tampilan.
    final normalizedRaw = fileName
        .replaceFirst(RegExp(r'\.gpx(?:\.gz)?$', caseSensitive: false), '')
        .replaceAll('_', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final rawViaMatch =
        RegExp(r'\s+via\s+', caseSensitive: false).firstMatch(normalizedRaw);
    final rawVia =
        rawViaMatch != null ? normalizedRaw.substring(rawViaMatch.end).trim() : '';
    final formattedTrail = rawVia.contains(RegExp(r'\s-\s'))
        ? rawVia
            .split(RegExp(r'\s*-\s*'))
            .map((part) => toTitleCaseLabel(part))
            .where((part) => part.isNotEmpty)
            .join(' - ')
        : toTitleCaseLabel(safeTrail);
    trailName = 'Via ${formattedTrail.isEmpty ? toTitleCaseLabel(safeTrail) : formattedTrail}';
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

final RegExp _xmlCommentRegex = RegExp(r'<!--[\s\S]*?-->');
final RegExp _rteBlockRegex = RegExp(
  r'<\s*(?:[a-zA-Z0-9_-]+:)?rte\b[^>]*>([\s\S]*?)<\s*/\s*(?:[a-zA-Z0-9_-]+:)?rte\s*>',
  caseSensitive: false,
);
final RegExp _rteptBlockRegex = RegExp(
  r'<\s*(?:[a-zA-Z0-9_-]+:)?rtept\b[^>]*?(?:/>|>([\s\S]*?)<\s*/\s*(?:[a-zA-Z0-9_-]+:)?rtept\s*>)',
  caseSensitive: false,
);
final RegExp _rptTagRegex = RegExp(
  r'<\s*(?:[a-zA-Z0-9_-]+:)?rpt\b([^>]*)>',
  caseSensitive: false,
);
final RegExp _latAttrRegex = RegExp(
  r'''\blat\s*=\s*["']([^"']+)["']''',
  caseSensitive: false,
);
final RegExp _lonAttrRegex = RegExp(
  r'''\blon\s*=\s*["']([^"']+)["']''',
  caseSensitive: false,
);

/// Mengekstrak sub-titik kurva Garmin (`<gpxx:rpt>` / `<*:rpt>`) per `<rte>` lalu
/// per `<rtept>` agar rute `<rte>` tidak terpotong menjadi garis lurus.
List<List<List<TrackRoutePoint>>> _extractRteExtensionPointsByRoute(
  String xmlString,
) {
  final cleaned = xmlString.replaceAll(_xmlCommentRegex, '');
  final routes = <List<List<TrackRoutePoint>>>[];
  for (final rteMatch in _rteBlockRegex.allMatches(cleaned)) {
    final rteBody = rteMatch.group(1);
    if (rteBody == null) {
      routes.add(const <List<TrackRoutePoint>>[]);
      continue;
    }
    final perRtept = <List<TrackRoutePoint>>[];
    for (final rteptMatch in _rteptBlockRegex.allMatches(rteBody)) {
      final body = rteptMatch.group(1);
      if (body == null || body.isEmpty) {
        perRtept.add(const <TrackRoutePoint>[]);
        continue;
      }
      final subPoints = <TrackRoutePoint>[];
      for (final rptMatch in _rptTagRegex.allMatches(body)) {
        final attrs = rptMatch.group(1);
        if (attrs == null || attrs.isEmpty) continue;
        final lat =
            double.tryParse(_latAttrRegex.firstMatch(attrs)?.group(1) ?? '');
        final lon =
            double.tryParse(_lonAttrRegex.firstMatch(attrs)?.group(1) ?? '');
        if (lat == null ||
            lon == null ||
            !lat.isFinite ||
            !lon.isFinite ||
            lat < -90 ||
            lat > 90 ||
            lon < -180 ||
            lon > 180) {
          continue;
        }
        subPoints.add(TrackRoutePoint(lat: lat, lon: lon));
      }
      perRtept.add(subPoints);
    }
    routes.add(perRtept);
  }
  return routes;
}

bool _samePointCoords(TrackRoutePoint a, TrackRoutePoint b) =>
    (a.lat - b.lat).abs() < 1e-7 && (a.lon - b.lon).abs() < 1e-7;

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
  final segments = <List<TrackRoutePoint>>[];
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
      final segPoints = <TrackRoutePoint>[];
      for (final pt in seg.trkpts) {
        final converted = _convertWpt(pt);
        if (converted != null) {
          if (segPoints.isNotEmpty && _samePointCoords(segPoints.last, converted)) {
            continue;
          }
          segPoints.add(converted);
        }
      }
      if (segPoints.isNotEmpty) {
        segments.add(segPoints);
      }
    }
  }

  if (segments.isEmpty) {
    if (gpx.rtes.isNotEmpty) {
      final extByRte = _extractRteExtensionPointsByRoute(xmlString);
      for (var rteIdx = 0; rteIdx < gpx.rtes.length; rteIdx++) {
        final rte = gpx.rtes[rteIdx];
        if (resolvedName == null && (rte.name?.trim().isNotEmpty ?? false)) {
          resolvedName = rte.name!.trim();
        }
        final extForThisRte =
            rteIdx < extByRte.length ? extByRte[rteIdx] : const <List<TrackRoutePoint>>[];
        final useExtForRte = extForThisRte.length == rte.rtepts.length;
        final segPoints = <TrackRoutePoint>[];

        for (var ptIdx = 0; ptIdx < rte.rtepts.length; ptIdx++) {
          final converted = _convertWpt(rte.rtepts[ptIdx]);
          if (converted != null) {
            if (segPoints.isEmpty || !_samePointCoords(segPoints.last, converted)) {
              segPoints.add(converted);
            }
          }
          if (useExtForRte) {
            for (final subPt in extForThisRte[ptIdx]) {
              if (segPoints.isNotEmpty && _samePointCoords(segPoints.last, subPt)) {
                continue;
              }
              segPoints.add(subPt);
            }
          }
        }
        if (segPoints.isNotEmpty) {
          segments.add(segPoints);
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

  if (resolvedName == null || resolvedName.isEmpty) {
    final metaName = gpx.metadata?.name?.trim();
    resolvedName =
        (metaName != null && metaName.isNotEmpty) ? metaName : defaultName;
  }

  final points = <TrackRoutePoint>[
    for (final seg in segments) ...seg,
  ];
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

  return TrackRoute.fromSegments(
    id: id,
    name: resolvedName,
    segments: segments,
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
