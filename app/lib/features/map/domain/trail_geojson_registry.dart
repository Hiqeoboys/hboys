import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:geo_utils/geo_utils.dart';

import '../../trails/domain/gpx_trail_parser.dart';
import 'generated_gpx_catalog.g.dart';
import 'map_package.dart';
import 'mountain_pack.dart';
import 'route_buffer_geometry.dart';

/// Hasil resolusi geometri area unduhan offline untuk satu paket gunung.
class ResolvedOfflineRegionGeometry {
  const ResolvedOfflineRegionGeometry({
    required this.geoJsonGeometry,
    required this.bounds,
    required this.polygonRings,
    required this.usesGeoJson,
    required this.matchedGeoJsonPaths,
  });

  /// Objek GeoJSON (`Polygon` atau `MultiPolygon`) yang diteruskan ke Mapbox `TileRegionLoadOptions`.
  final Map<String, Object?> geoJsonGeometry;

  /// Bounding box terluar seluruh geometri untuk referensi kamera/metadata.
  final GeoBounds bounds;

  /// Daftar ring koordinat `[lon, lat]` untuk perhitungan interseksi ubin Web Mercator.
  final List<List<List<double>>> polygonRings;

  /// Benar jika minimal satu jalur gunung memakai berkas `.geojson` resmi.
  final bool usesGeoJson;

  /// Daftar asset `.geojson` yang terpetakan.
  final List<String> matchedGeoJsonPaths;
}

/// Pemetaan resmi 37 berkas GeoJSON gunung Indonesia ke ID jalur Hiqeo
/// serta penemuan otomatis berkas baru di folder `assets/geojson/`.
class TrailGeoJsonRegistry {
  const TrailGeoJsonRegistry._();

  static const Map<String, String> kTrailGeoJsonAssets = <String, String>{
    'agung_besakih': 'assets/geojson/agung via besakih.geojson',
    'argopuro_baderan_bermi': 'assets/geojson/argopuro via baderan.geojson',
    'arjuno_sumber_brantas': 'assets/geojson/arjuno via sumber brantas.geojson',
    'batur_toya_bungkah': 'assets/geojson/batur via toya bungkah.geojson',
    'binaiya_piliana': 'assets/geojson/binaiya via piliana.geojson',
    'bukit_raya_rantau_malam':
        'assets/geojson/bukit raya via rantau malam.geojson',
    'bukittunggul_pasir_angling':
        'assets/geojson/bukittunggul via pasir angling.geojson',
    'burangrang_legok_haji': 'assets/geojson/burangrang via legok haji.geojson',
    'cikuray_pamancar': 'assets/geojson/cikuray via pamancar.geojson',
    'ciremai_apuy': 'assets/geojson/ciremai via apuy.geojson',
    'gede_putri': 'assets/geojson/gede via putri.geojson',
    'kerinci_kersik_tuo': 'assets/geojson/kerinci via kersik tuo.geojson',
    'latimojong_karangan': 'assets/geojson/latimojong via karangan.geojson',
    'lawu_candi_cetho': 'assets/geojson/lawu via candi cetho.geojson',
    'lawu_cemoro_sewu': 'assets/geojson/lawu via cemoro sewu.geojson',
    'leuser_kedah': 'assets/geojson/leuser via kedah.geojson',
    'liman_pulosari': 'assets/geojson/liman via pulosari.geojson',
    'manglayang_baru_beureum':
        'assets/geojson/manglayang via baru beureum.geojson',
    'manglayang_batu_kuda': 'assets/geojson/manglayang via batu kuda.geojson',
    'merbabu_selo': 'assets/geojson/merbabu via selo.geojson',
    'merbabu_suwanting': 'assets/geojson/merbabu via suwanting.geojson',
    'merbabu_thekelan': 'assets/geojson/merbabu via thekelan.geojson',
    'pangrango_cibodas': 'assets/geojson/pangrango via cibodas.geojson',
    'prau_patak_banteng': 'assets/geojson/prau via patak banteng.geojson',
    'puntang_sangar': 'assets/geojson/puntang via sangar.geojson',
    'raung_kalibaru': 'assets/geojson/raung via kalibaru.geojson',
    'rinjani_sembalun': 'assets/geojson/rinjani via sembalun.geojson',
    'sagara_sagara': 'assets/geojson/sagara via sagara.geojson',
    'salak_cidahu': 'assets/geojson/salak via cidahu.geojson',
    'salak_cimelati': 'assets/geojson/salak via cimelati.geojson',
    'semeru_ranu_pani': 'assets/geojson/semeru via ranu pane.geojson',
    'sindoro_kledung': 'assets/geojson/sindoro via kledung.geojson',
    'slamet_bambangan': 'assets/geojson/slamet via bambangan.geojson',
    'sumbing_gajah_mungkur':
        'assets/geojson/sumbing via gajah mungkur.geojson',
    'sumbing_garung': 'assets/geojson/sumbing via garung.geojson',
    'talang_air_batumbuk': 'assets/geojson/talang via batumbuk.geojson',
    'welirang_sumber_brantas':
        'assets/geojson/welirang via sumber brantas.geojson',
  };

  static const double _corridorBufferMeters = 750.0;
  static const double _tightFallbackPadDeg = 0.0065;

  static final Map<String, List<List<List<double>>>> _parsedGeoJsonCache =
      <String, List<List<List<double>>>>{};
  static Map<String, String>? _discoveredManifestMap;

  static Future<Map<String, String>> _manifestGeoJsonMap(
    AssetBundle? bundle,
  ) async {
    if (bundle == null && _discoveredManifestMap != null) {
      return _discoveredManifestMap!;
    }
    final result = <String, String>{...kTrailGeoJsonAssets};
    final effectiveBundle = bundle ?? rootBundle;
    var assets = const <String>[];
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(effectiveBundle);
      assets = manifest.listAssets();
    } catch (_) {
      try {
        final raw = await effectiveBundle.loadString('AssetManifest.json');
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          assets = decoded.keys.map((k) => k.toString()).toList();
        }
      } catch (_) {}
    }

    for (final rawAsset in assets) {
      final decodedPath = Uri.decodeFull(rawAsset).replaceAll('\\', '/');
      final lower = decodedPath.toLowerCase();
      if (!lower.startsWith('assets/geojson/') ||
          (!lower.endsWith('.geojson') && !lower.endsWith('.json'))) {
        continue;
      }
      final parsed = parseGpxTrailFilename(decodedPath);
      result.putIfAbsent(parsed.trailId, () => decodedPath);
    }

    if (bundle == null) {
      _discoveredManifestMap = Map<String, String>.unmodifiable(result);
    }
    return result;
  }

  static Future<String?> assetPathForTrail(
    String trailId, {
    AssetBundle? bundle,
  }) async {
    final norm = trailId.trim().toLowerCase();
    if (norm.isEmpty) return null;
    final staticHit = kTrailGeoJsonAssets[norm];
    if (staticHit != null) return staticHit;
    final map = await _manifestGeoJsonMap(bundle);
    return map[norm];
  }

  /// Mengekstrak ring luar `[lon, lat]` dari GeoJSON Polygon, MultiPolygon, Feature, atau FeatureCollection.
  static List<List<List<double>>> parseGeoJsonPolygonRings(String rawJson) {
    final decoded = jsonDecode(rawJson);
    final rings = <List<List<double>>>[];

    void collectCoords(dynamic coords, String type) {
      if (type == 'Polygon' && coords is List && coords.isNotEmpty) {
        final outer = _normalizeRing(coords.first);
        if (outer != null) rings.add(outer);
      } else if (type == 'MultiPolygon' && coords is List) {
        for (final poly in coords) {
          if (poly is List && poly.isNotEmpty) {
            final outer = _normalizeRing(poly.first);
            if (outer != null) rings.add(outer);
          }
        }
      }
    }

    void visit(dynamic node) {
      if (node is! Map) return;
      final type = node['type']?.toString() ?? '';
      if (type == 'FeatureCollection') {
        final features = node['features'];
        if (features is List) {
          for (final f in features) {
            visit(f);
          }
        }
      } else if (type == 'Feature') {
        visit(node['geometry']);
      } else if (type == 'GeometryCollection') {
        final geoms = node['geometries'];
        if (geoms is List) {
          for (final g in geoms) {
            visit(g);
          }
        }
      } else {
        collectCoords(node['coordinates'], type);
      }
    }

    visit(decoded);
    return rings;
  }

  static List<List<double>>? _normalizeRing(dynamic rawRing) {
    if (rawRing is! List) return null;
    final pts = <List<double>>[];
    for (final p in rawRing) {
      if (p is! List || p.length < 2) continue;
      final lon = (p[0] as num?)?.toDouble();
      final lat = (p[1] as num?)?.toDouble();
      if (lon == null || lat == null || !lon.isFinite || !lat.isFinite) {
        continue;
      }
      pts.add(<double>[lon, lat]);
    }
    if (pts.length < 3) return null;
    final first = pts.first;
    final last = pts.last;
    if (first[0] != last[0] || first[1] != last[1]) {
      pts.add(<double>[first[0], first[1]]);
    }
    return pts;
  }

  static Future<List<List<List<double>>>> _loadRingsForAsset(
    String assetPath, {
    AssetBundle? bundle,
  }) async {
    if (bundle == null) {
      final cached = _parsedGeoJsonCache[assetPath];
      if (cached != null) return cached;
    }
    final effectiveBundle = bundle ?? rootBundle;
    try {
      final raw = await effectiveBundle.loadString(assetPath);
      final rings = parseGeoJsonPolygonRings(raw);
      if (bundle == null && rings.isNotEmpty) {
        _parsedGeoJsonCache[assetPath] = rings;
      }
      return rings;
    } catch (_) {
      return const <List<List<double>>>[];
    }
  }

  static GeoBounds _boundsFromRings(
    List<List<List<double>>> rings,
    GeoBounds fallback,
  ) {
    double? south, west, north, east;
    for (final ring in rings) {
      for (final pt in ring) {
        final lon = pt[0];
        final lat = pt[1];
        south = south == null ? lat : math.min(south, lat);
        west = west == null ? lon : math.min(west, lon);
        north = north == null ? lat : math.max(north, lat);
        east = east == null ? lon : math.max(east, lon);
      }
    }
    if (south == null || west == null || north == null || east == null) {
      return fallback;
    }
    return GeoBounds(south: south, west: west, north: north, east: east);
  }

  /// Menghasilkan geometri GeoJSON persis untuk unduhan offline & estimasi ukuran.
  /// Bila [trailId] diberikan, hanya resolusi poligon/koridor jalur tersebut.
  /// Jalur terpetakan memakai berkas `.geojson`; sisanya memakai koridor ketat jalur GPX.
  static Future<ResolvedOfflineRegionGeometry> resolveGeometryForPack(
    MountainPack pack, {
    String? trailId,
    AssetBundle? bundle,
  }) async {
    final map = await _manifestGeoJsonMap(bundle);
    final rings = <List<List<double>>>[];
    final matchedPaths = <String>[];

    final cleanTrailId = trailId?.trim().toLowerCase();
    final candidateTrailIds = (cleanTrailId != null && cleanTrailId.isNotEmpty)
        ? <String>{cleanTrailId}
        : <String>{
            for (final t in pack.package.trails) t.id.trim().toLowerCase(),
            for (final e in kGeneratedGpxCatalog)
              if (e.mountainId == pack.id) e.trailId.trim().toLowerCase(),
          };

    for (final tid in candidateTrailIds) {
      final assetPath = map[tid];
      if (assetPath == null) continue;
      final loadedRings = await _loadRingsForAsset(assetPath, bundle: bundle);
      if (loadedRings.isNotEmpty) {
        rings.addAll(loadedRings);
        if (!matchedPaths.contains(assetPath)) {
          matchedPaths.add(assetPath);
        }
      }
    }

    if (rings.isNotEmpty) {
      final geoJson = rings.length == 1
          ? <String, Object?>{
              'type': 'Polygon',
              'coordinates': <List<List<double>>>[rings.first],
            }
          : <String, Object?>{
              'type': 'MultiPolygon',
              'coordinates': <List<List<List<double>>>>[
                for (final r in rings) <List<List<double>>>[r],
              ],
            };
      return ResolvedOfflineRegionGeometry(
        geoJsonGeometry: geoJson,
        bounds: _boundsFromRings(rings, pack.package.offline.bounds),
        polygonRings: rings,
        usesGeoJson: true,
        matchedGeoJsonPaths: List<String>.unmodifiable(matchedPaths),
      );
    }

    return resolveCorridorFallbackSync(pack, trailId: trailId);
  }

  /// Fallback koridor/poligon ketat berbasis koordinat GPX untuk gunung/jalur yang belum punya GeoJSON.
  static ResolvedOfflineRegionGeometry resolveCorridorFallbackSync(
    MountainPack pack, {
    String? trailId,
  }) {
    final cleanTrailId = trailId?.trim().toLowerCase();
    final trailsPoints = <List<LatLng>>[
      for (final t in pack.package.trails)
        if (t.points.isNotEmpty &&
            (cleanTrailId == null ||
                cleanTrailId.isEmpty ||
                t.id.trim().toLowerCase() == cleanTrailId))
          t.points,
    ];
    if (trailsPoints.isNotEmpty) {
      final poly = RouteBufferGeometry.computeBufferPolygon(
        trailsPoints,
        bufferMeters: _corridorBufferMeters,
      );
      final rings = <List<List<double>>>[];
      final rawType = poly['type']?.toString();
      final rawCoords = poly['coordinates'] as List?;
      if (rawType == 'Polygon' && rawCoords != null && rawCoords.isNotEmpty) {
        final r = _normalizeRing(rawCoords.first);
        if (r != null) rings.add(r);
      } else if (rawType == 'MultiPolygon' && rawCoords != null) {
        for (final polyItem in rawCoords) {
          if (polyItem is List && polyItem.isNotEmpty) {
            final r = _normalizeRing(polyItem.first);
            if (r != null) rings.add(r);
          }
        }
      }
      if (rings.isNotEmpty) {
        return ResolvedOfflineRegionGeometry(
          geoJsonGeometry: poly,
          bounds: _boundsFromRings(rings, pack.package.offline.bounds),
          polygonRings: rings,
          usesGeoJson: false,
          matchedGeoJsonPaths: const <String>[],
        );
      }
    }

    final base = pack.package.offline.bounds;
    final tight = GeoBounds(
      south: base.south - _tightFallbackPadDeg * 0.15,
      west: base.west - _tightFallbackPadDeg * 0.15,
      north: base.north + _tightFallbackPadDeg * 0.15,
      east: base.east + _tightFallbackPadDeg * 0.15,
    );
    final poly = tight.toGeoJsonPolygon();
    final coords = poly['coordinates'] as List;
    final ring = _normalizeRing(coords.first)!;
    return ResolvedOfflineRegionGeometry(
      geoJsonGeometry: poly,
      bounds: tight,
      polygonRings: <List<List<double>>>[ring],
      usesGeoJson: false,
      matchedGeoJsonPaths: const <String>[],
    );
  }
}
