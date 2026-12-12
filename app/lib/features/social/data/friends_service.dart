import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/ui/prism/hiqeo_avatar_border_painters.dart';
import '../../../infrastructure/api/hiqeo_backend_services.dart';
import '../../../infrastructure/cache/avatar_disk_cache.dart';
import '../../../infrastructure/cache/public_profile_cache_service.dart';
import '../../../infrastructure/storage/media_url_normalizer.dart';
import '../../kartu/domain/kartu_data.dart';
import '../../plus/domain/cloud_backup_bundle.dart';
import '../../plus/domain/plus_entitlement.dart';

@immutable
class FriendRecord {
  const FriendRecord({
    required this.friendshipId,
    required this.userId,
    required this.username,
    this.displayName,
    this.avatarUrl,
    required this.status,
    required this.isIncoming,
    required this.createdAt,
    this.isOfficial = false,
  });

  final String friendshipId;
  final String userId;
  final String username;
  final String? displayName;
  final String? avatarUrl;
  final String status; // pending | accepted
  final bool isIncoming;
  final DateTime createdAt;
  final bool isOfficial;

  String get label {
    final full = displayName?.trim();
    if (full != null && full.isNotEmpty) return full;
    final cleanUname = username.trim().replaceFirst(RegExp(r'^@+'), '');
    if (cleanUname.isNotEmpty) return '@$cleanUname';
    return 'Pendaki';
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'friendship_id': friendshipId,
        'user_id': userId,
        'username': username,
        'display_name': displayName,
        'avatar_url': avatarUrl,
        'status': status,
        'is_incoming': isIncoming,
        'created_at': createdAt.toUtc().toIso8601String(),
        'is_official': isOfficial,
      };

  static FriendRecord? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final fid = raw['friendship_id']?.toString() ?? '';
    final uid = raw['user_id']?.toString() ?? '';
    if (fid.isEmpty || uid.isEmpty) return null;
    return FriendRecord(
      friendshipId: fid,
      userId: uid,
      username: raw['username']?.toString() ?? '',
      displayName: raw['display_name']?.toString(),
      avatarUrl: MediaUrlNormalizer.normalize(raw['avatar_url']?.toString()),
      status: raw['status']?.toString() ?? 'accepted',
      isIncoming: raw['is_incoming'] == true,
      createdAt:
          DateTime.tryParse(raw['created_at']?.toString() ?? '')?.toUtc() ??
              DateTime.now().toUtc(),
      isOfficial: raw['is_official'] == true,
    );
  }
}

@immutable
class UserSearchResult {
  const UserSearchResult({
    required this.userId,
    required this.username,
    this.displayName,
    this.avatarUrl,
    this.isOfficial = false,
  });

  final String userId;
  final String username;
  final String? displayName;
  final String? avatarUrl;
  final bool isOfficial;

  String get label =>
      (displayName != null && displayName!.trim().isNotEmpty)
          ? displayName!.trim()
          : '@$username';
}

@immutable
class ClimberActivityItem {
  const ClimberActivityItem({
    required this.id,
    required this.activityType,
    this.mountainName,
    this.trailName,
    this.titleOverride,
    required this.distanceM,
    required this.movingSeconds,
    required this.elevationGainM,
    this.maxElevationM,
    this.calories,
    this.steps,
    this.avgPaceSecPerKmOverride,
    this.routePoints = const <KartuGeoPoint>[],
    required this.startedAt,
    this.endedAt,
  });

  final String id;
  final String activityType; // hiking | jogging
  final String? mountainName;
  final String? trailName;
  final String? titleOverride;
  final double distanceM;
  final int movingSeconds;
  final double elevationGainM;
  final double? maxElevationM;
  final double? calories;
  final int? steps;
  final double? avgPaceSecPerKmOverride;
  final List<KartuGeoPoint> routePoints;
  final DateTime startedAt;
  final DateTime? endedAt;

  bool get isJogging => activityType == 'jogging';

  String get title {
    if (isJogging) return 'Catatan Jogging';
    final mountain = mountainName?.trim();
    final overrideTitle = titleOverride?.trim();
    bool isGeneric(String? v) {
      if (v == null || v.isEmpty) return true;
      final lower = v.toLowerCase();
      return lower == 'pendakian' || lower == 'pendakian gunung';
    }

    if (!isGeneric(mountain)) return mountain!;
    if (!isGeneric(overrideTitle)) return overrideTitle!;
    if (mountain != null && mountain.isNotEmpty) return mountain;
    if (overrideTitle != null && overrideTitle.isNotEmpty) return overrideTitle;
    return 'Pendakian Gunung';
  }

  double? get avgPaceSecPerKm {
    final override = avgPaceSecPerKmOverride;
    if (override != null && override.isFinite && override > 0) {
      return override;
    }
    return distanceM >= 50 && movingSeconds > 0
        ? movingSeconds / (distanceM / 1000.0)
        : null;
  }

  static List<KartuGeoPoint> _parseRoutePoints(Object? raw) {
    Object? decoded = raw;
    if (decoded is String) {
      final trimmed = decoded.trim();
      if (trimmed.isEmpty) return const <KartuGeoPoint>[];
      try {
        decoded = jsonDecode(trimmed);
      } catch (_) {
        return const <KartuGeoPoint>[];
      }
    }
    if (decoded is! List) return const <KartuGeoPoint>[];
    final parsed = <KartuGeoPoint>[];
    for (final entry in decoded) {
      double? lat;
      double? lon;
      double? alt;
      if (entry is List && entry.length >= 2) {
        lat = (entry[0] as num?)?.toDouble();
        lon = (entry[1] as num?)?.toDouble();
        if (entry.length >= 3) {
          alt = (entry[2] as num?)?.toDouble();
        }
      } else if (entry is Map) {
        lat = (entry['lat'] as num?)?.toDouble();
        lon = ((entry['lng'] ?? entry['lon']) as num?)?.toDouble();
        alt = (entry['alt'] as num?)?.toDouble();
      }
      if (lat == null ||
          lon == null ||
          !lat.isFinite ||
          !lon.isFinite ||
          lat < -90 ||
          lat > 90 ||
          lon < -180 ||
          lon > 180 ||
          (lat.abs() < 1e-6 && lon.abs() < 1e-6)) {
        continue;
      }
      parsed.add(
        KartuGeoPoint(
          lat: lat,
          lon: lon,
          altitudeM: (alt != null && alt.isFinite) ? alt : null,
        ),
      );
    }
    return parsed;
  }

  static ClimberActivityItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString() ?? '';
    if (id.isEmpty) return null;
    final typeRaw = raw['activity_type']?.toString().trim().toLowerCase();
    final activityType = typeRaw == 'jogging' ? 'jogging' : 'hiking';
    final startedAt =
        DateTime.tryParse(raw['started_at']?.toString() ?? '')?.toUtc() ??
            DateTime.now().toUtc();
    final endedAt = DateTime.tryParse(raw['ended_at']?.toString() ?? '')?.toUtc();

    final distRaw = (raw['distance_m'] as num?)?.toDouble();
    final distKmRaw = (raw['distance_km'] as num?)?.toDouble();
    final distanceM = distRaw ?? (distKmRaw != null ? distKmRaw * 1000.0 : 0.0);

    final movingRaw =
        ((raw['moving_seconds'] ?? raw['duration_seconds']) as num?)?.toInt();
    final caloriesRaw =
        ((raw['calories'] ?? raw['calories_kcal']) as num?)?.toDouble();
    final stepsRaw = (raw['steps'] as num?)?.toInt();
    final paceRaw =
        ((raw['avg_pace_sec_per_km'] ?? raw['avg_pace']) as num?)?.toDouble();

    var points = _parseRoutePoints(raw['route_points']);
    if (points.length < 2) {
      final polyB64 = raw['route_polyline_b64']?.toString();
      if (polyB64 != null && polyB64.trim().isNotEmpty) {
        final decoded = decodeSimplifiedRoutePolyline(
          polyB64,
          startedAtUtc: startedAt,
        );
        if (decoded.length >= 2) {
          points = <KartuGeoPoint>[
            for (final pt in decoded)
              KartuGeoPoint(
                lat: pt.lat,
                lon: pt.lon,
                altitudeM: pt.altitudeM,
              ),
          ];
        }
      }
    }

    return ClimberActivityItem(
      id: id,
      activityType: activityType,
      mountainName: raw['mountain_name']?.toString(),
      trailName: raw['trail_name']?.toString(),
      titleOverride: raw['title']?.toString(),
      distanceM: distanceM,
      movingSeconds: movingRaw ?? 0,
      elevationGainM: (raw['elevation_gain_m'] as num?)?.toDouble() ?? 0,
      maxElevationM: (raw['max_elevation_m'] as num?)?.toDouble(),
      calories: (caloriesRaw != null && caloriesRaw.isFinite && caloriesRaw >= 0)
          ? caloriesRaw
          : null,
      steps: (stepsRaw != null && stepsRaw >= 0) ? stepsRaw : null,
      avgPaceSecPerKmOverride:
          (paceRaw != null && paceRaw.isFinite && paceRaw > 0) ? paceRaw : null,
      routePoints: points,
      startedAt: startedAt,
      endedAt: endedAt,
    );
  }
}

@immutable
class OtherUserProfileData {
  const OtherUserProfileData({
    required this.userId,
    required this.username,
    this.displayName,
    this.avatarUrl,
    this.isPlus = false,
    this.plusPlanId,
    this.isUltima = false,
    this.isOfficial = false,
    this.mountainsClimbed = 0,
    this.totalDistanceM = 0,
    this.totalMovingSeconds = 0,
    this.highestElevationM = 0,
    this.statsVisibility = 'everyone',
    this.canViewStats = true,
    this.isOwner = false,
    this.isFriend = false,
    this.recentHistory = const <ClimberActivityItem>[],
  });

  final String userId;
  final String username;
  final String? displayName;
  final String? avatarUrl;
  final bool isPlus;
  final String? plusPlanId;
  final bool isUltima;
  final bool isOfficial;
  final int mountainsClimbed;
  final double totalDistanceM;
  final int totalMovingSeconds;
  final double highestElevationM;
  final String statsVisibility; // everyone | friends | none
  final bool canViewStats;
  final bool isOwner;
  final bool isFriend;
  final List<ClimberActivityItem> recentHistory;

  /// Lencana Hiqeo Plus hanya muncul bila berlangganan Paket Mahasiswa / Tahunan.
  bool get showPlusBadge =>
      isPlus &&
      !isUltima &&
      (plusPlanId == null || PlusAccess.isFullSocialPlan(plusPlanId));

  String get label =>
      (displayName != null && displayName!.trim().isNotEmpty)
          ? displayName!.trim()
          : '@$username';
}

/// Layanan daftar teman, permintaan pertemanan, notifikasi in-app WebSocket,
/// dan profil ringkas pengguna lain via backend Hiqeo.
class FriendsService extends ChangeNotifier {
  FriendsService._();

  static final FriendsService instance = FriendsService._();

  final StreamController<FriendRecord> _incomingRequestController =
      StreamController<FriendRecord>.broadcast();

  Stream<FriendRecord> get onIncomingFriendRequest =>
      _incomingRequestController.stream;

  static const String _cachePrefix = 'hiqeo_friends_cache_v1_';

  List<FriendRecord> _friends = const <FriendRecord>[];
  List<FriendRecord> _incomingRequests = const <FriendRecord>[];
  List<FriendRecord> _outgoingRequests = const <FriendRecord>[];
  bool _loading = false;
  String? _error;
  String? _cachedForUserId;
  StreamSubscription<Map<String, dynamic>>? _channel;
  String? _subscribedUserId;
  Timer? _rtRefreshDebounce;
  bool _refreshInFlight = false;
  bool _refreshPending = false;

  List<FriendRecord> get friends => _friends;
  List<FriendRecord> get incomingRequests => _incomingRequests;
  List<FriendRecord> get outgoingRequests => _outgoingRequests;
  int get incomingCount => _incomingRequests.length;
  bool get isLoading => _loading;
  String? get error => _error;

  void _scheduleRealtimeRefresh() {
    _rtRefreshDebounce?.cancel();
    _rtRefreshDebounce = Timer(
      const Duration(milliseconds: 500),
      () => unawaited(refresh()),
    );
  }

  void ensureRealtimeSubscribed() {
    final uid = HiqeoBackendServices.currentUserIdOrNull;
    if (!HiqeoBackendServices.isSignedIn || uid == null) return;
    if (_subscribedUserId == uid && _channel != null) return;
    unawaited(disposeChannel());
    _subscribedUserId = uid;

    _channel = HiqeoBackendServices.wsClient.events.listen((event) async {
      if (event['event']?.toString() != 'friendship') return;
      await refresh();
      final raw = event['friendship'];
      final id = raw is Map ? raw['id']?.toString() : null;
      if (id != null) {
        for (final req in _incomingRequests) {
          if (req.friendshipId == id) {
            _incomingRequestController.add(req);
            break;
          }
        }
      }
    });
  }

  Future<void> disposeChannel() async {
    _rtRefreshDebounce?.cancel();
    _rtRefreshDebounce = null;
    final ch = _channel;
    _channel = null;
    _subscribedUserId = null;
    if (ch != null) {
      await ch.cancel();
    }
  }

  Future<void> loadCached({String? userIdOverride}) async {
    final uid = userIdOverride ?? HiqeoBackendServices.currentUserIdOrNull;
    if (uid == null || uid.isEmpty) return;
    if (_cachedForUserId == uid &&
        (_friends.isNotEmpty ||
            _incomingRequests.isNotEmpty ||
            _outgoingRequests.isNotEmpty)) {
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_cachePrefix$uid');
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;

      List<FriendRecord> decodeList(Object? rawList) {
        if (rawList is! List) return const <FriendRecord>[];
        return rawList
            .map(FriendRecord.fromJson)
            .whereType<FriendRecord>()
            .toList(growable: false);
      }

      var accepted = decodeList(decoded['friends']);
      var incoming = decodeList(decoded['incoming']);
      var outgoing = decodeList(decoded['outgoing']);

      final allIds = <String>{
        for (final r in accepted) r.userId,
        for (final r in incoming) r.userId,
        for (final r in outgoing) r.userId,
      };
      if (allIds.isNotEmpty) {
        await PublicProfileCacheService.instance.hydrateFromDisk(allIds);
      }

      FriendRecord enrich(FriendRecord item) {
        final prof = PublicProfileCacheService.instance.getCached(item.userId);
        if (prof == null) return item;
        final uname = (prof.username?.trim().isNotEmpty == true)
            ? prof.username!.trim()
            : item.username;
        final dname = (prof.fullName?.trim().isNotEmpty == true)
            ? prof.fullName!.trim()
            : item.displayName;
        final av = MediaUrlNormalizer.normalize(prof.avatarUrl) ?? item.avatarUrl;
        return FriendRecord(
          friendshipId: item.friendshipId,
          userId: item.userId,
          username: uname,
          displayName: dname,
          avatarUrl: av,
          status: item.status,
          isIncoming: item.isIncoming,
          createdAt: item.createdAt,
          isOfficial: prof.isOfficial || item.isOfficial,
        );
      }

      _friends = accepted.map(enrich).toList(growable: false);
      _incomingRequests = incoming.map(enrich).toList(growable: false);
      _outgoingRequests = outgoing.map(enrich).toList(growable: false);
      _cachedForUserId = uid;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _persistCache(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        '$_cachePrefix$uid',
        jsonEncode(<String, Object?>{
          'friends': _friends.map((e) => e.toJson()).toList(growable: false),
          'incoming':
              _incomingRequests.map((e) => e.toJson()).toList(growable: false),
          'outgoing':
              _outgoingRequests.map((e) => e.toJson()).toList(growable: false),
        }),
      );
      _cachedForUserId = uid;
    } catch (_) {}
  }

  void clear({String? userId}) {
    unawaited(disposeChannel());
    final uid = userId ?? _cachedForUserId;
    _friends = const <FriendRecord>[];
    _incomingRequests = const <FriendRecord>[];
    _outgoingRequests = const <FriendRecord>[];
    _cachedForUserId = null;
    _error = null;
    notifyListeners();
    unawaited(clearPersistedCache(userId: uid));
  }

  Future<void> clearPersistedCache({String? userId}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (userId != null && userId.trim().isNotEmpty) {
        await prefs.remove('$_cachePrefix${userId.trim()}');
      } else {
        final keys = prefs
            .getKeys()
            .where((k) => k.startsWith(_cachePrefix))
            .toList(growable: false);
        for (final key in keys) {
          await prefs.remove(key);
        }
      }
    } catch (_) {}
  }

  Future<void> refresh() async {
    final uid = HiqeoBackendServices.currentUserIdOrNull;
    if (!HiqeoBackendServices.isSignedIn || uid == null) {
      await loadCached();
      return;
    }
    if (_refreshInFlight) {
      _refreshPending = true;
      return;
    }
    _refreshInFlight = true;
    _refreshPending = false;

    if (_friends.isEmpty &&
        _incomingRequests.isEmpty &&
        _outgoingRequests.isEmpty) {
      await loadCached(userIdOverride: uid);
    }

    _loading = true;
    _error = null;
    notifyListeners();

    try {
      final res = await HiqeoBackendServices.apiClient.getJson('/v1/friends');
      final rows = res['friendships'] as List? ?? const <dynamic>[];

      final prevByUserId = <String, FriendRecord>{
        for (final r in _friends) r.userId: r,
        for (final r in _incomingRequests) r.userId: r,
        for (final r in _outgoingRequests) r.userId: r,
      };

      final accepted = <FriendRecord>[];
      final incoming = <FriendRecord>[];
      final outgoing = <FriendRecord>[];
      final avatarsToWarm = <String, String?>{};
      final profilesToCache = <PublicProfile>[];

      for (final item in rows) {
        if (item is! Map) continue;
        final r = Map<String, dynamic>.from(item);
        final id = r['id']?.toString() ?? '';
        final reqId = r['requester_id']?.toString() ?? '';
        final addId = r['addressee_id']?.toString() ?? '';
        final status = r['status']?.toString() ?? 'pending';
        final createdAt =
            DateTime.tryParse(r['created_at']?.toString() ?? '') ??
                DateTime.now().toUtc();
        final isIncoming = addId == uid;
        final otherId = r['other_id']?.toString() ?? (isIncoming ? reqId : addId);
        final prev = prevByUserId[otherId];

        final resolvedUsername = r['username']?.toString().trim().isNotEmpty == true
            ? r['username'].toString().trim()
            : ((prev?.username.trim().isNotEmpty == true && prev!.username != 'pendaki')
                ? prev.username.trim()
                : '');
        final resolvedDisplayName =
            r['full_name']?.toString().trim().isNotEmpty == true
                ? r['full_name'].toString().trim()
                : prev?.displayName;
        final resolvedAvatar =
            MediaUrlNormalizer.normalize(r['avatar_url']?.toString()) ??
                prev?.avatarUrl;

        avatarsToWarm[otherId] = resolvedAvatar;
        profilesToCache.add(_publicProfileFromRow(otherId, r));

        final record = FriendRecord(
          friendshipId: id,
          userId: otherId,
          username: resolvedUsername,
          displayName: resolvedDisplayName,
          avatarUrl: resolvedAvatar,
          status: status,
          isIncoming: isIncoming,
          createdAt: createdAt,
          isOfficial: (r['is_official'] == true) || (prev?.isOfficial ?? false),
        );
        if (status == 'accepted') {
          accepted.add(record);
        } else if (status == 'pending') {
          if (isIncoming) {
            incoming.add(record);
          } else {
            outgoing.add(record);
          }
        }
      }

      if (profilesToCache.isNotEmpty) {
        unawaited(PublicProfileCacheService.instance.putAll(profilesToCache));
      }
      _friends = accepted;
      _incomingRequests = incoming;
      _outgoingRequests = outgoing;
      _loading = false;
      notifyListeners();
      unawaited(_persistCache(uid));
      unawaited(AvatarDiskCache.instance.warmAll(avatarsToWarm));
    } catch (e) {
      if (kDebugMode) {
        debugPrint('FriendsService.refresh failed: $e');
      }
      _loading = false;
      if (_friends.isEmpty && _incomingRequests.isEmpty) {
        _error =
            'Belum bisa memuat daftar teman. Periksa sinyal lalu coba lagi.';
      }
      notifyListeners();
    } finally {
      _refreshInFlight = false;
      if (_refreshPending) {
        _refreshPending = false;
        _scheduleRealtimeRefresh();
      }
    }
  }

  /// Mengembalikan status relasi saat ini: `'friend'`, `'outgoing'`, `'incoming'`, atau `null`.
  String? relationshipStatusFor(String userId) {
    if (_friends.any((f) => f.userId == userId)) return 'friend';
    if (_outgoingRequests.any((f) => f.userId == userId)) return 'outgoing';
    if (_incomingRequests.any((f) => f.userId == userId)) return 'incoming';
    return null;
  }

  FriendRecord? incomingRequestFrom(String userId) {
    for (final req in _incomingRequests) {
      if (req.userId == userId) return req;
    }
    return null;
  }

  Future<List<UserSearchResult>> searchUsersByUsername(
    String rawQuery, {
    int limit = 15,
  }) async {
    final clean = rawQuery.trim().replaceFirst(RegExp(r'^@+'), '').toLowerCase();
    if (clean.isEmpty) return const <UserSearchResult>[];
    if (!HiqeoBackendServices.isSignedIn) {
      throw StateError('Masuk akun dan sambungkan internet untuk mencari.');
    }
    final res = await HiqeoBackendServices.apiClient.getJson(
      '/v1/profiles/search',
      query: <String, String>{
        'q': clean,
        'limit': '${limit.clamp(1, 15)}',
      },
    );
    final raw = res['users'] as List? ?? const <dynamic>[];
    return raw.whereType<Map>().map((row) {
      final r = Map<String, dynamic>.from(row);
      return UserSearchResult(
        userId: r['id']?.toString() ?? '',
        username: r['username']?.toString() ?? '',
        displayName: (r['full_name'] ?? r['display_name'])?.toString(),
        avatarUrl: r['avatar_url']?.toString(),
        isOfficial: r['is_official'] == true,
      );
    }).where((u) => u.userId.isNotEmpty && u.username.isNotEmpty).toList();
  }

  static final RegExp _uuidRe = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    caseSensitive: false,
  );

  Future<void> sendFriendRequest(String targetUserId) async {
    final uid = HiqeoBackendServices.currentUserIdOrNull;
    if (!HiqeoBackendServices.isSignedIn || uid == null) {
      throw StateError('Masuk akun terlebih dahulu untuk menambah teman.');
    }
    final cleanTargetId = targetUserId.trim();
    if (!_uuidRe.hasMatch(cleanTargetId) || !_uuidRe.hasMatch(uid)) {
      throw ArgumentError('ID pengguna tidak valid.');
    }
    if (cleanTargetId == uid) {
      throw StateError('Tidak dapat menambahkan diri sendiri sebagai teman.');
    }
    await HiqeoBackendServices.apiClient.postJson(
      '/v1/friends/request',
      body: <String, Object?>{'targetUserId': cleanTargetId},
    );
    await refresh();
  }

  Future<void> respondToRequest(
    String friendshipId, {
    required bool accept,
  }) async {
    if (!HiqeoBackendServices.isSignedIn) return;
    await HiqeoBackendServices.apiClient.postJson(
      '/v1/friends/$friendshipId/respond',
      body: <String, Object?>{'accept': accept},
    );
    await refresh();
  }

  Future<void> removeFriend(String friendshipId) async {
    if (!HiqeoBackendServices.isSignedIn) return;
    await HiqeoBackendServices.apiClient.deleteJson('/v1/friends/$friendshipId');
    await refresh();
  }

  Future<OtherUserProfileData> fetchUserProfile(String userId) async {
    if (!HiqeoBackendServices.isAvailable) {
      throw StateError('Koneksi API Hiqeo tidak tersedia.');
    }
    final callerUid = HiqeoBackendServices.currentUserIdOrNull;
    final res = await HiqeoBackendServices.apiClient.getJson('/v1/profiles/$userId');
    final r = Map<String, dynamic>.from(res['profile'] as Map);

    final tierInfo = resolveAvatarTierFromRemoteRow(r);
    final isUltima = tierInfo.tier == HiqeoAvatarBorderTier.ultima;
    final isPlus = tierInfo.tier != HiqeoAvatarBorderTier.none ||
        r['is_plus'] == true;
    final planId = tierInfo.canonicalPlanId ?? r['plus_plan_id']?.toString();
    _syncPublicProfileCacheFromRow(userId, r, tierInfo: tierInfo);

    final visibilityRaw = r['stats_visibility']?.toString().trim() ?? 'everyone';
    final visibility = (visibilityRaw == 'friends' || visibilityRaw == 'none')
        ? visibilityRaw
        : 'everyone';
    final canViewStats = r['can_view_stats'] != false;

    final history = <ClimberActivityItem>[];
    if (canViewStats && r['recent_hikes'] is List) {
      for (final item in (r['recent_hikes'] as List)) {
        final parsed = ClimberActivityItem.fromJson(item);
        if (parsed != null) history.add(parsed);
      }
    }

    return OtherUserProfileData(
      userId: r['id']?.toString() ?? userId,
      username: r['username']?.toString() ?? 'pendaki',
      displayName: (r['full_name'] ?? r['display_name'])?.toString(),
      avatarUrl: r['avatar_url']?.toString(),
      isPlus: isPlus,
      plusPlanId: planId,
      isUltima: isUltima,
      isOfficial: r['is_official'] == true,
      mountainsClimbed:
          canViewStats ? ((r['mountains_climbed'] as num?)?.toInt() ?? 0) : 0,
      totalDistanceM:
          canViewStats ? ((r['total_distance_m'] as num?)?.toDouble() ?? 0) : 0,
      totalMovingSeconds:
          canViewStats ? ((r['total_moving_seconds'] as num?)?.toInt() ?? 0) : 0,
      highestElevationM: 0,
      statsVisibility: visibility,
      canViewStats: canViewStats,
      isOwner: callerUid != null && callerUid == userId,
      isFriend: relationshipStatusFor(userId) == 'friend',
      recentHistory: history,
    );
  }

  PublicProfile _publicProfileFromRow(
    String userId,
    Map<String, dynamic> r, {
    ({HiqeoAvatarBorderTier tier, bool hasPlusRim, String? canonicalPlanId})?
        tierInfo,
  }) {
    final hasTierColumn = r.containsKey('has_plus_rim') ||
        r.containsKey('plus_plan_id') ||
        r.containsKey('subscription_tier') ||
        r.containsKey('border_tier') ||
        r.containsKey('is_plus') ||
        r.containsKey('has_plus_badge') ||
        r.containsKey('is_ultima') ||
        r.containsKey('is_founder') ||
        r.containsKey('is_founding');
    final resolved = tierInfo ??
        (hasTierColumn ? resolveAvatarTierFromRemoteRow(r) : null);
    return PublicProfile(
      userId: userId,
      username: r['username']?.toString(),
      fullName: (r['full_name'] ?? r['display_name'])?.toString(),
      avatarUrl: MediaUrlNormalizer.normalize(r['avatar_url']?.toString()),
      isOfficial: r['is_official'] == true,
      hasPlusRim: resolved?.hasPlusRim,
      plusPlanId: resolved?.canonicalPlanId,
      updatedAtUtc: resolved != null ? DateTime.now().toUtc() : null,
    );
  }

  void _syncPublicProfileCacheFromRow(
    String userId,
    Map<String, dynamic> r, {
    required ({
      HiqeoAvatarBorderTier tier,
      bool hasPlusRim,
      String? canonicalPlanId,
    }) tierInfo,
  }) {
    final prof = _publicProfileFromRow(userId, r, tierInfo: tierInfo);
    unawaited(
      PublicProfileCacheService.instance.putAll(
        <PublicProfile>[prof],
        persistToDisk: true,
      ),
    );
  }
}
