import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/monitoring/sentry_service.dart';
import '../../../core/platform/ios_backup_exclusion.dart';
import '../../../infrastructure/api/hiqeo_backend_services.dart';
import '../../map/domain/generated_gpx_catalog.g.dart';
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
  static Future<Directory> Function()? cacheDirectoryProviderForTesting;

  @visibleForTesting
  static Future<({int statusCode, Uint8List? bytes, String? etag})> Function(
    String trailId,
    String? ifNoneMatch,
  )? remoteFetcherForTesting;

  @visibleForTesting
  static void clearCacheForTesting() {
    _assetCache.clear();
    _inFlightAssets.clear();
  }

  /// Memetakan asset path atau ID jalur menjadi `trailId` kanonik pada backend PostgreSQL AWS.
  static String? resolveTrailId(String assetPathOrId) {
    final raw = assetPathOrId.trim();
    if (raw.isEmpty) return null;
    final lower = raw.toLowerCase().replaceAll('\\', '/');
    for (final entry in kGeneratedGpxCatalog) {
      if (entry.trailId.toLowerCase() == lower ||
          entry.gpxAssetPath.toLowerCase() == lower) {
        return entry.trailId;
      }
    }
    final parsed = parseGpxTrailFilename(raw);
    return parsed.trailId.isNotEmpty ? parsed.trailId : null;
  }

  static Future<Directory?> _resolveGpxCacheDir() async {
    if (cacheDirectoryProviderForTesting != null) {
      return cacheDirectoryProviderForTesting!();
    }
    if (kIsWeb) return null;
    try {
      final base = await getApplicationSupportDirectory();
      final dir = Directory(p.join(base.path, 'gpx_cache'));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      unawaited(excludePathFromIosBackup(dir.path));
      return dir;
    } catch (_) {
      return null;
    }
  }

  static Future<Uint8List?> _readCachedGpxBytes(String trailId) async {
    final dir = await _resolveGpxCacheDir();
    if (dir == null) return null;
    final file = File(p.join(dir.path, '$trailId.gpx'));
    if (!await file.exists()) return null;
    try {
      final bytes = await file.readAsBytes();
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  static Future<String?> _readCachedEtag(String trailId) async {
    final dir = await _resolveGpxCacheDir();
    if (dir == null) return null;
    final file = File(p.join(dir.path, '$trailId.etag'));
    if (!await file.exists()) return null;
    try {
      final v = (await file.readAsString()).trim();
      return v.isEmpty ? null : v;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _writeCachedGpxBytes(
    String trailId,
    Uint8List bytes,
    String? etag,
  ) async {
    final dir = await _resolveGpxCacheDir();
    if (dir == null) return;
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final gpxFile = File(p.join(dir.path, '$trailId.gpx'));
    final tmpFile = File(p.join(dir.path, '$trailId.gpx.tmp'));
    await tmpFile.writeAsBytes(bytes, flush: true);
    await tmpFile.rename(gpxFile.path);
    if (etag != null && etag.trim().isNotEmpty) {
      final etagFile = File(p.join(dir.path, '$trailId.etag'));
      await etagFile.writeAsString(etag.trim(), flush: true);
    }
  }

  static Future<Uint8List?> _fetchAndCacheRemoteGpx(
    String trailId, {
    bool useEtag = true,
  }) async {
    final ifNoneMatch = useEtag ? await _readCachedEtag(trailId) : null;
    final override = remoteFetcherForTesting;
    if (override != null) {
      final res = await override(trailId, ifNoneMatch);
      if (res.statusCode == 304) {
        return _readCachedGpxBytes(trailId);
      }
      if (res.statusCode >= 200 &&
          res.statusCode < 300 &&
          res.bytes != null &&
          res.bytes!.isNotEmpty) {
        await _writeCachedGpxBytes(trailId, res.bytes!, res.etag);
        return res.bytes!;
      }
      return null;
    }

    if (!HiqeoBackendServices.isAvailable) return null;
    final res = await HiqeoBackendServices.apiClient.getRawBytesWithHeaders(
      '/v1/catalog/gpx/$trailId',
      headers: <String, String>{
        if (ifNoneMatch != null) 'If-None-Match': ifNoneMatch,
      },
      auth: false,
    );
    if (res.statusCode == 304) {
      return _readCachedGpxBytes(trailId);
    }
    if (res.statusCode >= 200 &&
        res.statusCode < 300 &&
        res.bodyBytes.isNotEmpty) {
      final etag = res.headers['etag'] ?? res.headers['ETag'];
      await _writeCachedGpxBytes(trailId, res.bodyBytes, etag);
      return res.bodyBytes;
    }
    return null;
  }

  /// Mengunduh & menyimpan GPX jalur ke penyimpanan lokal untuk navigasi 100% offline.
  static Future<TrackRoute> downloadAndCacheTrailGpx(
    String trailIdOrAssetPath, {
    bool forceRefresh = false,
  }) async {
    final trailId = resolveTrailId(trailIdOrAssetPath) ??
        _idFromPath(trailIdOrAssetPath);
    Uint8List? bytes;
    try {
      bytes = await _fetchAndCacheRemoteGpx(trailId, useEtag: !forceRefresh);
    } catch (_) {
      bytes = await _readCachedGpxBytes(trailId);
    }
    bytes ??= await _readCachedGpxBytes(trailId);
    if (bytes == null || bytes.isEmpty) {
      throw StateError('Data GPX $trailId belum tersedia di cache maupun server.');
    }
    final route = await _parseSingleInIsolate((
      assetPath: trailIdOrAssetPath,
      id: trailId,
      defaultName: trailId,
      simplifyToleranceM: 5.0,
      elevationThresholdM: 2.5,
      bytes: bytes,
    ));
    _storeInCache(
      _cacheKey(trailIdOrAssetPath, trailId, trailId, 5.0, 2.5),
      route,
    );
    return route;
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

  /// Memuat dan mem-parsing daftar berkas GPX dari bundle uji atau cache lokal
  /// tanpa memicu panggilan jaringan massal saat inisialisasi katalog.
  static Future<Map<String, TrackRoute>> preloadAssetsBatch(
    List<GpxPreloadRequest> items, {
    AssetBundle? bundle,
  }) async {
    if (items.isEmpty) return const <String, TrackRoute>{};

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
          if (bundle != null) {
            final bytes = await _loadRawAssetBytes(bundle, item.assetPath);
            return (item: item, bytes: bytes);
          }
          final tid = resolveTrailId(item.id) ??
              resolveTrailId(item.assetPath) ??
              item.id;
          final diskBytes = await _readCachedGpxBytes(tid);
          if (diskBytes != null && diskBytes.isNotEmpty) {
            return (item: item, bytes: diskBytes);
          }
          final fallbackBytes =
              await _loadRawAssetBytes(rootBundle, item.assetPath);
          return (item: item, bytes: fallbackBytes);
        } catch (_) {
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
      Uint8List? bytes;
      if (bundle != null) {
        try {
          bytes = await _loadRawAssetBytes(bundle, assetPath);
        } catch (_) {}
      }
      final tid =
          resolveTrailId(routeId) ?? resolveTrailId(assetPath) ?? routeId;
      // Prioritaskan cache lokal persisten sehingga navigasi 100% berjalan tanpa internet.
      bytes ??= await _readCachedGpxBytes(tid);
      if (bytes == null) {
        try {
          bytes = await _fetchAndCacheRemoteGpx(tid);
        } catch (_) {}
      }
      bytes ??= await _loadRawAssetBytes(rootBundle, assetPath);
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
