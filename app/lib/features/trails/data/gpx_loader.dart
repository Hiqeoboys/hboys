import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geo_utils/geo_utils.dart';
import 'package:gpx/gpx.dart';

import '../../../core/monitoring/sentry_service.dart';
import '../domain/track_route.dart';

/// Item masukan untuk pemuatan GPX paralel dalam satu batch isolate.
typedef GpxPreloadRequest = ({
  String assetPath,
  String id,
  String defaultName,
  double simplifyToleranceM,
  double elevationThresholdM,
});

typedef _IsolateGpxPayload = ({
  String assetPath,
  String id,
  String defaultName,
  double simplifyToleranceM,
  double elevationThresholdM,
  Uint8List bytes,
});

/// Pembaca berkas GPX dari Flutter assets maupun string XML menggunakan paket `gpx`.
///
/// Menangani:
/// - Berkas GPX XML maupun terkompresi `.gpx.gz` secara transparan
/// - Berkas tanpa informasi elevasi (`<ele>`) atau waktu (`<time>`)
/// - Beberapa track (`<trk>`) dan beberapa segmen (`<trkseg>`)
/// - Elemen route (`<rte>` / `<rtept>`) selain track (`<trk>` / `<trkpt>`)
class GpxLoader {
  const GpxLoader._();

  static const String defaultGpxAssetPath = 'assets/gpx/CIREMAI VIA APUY.gpx';

  static final Map<String, TrackRoute> _assetCache = <String, TrackRoute>{};
  static final Map<String, Future<TrackRoute>> _inFlightAssets =
      <String, Future<TrackRoute>>{};

  @visibleForTesting
  static void clearCacheForTesting() {
    _assetCache.clear();
    _inFlightAssets.clear();
  }

  static String _cacheKey(
    String assetPath,
    String routeId,
    String defaultName,
    double simplifyToleranceM,
    double elevationThresholdM,
  ) =>
      '$assetPath|$routeId|$defaultName|$simplifyToleranceM|$elevationThresholdM';

  static void _storeInCache(String cacheKey, TrackRoute route) {
    if (_assetCache.length >= 128) {
      _assetCache.remove(_assetCache.keys.first);
    }
    _assetCache[cacheKey] = route;
  }

  static String _decodeAssetBytes(Uint8List bytes, String assetPath) {
    final isGzip =
        (bytes.length >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b) ||
            assetPath.toLowerCase().endsWith('.gz');
    final decodedBytes = isGzip ? gzip.decode(bytes) : bytes;
    return utf8.decode(decodedBytes);
  }

  static Future<Uint8List> _loadRawAssetBytes(
    AssetBundle bundle,
    String assetPath,
  ) async {
    ByteData data;
    try {
      data = await bundle.load(assetPath);
    } catch (_) {
      if (assetPath.toLowerCase().endsWith('.gz')) rethrow;
      data = await bundle.load('$assetPath.gz');
    }
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  /// Memuat dan mem-parsing daftar berkas GPX secara paralel dalam satu isolate
  /// agar seluruh jalur tersedia instan tanpa jeda saat membuka daftar gunung.
  static Future<Map<String, TrackRoute>> preloadAssetsBatch(
    List<GpxPreloadRequest> items, {
    AssetBundle? bundle,
  }) async {
    if (items.isEmpty) return const <String, TrackRoute>{};

    final effectiveBundle = bundle ?? rootBundle;
    final results = <String, TrackRoute>{};
    final toRead = <GpxPreloadRequest>[];

    for (final item in items) {
      final key = _cacheKey(
        item.assetPath,
        item.id,
        item.defaultName,
        item.simplifyToleranceM,
        item.elevationThresholdM,
      );
      final cached = bundle == null ? _assetCache[key] : null;
      if (cached != null) {
        results[item.assetPath] = cached;
      } else {
        toRead.add(item);
      }
    }

    if (toRead.isEmpty) return results;

    final loadedBytes = await Future.wait(
      toRead.map((item) async {
        try {
          final bytes =
              await _loadRawAssetBytes(effectiveBundle, item.assetPath);
          return (item: item, bytes: bytes);
        } catch (error, stackTrace) {
          unawaited(
            HiqeoMonitoring.captureException(
              error,
              stackTrace,
              context: 'gpx.preload_asset',
              extras: <String, Object?>{'asset_path': item.assetPath},
            ),
          );
          return (item: item, bytes: null);
        }
      }),
    );

    final toParse = <_IsolateGpxPayload>[];
    for (final entry in loadedBytes) {
      final bytes = entry.bytes;
      if (bytes == null) continue;
      toParse.add((
        assetPath: entry.item.assetPath,
        id: entry.item.id,
        defaultName: entry.item.defaultName,
        simplifyToleranceM: entry.item.simplifyToleranceM,
        elevationThresholdM: entry.item.elevationThresholdM,
        bytes: bytes,
      ));
    }

    if (toParse.isEmpty) return results;

    final parsed = await _parseBatchInIsolate(toParse);

    for (final entry in toParse) {
      final route = parsed[entry.assetPath];
      if (route == null) continue;
      results[entry.assetPath] = route;
      if (bundle == null) {
        _storeInCache(
          _cacheKey(
            entry.assetPath,
            entry.id,
            entry.defaultName,
            entry.simplifyToleranceM,
            entry.elevationThresholdM,
          ),
          route,
        );
      }
    }

    return results;
  }

  static Future<Map<String, TrackRoute>> _parseBatchInIsolate(
    List<_IsolateGpxPayload> payload,
  ) =>
      Isolate.run(() => _parseBatchSync(payload));

  static Map<String, TrackRoute> _parseBatchSync(
    List<_IsolateGpxPayload> payload,
  ) {
    final out = <String, TrackRoute>{};
    for (final entry in payload) {
      try {
        final xmlString = _decodeAssetBytes(entry.bytes, entry.assetPath);
        out[entry.assetPath] = parseString(
          xmlString,
          id: entry.id,
          defaultName: entry.defaultName,
          simplifyToleranceM: entry.simplifyToleranceM,
          elevationThresholdM: entry.elevationThresholdM,
        );
      } catch (_) {
        // Lewati berkas yang rusak agar jalur lain tetap termuat.
      }
    }
    return out;
  }

  static Future<TrackRoute> _parseSingleInIsolate(
    _IsolateGpxPayload payload,
  ) =>
      Isolate.run(() => _parseSingleSync(payload));

  static TrackRoute _parseSingleSync(_IsolateGpxPayload payload) {
    final xmlString = _decodeAssetBytes(payload.bytes, payload.assetPath);
    return parseString(
      xmlString,
      id: payload.id,
      defaultName: payload.defaultName,
      simplifyToleranceM: payload.simplifyToleranceM,
      elevationThresholdM: payload.elevationThresholdM,
    );
  }

  /// Memuat dan mem-parsing berkas GPX dari `assets` di isolate latar belakang.
  static Future<TrackRoute> loadAsset(
    String assetPath, {
    AssetBundle? bundle,
    String? id,
    String defaultName = 'Jalur GPX',
    double simplifyToleranceM = 5.0,
    double elevationThresholdM = 2.5,
  }) {
    final routeId = id ?? _idFromPath(assetPath);
    final cacheKey = _cacheKey(
      assetPath,
      routeId,
      defaultName,
      simplifyToleranceM,
      elevationThresholdM,
    );
    final cached = bundle == null ? _assetCache[cacheKey] : null;
    if (cached != null) {
      return Future<TrackRoute>.value(cached);
    }
    if (bundle == null) {
      final inFlight = _inFlightAssets[cacheKey];
      if (inFlight != null) return inFlight;
    }

    final future = _loadAssetUncached(
      assetPath: assetPath,
      bundle: bundle,
      routeId: routeId,
      defaultName: defaultName,
      simplifyToleranceM: simplifyToleranceM,
      elevationThresholdM: elevationThresholdM,
      cacheKey: bundle == null ? cacheKey : null,
    );
    if (bundle == null) {
      _inFlightAssets[cacheKey] = future;
    }
    return future;
  }

  static Future<TrackRoute> _loadAssetUncached({
    required String assetPath,
    required AssetBundle? bundle,
    required String routeId,
    required String defaultName,
    required double simplifyToleranceM,
    required double elevationThresholdM,
    required String? cacheKey,
  }) async {
    try {
      final effectiveBundle = bundle ?? rootBundle;
      final bytes = await _loadRawAssetBytes(effectiveBundle, assetPath);
      final route = await _parseSingleInIsolate((
        assetPath: assetPath,
        id: routeId,
        defaultName: defaultName,
        simplifyToleranceM: simplifyToleranceM,
        elevationThresholdM: elevationThresholdM,
        bytes: bytes,
      ));
      if (cacheKey != null) {
        _storeInCache(cacheKey, route);
      }
      return route;
    } catch (error, stackTrace) {
      unawaited(
        HiqeoMonitoring.captureException(
          error,
          stackTrace,
          context: 'gpx.load_asset',
          extras: <String, Object?>{'asset_path': assetPath},
        ),
      );
      rethrow;
    } finally {
      if (cacheKey != null) {
        unawaited(_inFlightAssets.remove(cacheKey));
      }
    }
  }

  /// Mem-parsing string XML GPX menjadi [TrackRoute].
  static TrackRoute parseString(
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

    // 1. Baca semua <trk> dan <trkseg>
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

    // 2. Bila tidak ada titik pada <trk> (atau berkas memakai <rte>), baca <rte>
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
    } else {
      // Jika file memiliki <trk> sekaligus <rte> tambahan yang terpisah,
      // tetap utamakan <trk> agar titik tidak terduplikasi, namun ambil nama
      // dari <rte> bila <trk> tidak bernama.
      if (resolvedName == null) {
        for (final rte in gpx.rtes) {
          if (rte.name?.trim().isNotEmpty ?? false) {
            resolvedName = rte.name!.trim();
            break;
          }
        }
      }
    }

    // 3. Fallback ke <wpt> bila <trk> dan <rte> sama-sama kosong
    if (points.isEmpty) {
      for (final wpt in gpx.wpts) {
        final converted = _convertWpt(wpt);
        if (converted != null) {
          points.add(converted);
        }
      }
    }

    // 4. Fallback nama dari metadata GPX atau defaultName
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

  static final RegExp _regionTagRegex = RegExp(
    r'<\s*(?:[a-zA-Z0-9_-]+:)?region\s*>\s*([^<]+?)\s*<\s*/\s*(?:[a-zA-Z0-9_-]+:)?region\s*>',
    caseSensitive: false,
  );

  static String? _extractRegionTag(String xml) {
    final match = _regionTagRegex.firstMatch(xml);
    final raw = match?.group(1)?.trim();
    if (raw == null || raw.isEmpty) return null;
    return raw;
  }

  static List<TrackWaypoint> _extractWaypoints(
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

  static TrackRoutePoint? _convertWpt(Wpt wpt) {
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

  static String _idFromPath(String path) {
    final slash = path.lastIndexOf('/');
    var base = slash >= 0 ? path.substring(slash + 1) : path;
    if (base.toLowerCase().endsWith('.gz')) {
      base = base.substring(0, base.length - 3);
    }
    final dot = base.lastIndexOf('.');
    final stem = dot > 0 ? base.substring(0, dot) : base;
    return stem.isEmpty ? 'gpx_route' : stem;
  }
}
