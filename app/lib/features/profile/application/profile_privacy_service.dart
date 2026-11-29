import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../infrastructure/supabase/supabase_services.dart';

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
/// ke Supabase beserta cache lokal `SharedPreferences`.
class ProfilePrivacyService {
  ProfilePrivacyService._();

  static final ProfilePrivacyService instance = ProfilePrivacyService._();

  static const String _cachePrefix = 'hiqeo_stats_visibility_v1_';

  String _cacheKey(String? userId) =>
      '$_cachePrefix${(userId == null || userId.isEmpty) ? 'guest' : userId}';

  Future<ProfileStatsVisibility> loadCached({String? userId}) async {
    try {
      final uid = userId ?? SupabaseServices.clientOrNull?.auth.currentUser?.id;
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
    final client = SupabaseServices.clientOrNull;
    final user = client?.auth.currentUser;
    if (client == null || user == null) {
      return loadCached(userId: user?.id);
    }
    try {
      final row = await client
          .from('profiles')
          .select('stats_visibility')
          .eq('id', user.id)
          .maybeSingle();
      if (row != null && row['stats_visibility'] != null) {
        final parsed = ProfileStatsVisibility.fromDbValue(
          row['stats_visibility']?.toString(),
        );
        await _writeCache(user.id, parsed);
        return parsed;
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('ProfilePrivacyService.syncFromServer failed: $e');
      }
    }
    return loadCached(userId: user.id);
  }

  Future<void> saveVisibility(ProfileStatsVisibility next) async {
    final client = SupabaseServices.clientOrNull;
    final user = client?.auth.currentUser;
    if (client == null || user == null) {
      throw StateError('Masuk akun terlebih dahulu untuk mengubah privasi.');
    }
    await client
        .from('profiles')
        .update(<String, dynamic>{'stats_visibility': next.dbValue})
        .eq('id', user.id);
    await _writeCache(user.id, next);
  }
}
