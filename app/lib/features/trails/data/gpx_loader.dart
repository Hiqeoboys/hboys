import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../core/monitoring/sentry_service.dart';
import '../domain/gpx_trail_parser.dart';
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
  static const int maxDecodedGpxBytes = 5 * 1024 * 1024;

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
    if (!isGzip) {
      if (bytes.length > maxDecodedGpxBytes) {
        throw const FormatException(
          'Berkas GPX melebihi batas ukuran aman (5 MB).',
        );
      }
      return utf8.decode(bytes);
    }

    final builder = BytesBuilder(copy: false);
    var totalBytes = 0;
    final byteSink = ByteConversionSink.withCallback((accumulated) {
      totalBytes += accumulated.length;
      if (totalBytes > maxDecodedGpxBytes) {
        throw const FormatException(
          'Berkas GPX terkompresi melebihi batas ukuran aman (5 MB).',
        );
      }
      builder.add(accumulated);
    });
    final gzipSink = gzip.decoder.startChunkedConversion(byteSink);
    gzipSink.add(bytes);
    gzipSink.close();
    return utf8.decode(builder.takeBytes());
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
  }) =>
      parseGpxXmlString(
        xmlString,
        id: id,
        defaultName: defaultName,
        simplifyToleranceM: simplifyToleranceM,
        elevationThresholdM: elevationThresholdM,
      );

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
