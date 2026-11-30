import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/ui/prism/hiqeo_avatar_border_painters.dart';
import '../../../infrastructure/cache/avatar_disk_cache.dart';
import '../../../infrastructure/cache/public_profile_cache_service.dart';
import '../../../infrastructure/storage/media_url_normalizer.dart';
import '../../../infrastructure/supabase/supabase_services.dart';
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

/// Layanan daftar teman, permintaan pertemanan, notifikasi in-app Realtime,
/// dan profil ringkas pengguna lain via Supabase.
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
  RealtimeChannel? _channel;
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
    final client = SupabaseServices.clientOrNull;
    final user = client?.auth.currentUser;
    if (client == null || user == null) return;
    if (_subscribedUserId == user.id && _channel != null) return;
    unawaited(disposeChannel());
    _subscribedUserId = user.id;

    _channel = client
        .channel('hiqeo_friendships_${user.id}')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'friendships',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'addressee_id',
            value: user.id,
          ),
          callback: (payload) async {
            await refresh();
            final newRow = payload.newRecord;
            final id = newRow['id']?.toString();
            if (id != null) {
              for (final req in _incomingRequests) {
                if (req.friendshipId == id) {
                  _incomingRequestController.add(req);
                  break;
                }
              }
            }
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'friendships',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'addressee_id',
            value: user.id,
          ),
          callback: (_) => _scheduleRealtimeRefresh(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'friendships',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'requester_id',
            value: user.id,
          ),
          callback: (_) => _scheduleRealtimeRefresh(),
        )
        .subscribe();
  }

  Future<void> disposeChannel() async {
    _rtRefreshDebounce?.cancel();
    _rtRefreshDebounce = null;
    final ch = _channel;
    _channel = null;
    _subscribedUserId = null;
    if (ch != null) {
      try {
        await SupabaseServices.clientOrNull?.removeChannel(ch);
      } catch (_) {}
    }
  }

  Future<void> loadCached({String? userIdOverride}) async {
    final uid = userIdOverride ?? SupabaseServices.clientOrNull?.auth.currentUser?.id;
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
    final client = SupabaseServices.clientOrNull;
    final user = client?.auth.currentUser;
    if (client == null || user == null) {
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
      await loadCached(userIdOverride: user.id);
    }

    _loading = true;
    _error = null;
    notifyListeners();

    try {
      final rows = await client
          .from('friendships')
          .select('id, requester_id, addressee_id, status, created_at')
          .or('requester_id.eq.${user.id},addressee_id.eq.${user.id}')
          .order('created_at', ascending: false);

      final otherIds = <String>{};
      for (final r in rows) {
        final reqId = r['requester_id']?.toString() ?? '';
        final addId = r['addressee_id']?.toString() ?? '';
        final other = reqId == user.id ? addId : reqId;
        if (other.isNotEmpty) otherIds.add(other);
      }

      final prevByUserId = <String, FriendRecord>{
        for (final r in _friends) r.userId: r,
        for (final r in _incomingRequests) r.userId: r,
        for (final r in _outgoingRequests) r.userId: r,
      };

      final profilesById = <String, PublicProfile>{
        if (otherIds.isNotEmpty)
          ...await PublicProfileCacheService.instance.fetchProfiles(otherIds),
      };

      // Fallback RPC user_public_profile bila get_public_profiles belum terdeploy
      // atau mengembalikan baris profil yang belum lengkap.
      final unresolvedIds = otherIds.where((id) {
        final p = profilesById[id];
        if (p == null) return true;
        final hasName = p.fullName != null && p.fullName!.trim().isNotEmpty;
        final hasUname = p.username != null && p.username!.trim().isNotEmpty;
        return !hasName && !hasUname;
      }).toList(growable: false);

      if (unresolvedIds.isNotEmpty) {
        final fallbackProfiles = <PublicProfile>[];
        for (final uid in unresolvedIds) {
          try {
            final res = await client.rpc(
              'user_public_profile',
              params: <String, dynamic>{'p_user_id': uid},
            );
            if (res is List && res.isNotEmpty && res.first is Map) {
              final r = Map<String, dynamic>.from(res.first as Map);
              final prof = _publicProfileFromRow(uid, r);
              profilesById[uid] = prof;
              fallbackProfiles.add(prof);
            }
          } catch (_) {}
        }
        if (fallbackProfiles.isNotEmpty) {
          unawaited(
            PublicProfileCacheService.instance.putAll(fallbackProfiles),
          );
        }
      }

      final accepted = <FriendRecord>[];
      final incoming = <FriendRecord>[];
      final outgoing = <FriendRecord>[];
      final avatarsToWarm = <String, String?>{};

      for (final r in rows) {
        final id = r['id']?.toString() ?? '';
        final reqId = r['requester_id']?.toString() ?? '';
        final addId = r['addressee_id']?.toString() ?? '';
        final status = r['status']?.toString() ?? 'pending';
        final createdAt =
            DateTime.tryParse(r['created_at']?.toString() ?? '') ??
                DateTime.now().toUtc();
        final isIncoming = addId == user.id;
        final otherId = isIncoming ? reqId : addId;
        final prof = profilesById[otherId];
        final prev = prevByUserId[otherId];

        final resolvedUsername =
            (prof?.username?.trim().isNotEmpty == true)
                ? prof!.username!.trim()
                : ((prev?.username.trim().isNotEmpty == true &&
                        prev!.username != 'pendaki')
                    ? prev.username.trim()
                    : '');
        final resolvedDisplayName =
            (prof?.fullName?.trim().isNotEmpty == true)
                ? prof!.fullName!.trim()
                : ((prev?.displayName?.trim().isNotEmpty == true)
                    ? prev!.displayName!.trim()
                    : null);
        final resolvedAvatar =
            MediaUrlNormalizer.normalize(prof?.avatarUrl) ?? prev?.avatarUrl;

        avatarsToWarm[otherId] = resolvedAvatar;

        final record = FriendRecord(
          friendshipId: id,
          userId: otherId,
          username: resolvedUsername,
          displayName: resolvedDisplayName,
          avatarUrl: resolvedAvatar,
          status: status,
          isIncoming: isIncoming,
          createdAt: createdAt,
          isOfficial: (prof?.isOfficial ?? false) || (prev?.isOfficial ?? false),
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

      _friends = accepted;
      _incomingRequests = incoming;
      _outgoingRequests = outgoing;
      _loading = false;
      notifyListeners();
      unawaited(_persistCache(user.id));
      unawaited(AvatarDiskCache.instance.warmAll(avatarsToWarm));
    } catch (e) {
      if (kDebugMode) {
        debugPrint('FriendsService.refresh failed: $e');
      }
      _loading = false;
      // Offline-first: pertahankan daftar teman tersimpan bila sudah ada cache.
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

  /// Pencarian prefix username (`ILIKE 'kata%'`, LIMIT maks 15) untuk halaman
  /// Daftar Teman maupun pencarian akun Hiqeo di Kontak Darurat.
  Future<List<UserSearchResult>> searchUsersByUsername(
    String rawQuery, {
    int limit = 15,
  }) async {
    final clean = rawQuery.trim().replaceFirst(RegExp(r'^@+'), '').toLowerCase();
    if (clean.isEmpty) return const <UserSearchResult>[];
    final client = SupabaseServices.clientOrNull;
    final user = client?.auth.currentUser;
    if (client == null || user == null) {
      throw StateError('Masuk akun dan sambungkan internet untuk mencari.');
    }
    final safeLimit = limit.clamp(1, 15);
    try {
      final raw = await client.rpc(
        'search_users_by_username',
        params: <String, dynamic>{'p_query': clean, 'p_limit': safeLimit},
      );
      if (raw is List) {
        return raw.whereType<Map>().map((row) {
          final r = Map<String, dynamic>.from(row);
          return UserSearchResult(
            userId: r['id']?.toString() ?? '',
            username: r['username']?.toString() ?? '',
            displayName: r['full_name']?.toString(),
            avatarUrl: r['avatar_url']?.toString(),
            isOfficial: r['is_official'] == true,
          );
        }).where((u) => u.userId.isNotEmpty && u.username.isNotEmpty).toList();
      }
    } catch (_) {
      // Fallback prefix query langsung saat fungsi RPC belum dimigrasi.
    }

    final escaped = clean
        .replaceAll(r'\', r'\\')
        .replaceAll('%', r'\%')
        .replaceAll('_', r'\_');
    final rows = await client
        .from('profiles')
        .select('id, username, full_name, avatar_url, is_official')
        .neq('id', user.id)
        .ilike('username', '$escaped%')
        .order('username', ascending: true)
        .limit(safeLimit);
    return rows
        .map<UserSearchResult>(
          (r) => UserSearchResult(
            userId: r['id']?.toString() ?? '',
            username: r['username']?.toString() ?? '',
            displayName:
                (r['full_name'] ?? r['display_name'])?.toString(),
            avatarUrl: r['avatar_url']?.toString(),
            isOfficial: r['is_official'] == true,
          ),
        )
        .where((u) => u.userId.isNotEmpty && u.username.isNotEmpty)
        .toList();
  }

  static final RegExp _uuidRe = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    caseSensitive: false,
  );

  /// Mengirim permintaan pertemanan (khusus Plus Mahasiswa & Tahunan).
  Future<void> sendFriendRequest(String targetUserId) async {
    final client = SupabaseServices.clientOrNull;
    final user = client?.auth.currentUser;
    if (client == null || user == null) {
      throw StateError('Masuk akun terlebih dahulu untuk menambah teman.');
    }
    final cleanTargetId = targetUserId.trim();
    if (!_uuidRe.hasMatch(cleanTargetId) || !_uuidRe.hasMatch(user.id)) {
      throw ArgumentError('ID pengguna tidak valid.');
    }
    if (cleanTargetId == user.id) {
      throw StateError('Tidak dapat menambahkan diri sendiri sebagai teman.');
    }
    final existing = await client
        .from('friendships')
        .select('id, status')
        .or(
          'and(requester_id.eq.${user.id},addressee_id.eq.$cleanTargetId),'
          'and(requester_id.eq.$cleanTargetId,addressee_id.eq.${user.id})',
        )
        .maybeSingle();
    if (existing != null) {
      final st = existing['status']?.toString();
      if (st == 'accepted') {
        throw StateError('Kalian sudah berteman.');
      }
      if (st == 'pending') {
        throw StateError('Permintaan pertemanan sudah dikirim.');
      }
      await client.from('friendships').delete().eq('id', existing['id']);
    }

    await client.from('friendships').insert(<String, dynamic>{
      'requester_id': user.id,
      'addressee_id': cleanTargetId,
      'status': 'pending',
    });
    await refresh();
  }

  Future<void> respondToRequest(
    String friendshipId, {
    required bool accept,
  }) async {
    final client = SupabaseServices.clientOrNull;
    if (client == null) return;
    if (accept) {
      await client
          .from('friendships')
          .update(<String, dynamic>{'status': 'accepted'})
          .eq('id', friendshipId);
    } else {
      await client.from('friendships').delete().eq('id', friendshipId);
    }
    await refresh();
  }

  Future<void> removeFriend(String friendshipId) async {
    final client = SupabaseServices.clientOrNull;
    if (client == null) return;
    await client.from('friendships').delete().eq('id', friendshipId);
    await refresh();
  }

  Future<OtherUserProfileData> fetchUserProfile(String userId) async {
    final client = SupabaseServices.clientOrNull;
    if (client == null) {
      throw StateError('Koneksi Supabase tidak tersedia.');
    }
    final callerUid = client.auth.currentUser?.id;

    try {
      final raw = await client.rpc(
        'get_climber_public_profile',
        params: <String, dynamic>{'p_target_user_id': userId},
      );
      Map<String, dynamic>? r;
      if (raw is Map) {
        r = Map<String, dynamic>.from(raw);
      } else if (raw is List && raw.isNotEmpty && raw.first is Map) {
        r = Map<String, dynamic>.from(raw.first as Map);
      }
      if (r != null) {
        final tierInfo = resolveAvatarTierFromRemoteRow(r);
        final isUltima = tierInfo.tier == HiqeoAvatarBorderTier.ultima;
        final isPlus = tierInfo.tier != HiqeoAvatarBorderTier.none ||
            r['has_plus_badge'] == true ||
            r['is_plus'] == true;
        final planId =
            tierInfo.canonicalPlanId ?? r['plus_plan_id']?.toString();
        _syncPublicProfileCacheFromRow(
          r['user_id']?.toString() ?? userId,
          r,
          tierInfo: tierInfo,
        );
        final statsRaw = r['stats'];
        final statsMap =
            statsRaw is Map ? Map<String, dynamic>.from(statsRaw) : null;
        final canViewStats = r['can_view_stats'] is bool
            ? (r['can_view_stats'] as bool)
            : statsMap != null;
        final visibilityRaw = r['stats_visibility']?.toString().trim() ?? 'everyone';
        final visibility = (visibilityRaw == 'friends' || visibilityRaw == 'none')
            ? visibilityRaw
            : 'everyone';

        final history = <ClimberActivityItem>[];
        if (canViewStats && r['recent_history'] is List) {
          for (final item in (r['recent_history'] as List)) {
            final parsed = ClimberActivityItem.fromJson(item);
            if (parsed != null) history.add(parsed);
          }
        }

        return OtherUserProfileData(
          userId: r['user_id']?.toString() ?? userId,
          username: r['username']?.toString() ?? 'pendaki',
          displayName: (r['full_name'] ?? r['display_name'])?.toString(),
          avatarUrl: r['avatar_url']?.toString(),
          isPlus: isPlus,
          plusPlanId: planId,
          isUltima: isUltima,
          isOfficial: r['is_official'] == true,
          mountainsClimbed:
              canViewStats ? ((statsMap?['mountains_climbed'] as num?)?.toInt() ?? 0) : 0,
          totalDistanceM:
              canViewStats ? ((statsMap?['total_distance_m'] as num?)?.toDouble() ?? 0) : 0,
          totalMovingSeconds:
              canViewStats ? ((statsMap?['total_moving_seconds'] as num?)?.toInt() ?? 0) : 0,
          highestElevationM:
              canViewStats ? ((statsMap?['highest_elevation_m'] as num?)?.toDouble() ?? 0) : 0,
          statsVisibility: visibility,
          canViewStats: canViewStats,
          isOwner: r['is_owner'] == true || (callerUid != null && callerUid == userId),
          isFriend: r['is_friend'] == true,
          recentHistory: history,
        );
      }
    } on PostgrestException catch (e) {
      final msgLower = e.message.toLowerCase();
      final missingRpc = e.code == 'PGRST202' ||
          e.code == '42883' ||
          msgLower.contains('get_climber_public_profile');
      if (!missingRpc) {
        if (kDebugMode) {
          debugPrint('FriendsService.fetchUserProfile RPC failed: $e');
        }
        rethrow;
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('FriendsService.fetchUserProfile RPC fallback: $e');
      }
    }

    try {
      final rows = await client.rpc(
        'user_public_profile',
        params: <String, dynamic>{'p_user_id': userId},
      );
      if (rows is List && rows.isNotEmpty && rows.first is Map) {
        final r = Map<String, dynamic>.from(rows.first as Map);
        final tierInfo = resolveAvatarTierFromRemoteRow(r);
        final isUltima = tierInfo.tier == HiqeoAvatarBorderTier.ultima;
        final isPlus = tierInfo.tier != HiqeoAvatarBorderTier.none ||
            r['has_plus_badge'] == true ||
            r['is_plus'] == true;
        final planId =
            tierInfo.canonicalPlanId ?? r['plus_plan_id']?.toString();
        final resolvedUserId = r['user_id']?.toString() ?? userId;
        _syncPublicProfileCacheFromRow(
          resolvedUserId,
          r,
          tierInfo: tierInfo,
        );
        return OtherUserProfileData(
          userId: resolvedUserId,
          username: r['username']?.toString() ?? 'pendaki',
          displayName: (r['full_name'] ?? r['display_name'])?.toString(),
          avatarUrl: r['avatar_url']?.toString(),
          isPlus: isPlus,
          plusPlanId: planId,
          isUltima: isUltima,
          isOfficial: r['is_official'] == true,
          mountainsClimbed: (r['mountains_climbed'] as num?)?.toInt() ?? 0,
          totalDistanceM: (r['total_distance_m'] as num?)?.toDouble() ?? 0,
          totalMovingSeconds: (r['total_moving_seconds'] as num?)?.toInt() ?? 0,
          isOwner: callerUid != null && callerUid == userId,
        );
      }
    } catch (_) {
      // Fallback baca langsung tabel profiles + hike_sessions.
    }

    final prof = await client
        .from('profiles')
        .select(
          'id, username, full_name, avatar_url, is_plus, plus_plan_id, plus_expires_at, is_official',
        )
        .eq('id', userId)
        .maybeSingle();
    dynamic sessions;
    try {
      sessions = await client
          .from('hike_sessions')
          .select(
            'id, activity_type, mountain_name, trail_name, distance_m, moving_seconds, elevation_gain_m, max_elevation_m, calories, steps, avg_pace_sec_per_km, route_points, route_polyline_b64, started_at, ended_at',
          )
          .eq('user_id', userId)
          .order('started_at', ascending: false)
          .limit(20);
    } on PostgrestException catch (e) {
      if (e.code != 'PGRST204' && e.code != '42703') rethrow;
      sessions = await client
          .from('hike_sessions')
          .select(
            'id, activity_type, mountain_name, trail_name, distance_m, moving_seconds, elevation_gain_m, max_elevation_m, route_polyline_b64, started_at, ended_at',
          )
          .eq('user_id', userId)
          .order('started_at', ascending: false)
          .limit(20);
    }
    final mountains = <String>{};
    var dist = 0.0;
    var secs = 0;
    var maxEle = 0.0;
    final history = <ClimberActivityItem>[];
    if (sessions is List) {
      for (final raw in sessions) {
        if (raw is! Map) continue;
        final s = Map<String, dynamic>.from(raw);
        final parsed = ClimberActivityItem.fromJson(s);
        if (parsed != null) history.add(parsed);
        dist += (s['distance_m'] as num?)?.toDouble() ?? 0;
        secs += (s['moving_seconds'] as num?)?.toInt() ?? 0;
        final ele = (s['max_elevation_m'] as num?)?.toDouble() ?? 0;
        if (ele > maxEle) maxEle = ele;
        if (s['activity_type']?.toString() == 'jogging') continue;
        final m = s['mountain_name']?.toString().trim();
        if (m != null && m.isNotEmpty) mountains.add(m.toLowerCase());
      }
    }

    final tierInfo = prof != null
        ? resolveAvatarTierFromRemoteRow(prof)
        : (
            tier: HiqeoAvatarBorderTier.none,
            hasPlusRim: false,
            canonicalPlanId: null,
          );
    final isUltima = tierInfo.tier == HiqeoAvatarBorderTier.ultima;
    final isPlus = tierInfo.tier != HiqeoAvatarBorderTier.none ||
        prof?['is_plus'] == true;
    final planId =
        tierInfo.canonicalPlanId ?? prof?['plus_plan_id']?.toString();
    if (prof != null) {
      _syncPublicProfileCacheFromRow(userId, prof, tierInfo: tierInfo);
    }

    return OtherUserProfileData(
      userId: userId,
      username: prof?['username']?.toString() ?? 'pendaki',
      displayName: (prof?['full_name'] ?? prof?['display_name'])?.toString(),
      avatarUrl: prof?['avatar_url']?.toString(),
      isPlus: isPlus,
      plusPlanId: planId,
      isUltima: isUltima,
      isOfficial: prof?['is_official'] == true,
      mountainsClimbed: mountains.length,
      totalDistanceM: dist,
      totalMovingSeconds: secs,
      highestElevationM: maxEle,
      isOwner: callerUid != null && callerUid == userId,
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
