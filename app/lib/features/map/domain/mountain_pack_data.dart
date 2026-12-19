import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geo_utils/geo_utils.dart';

import '../../trails/data/gpx_loader.dart';
import '../../trails/domain/gpx_trail_parser.dart';
import '../../trails/domain/track_route.dart';
import 'generated_gpx_catalog.g.dart';
import 'indonesia_region_resolver.dart';
import 'map_package.dart';
import 'mountain_pack.dart';
import 'offline_map_size_estimator.dart';
import 'trail_geojson_registry.dart';

export '../../trails/domain/gpx_trail_parser.dart' show ParsedGpxFileName;

class _DiscoveredTrail {
  const _DiscoveredTrail({
    required this.trail,
    required this.startLat,
    required this.startLon,
    required this.region,
  });

  final MapTrail trail;
  final double? startLat;
  final double? startLon;
  final String? region;
}

class _MutableMountainGroup {
  _MutableMountainGroup({
    required this.id,
    required this.name,
    required this.province,
    required this.elevationM,
    required this.sizeMb,
    required this.isDownloaded,
    this.fallbackBounds,
  });

  final String id;
  final String name;
  String province;
  int elevationM;
  int sizeMb;
  final bool isDownloaded;
  final GeoBounds? fallbackBounds;
  final Map<String, MapTrail> trailsByCanonicalKey = <String, MapTrail>{};
}

/// Katalog gunung resmi Hiqeo yang 100% bersumber dari berkas GPX lokal
/// di `assets/gpx`. Path berkas GPX bersifat internal dan tidak pernah
/// ditampilkan di antarmuka pengguna — UI hanya menampilkan Nama Gunung
/// dan Nama Via Jalur.
class MountainPackData {
  const MountainPackData._();

  static final DateTime _catalogDate = DateTime.utc(2026, 10, 1);
  static List<MountainPack>? _cachedBasePacks;
  static Future<List<MountainPack>>? _inFlightBaseLoad;

  @visibleForTesting
  static void clearCacheForTesting() {
    _cachedBasePacks = null;
    _inFlightBaseLoad = null;
  }

  /// Mengembalikan nama tampilan gunung dari [mountainId] atau [trailId] menggunakan
  /// katalog terhidrasi (atau katalog default lokal).
  static String? resolveMountainDisplayName({
    String? mountainId,
    String? trailId,
  }) {
    final cleanMountainId = mountainId?.trim().toLowerCase();
    final cleanTrailId = trailId?.trim().toLowerCase();
    if ((cleanMountainId == null || cleanMountainId.isEmpty) &&
        (cleanTrailId == null || cleanTrailId.isEmpty)) {
      return null;
    }
    final packs = _cachedBasePacks ?? createDefaultPacks();
    for (final pack in packs) {
      if (cleanMountainId != null &&
          cleanMountainId.isNotEmpty &&
          pack.id.toLowerCase() == cleanMountainId) {
        return pack.name;
      }
      if (cleanTrailId != null && cleanTrailId.isNotEmpty) {
        for (final trail in pack.package.trails) {
          if (trail.id.toLowerCase() == cleanTrailId) {
            return pack.name;
          }
        }
      }
    }
    if (cleanTrailId != null && cleanTrailId.isNotEmpty) {
      final parsed = parseGpxFilename(cleanTrailId);
      if (parsed.mountainName.trim().isNotEmpty) {
        return parsed.mountainName;
      }
    }
    if (cleanMountainId != null && cleanMountainId.isNotEmpty) {
      final bare = cleanMountainId.replaceAll('_', ' ').trim();
      if (bare.isNotEmpty) {
        return bare.startsWith('gunung ')
            ? _toTitleCase(bare)
            : 'Gunung ${_toTitleCase(bare)}';
      }
    }
    return null;
  }

  static String _safeDecodeUri(String raw) {
    if (!raw.contains('%')) return raw;
    return raw.replaceAllMapped(RegExp(r'(?:%[0-9A-Fa-f]{2})+'), (match) {
      final segment = match.group(0)!;
      try {
        return Uri.decodeFull(segment);
      } on ArgumentError {
        return segment;
      } on FormatException {
        return segment;
      }
    });
  }

  /// Normalisasi kunci kanonis nama gunung (abaikan kapitalisasi, spasi ganda,
  /// tanda baca, serta awalan "Gunung ", "Gn. ", atau "Mt. ") untuk anti-duplikasi.
  static String canonicalMountainKey(String raw) {
    var s = _safeDecodeUri(raw)
        .toLowerCase()
        .replaceAll(RegExp(r'[-_—–.,/]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final prefix = RegExp(r'^(?:gunung|gn|mt)\s+');
    while (prefix.hasMatch(s)) {
      s = s.replaceFirst(prefix, '').trim();
    }
    return _slugify(s, fallback: 'gunung');
  }

  /// Normalisasi kunci kanonis nama jalur (abaikan awalan "Via "/"Jalur ",
  /// nama gunung yang mendahului, spasi ganda, dan kapitalisasi).
  static String canonicalTrailKey(String raw, {String? mountainKey}) {
    var s = _safeDecodeUri(raw)
        .toLowerCase()
        .replaceAll(RegExp(r'[-_—–.,/]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final mPrefix = RegExp(r'^(?:gunung|gn|mt)\s+');
    while (mPrefix.hasMatch(s)) {
      s = s.replaceFirst(mPrefix, '').trim();
    }
    if (mountainKey != null && mountainKey.isNotEmpty) {
      final mWords = mountainKey.replaceAll('_', ' ').trim();
      if (mWords.isNotEmpty) {
        final mountainLead = RegExp('^${RegExp.escape(mWords)}\\s+');
        if (mountainLead.hasMatch(s)) {
          s = s.replaceFirst(mountainLead, '').trim();
        }
      }
    }
    final tPrefix = RegExp(r'^(?:via|jalur)\s+');
    while (tPrefix.hasMatch(s)) {
      s = s.replaceFirst(tPrefix, '').trim();
    }
    return _slugify(s);
  }

  /// Daftar seluruh paket gunung yang disinkronkan dengan katalog GPX &
  /// kalkulasi ukuran multi-layer deterministik tanpa angka statis.
  static List<MountainPack> createDefaultPacks({
    Set<String> downloadedIds = const <String>{},
  }) {
    final grouped = <String, List<GeneratedGpxTrailEntry>>{};
    for (final entry in kGeneratedGpxCatalog) {
      grouped
          .putIfAbsent(entry.mountainId, () => <GeneratedGpxTrailEntry>[])
          .add(entry);
    }

    final mountainIds = grouped.keys.toList()..sort();
    return <MountainPack>[
      for (final mId in mountainIds)
        () {
          final entries = grouped[mId]!;
          final first = entries.first;
          var south = first.south;
          var west = first.west;
          var north = first.north;
          var east = first.east;
          var maxEle = first.maxElevationM;
          var province = first.province;

          final trails = <MapTrail>[];
          for (final e in entries) {
            if (e.south < south) south = e.south;
            if (e.west < west) west = e.west;
            if (e.north > north) north = e.north;
            if (e.east > east) east = e.east;
            if (e.maxElevationM > maxEle) maxEle = e.maxElevationM;
            if ((province == 'Indonesia' || province.isEmpty) &&
                e.province.isNotEmpty) {
              province = e.province;
            }
            trails.add(
              _trail(
                id: e.trailId,
                name: e.trailName,
                gpxAssetPath: e.gpxAssetPath,
                distanceM: e.distanceM,
                elevationGainM: e.elevationGainM,
                maxElevationM: e.maxElevationM.toDouble(),
                points: e.previewPoints,
              ),
            );
          }

          const padDeg = 0.008;
          final bounds = GeoBounds(
            south: south - padDeg,
            west: west - padDeg,
            north: north + padDeg,
            east: east + padDeg,
          );
          final preliminary = _buildMountain(
            id: mId,
            name: first.mountainName,
            province: province,
            elevationM: maxEle,
            sizeMb: 24,
            bounds: bounds,
            trails: trails,
            isDownloaded: downloadedIds.contains(mId),
          );
          final geom = TrailGeoJsonRegistry.resolveCorridorFallbackSync(preliminary);
          final sizeMb = OfflineMapSizeEstimator.estimateForGeometry(geom).sizeMb;

          return _buildMountain(
            id: mId,
            name: first.mountainName,
            province: province,
            elevationM: maxEle,
            sizeMb: sizeMb,
            bounds: geom.bounds,
            trails: trails,
            isDownloaded: downloadedIds.contains(mId),
          );
        }(),
    ];
  }

  /// Mem-parsing nama berkas GPX berformat `"NAMA GUNUNG VIA RUTE.gpx"` atau `.gpx.gz`.
  /// Pemisahan kata `VIA` bersifat case-insensitive.
  static ParsedGpxFileName parseGpxFilename(String assetPath) =>
      parseGpxTrailFilename(assetPath);

  /// Memindai seluruh aset `.gpx` dan `.gpx.gz` pada `assets/gpx/` dan
  /// `assets/routes/` dari `AssetManifest` Flutter secara otomatis.
  static Future<List<String>> discoverGpxAssetPaths({
    AssetBundle? bundle,
  }) async {
    final effectiveBundle = bundle ?? rootBundle;
    var candidates = <String>[];

    try {
      final manifest = await AssetManifest.loadFromAssetBundle(effectiveBundle);
      candidates = manifest.listAssets();
    } catch (_) {
      try {
        final raw = await effectiveBundle.loadString('AssetManifest.json');
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          candidates = decoded.keys.map((k) => k.toString()).toList();
        }
      } catch (_) {
        return const <String>[];
      }
    }

    final gpxPaths = <String>[];
    final seenNormalized = <String>{};
    for (final rawPath in candidates) {
      final decoded = _safeDecodeUri(rawPath).replaceAll('\\', '/');
      final lower = decoded.toLowerCase();
      final inRoutesFolder =
          lower.startsWith('assets/gpx/') || lower.startsWith('assets/routes/');
      final isGpx = lower.endsWith('.gpx') || lower.endsWith('.gpx.gz');
      if (inRoutesFolder && isGpx && seenNormalized.add(lower)) {
        gpxPaths.add(decoded);
      }
    }

    // Prioritaskan `assets/routes/` jika ada nama berkas jalur identik di kedua folder.
    gpxPaths.sort((a, b) {
      final aRoutes = a.toLowerCase().startsWith('assets/routes/') ? 0 : 1;
      final bRoutes = b.toLowerCase().startsWith('assets/routes/') ? 0 : 1;
      if (aRoutes != bRoutes) return aRoutes.compareTo(bRoutes);
      return a.compareTo(b);
    });
    return List<String>.unmodifiable(gpxPaths);
  }

  static List<MountainPack> _applyDownloadedIds(
    List<MountainPack> packs,
    Set<String> downloadedIds,
  ) {
    return List<MountainPack>.unmodifiable(
      packs.map((p) {
        final hasDownloaded = downloadedIds.contains(p.id) ||
            p.package.trails.any((t) => downloadedIds.contains(t.id));
        final nextStatus = hasDownloaded
            ? MountainDownloadStatus.downloaded
            : MountainDownloadStatus.notDownloaded;
        return p.status == nextStatus ? p : p.copyWith(status: nextStatus);
      }),
    );
  }

  /// Memindai dan menghidrasi seluruh jalur dari berkas GPX lokal
  /// (`assets/gpx/` dan `assets/routes/`) agar setiap file GPX langsung
  /// muncul otomatis di Peta dan Siapkan Pendakian tanpa duplikasi dan instan dari cache.
  static Future<List<MountainPack>> loadHydratedPacks({
    Set<String> downloadedIds = const <String>{},
    AssetBundle? bundle,
    bool forceRefresh = false,
  }) async {
    if (bundle == null && !forceRefresh) {
      final cached = _cachedBasePacks;
      if (cached != null) {
        return _applyDownloadedIds(cached, downloadedIds);
      }
      final inFlight = _inFlightBaseLoad;
      if (inFlight != null) {
        final loaded = await inFlight;
        return _applyDownloadedIds(loaded, downloadedIds);
      }
      final future = _hydrateUncachedPacks();
      _inFlightBaseLoad = future;
      try {
        final loaded = await future;
        _cachedBasePacks = loaded;
        return _applyDownloadedIds(loaded, downloadedIds);
      } finally {
        if (identical(_inFlightBaseLoad, future)) {
          _inFlightBaseLoad = null;
        }
      }
    }

    final base = await _hydrateUncachedPacks(bundle: bundle);
    return _applyDownloadedIds(base, downloadedIds);
  }

  static Future<List<MountainPack>> _hydrateUncachedPacks({
    AssetBundle? bundle,
  }) async {
    final discoveredPaths = await discoverGpxAssetPaths(bundle: bundle);
    final useOnlyDiscovered = bundle != null && discoveredPaths.isNotEmpty;
    final groups = <String, _MutableMountainGroup>{};

    if (!useOnlyDiscovered) {
      for (final pack in createDefaultPacks()) {
        final mKey = canonicalMountainKey(pack.name);
        final group = groups.putIfAbsent(
          mKey,
          () => _MutableMountainGroup(
            id: pack.id,
            name: pack.name,
            province: pack.province,
            elevationM: pack.elevationM,
            sizeMb: pack.sizeMb,
            isDownloaded: false,
            fallbackBounds: pack.package.offline.bounds,
          ),
        );
        for (final trail in pack.package.trails) {
          final tKey = canonicalTrailKey(trail.name, mountainKey: mKey);
          group.trailsByCanonicalKey[tKey] = trail;
        }
      }
    }

    final uniqueDiscovered = <({
      String assetPath,
      ParsedGpxFileName parsed,
      String mKey,
      String tKey,
    })>[];
    final seenCanonicalPairs = <String>{};
    for (final assetPath in discoveredPaths) {
      final parsed = parseGpxFilename(assetPath);
      final mKey = canonicalMountainKey(parsed.mountainName);
      final tKey = canonicalTrailKey(parsed.trailName, mountainKey: mKey);
      if (!seenCanonicalPairs.add('$mKey::$tKey')) continue;
      uniqueDiscovered.add((
        assetPath: assetPath,
        parsed: parsed,
        mKey: mKey,
        tKey: tKey,
      ));
    }

    final preloadRequests = <GpxPreloadRequest>[];
    final requestedPaths = <String>{};
    for (final entry in uniqueDiscovered) {
      if (requestedPaths.add(entry.assetPath)) {
        preloadRequests.add((
          assetPath: entry.assetPath,
          id: entry.parsed.trailId,
          defaultName: entry.parsed.trailName,
          simplifyToleranceM: 6.0,
          elevationThresholdM: 2.5,
        ));
      }
    }
    if (!useOnlyDiscovered) {
      for (final groupEntry in groups.entries) {
        final mKey = groupEntry.key;
        for (final trailEntry
            in groupEntry.value.trailsByCanonicalKey.entries) {
          final tKey = trailEntry.key;
          if (seenCanonicalPairs.contains('$mKey::$tKey')) continue;
          final path = trailEntry.value.gpxAssetPath;
          if (path != null && path.isNotEmpty && requestedPaths.add(path)) {
            preloadRequests.add((
              assetPath: path,
              id: trailEntry.value.id,
              defaultName: trailEntry.value.name,
              simplifyToleranceM: 6.0,
              elevationThresholdM: 2.5,
            ));
          }
        }
      }
    }

    final loadedRoutes = await GpxLoader.preloadAssetsBatch(
      preloadRequests,
      bundle: bundle,
    );

    for (final entry in uniqueDiscovered) {
      final route = loadedRoutes[entry.assetPath];
      if (route == null) continue;
      final discovered = _buildDiscoveredTrail(
        route: route,
        assetPath: entry.assetPath,
        parsed: entry.parsed,
      );
      if (discovered == null) continue;

      final group = groups[entry.mKey];
      if (group == null) {
        final region = discovered.region ?? 'Indonesia';
        final elev = (discovered.trail.maxElevationM ?? 0).round();
        groups[entry.mKey] = _MutableMountainGroup(
          id: entry.parsed.mountainId,
          name: entry.parsed.mountainName,
          province: region,
          elevationM: elev,
          sizeMb: 36,
          isDownloaded: false,
        )..trailsByCanonicalKey[entry.tKey] = discovered.trail;
      } else {
        final existing = group.trailsByCanonicalKey[entry.tKey];
        if (existing != null) {
          group.trailsByCanonicalKey[entry.tKey] = existing.copyWith(
            points: discovered.trail.points,
            distanceM: (discovered.trail.distanceM ?? 0) > 0
                ? discovered.trail.distanceM
                : existing.distanceM,
            elevationGainM: (discovered.trail.elevationGainM ?? 0) > 0
                ? discovered.trail.elevationGainM
                : existing.elevationGainM,
            maxElevationM:
                discovered.trail.maxElevationM ?? existing.maxElevationM,
            gpxAssetPath: discovered.trail.gpxAssetPath,
          );
        } else {
          group.trailsByCanonicalKey[entry.tKey] = discovered.trail;
        }
        final elev = (discovered.trail.maxElevationM ?? 0).round();
        if (elev > group.elevationM) {
          group.elevationM = elev;
        }
        if ((group.province == 'Indonesia' || group.province.isEmpty) &&
            discovered.region != null) {
          group.province = discovered.region!;
        }
      }
    }

    // Pastikan jalur bawaan tanpa entry discoveredPaths tetap terhidrasi bila tersedia.
    if (!useOnlyDiscovered) {
      for (final groupEntry in groups.entries) {
        final mKey = groupEntry.key;
        final group = groupEntry.value;
        for (final entry in group.trailsByCanonicalKey.entries.toList()) {
          final tKey = entry.key;
          if (seenCanonicalPairs.contains('$mKey::$tKey')) continue;
          final trail = entry.value;
          final path = trail.gpxAssetPath;
          if (path == null || path.isEmpty) continue;
          final route = loadedRoutes[path];
          if (route == null) continue;
          final reloaded = _buildDiscoveredTrail(
            route: route,
            assetPath: path,
            parsed: ParsedGpxFileName(
              mountainId: group.id,
              mountainName: group.name,
              trailId: trail.id,
              trailName: trail.name,
            ),
          );
          if (reloaded != null) {
            group.trailsByCanonicalKey[tKey] = trail.copyWith(
              points: reloaded.trail.points,
              distanceM: (reloaded.trail.distanceM ?? 0) > 0
                  ? reloaded.trail.distanceM
                  : trail.distanceM,
              elevationGainM: (reloaded.trail.elevationGainM ?? 0) > 0
                  ? reloaded.trail.elevationGainM
                  : trail.elevationGainM,
              maxElevationM:
                  reloaded.trail.maxElevationM ?? trail.maxElevationM,
            );
          }
        }
      }
    }

    final hydrated = <MountainPack>[];
    for (final group in groups.values) {
      final hydratedTrails = group.trailsByCanonicalKey.values.toList()
        ..sort((a, b) => a.name.compareTo(b.name));
      if (hydratedTrails.isEmpty) continue;

      double? minLat, maxLat, minLon, maxLon;
      var computedMaxElevation = group.elevationM;
      for (final trail in hydratedTrails) {
        final trailMaxEle = (trail.maxElevationM ?? 0).round();
        if (trailMaxEle > computedMaxElevation) {
          computedMaxElevation = trailMaxEle;
        }
        for (final p in trail.points) {
          minLat = minLat == null ? p.lat : math.min(minLat, p.lat);
          maxLat = maxLat == null ? p.lat : math.max(maxLat, p.lat);
          minLon = minLon == null ? p.lon : math.min(minLon, p.lon);
          maxLon = maxLon == null ? p.lon : math.max(maxLon, p.lon);
        }
      }

      // Margin ketat (~800 m) untuk fallback non-GeoJSON agar unduhan tidak boros kuota.
      const padDeg = 0.0075;
      final bounds =
          (minLat != null && maxLat != null && minLon != null && maxLon != null)
              ? GeoBounds(
                  south: minLat - padDeg,
                  west: minLon - padDeg,
                  north: maxLat + padDeg,
                  east: maxLon + padDeg,
                )
              : (group.fallbackBounds ??
                  const GeoBounds(
                    south: -7.5,
                    west: 110.0,
                    north: -7.4,
                    east: 110.1,
                  ));

      final preliminaryPack = _buildMountain(
        id: group.id,
        name: group.name,
        province: group.province,
        elevationM: computedMaxElevation,
        sizeMb: group.sizeMb,
        bounds: bounds,
        trails: hydratedTrails,
        isDownloaded: group.isDownloaded,
      );
      final resolvedGeom = await TrailGeoJsonRegistry.resolveGeometryForPack(
        preliminaryPack,
        bundle: bundle,
      );
      final estimatedMb =
          OfflineMapSizeEstimator.estimateForGeometry(resolvedGeom).sizeMb;

      hydrated.add(
        _buildMountain(
          id: group.id,
          name: group.name,
          province: group.province,
          elevationM: computedMaxElevation,
          sizeMb: estimatedMb,
          bounds: resolvedGeom.bounds,
          trails: hydratedTrails,
          isDownloaded: group.isDownloaded,
        ),
      );
    }

    hydrated.sort((a, b) => a.name.compareTo(b.name));
    return hydrated;
  }

  static _DiscoveredTrail? _buildDiscoveredTrail({
    required TrackRoute route,
    required String assetPath,
    required ParsedGpxFileName parsed,
  }) {
    final pts = route.simplifiedPositions.length >= 2
        ? route.simplifiedPositions
        : route.positions;
    if (pts.length < 2) return null;

    final start = pts.first;
    final region = IndonesiaRegionResolver.resolve(
      lat: start.lat,
      lon: start.lon,
      regionHint: route.regionHint,
      description: route.description,
    );
    final trail = _trail(
      id: parsed.trailId,
      name: parsed.trailName,
      gpxAssetPath: assetPath,
      distanceM: route.totalDistanceM,
      elevationGainM: route.totalElevationGainM,
      maxElevationM: route.maxElevationM ?? 0,
      points: pts,
    );
    return _DiscoveredTrail(
      trail: trail,
      startLat: start.lat,
      startLon: start.lon,
      region: region,
    );
  }

  static String _slugify(String value, {String fallback = 'jalur'}) =>
      slugifyTrailToken(value, fallback: fallback);

  static String _toTitleCase(String value) => toTitleCaseLabel(value);

  static MapTrail _trail({
    required String id,
    required String name,
    required String gpxAssetPath,
    required double distanceM,
    required double elevationGainM,
    required double maxElevationM,
    required List<LatLng> points,
  }) =>
      MapTrail(
        id: id,
        name: name,
        source: 'Jalur Lokal Hiqeo',
        verified: true,
        verifiedAtUtc: _catalogDate,
        verifiedBy: 'Tim Pemetaan Hiqeo',
        distanceM: distanceM,
        elevationGainM: elevationGainM,
        maxElevationM: maxElevationM,
        points: points,
        gpxAssetPath: gpxAssetPath,
      );

  static MountainPack _buildMountain({
    required String id,
    required String name,
    required String province,
    required int elevationM,
    required int sizeMb,
    required GeoBounds bounds,
    required List<MapTrail> trails,
    required bool isDownloaded,
  }) {
    final offline = OfflineConfig(
      bounds: bounds,
      minZoom: 10,
      maxZoom: 15,
      maxAreaKm2: 180,
      maxTiles: 3600,
    );
    final firstGpx = trails.isNotEmpty ? trails.first.gpxAssetPath : null;
    final package = MountainMapPackage(
      id: id,
      name: name,
      version: 1,
      dataDateUtc: _catalogDate,
      verified: true,
      verifiedAtUtc: _catalogDate,
      verifiedBy: 'Tim Pemetaan Hiqeo',
      offline: offline,
      trails: trails,
      province: province,
      elevationM: elevationM,
      sizeMb: sizeMb,
      gpxAssetPath: firstGpx,
    );

    return MountainPack(
      id: id,
      name: name,
      province: province,
      elevationM: elevationM,
      trailCount: trails.length,
      sizeMb: sizeMb,
      package: package,
      status: isDownloaded
          ? MountainDownloadStatus.downloaded
          : MountainDownloadStatus.notDownloaded,
      gpxAssetPath: firstGpx,
    );
  }
}
