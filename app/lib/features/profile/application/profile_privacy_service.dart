import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../infrastructure/api/hiqeo_backend_services.dart';

/// Visibilitas statistik dan riwayat aktivitas pada profil publik pendaki.
enum ProfileStatsVisibility {
  everyone(
    'everyone',
    'Semua orang',
    'Siapa saja di Hiqeo dapat melihat statistik dan riwayat aktivitasmu.',
  ),
  friends(
    'friends',
    'Teman',
    'Hanya pengguna di daftar temanmu yang dapat melihat statistik dan riwayat.',
  ),
  none(
    'none',
    'Tidak ada',
    'Statistik dan riwayat aktivitas hanya terlihat olehmu.',
  );

  const ProfileStatsVisibility(this.dbValue, this.label, this.description);

  final String dbValue;
  final String label;
  final String description;

  static ProfileStatsVisibility fromDbValue(String? raw) {
    final normalized = raw?.trim().toLowerCase() ?? '';
    for (final v in values) {
      if (v.dbValue == normalized) return v;
    }
    return ProfileStatsVisibility.everyone;
  }
}

/// Layanan pembaca & penyimpan privasi statistik (`profiles.stats_visibility`)
/// ke Fastify API beserta cache lokal `SharedPreferences`.
class ProfilePrivacyService {
  ProfilePrivacyService._();

  static final ProfilePrivacyService instance = ProfilePrivacyService._();

  static const String _cachePrefix = 'hiqeo_stats_visibility_v1_';

  String _cacheKey(String? userId) =>
      '$_cachePrefix${(userId == null || userId.isEmpty) ? 'guest' : userId}';

  Future<ProfileStatsVisibility> loadCached({String? userId}) async {
    try {
      final uid = userId ?? HiqeoBackendServices.currentUserIdOrNull;
      final prefs = await SharedPreferences.getInstance();
      return ProfileStatsVisibility.fromDbValue(prefs.getString(_cacheKey(uid)));
    } catch (_) {
      return ProfileStatsVisibility.everyone;
    }
  }

  Future<void> _writeCache(String? userId, ProfileStatsVisibility value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cacheKey(userId), value.dbValue);
    } catch (_) {}
  }

  Future<ProfileStatsVisibility> syncFromServer() async {
    final uid = HiqeoBackendServices.currentUserIdOrNull;
    if (!HiqeoBackendServices.isSignedIn || uid == null) {
      return loadCached(userId: uid);
    }
    try {
      final res = await HiqeoBackendServices.apiClient.getJson('/v1/profiles/me');
      final row = res['profile'];
      if (row is Map && row['stats_visibility'] != null) {
        final parsed = ProfileStatsVisibility.fromDbValue(
          row['stats_visibility']?.toString(),
        );
        await _writeCache(uid, parsed);
        return parsed;
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('ProfilePrivacyService.syncFromServer failed: $e');
      }
    }
    return loadCached(userId: uid);
  }

  Future<void> saveVisibility(ProfileStatsVisibility next) async {
    final uid = HiqeoBackendServices.currentUserIdOrNull;
    if (!HiqeoBackendServices.isSignedIn || uid == null) {
      throw StateError('Masuk akun terlebih dahulu untuk mengubah privasi.');
    }
    await HiqeoBackendServices.apiClient.patchJson(
      '/v1/profiles/me',
      body: <String, Object?>{'stats_visibility': next.dbValue},
    );
    await _writeCache(uid, next);
  }
}
