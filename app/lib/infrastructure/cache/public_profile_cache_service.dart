import 'dart:async';
import 'dart:io' show SocketException;

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../../core/monitoring/sentry_service.dart';
import '../../core/ui/prism/hiqeo_avatar_border_painters.dart';
import '../../core/utils/uuid_utils.dart';
import '../../features/auth/domain/username_policy.dart';
import '../database/app_database.dart';
import '../database/database_connection.dart';
import '../storage/media_url_normalizer.dart';
import '../supabase/supabase_services.dart';
import 'avatar_disk_cache.dart';

@immutable
class PublicProfile {
  const PublicProfile({
    required this.userId,
    this.username,
    this.fullName,
    this.avatarUrl,
    this.lastSeenAtUtc,
    this.isOfficial = false,
    bool? hasPlusRim,
    this.plusPlanId,
    this.updatedAtUtc,
  }) : _hasPlusRim = hasPlusRim;

  final String userId;
  final String? username;
  final String? fullName;
  final String? avatarUrl;
  final DateTime? lastSeenAtUtc;
  final bool isOfficial;
  final bool? _hasPlusRim;
  final String? plusPlanId;
  final DateTime? updatedAtUtc;

  bool get hasPlusRim => _hasPlusRim ?? false;
  bool get hasPlusRimKnown => _hasPlusRim != null || plusPlanId != null;

  /// True only when we know for certain either that the user has NO custom rim
  /// (`_hasPlusRim == false`) or which exact tier/plan they belong to (`plusPlanId`).
  bool get hasCompleteTierInfo =>
      _hasPlusRim == false ||
      (plusPlanId != null && plusPlanId!.trim().isNotEmpty);

  HiqeoAvatarBorderTier get resolvedBorderTier => _hasPlusRim == false
      ? HiqeoAvatarBorderTier.none
      : resolveAvatarBorderTier(
          isPlus: hasPlusRim || (plusPlanId?.trim().isNotEmpty ?? false),
          planId: plusPlanId,
        );

  bool isTierStale(
    DateTime nowUtc, {
    Duration ttl = const Duration(minutes: 30),
  }) =>
      !hasCompleteTierInfo ||
      updatedAtUtc == null ||
      nowUtc.difference(updatedAtUtc!).abs() >= ttl;

  String get displayName {
    final full = fullName?.trim();
    if (full != null && full.isNotEmpty) return full;
    final user = username?.trim().replaceFirst(RegExp(r'^@+'), '');
    if (user != null && user.isNotEmpty) return user;
    return 'Pendaki';
  }
}

typedef PublicProfileRemoteFetcher = Future<List<PublicProfile>> Function(
  List<String> userIds,
);

/// Cache profil publik reaktif (in-memory + SQLite `cached_public_profiles`)
/// agar perubahan nama/foto profil langsung tercermin di seluruh pesan lama
/// maupun baru tanpa bergantung pada snapshot statis di baris pesan.
class PublicProfileCacheService extends ChangeNotifier {
  PublicProfileCacheService({
    AppDatabase? database,
    PublicProfileRemoteFetcher? remoteFetcher,
    void Function(String url)? onEvictImageUrl,
  })  : _injectedDb = database,
        _remoteFetcher = remoteFetcher ?? _defaultRemoteFetcher,
        _onEvictImageUrl = onEvictImageUrl ?? evictAvatarFromImageCache;

  static final PublicProfileCacheService instance = PublicProfileCacheService();

  final AppDatabase? _injectedDb;
  final PublicProfileRemoteFetcher _remoteFetcher;
  final void Function(String url) _onEvictImageUrl;

  final Map<String, PublicProfile> _memory = <String, PublicProfile>{};
  final Map<String, DateTime> _lastRimFetchAtUtc = <String, DateTime>{};
  final Set<String> _pendingEnsureIds = <String>{};
  bool _ensureScheduled = false;
  AppDatabase? _openedDb;
  Completer<AppDatabase?>? _openCompleter;

  static void evictAvatarFromImageCache(String? url) {
    final normalized = MediaUrlNormalizer.normalize(url);
    if (normalized == null || normalized.isEmpty) return;
    try {
      final base = NetworkImage(normalized);
      unawaited(base.evict());
      unawaited(ResizeImage(base, width: 128).evict());
      unawaited(ResizeImage(base, width: 160).evict());
      unawaited(ResizeImage(base, width: 256).evict());
    } catch (_) {}
  }

  PublicProfile? getCached(String userId) => _memory[userId];

  String? resolveAvatarUrl(String userId, {String? fallback}) {
    final live = _memory[userId]?.avatarUrl;
    if (live != null && live.trim().isNotEmpty) {
      return MediaUrlNormalizer.normalize(live);
    }
    return MediaUrlNormalizer.normalize(fallback);
  }

  String resolveDisplayName(String userId, {String fallback = 'Pendaki'}) {
    final cached = _memory[userId];
    if (cached != null) {
      final full = cached.fullName?.trim();
      if (full != null && full.isNotEmpty) return full;
      final uname = cached.username?.trim();
      if (uname != null && uname.isNotEmpty) return uname;
    }
    final cleanFallback = fallback.trim();
    return cleanFallback.isNotEmpty ? cleanFallback : 'Pendaki';
  }

  String? resolveUsername(String userId, {String? fallback}) {
    final cached = _memory[userId]?.username?.trim();
    if (cached != null && cached.isNotEmpty) return cached;
    final cleanFallback = fallback?.trim();
    return (cleanFallback != null && cleanFallback.isNotEmpty)
        ? cleanFallback
        : null;
  }

  bool resolveIsOfficial(
    String userId, {
    bool fallback = false,
    String? usernameFallback,
  }) {
    final cached = _memory[userId];
    if (cached != null && cached.isOfficial) return true;
    final uname = cached?.username ?? usernameFallback;
    if (UsernamePolicy.isOfficialUsername(uname)) return true;
    return fallback;
  }

  bool resolveHasPlusRim(String? userId, {bool fallback = false}) {
    if (userId == null || userId.trim().isEmpty) return fallback;
    final cached = _memory[userId.trim()];
    if (cached != null && cached.hasPlusRimKnown) {
      return cached.hasPlusRim;
    }
    return fallback;
  }

  HiqeoAvatarBorderTier resolveBorderTier(String? userId) {
    if (userId == null || userId.trim().isEmpty) {
      return HiqeoAvatarBorderTier.none;
    }
    final cached = _memory[userId.trim()];
    if (cached != null && cached.hasCompleteTierInfo) {
      return cached.resolvedBorderTier;
    }
    return HiqeoAvatarBorderTier.none;
  }

  bool hasCompleteTier(String? userId) {
    if (userId == null || userId.trim().isEmpty) return false;
    return _memory[userId.trim()]?.hasCompleteTierInfo ?? false;
  }

  void ensureLoaded(String userId) {
    final clean = userId.trim();
    if (clean.isEmpty || !isValidUuid(clean)) return;
    final existing = _memory[clean];
    final nowUtc = DateTime.now().toUtc();
    if (existing != null && !existing.isTierStale(nowUtc)) {
      return;
    }
    final lastAttempt = _lastRimFetchAtUtc[clean];
    if (lastAttempt != null && nowUtc.difference(lastAttempt).inSeconds < 15) {
      return;
    }
    _lastRimFetchAtUtc[clean] = nowUtc;
    _pendingEnsureIds.add(clean);
    if (!_ensureScheduled) {
      _ensureScheduled = true;
      scheduleMicrotask(_flushPendingEnsures);
    }
  }

  void _flushPendingEnsures() {
    _ensureScheduled = false;
    if (_pendingEnsureIds.isEmpty) return;
    final batch = _pendingEnsureIds.toList(growable: false);
    _pendingEnsureIds.clear();
    unawaited(fetchProfiles(batch));
  }

  Future<AppDatabase?> _db() async {
    if (_injectedDb != null) return _injectedDb;
    if (_openedDb != null) return _openedDb;
    if (_openCompleter != null) return _openCompleter!.future;

    final completer = Completer<AppDatabase?>();
    _openCompleter = completer;
    try {
      final file = await defaultAppDatabaseFile();
      final db = openAppDatabase(file);
      _openedDb = db;
      completer.complete(db);
      return db;
    } catch (_) {
      completer.complete(null);
      _openCompleter = null;
      return null;
    }
  }

  Variable<Object> _nullableText(String? value) =>
      value == null ? const Variable<String>(null) : Variable<String>(value);

  Future<void> hydrateFromDisk(Iterable<String> userIds) async {
    final ids = userIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (ids.isEmpty) return;

    final db = await _db();
    if (db == null) return;

    try {
      final placeholders = List<String>.filled(ids.length, '?').join(', ');
      final rows = await db.customSelect(
        'SELECT * FROM cached_public_profiles WHERE user_id IN ($placeholders)',
        variables: <Variable<Object>>[
          for (final id in ids) Variable<String>(id),
        ],
      ).get();

      var changed = false;
      for (final r in rows) {
        final d = r.data;
        final uid = d['user_id']?.toString() ?? '';
        if (uid.isEmpty) continue;
        final existing = _memory[uid];
        if (existing != null && existing.hasCompleteTierInfo) continue;

        final rawLastSeen = d['last_seen_at']?.toString();
        final rawUpdated = (d['updated_at'] as num?)?.toInt();
        final rawRim = d['has_plus_rim'] as num?;
        final diskHasPlusRim = rawRim == null ? null : rawRim.toInt() == 1;
        final diskPlanId = d['plus_plan_id']?.toString().trim();
        final normalizedPlanId =
            (diskPlanId != null && diskPlanId.isNotEmpty) ? diskPlanId : null;
        final diskUpdatedAt = (rawUpdated != null && rawUpdated > 0)
            ? DateTime.fromMillisecondsSinceEpoch(rawUpdated, isUtc: true)
            : null;
        final diskLastSeen =
            rawLastSeen != null ? DateTime.tryParse(rawLastSeen)?.toUtc() : null;
        final diskAvatar =
            MediaUrlNormalizer.normalize(d['avatar_url']?.toString());
        final diskUsername = d['username']?.toString();
        final diskFullName = d['full_name']?.toString();
        final diskIsOfficial = ((d['is_official'] as num?)?.toInt() ?? 0) == 1;

        final nextHasPlusRim = existing?._hasPlusRim ?? diskHasPlusRim;
        final nextPlanId = (nextHasPlusRim == false)
            ? null
            : ((existing?.plusPlanId?.trim().isNotEmpty == true)
                ? existing!.plusPlanId
                : normalizedPlanId);
        final next = PublicProfile(
          userId: uid,
          username: existing?.username ?? diskUsername,
          fullName: (existing?.fullName?.trim().isNotEmpty == true)
              ? existing!.fullName
              : diskFullName,
          avatarUrl: existing?.avatarUrl ?? diskAvatar,
          lastSeenAtUtc: existing?.lastSeenAtUtc ?? diskLastSeen,
          isOfficial: (existing?.isOfficial ?? false) || diskIsOfficial,
          hasPlusRim: nextHasPlusRim,
          plusPlanId: nextPlanId,
          updatedAtUtc: existing?.updatedAtUtc ?? diskUpdatedAt,
        );
        if (existing == null ||
            existing.username != next.username ||
            existing.fullName != next.fullName ||
            existing.avatarUrl != next.avatarUrl ||
            existing.lastSeenAtUtc != next.lastSeenAtUtc ||
            existing.isOfficial != next.isOfficial ||
            existing._hasPlusRim != next._hasPlusRim ||
            existing.plusPlanId != next.plusPlanId) {
          changed = true;
        }
        _memory[uid] = next;
      }
      if (changed) notifyListeners();
    } catch (_) {}
  }

  Future<void> putAll(
    Iterable<PublicProfile> profiles, {
    bool persistToDisk = true,
  }) async {
    final incomingList = profiles.toList(growable: false);
    if (incomingList.isEmpty) return;

    var changed = false;
    final toPersist = <PublicProfile>[];
    final nowUtc = DateTime.now().toUtc();

    for (final raw in incomingList) {
      if (raw.userId.trim().isEmpty) continue;
      final existing = _memory[raw.userId];
      final normalizedAvatar = MediaUrlNormalizer.normalize(raw.avatarUrl);
      final oldAvatar = existing?.avatarUrl;
      if (oldAvatar != null &&
          oldAvatar.isNotEmpty &&
          normalizedAvatar != null &&
          normalizedAvatar != oldAvatar) {
        _onEvictImageUrl(oldAvatar);
      }

      final rawPlan = raw.plusPlanId?.trim();
      final hasIncomingTier =
          raw._hasPlusRim != null || (rawPlan != null && rawPlan.isNotEmpty);

      final bool? nextHasPlusRim;
      final String? nextPlusPlanId;
      final DateTime? nextUpdatedAtUtc;
      if (hasIncomingTier) {
        if (raw._hasPlusRim == false) {
          nextHasPlusRim = false;
          nextPlusPlanId = null;
        } else if (rawPlan != null && rawPlan.isNotEmpty) {
          final tier = resolveAvatarBorderTier(isPlus: true, planId: rawPlan);
          nextHasPlusRim = tierHasCustomBorder(tier);
          nextPlusPlanId = canonicalPlanIdForTier(tier);
        } else {
          nextHasPlusRim = true;
          nextPlusPlanId = existing?.plusPlanId;
        }
        nextUpdatedAtUtc = raw.updatedAtUtc ?? nowUtc;
      } else {
        // Never stamp updatedAtUtc on partial seeds lacking tier metadata so
        // TTL-gated profile hydrations are not suppressed.
        nextHasPlusRim = existing?._hasPlusRim;
        nextPlusPlanId = existing?.plusPlanId;
        nextUpdatedAtUtc = existing?.updatedAtUtc;
      }

      final next = PublicProfile(
        userId: raw.userId,
        username: raw.username ?? existing?.username,
        fullName: (raw.fullName?.trim().isNotEmpty == true)
            ? raw.fullName!.trim()
            : existing?.fullName,
        avatarUrl: normalizedAvatar ?? existing?.avatarUrl,
        lastSeenAtUtc: raw.lastSeenAtUtc ?? existing?.lastSeenAtUtc,
        isOfficial: raw.isOfficial ||
            (existing?.isOfficial ?? false) ||
            UsernamePolicy.isOfficialUsername(raw.username ?? existing?.username),
        hasPlusRim: nextHasPlusRim,
        plusPlanId: nextPlusPlanId,
        updatedAtUtc: nextUpdatedAtUtc,
      );

      if (existing == null ||
          existing.username != next.username ||
          existing.fullName != next.fullName ||
          existing.avatarUrl != next.avatarUrl ||
          existing.lastSeenAtUtc != next.lastSeenAtUtc ||
          existing.isOfficial != next.isOfficial ||
          existing._hasPlusRim != next._hasPlusRim ||
          existing.plusPlanId != next.plusPlanId) {
        changed = true;
      }
      _memory[raw.userId] = next;
      toPersist.add(next);
      if (next.avatarUrl != null && next.avatarUrl!.isNotEmpty) {
        unawaited(AvatarDiskCache.instance.ensureCached(next.userId, next.avatarUrl));
      }
    }

    if (changed) {
      notifyListeners();
    }

    if (!persistToDisk || toPersist.isEmpty) return;
    final db = await _db();
    if (db == null) return;
    try {
      await db.transaction(() async {
        for (final p in toPersist) {
          await db.customInsert(
            '''
            INSERT INTO cached_public_profiles (
              user_id, username, full_name, avatar_url, last_seen_at, is_official, has_plus_rim, plus_plan_id, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(user_id) DO UPDATE SET
              username = COALESCE(excluded.username, cached_public_profiles.username),
              full_name = COALESCE(excluded.full_name, cached_public_profiles.full_name),
              avatar_url = COALESCE(excluded.avatar_url, cached_public_profiles.avatar_url),
              last_seen_at = COALESCE(excluded.last_seen_at, cached_public_profiles.last_seen_at),
              is_official = CASE
                WHEN excluded.is_official = 1 THEN 1
                ELSE cached_public_profiles.is_official
              END,
              has_plus_rim = COALESCE(excluded.has_plus_rim, cached_public_profiles.has_plus_rim),
              plus_plan_id = CASE
                WHEN excluded.has_plus_rim = 0 THEN NULL
                ELSE COALESCE(excluded.plus_plan_id, cached_public_profiles.plus_plan_id)
              END,
              updated_at = CASE
                WHEN excluded.updated_at > 0 THEN excluded.updated_at
                ELSE cached_public_profiles.updated_at
              END
            ''',
            variables: <Variable<Object>>[
              Variable<String>(p.userId),
              _nullableText(p.username),
              _nullableText(p.fullName),
              _nullableText(p.avatarUrl),
              _nullableText(p.lastSeenAtUtc?.toUtc().toIso8601String()),
              Variable<int>(p.isOfficial ? 1 : 0),
              p._hasPlusRim == null
                  ? const Variable<int>(null)
                  : Variable<int>(p._hasPlusRim ? 1 : 0),
              _nullableText(p.plusPlanId),
              Variable<int>(
                p.updatedAtUtc == null
                    ? 0
                    : p.updatedAtUtc!.toUtc().millisecondsSinceEpoch,
              ),
            ],
          );
        }
      });
    } catch (_) {}
  }

  /// Mengambil profil terbaru dari server untuk [userIds], memperbarui cache
  /// memori + disk, dan memicu pembaruan UI secara reaktif.
  Future<Map<String, PublicProfile>> fetchProfiles(
    Iterable<String> userIds, {
    bool forceRefresh = false,
  }) async {
    final requested = userIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet();
    if (requested.isEmpty) return const <String, PublicProfile>{};

    await hydrateFromDisk(requested);

    final nowUtc = DateTime.now().toUtc();
    final validUuids = requested.where(isValidUuid).toList(growable: false);
    final toFetch = forceRefresh
        ? validUuids
        : validUuids.where((id) {
            final existing = _memory[id];
            return existing == null || existing.isTierStale(nowUtc);
          }).toList(growable: false);

    if (toFetch.isNotEmpty) {
      if (forceRefresh) {
        for (final id in toFetch) {
          _lastRimFetchAtUtc.remove(id);
        }
      }
      try {
        final fetched = await _remoteFetcher(toFetch);
        await putAll(fetched);
      } catch (error, stackTrace) {
        if (!_isOfflineOrTimeoutError(error)) {
          unawaited(
            HiqeoMonitoring.captureException(
              error,
              stackTrace,
              context: 'profile_cache.fetch_profiles',
              extras: <String, Object?>{'count': toFetch.length},
            ),
          );
        }
      }
    }

    return <String, PublicProfile>{
      for (final id in requested)
        if (_memory[id] != null) id: _memory[id]!,
    };
  }

  static bool _isOfflineOrTimeoutError(Object error) {
    if (error is TimeoutException || error is SocketException) return true;
    final lower = error.toString().toLowerCase();
    return lower.contains('socketexception') ||
        lower.contains('failed host lookup') ||
        lower.contains('network is unreachable') ||
        lower.contains('connection closed');
  }

  static Future<List<PublicProfile>> _defaultRemoteFetcher(
    List<String> userIds,
  ) async {
    final client = SupabaseServices.clientOrNull;
    if (client == null || client.auth.currentUser == null || userIds.isEmpty) {
      return const <PublicProfile>[];
    }
    try {
      final raw = await client.rpc(
        'get_public_profiles',
        params: <String, dynamic>{'p_user_ids': userIds},
      );
      if (raw is List) {
        return raw.whereType<Map>().map((row) {
          final r = Map<String, dynamic>.from(row);
          final rawLastSeen = r['last_seen_at']?.toString();
          final tierInfo = resolveAvatarTierFromRemoteRow(r);
          return PublicProfile(
            userId: r['id']?.toString() ?? '',
            username: r['username']?.toString(),
            fullName: r['full_name']?.toString(),
            avatarUrl: MediaUrlNormalizer.normalize(r['avatar_url']?.toString()),
            lastSeenAtUtc: rawLastSeen != null
                ? DateTime.tryParse(rawLastSeen)?.toUtc()
                : null,
            isOfficial: r['is_official'] == true,
            hasPlusRim: tierInfo.hasPlusRim,
            plusPlanId: tierInfo.canonicalPlanId,
            updatedAtUtc: DateTime.now().toUtc(),
          );
        }).where((p) => p.userId.isNotEmpty).toList(growable: false);
      }
    } catch (_) {
      // Fallback bila RPC belum dimigrasi: hanya membaca profil yang diizinkan RLS.
      final rows = await client
          .from('profiles')
          .select(
            'id, username, full_name, avatar_url, last_seen_at, '
            'is_official, is_plus, plus_plan_id, plus_expires_at',
          )
          .inFilter('id', userIds);
      return rows.map((r) {
        final rawLastSeen = r['last_seen_at']?.toString();
        final tierInfo = resolveAvatarTierFromRemoteRow(r);
        return PublicProfile(
          userId: r['id']?.toString() ?? '',
          username: r['username']?.toString(),
          fullName: r['full_name']?.toString(),
          avatarUrl: MediaUrlNormalizer.normalize(r['avatar_url']?.toString()),
          lastSeenAtUtc: rawLastSeen != null
              ? DateTime.tryParse(rawLastSeen)?.toUtc()
              : null,
          isOfficial: r['is_official'] == true,
          hasPlusRim: tierInfo.hasPlusRim,
          plusPlanId: tierInfo.canonicalPlanId,
          updatedAtUtc: DateTime.now().toUtc(),
        );
      }).where((p) => p.userId.isNotEmpty).toList(growable: false);
    }
    return const <PublicProfile>[];
  }

  void clearMemory() {
    _memory.clear();
    _lastRimFetchAtUtc.clear();
    _pendingEnsureIds.clear();
    _ensureScheduled = false;
    notifyListeners();
  }
}
