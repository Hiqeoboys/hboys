import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../map/data/mountain_catalog_repository.dart';
import '../../map/domain/map_package.dart';
import '../../map/domain/mountain_pack_data.dart';
import '../../trails/data/gpx_loader.dart';

enum ActiveHikeMode { ascent, descent }

@immutable
class ActiveHikeSession {
  const ActiveHikeSession({
    required this.isActiveHike,
    required this.mountainId,
    required this.mountainName,
    required this.mode,
    required this.startedAtUtc,
    required this.isRecording,
    this.routeId,
    this.trailName,
    this.gpxAssetPath,
    this.allowStartAscent = true,
    this.ownerUserId,
    this.sessionId,
    this.localUuid,
  });

  final bool isActiveHike;
  final String mountainId;
  final String mountainName;
  final String? routeId;
  final String? trailName;
  final String? gpxAssetPath;
  final ActiveHikeMode mode;
  final DateTime startedAtUtc;
  final bool isRecording;
  final bool allowStartAscent;
  final String? ownerUserId;
  final String? sessionId;
  final String? localUuid;

  ActiveHikeSession copyWith({
    bool? isActiveHike,
    String? mountainId,
    String? mountainName,
    String? routeId,
    String? trailName,
    String? gpxAssetPath,
    ActiveHikeMode? mode,
    DateTime? startedAtUtc,
    bool? isRecording,
    bool? allowStartAscent,
    String? ownerUserId,
    String? sessionId,
    String? localUuid,
  }) =>
      ActiveHikeSession(
        isActiveHike: isActiveHike ?? this.isActiveHike,
        mountainId: mountainId ?? this.mountainId,
        mountainName: mountainName ?? this.mountainName,
        routeId: routeId ?? this.routeId,
        trailName: trailName ?? this.trailName,
        gpxAssetPath: gpxAssetPath ?? this.gpxAssetPath,
        mode: mode ?? this.mode,
        startedAtUtc: startedAtUtc ?? this.startedAtUtc,
        isRecording: isRecording ?? this.isRecording,
        allowStartAscent: allowStartAscent ?? this.allowStartAscent,
        ownerUserId: ownerUserId ?? this.ownerUserId,
        sessionId: sessionId ?? this.sessionId,
        localUuid: localUuid ?? this.localUuid,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'isActiveHike': isActiveHike,
        'mountainId': mountainId,
        'mountainName': mountainName,
        'routeId': routeId,
        'trailName': trailName,
        'gpxAssetPath': gpxAssetPath,
        'mode': mode.name,
        'startedAt': startedAtUtc.toUtc().toIso8601String(),
        'isRecording': isRecording,
        'allowStartAscent': allowStartAscent,
        'ownerUserId': ownerUserId,
        'sessionId': sessionId,
        'localUuid': localUuid,
      };

  static ActiveHikeSession? fromJson(Map<String, dynamic> map) {
    if (map['isActiveHike'] != true) return null;
    final mountainId = (map['mountainId'] as String?)?.trim() ?? '';
    final mountainName = (map['mountainName'] as String?)?.trim() ?? '';
    if (mountainId.isEmpty && mountainName.isEmpty) return null;

    final rawStartedAt = map['startedAt'] as String?;
    final startedAt = rawStartedAt != null
        ? DateTime.tryParse(rawStartedAt)?.toUtc()
        : null;
    final rawMode = map['mode'] as String?;
    final mode = rawMode == ActiveHikeMode.descent.name
        ? ActiveHikeMode.descent
        : ActiveHikeMode.ascent;

    return ActiveHikeSession(
      isActiveHike: true,
      mountainId: mountainId.isEmpty ? mountainName.toLowerCase() : mountainId,
      mountainName: mountainName.isEmpty ? mountainId : mountainName,
      routeId: (map['routeId'] as String?)?.trim(),
      trailName: (map['trailName'] as String?)?.trim(),
      gpxAssetPath: (map['gpxAssetPath'] as String?)?.trim(),
      mode: mode,
      startedAtUtc: startedAt ?? DateTime.now().toUtc(),
      isRecording: map['isRecording'] == true,
      allowStartAscent: map['allowStartAscent'] != false,
      ownerUserId: (map['ownerUserId'] as String?)?.trim(),
      sessionId: (map['sessionId'] as String?)?.trim(),
      localUuid: (map['localUuid'] as String?)?.trim(),
    );
  }
}

/// Menyimpan status sesi pendakian/turun aktif ke `SharedPreferences` agar
/// ketika aplikasi ditutup atau dimatikan OS lalu dibuka lagi, pengguna
/// langsung masuk kembali ke halaman peta jalur pendakian yang sedang berjalan.
class ActiveHikeSessionStore {
  ActiveHikeSessionStore({
    Future<SharedPreferences> Function()? prefsLoader,
  }) : _prefsLoader = prefsLoader ?? SharedPreferences.getInstance;

  static final ActiveHikeSessionStore instance = ActiveHikeSessionStore();

  static const String storageKey = 'hiqeo_active_hike_session_v1';

  final Future<SharedPreferences> Function() _prefsLoader;
  ActiveHikeSession? _cached;
  bool _userLeftMapInCurrentRun = false;

  ActiveHikeSession? get cached => _cached;
  bool get userLeftMapInCurrentRun => _userLeftMapInCurrentRun;

  void markUserLeftMapInCurrentRun() {
    _userLeftMapInCurrentRun = true;
  }

  void clearUserLeftMapFlag() {
    _userLeftMapInCurrentRun = false;
  }

  Future<ActiveHikeSession?> load({String? expectedOwnerUserId}) async {
    try {
      final prefs = await _prefsLoader();
      final raw = prefs.getString(storageKey);
      if (raw == null || raw.isEmpty) {
        _cached = null;
        return null;
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        _cached = null;
        return null;
      }
      final session =
          ActiveHikeSession.fromJson(Map<String, dynamic>.from(decoded));
      if (session == null || !session.isActiveHike) {
        _cached = null;
        return null;
      }
      final expected = expectedOwnerUserId?.trim();
      final owner = session.ownerUserId?.trim();
      if (expected != null &&
          expected.isNotEmpty &&
          owner != null &&
          owner.isNotEmpty &&
          expected != owner) {
        return null;
      }
      _cached = session;
      return session;
    } catch (_) {
      return null;
    }
  }

  Future<void> save(ActiveHikeSession session) async {
    _cached = session;
    _userLeftMapInCurrentRun = false;
    try {
      final prefs = await _prefsLoader();
      await prefs.setString(storageKey, jsonEncode(session.toJson()));
    } catch (_) {}
  }

  Future<void> clear() async {
    _cached = null;
    _userLeftMapInCurrentRun = false;
    try {
      final prefs = await _prefsLoader();
      await prefs.remove(storageKey);
    } catch (_) {}
  }
}

/// Memulihkan [MountainMapPackage] & [MapTrail] dari katalog lokal atau langsung
/// dari berkas GPX untuk rute yang sedang berlangsung.
Future<({MountainMapPackage package, MapTrail? trail})?> resolveActiveHikeTarget(
  ActiveHikeSession session, {
  MountainCatalogRepository? catalogRepository,
}) async {
  try {
    final repo = catalogRepository ?? MountainCatalogRepository.instance;
    final packs = await repo.loadPacks();
    final targetId = session.mountainId.trim().toLowerCase();
    final targetName = session.mountainName.trim().toLowerCase();
    final targetGpx = session.gpxAssetPath?.trim();
    final targetRouteId = session.routeId?.trim();
    final targetTrailName = session.trailName?.trim().toLowerCase();

    for (final pack in packs) {
      final pkg = pack.package;
      final matchesPackage = pkg.id.toLowerCase() == targetId ||
          pkg.name.toLowerCase() == targetName ||
          (targetGpx != null &&
              targetGpx.isNotEmpty &&
              pkg.trails.any((t) => t.gpxAssetPath == targetGpx));
      if (!matchesPackage) continue;

      MapTrail? matchedTrail;
      for (final t in pkg.trails) {
        if (targetRouteId != null &&
            targetRouteId.isNotEmpty &&
            t.id == targetRouteId) {
          matchedTrail = t;
          break;
        }
        if (targetGpx != null &&
            targetGpx.isNotEmpty &&
            t.gpxAssetPath == targetGpx) {
          matchedTrail = t;
          break;
        }
        if (targetTrailName != null &&
            targetTrailName.isNotEmpty &&
            t.name.toLowerCase() == targetTrailName) {
          matchedTrail = t;
          break;
        }
      }
      matchedTrail ??= pkg.trails.isNotEmpty ? pkg.trails.first : null;
      return (package: pkg, trail: matchedTrail);
    }
  } catch (_) {}

  // Fallback untuk berkas GPX lokal apa pun agar jalur tetap bisa dibuka meski katalog gagal dimuat.
  final gpxPath = session.gpxAssetPath?.trim();
  if (gpxPath != null && gpxPath.isNotEmpty) {
    try {
      final parsed = MountainPackData.parseGpxFilename(gpxPath);
      final route = await GpxLoader.loadAsset(
        gpxPath,
        id: session.routeId ?? parsed.trailId,
        defaultName: session.trailName ?? parsed.trailName,
      );
      if (route.isNotEmpty) {
        final pts = route.simplifiedPositions.length >= 2
            ? route.simplifiedPositions
            : route.positions;
        final bounds = route.bounds;
        final trail = MapTrail(
          id: session.routeId ?? parsed.trailId,
          name: session.trailName ?? parsed.trailName,
          source: 'Jalur Lokal Hiqeo',
          verified: true,
          points: pts,
          distanceM: route.totalDistanceM,
          elevationGainM: route.totalElevationGainM,
          maxElevationM: route.maxElevationM,
          gpxAssetPath: gpxPath,
        );
        final package = MountainMapPackage(
          id: session.mountainId.isNotEmpty
              ? session.mountainId
              : parsed.mountainId,
          name: session.mountainName.isNotEmpty
              ? session.mountainName
              : parsed.mountainName,
          version: 1,
          dataDateUtc: DateTime.utc(2026, 10, 1),
          verified: true,
          offline: OfflineConfig(
            bounds: GeoBounds(
              south: bounds.south - 0.015,
              west: bounds.west - 0.015,
              north: bounds.north + 0.015,
              east: bounds.east + 0.015,
            ),
            minZoom: 10,
            maxZoom: 15,
            maxAreaKm2: 180,
            maxTiles: 3600,
          ),
          trails: <MapTrail>[trail],
          elevationM: (route.maxElevationM ?? 0).round(),
          gpxAssetPath: gpxPath,
        );
        return (package: package, trail: trail);
      }
    } catch (_) {}
  }
  return null;
}
