import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:geo_utils/geo_utils.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../infrastructure/auth/active_account_scope.dart';
import '../../map/data/mountain_catalog_repository.dart';
import '../../map/domain/map_package.dart';
import '../../map/domain/mountain_pack_data.dart';
import '../../map/presentation/widgets/trail_map_bottom_panel.dart';
import '../../trails/data/gpx_loader.dart';
import '../../trails/domain/track_route.dart';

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
    this.currentWaypointIndex = 0,
    this.nextWaypointName,
    this.progressToNextPercent = 0,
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
  final int currentWaypointIndex;
  final String? nextWaypointName;
  final int progressToNextPercent;

  bool get isActive => isActiveHike;
  String get direction => mode.name;
  String? get trailId => routeId;
  String? get routeName => trailName;
  String? get trackingSessionId => sessionId;

  NextPostProgress? toStoredProgress() {
    final name = nextWaypointName?.trim();
    if (name == null || name.isEmpty) return null;
    final pct = progressToNextPercent.clamp(0, 100);
    return NextPostProgress(
      nextPostName: name,
      percent: pct,
      fraction: (pct / 100.0).clamp(0.0, 1.0),
      currentWaypointIndex: currentWaypointIndex,
    );
  }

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
    int? currentWaypointIndex,
    String? nextWaypointName,
    int? progressToNextPercent,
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
        currentWaypointIndex:
            currentWaypointIndex ?? this.currentWaypointIndex,
        nextWaypointName: nextWaypointName ?? this.nextWaypointName,
        progressToNextPercent:
            progressToNextPercent ?? this.progressToNextPercent,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'isActiveHike': isActiveHike,
        'isActive': isActiveHike,
        'mountainId': mountainId,
        'mountainName': mountainName,
        'routeId': routeId,
        'trailId': routeId,
        'trailName': trailName,
        'routeName': trailName,
        'gpxAssetPath': gpxAssetPath,
        'mode': mode.name,
        'direction': mode.name,
        'startedAt': startedAtUtc.toUtc().toIso8601String(),
        'isRecording': isRecording,
        'allowStartAscent': allowStartAscent,
        'ownerUserId': ownerUserId,
        'sessionId': sessionId,
        'trackingSessionId': sessionId,
        'localUuid': localUuid,
        'currentWaypointIndex': currentWaypointIndex,
        'nextWaypointName': nextWaypointName,
        'progressToNextPercent': progressToNextPercent,
      };

  static ActiveHikeSession? fromJson(Map<String, dynamic> map) {
    final activeFlag = map['isActiveHike'] == true || map['isActive'] == true;
    if (!activeFlag) return null;
    final mountainId = (map['mountainId'] as String?)?.trim() ?? '';
    final mountainName = (map['mountainName'] as String?)?.trim() ?? '';
    if (mountainId.isEmpty && mountainName.isEmpty) return null;

    final rawStartedAt = map['startedAt'] as String?;
    final startedAt = rawStartedAt != null
        ? DateTime.tryParse(rawStartedAt)?.toUtc()
        : null;
    final rawMode = (map['mode'] ?? map['direction']) as String?;
    final mode = rawMode == ActiveHikeMode.descent.name
        ? ActiveHikeMode.descent
        : ActiveHikeMode.ascent;
    final rawWptIndex = map['currentWaypointIndex'];
    final wptIndex = rawWptIndex is num ? rawWptIndex.toInt().clamp(0, 999) : 0;
    final rawPct = map['progressToNextPercent'];
    final pct = rawPct is num ? rawPct.toInt().clamp(0, 100) : 0;

    return ActiveHikeSession(
      isActiveHike: true,
      mountainId: mountainId.isEmpty ? mountainName.toLowerCase() : mountainId,
      mountainName: mountainName.isEmpty ? mountainId : mountainName,
      routeId: ((map['routeId'] ?? map['trailId']) as String?)?.trim(),
      trailName: ((map['trailName'] ?? map['routeName']) as String?)?.trim(),
      gpxAssetPath: (map['gpxAssetPath'] as String?)?.trim(),
      mode: mode,
      startedAtUtc: startedAt ?? DateTime.now().toUtc(),
      isRecording: map['isRecording'] == true,
      allowStartAscent: map['allowStartAscent'] != false,
      ownerUserId: (map['ownerUserId'] as String?)?.trim(),
      sessionId:
          ((map['sessionId'] ?? map['trackingSessionId']) as String?)?.trim(),
      localUuid: (map['localUuid'] as String?)?.trim(),
      currentWaypointIndex: wptIndex,
      nextWaypointName: (map['nextWaypointName'] as String?)?.trim(),
      progressToNextPercent: pct,
    );
  }
}

/// Sumber tunggal progres pos berikutnya yang dibagikan ke MapPage dan
/// notifikasi foreground Android agar persentasenya selalu identik 100%.
class ActiveHikeProgressTracker {
  ActiveHikeProgressTracker._();

  static final ActiveHikeProgressTracker instance =
      ActiveHikeProgressTracker._();

  final ValueNotifier<NextPostProgress?> progressNotifier =
      ValueNotifier<NextPostProgress?>(null);

  TrackRoute? _ascentRoute;
  TrackRoute? _activeRoute;
  bool _isDescentMode = false;
  String? _loadedRouteKey;
  DateTime? _lastPersistedAtUtc;
  Future<void>? _loadFuture;

  TrackRoute? get ascentRoute => _ascentRoute;
  TrackRoute? get activeRoute => _activeRoute;

  void attachRoute({
    required TrackRoute ascentRoute,
    required bool isDescentMode,
    LatLng? userPosition,
    ActiveHikeSession? sessionOverride,
  }) {
    _ascentRoute = ascentRoute;
    _isDescentMode = isDescentMode;
    _activeRoute = isDescentMode ? ascentRoute.reversed() : ascentRoute;
    _loadedRouteKey = '${ascentRoute.id}:${isDescentMode ? 'd' : 'a'}';
    updateFromPosition(userPosition, sessionOverride: sessionOverride);
  }

  Future<void> ensureRouteLoadedForSession(ActiveHikeSession session) async {
    final targetDescent = session.mode == ActiveHikeMode.descent;
    final desiredKey =
        '${session.routeId ?? session.gpxAssetPath ?? session.mountainId}:'
        '${targetDescent ? 'd' : 'a'}';
    progressNotifier.value ??= session.toStoredProgress();

    if (_ascentRoute != null &&
        _isDescentMode == targetDescent &&
        _loadedRouteKey != null &&
        (_loadedRouteKey == desiredKey ||
            _ascentRoute!.id == session.routeId)) {
      return;
    }

    if (_loadFuture != null) {
      await _loadFuture;
      return;
    }

    _loadFuture = () async {
      try {
        TrackRoute? loaded;
        final gpxPath = session.gpxAssetPath?.trim();
        if (gpxPath != null && gpxPath.isNotEmpty) {
          loaded = await GpxLoader.loadAsset(
            gpxPath,
            id: session.routeId ?? session.mountainId,
            defaultName: session.trailName ?? session.mountainName,
          );
        } else {
          final target = await resolveActiveHikeTarget(session);
          final resolvedPath =
              target?.trail?.gpxAssetPath ?? target?.package.gpxAssetPath;
          if (resolvedPath != null && resolvedPath.isNotEmpty) {
            loaded = await GpxLoader.loadAsset(
              resolvedPath,
              id: target?.trail?.id ?? session.routeId,
              defaultName: target?.trail?.name ?? session.trailName ?? '',
            );
          } else if (target?.trail != null &&
              target!.trail!.points.length >= 2) {
            loaded = TrackRoute.fromPoints(
              id: target.trail!.id,
              name: target.trail!.name,
              points: target.trail!.points
                  .map((p) => TrackRoutePoint(lat: p.lat, lon: p.lon))
                  .toList(growable: false),
            );
          }
        }
        if (loaded != null && loaded.isNotEmpty) {
          _ascentRoute = loaded;
          _isDescentMode = targetDescent;
          _activeRoute = targetDescent ? loaded.reversed() : loaded;
          _loadedRouteKey = desiredKey;
        }
      } catch (_) {
        // GPX opsional bila dipanggil pada lingkungan tes terisolasi.
      } finally {
        _loadFuture = null;
      }
    }();
    await _loadFuture;
  }

  NextPostProgress? updateFromPosition(
    LatLng? userPosition, {
    ActiveHikeSession? sessionOverride,
    bool forcePersist = false,
  }) {
    final session = sessionOverride ?? ActiveHikeSessionStore.instance.cached;
    if (session == null || !session.isActiveHike) {
      progressNotifier.value = null;
      return null;
    }

    final descent = session.mode == ActiveHikeMode.descent;
    final route = _activeRoute;
    final NextPostProgress next;
    if (route != null && route.points.length >= 2) {
      next = computeNextPostProgress(
        route: route,
        userPosition: userPosition,
        isDescentMode: descent,
        ascentWaypoints: _ascentRoute?.waypoints,
      );
    } else {
      final stored = session.toStoredProgress();
      if (stored == null) return progressNotifier.value;
      next = stored;
    }

    if (progressNotifier.value != next) {
      progressNotifier.value = next;
    }

    final changed = next.percent != session.progressToNextPercent ||
        next.nextPostName != session.nextWaypointName ||
        next.currentWaypointIndex != session.currentWaypointIndex;
    if (changed || forcePersist) {
      final now = DateTime.now().toUtc();
      final majorChange = forcePersist ||
          next.nextPostName != session.nextWaypointName ||
          next.currentWaypointIndex != session.currentWaypointIndex ||
          (next.percent - session.progressToNextPercent).abs() >= 2;
      final shouldPersistDisk = majorChange ||
          _lastPersistedAtUtc == null ||
          now.difference(_lastPersistedAtUtc!) >= const Duration(seconds: 3);
      if (shouldPersistDisk) {
        _lastPersistedAtUtc = now;
      }
      unawaited(
        ActiveHikeSessionStore.instance.updateProgress(
          currentWaypointIndex: next.currentWaypointIndex,
          nextWaypointName: next.nextPostName,
          progressToNextPercent: next.percent,
          persist: shouldPersistDisk,
        ),
      );
    }
    return next;
  }

  void clear() {
    _ascentRoute = null;
    _activeRoute = null;
    _isDescentMode = false;
    _loadedRouteKey = null;
    _lastPersistedAtUtc = null;
    progressNotifier.value = null;
  }
}

/// Menyimpan status sesi pendakian/turun aktif ke `SharedPreferences` agar
/// ketika aplikasi ditutup atau dimatikan OS lalu dibuka lagi, pengguna
/// langsung masuk kembali ke halaman peta jalur pendakian yang sedang berjalan.
class ActiveHikeSessionStore extends ChangeNotifier {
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

  static bool matchesOwner(
    ActiveHikeSession? session,
    String? expectedOwnerUserId,
  ) {
    if (session == null || !session.isActiveHike) return false;
    final owner = session.ownerUserId?.trim();
    if (owner == null || owner.isEmpty) return true;
    final expected = expectedOwnerUserId?.trim();
    if (expected == null || expected.isEmpty) return false;
    return expected == owner;
  }

  void markUserLeftMapInCurrentRun() {
    _userLeftMapInCurrentRun = true;
  }

  void clearUserLeftMapFlag() {
    _userLeftMapInCurrentRun = false;
  }

  Future<ActiveHikeSession?> load({String? expectedOwnerUserId}) async {
    final prev = _cached;
    try {
      final prefs = await _prefsLoader();
      final raw = prefs.getString(storageKey);
      if (raw == null || raw.isEmpty) {
        _cached = null;
        if (prev != null) notifyListeners();
        return null;
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        _cached = null;
        if (prev != null) notifyListeners();
        return null;
      }
      final session =
          ActiveHikeSession.fromJson(Map<String, dynamic>.from(decoded));
      if (session == null || !session.isActiveHike) {
        _cached = null;
        if (prev != null) notifyListeners();
        return null;
      }
      if (!matchesOwner(session, expectedOwnerUserId)) {
        return null;
      }
      _cached = session;
      if (prev?.sessionId != session.sessionId ||
          prev?.mode != session.mode ||
          prev?.isRecording != session.isRecording) {
        notifyListeners();
      }
      return session;
    } catch (_) {
      return null;
    }
  }

  Future<void> save(ActiveHikeSession session) async {
    _cached = session;
    _userLeftMapInCurrentRun = false;
    notifyListeners();
    try {
      final prefs = await _prefsLoader();
      await prefs.setString(storageKey, jsonEncode(session.toJson()));
    } catch (_) {}
  }

  Future<void> updateProgress({
    required int currentWaypointIndex,
    required String nextWaypointName,
    required int progressToNextPercent,
    bool persist = true,
  }) async {
    final current = _cached;
    if (current == null || !current.isActiveHike) return;
    final updated = current.copyWith(
      currentWaypointIndex: currentWaypointIndex,
      nextWaypointName: nextWaypointName,
      progressToNextPercent: progressToNextPercent.clamp(0, 100),
    );
    _cached = updated;
    notifyListeners();
    if (!persist) return;
    try {
      final prefs = await _prefsLoader();
      await prefs.setString(storageKey, jsonEncode(updated.toJson()));
    } catch (_) {}
  }

  Future<void> clear() async {
    final hadCached = _cached != null;
    _cached = null;
    _userLeftMapInCurrentRun = false;
    ActiveHikeProgressTracker.instance.clear();
    if (hadCached) {
      notifyListeners();
    }
    try {
      final prefs = await _prefsLoader();
      await prefs.remove(storageKey);
    } catch (_) {}
  }
}

bool _reopeningActiveHikeInFlight = false;

/// Mengarahkan router langsung ke [MapPage] (`/peta/jalur`) bila ada sesi
/// pendakian atau turun yang masih aktif, baik saat warm resume maupun tap notifikasi.
Future<bool> reopenActiveHikeMap(
  GoRouter router, {
  void Function({
    String? mountainId,
    String? mountainName,
    String? trailName,
    String? trailId,
  })? onSyncActiveRoute,
  bool forceIgnoreLeftFlag = false,
}) async {
  if (_reopeningActiveHikeInFlight) return false;
  if (!forceIgnoreLeftFlag &&
      ActiveHikeSessionStore.instance.userLeftMapInCurrentRun) {
    return false;
  }
  final currentPath = router.routeInformationProvider.value.uri.path;
  if (currentPath == '/peta/jalur' || currentPath == '/sos') return true;

  _reopeningActiveHikeInFlight = true;
  try {
    final activeHike = await ActiveHikeSessionStore.instance.load(
      expectedOwnerUserId: ActiveAccountScope.currentUserId(),
    );
    if (activeHike == null || !activeHike.isActiveHike) return false;
    final target = await resolveActiveHikeTarget(activeHike);
    if (activeHike.mode == ActiveHikeMode.ascent) {
      onSyncActiveRoute?.call(
        mountainId: target?.package.id ?? activeHike.mountainId,
        mountainName: target?.package.name ?? activeHike.mountainName,
        trailName: target?.trail?.name ?? activeHike.trailName,
        trailId: target?.trail?.id ?? activeHike.routeId,
      );
    }
    router.go(
      '/peta/jalur',
      extra: <String, dynamic>{
        'package': target?.package,
        'trail': target?.trail,
        'allowStartAscent': activeHike.allowStartAscent,
        'restoredActiveHike': activeHike,
        'initialDescentMode': activeHike.mode == ActiveHikeMode.descent,
        'initialDirection': activeHike.mode,
      },
    );
    return true;
  } catch (_) {
    return false;
  } finally {
    _reopeningActiveHikeInFlight = false;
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
