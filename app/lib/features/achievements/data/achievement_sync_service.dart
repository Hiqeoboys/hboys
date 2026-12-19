import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../infrastructure/api/hiqeo_api_client.dart';
import '../../../infrastructure/api/hiqeo_backend_services.dart';
import '../../../infrastructure/auth/active_account_scope.dart';
import '../domain/achievement_models.dart';

/// Layanan sinkronisasi offline-first untuk Dual-Layer Streak & 25 Lencana
/// ke backend PostgreSQL Hiqeo (`/api/achievements/*` & `/api/users/:userId/achievements`).
class AchievementSyncService {
  AchievementSyncService({
    HiqeoApiClient? apiClient,
    Future<SharedPreferences> Function()? prefsProvider,
  })  : _apiClientOverride = apiClient,
        _prefsProvider = prefsProvider ?? SharedPreferences.getInstance;

  static final AchievementSyncService instance = AchievementSyncService();

  static const String _pinnedKey = 'hiqeo_achievements_pinned_v1';
  static const String _lastServerSyncKey = 'hiqeo_achievements_last_server_sync_v1';
  static const String _pendingSyncKey = 'hiqeo_achievements_pending_sync_v1';
  static const String _streakCacheKey = 'hiqeo_achievements_streak_cache_v1';

  final HiqeoApiClient? _apiClientOverride;
  final Future<SharedPreferences> Function() _prefsProvider;

  HiqeoApiClient get _client => _apiClientOverride ?? HiqeoBackendServices.apiClient;

  String _scoped(String base) => ActiveAccountScope.namespacedKey(base);

  Future<List<String>> loadPinnedBadgeIds() async {
    try {
      final prefs = await _prefsProvider();
      final list = prefs.getStringList(_scoped(_pinnedKey));
      if (list == null) return const <String>[];
      return list.take(3).toList(growable: false);
    } catch (_) {
      return const <String>[];
    }
  }

  Future<void> savePinnedBadgeIds(List<String> ids) async {
    try {
      final prefs = await _prefsProvider();
      await prefs.setStringList(
        _scoped(_pinnedKey),
        ids.take(3).toList(growable: false),
      );
    } catch (_) {}
  }

  Future<DateTime?> loadLastSyncedServerAtUtc() async {
    try {
      final prefs = await _prefsProvider();
      final raw = prefs.getString(_scoped(_lastServerSyncKey));
      if (raw == null || raw.isEmpty) return null;
      return DateTime.tryParse(raw)?.toUtc();
    } catch (_) {
      return null;
    }
  }

  Future<void> saveLastSyncedServerAtUtc(DateTime utc) async {
    try {
      final prefs = await _prefsProvider();
      await prefs.setString(
        _scoped(_lastServerSyncKey),
        utc.toUtc().toIso8601String(),
      );
    } catch (_) {}
  }

  Future<bool> hasPendingSync() async {
    try {
      final prefs = await _prefsProvider();
      return prefs.getBool(_scoped(_pendingSyncKey)) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> setPendingSync(bool pending) async {
    try {
      final prefs = await _prefsProvider();
      await prefs.setBool(_scoped(_pendingSyncKey), pending);
    } catch (_) {}
  }

  Future<DualLayerStreakSummary?> loadCachedStreakSummary() async {
    try {
      final prefs = await _prefsProvider();
      final raw = prefs.getString(_scoped(_streakCacheKey));
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return DualLayerStreakSummary.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }

  Future<void> saveCachedStreakSummary(DualLayerStreakSummary summary) async {
    try {
      final prefs = await _prefsProvider();
      await prefs.setString(
        _scoped(_streakCacheKey),
        jsonEncode(summary.toLocalCacheJson()),
      );
    } catch (_) {}
  }

  /// Dorong snapshot streak & lencana terbuka secara idempotent ke PostgreSQL.
  /// Aman dipanggil saat offline: menandai `pendingSync` tanpa melempar error UI.
  Future<({bool synced, DateTime? serverTimeUtc})> syncSnapshot(
    AchievementSnapshot snapshot,
  ) async {
    if (_apiClientOverride == null && !HiqeoBackendServices.isSignedIn) {
      await setPendingSync(true);
      return (synced: false, serverTimeUtc: null);
    }
    try {
      final unlockedPayload = <Map<String, Object?>>[
        for (final b in snapshot.badges)
          if (b.isUnlocked) b.toUnlockedApiJson(),
      ];
      final res = await _client.postJson(
        '/api/achievements/sync',
        body: <String, Object?>{
          'streak': snapshot.streak.toApiJson(),
          'unlocked_badges': unlockedPayload,
          'pinned_badge_ids': snapshot.pinnedBadgeIds,
        },
        retry: true,
      );
      final serverTime =
          DateTime.tryParse(res['server_time']?.toString() ?? '')?.toUtc() ??
              DateTime.now().toUtc();
      await saveLastSyncedServerAtUtc(serverTime);
      await setPendingSync(false);
      return (synced: true, serverTimeUtc: serverTime);
    } catch (err) {
      if (kDebugMode) {
        debugPrint('[AchievementSyncService] syncSnapshot deferred: $err');
      }
      await setPendingSync(true);
      return (synced: false, serverTimeUtc: null);
    }
  }

  /// Simpan maksimal 3 lencana tersemat ke profil via `PATCH /api/achievements/pins`.
  Future<bool> patchPinnedBadges(List<String> pinnedBadgeIds) async {
    final clean = pinnedBadgeIds.take(3).toList(growable: false);
    await savePinnedBadgeIds(clean);
    if (_apiClientOverride == null && !HiqeoBackendServices.isSignedIn) {
      await setPendingSync(true);
      return false;
    }
    try {
      await _client.patchJson(
        '/api/achievements/pins',
        body: <String, Object?>{'badge_ids': clean},
      );
      return true;
    } catch (err) {
      if (kDebugMode) {
        debugPrint('[AchievementSyncService] patchPinnedBadges deferred: $err');
      }
      await setPendingSync(true);
      return false;
    }
  }

  /// Muat ringkasan streak & lencana milik user lain (atau profil sendiri)
  /// dari `GET /api/users/:userId/achievements` dengan fallback cache offline.
  Future<RemoteUserAchievements?> fetchUserAchievements(String userId) async {
    final cleanId = userId.trim();
    if (cleanId.isEmpty) return null;
    if (_apiClientOverride == null && !HiqeoBackendServices.isAvailable) {
      return null;
    }
    try {
      final res = await _client.getJson(
        '/api/users/$cleanId/achievements',
        cacheKey: 'user_achievements_$cleanId',
        cacheTtl: const Duration(hours: 24),
      );
      return RemoteUserAchievements.fromJson(res);
    } catch (err) {
      if (kDebugMode) {
        debugPrint('[AchievementSyncService] fetchUserAchievements failed: $err');
      }
      return null;
    }
  }
}
