import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/auth/domain/profile_repository.dart';
import '../database/app_database.dart';
import '../database/database_connection.dart';
import 'avatar_disk_cache.dart';
import 'hiqeo_media_cache_service.dart';

/// Kontrak penyimpanan cache lokal offline-first untuk profil pengguna dan avatar lokal.
abstract interface class OfflineAccountCache {
  Future<UserProfile?> readProfile(String userId);
  Future<void> writeProfile(UserProfile profile);
  Future<void> deleteProfile(String userId);

  /// Mengunduh & menyimpan foto avatar ke penyimpanan lokal perangkat agar
  /// tetap tampil tanpa jaringan. Mengembalikan path lokal jika tersedia.
  Future<String?> cacheAvatarFile({
    required String userId,
    required String avatarUrl,
  });

  /// Menyimpan byte avatar hasil pemotongan/kompresi langsung ke cache lokal.
  Future<String?> saveAvatarBytes({
    required String userId,
    required String avatarUrl,
    required Uint8List bytes,
  });

  Future<void> clearUser(String userId);
}

/// Implementasi SQLite (via [AppDatabase]) untuk cache profil dan avatar
/// secara offline-first.
class SqliteOfflineAccountCache implements OfflineAccountCache {
  SqliteOfflineAccountCache({
    AppDatabase? database,
    Future<Directory> Function()? avatarDirResolver,
    Future<Uint8List?> Function(Uri uri)? httpDownloader,
    Future<SharedPreferences> Function()? prefsLoader,
  })  : _injectedDb = database,
        _avatarDirResolver = avatarDirResolver,
        _httpDownloader = httpDownloader,
        _prefsLoader = prefsLoader;

  final AppDatabase? _injectedDb;
  final Future<Directory> Function()? _avatarDirResolver;
  final Future<Uint8List?> Function(Uri uri)? _httpDownloader;
  final Future<SharedPreferences> Function()? _prefsLoader;

  AppDatabase? _openedDb;
  Completer<AppDatabase?>? _openCompleter;

  static String _prefsProfileKey(String userId) =>
      'hiqeo_cached_profile_v1_$userId';

  static const String _legacyCleanupFlagKey =
      'hiqeo_legacy_group_mesh_prefs_purged_v1';

  static const List<String> _legacyPrefPrefixes = <String>[
    'hiqeo_active_group_hike_plan_v1',
    'hiqeo_completed_hike_invites_v1',
    'hiqeo_social_deleted_groups',
    'hiqeo_group_share_loc_v1_',
    'hiqeo_last_read_group_',
    'hiqeo_last_read_msg_group_',
    'muted_group_ids_u_',
    'hiqeo_sms_rationale_prompted_v1',
  ];

  /// Menghapus kunci `SharedPreferences` lama milik fitur grup chat & Hiqeo Mesh.
  static Future<void> purgeLegacyGroupAndMeshPrefs({
    Future<SharedPreferences> Function()? prefsLoader,
    bool force = false,
  }) async {
    try {
      final prefs = await (prefsLoader ?? SharedPreferences.getInstance)();
      if (!force && prefs.getBool(_legacyCleanupFlagKey) == true) return;
      final keysToRemove = prefs
          .getKeys()
          .where(
            (key) => _legacyPrefPrefixes.any((prefix) => key.startsWith(prefix)),
          )
          .toList(growable: false);
      for (final key in keysToRemove) {
        await prefs.remove(key);
      }
      await prefs.setBool(_legacyCleanupFlagKey, true);
    } catch (_) {}
  }

  Future<SharedPreferences?> _safePrefs() async {
    try {
      return await (_prefsLoader ?? SharedPreferences.getInstance)();
    } catch (_) {
      return null;
    }
  }

  Future<String?> _resolveValidLocalAvatarPath(
    String? storedPath,
    String userId,
    String? avatarUrl,
  ) async {
    if (kIsWeb) return null;
    final trimmed = storedPath?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      final direct = File(trimmed);
      if (direct.existsSync() && direct.lengthSync() > 0) {
        return direct.path;
      }
      // Pada iOS, UUID kontainer aplikasi dapat berubah saat update/install ulang:
      // periksa nama file relatif di `ApplicationSupportDirectory/avatar_cache`.
      try {
        final baseDir = _avatarDirResolver != null
            ? await _avatarDirResolver()
            : await getApplicationSupportDirectory();
        final fileName = trimmed.split(RegExp(r'[/\\]')).last;
        if (fileName.isNotEmpty) {
          final relocated = File(
            '${baseDir.path}${Platform.pathSeparator}avatar_cache${Platform.pathSeparator}$fileName',
          );
          if (relocated.existsSync() && relocated.lengthSync() > 0) {
            return relocated.path;
          }
        }
      } catch (_) {}
    }

    try {
      await AvatarDiskCache.instance.init();
      final diskFile =
          AvatarDiskCache.instance.cachedFileFor(userId, avatarUrl);
      if (diskFile != null &&
          diskFile.existsSync() &&
          diskFile.lengthSync() > 0) {
        return diskFile.path;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _writeProfileMirror(UserProfile profile) async {
    final prefs = await _safePrefs();
    if (prefs == null) return;
    try {
      final key = _prefsProfileKey(profile.userId);
      final existingRaw = prefs.getString(key);
      Map<String, dynamic> merged = <String, dynamic>{};
      if (existingRaw != null && existingRaw.isNotEmpty) {
        final decoded = jsonDecode(existingRaw);
        if (decoded is Map) {
          merged = Map<String, dynamic>.from(decoded);
        }
      }
      String? pickNonEmpty(String? next, dynamic prev) =>
          (next != null && next.trim().isNotEmpty)
              ? next
              : (prev is String && prev.trim().isNotEmpty ? prev : null);

      merged['userId'] = profile.userId;
      merged['username'] = pickNonEmpty(profile.username, merged['username']);
      merged['fullName'] = pickNonEmpty(profile.fullName, merged['fullName']);
      merged['avatarUrl'] = pickNonEmpty(profile.avatarUrl, merged['avatarUrl']);
      merged['localAvatarPath'] =
          pickNonEmpty(profile.localAvatarPath, merged['localAvatarPath']);
      merged['email'] = pickNonEmpty(profile.email, merged['email']);
      merged['birthDate'] =
          profile.birthDateIso ?? merged['birthDate'];
      merged['publicKeyBase64'] =
          pickNonEmpty(profile.publicKeyBase64, merged['publicKeyBase64']);
      merged['usernameChangedAtUtc'] = profile.usernameChangedAtUtc
              ?.toUtc()
              .toIso8601String() ??
          merged['usernameChangedAtUtc'];
      merged['isProfileComplete'] = profile.isProfileComplete ||
          (merged['isProfileComplete'] == true);
      merged['isPlus'] = profile.isPlus;
      merged['plusPlanId'] = profile.plusPlanId;
      merged['plusStartedAtUtc'] =
          profile.plusStartedAtUtc?.toUtc().toIso8601String() ??
              merged['plusStartedAtUtc'];
      merged['plusExpiresAtUtc'] =
          profile.plusExpiresAtUtc?.toUtc().toIso8601String();
      merged['isOfficial'] = profile.isVerifiedBadge;
      merged['role'] = pickNonEmpty(profile.role, merged['role']);
      merged['createdAtUtc'] =
          profile.createdAtUtc?.toUtc().toIso8601String() ??
              merged['createdAtUtc'];
      merged['studentVerifiedAtUtc'] =
          profile.studentVerifiedAtUtc?.toUtc().toIso8601String();
      merged['studentVerificationMethod'] = profile.studentVerificationMethod;
      merged['studentInstitutionDomain'] = profile.studentInstitutionDomain;
      await prefs.setString(key, jsonEncode(merged));
    } catch (_) {}
  }

  Future<UserProfile?> _readProfileMirror(String userId) async {
    final prefs = await _safePrefs();
    if (prefs == null) return null;
    try {
      final raw = prefs.getString(_prefsProfileKey(userId));
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final d = Map<String, dynamic>.from(decoded);
      final avatarUrl = d['avatarUrl'] as String?;
      final validLocal = await _resolveValidLocalAvatarPath(
        d['localAvatarPath'] as String?,
        userId,
        avatarUrl,
      );
      final parsedBirth =
          UserProfile.parseBirthDateIso(d['birthDate'] as String?);
      final rawChanged = d['usernameChangedAtUtc'] as String?;
      final rawPlusStarted = d['plusStartedAtUtc'] as String?;
      final rawPlusExp = d['plusExpiresAtUtc'] as String?;
      final rawCreatedAt = d['createdAtUtc'] as String?;
      final rawStudentVerifiedAt = d['studentVerifiedAtUtc'] as String?;
      final role = d['role'] as String?;
      return UserProfile(
        userId: (d['userId'] as String?) ?? userId,
        username: d['username'] as String?,
        fullName: d['fullName'] as String?,
        avatarUrl: avatarUrl,
        localAvatarPath: validLocal,
        email: d['email'] as String?,
        birthDate: parsedBirth,
        publicKeyBase64: d['publicKeyBase64'] as String?,
        usernameChangedAtUtc:
            rawChanged != null ? DateTime.tryParse(rawChanged)?.toUtc() : null,
        isProfileComplete: d['isProfileComplete'] == true,
        isPlus: d['isPlus'] == true,
        plusPlanId: d['plusPlanId'] as String?,
        plusStartedAtUtc: rawPlusStarted != null
            ? DateTime.tryParse(rawPlusStarted)?.toUtc()
            : null,
        plusExpiresAtUtc:
            rawPlusExp != null ? DateTime.tryParse(rawPlusExp)?.toUtc() : null,
        isOfficial: (d['isOfficial'] == true) ||
            (role?.trim().toLowerCase() == 'admin'),
        role: role,
        createdAtUtc: rawCreatedAt != null
            ? DateTime.tryParse(rawCreatedAt)?.toUtc()
            : null,
        studentVerifiedAtUtc: rawStudentVerifiedAt != null
            ? DateTime.tryParse(rawStudentVerifiedAt)?.toUtc()
            : null,
        studentVerificationMethod: d['studentVerificationMethod'] as String?,
        studentInstitutionDomain: d['studentInstitutionDomain'] as String?,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _deleteProfileMirror(String userId) async {
    final prefs = await _safePrefs();
    if (prefs == null) return;
    try {
      await prefs.remove(_prefsProfileKey(userId));
    } catch (_) {}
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

  @override
  Future<UserProfile?> readProfile(String userId) async {
    final db = await _db();
    if (db == null) return _readProfileMirror(userId);
    try {
      final row = await db.customSelect(
        'SELECT * FROM cached_user_profiles WHERE user_id = ? LIMIT 1',
        variables: <Variable<Object>>[Variable<String>(userId)],
      ).getSingleOrNull();
      if (row == null) return await _readProfileMirror(userId);
      final d = row.data;
      final parsedBirth =
          UserProfile.parseBirthDateIso(d['birth_date'] as String?);
      final rawChanged = d['username_changed_at'] as String?;
      final rawPlusStarted = d['plus_started_at'] as String?;
      final rawPlusExp = d['plus_expires_at'] as String?;
      final avatarUrl = d['avatar_url'] as String?;
      final validLocalAvatar = await _resolveValidLocalAvatarPath(
        d['local_avatar_path'] as String?,
        userId,
        avatarUrl,
      );
      final mirror = await _readProfileMirror(userId);
      return UserProfile(
        userId: d['user_id'] as String,
        username: d['username'] as String?,
        fullName: d['display_name'] as String?,
        avatarUrl: avatarUrl,
        localAvatarPath: validLocalAvatar,
        email: d['email'] as String?,
        birthDate: parsedBirth,
        publicKeyBase64: d['public_key'] as String?,
        usernameChangedAtUtc:
            rawChanged != null ? DateTime.tryParse(rawChanged)?.toUtc() : null,
        isProfileComplete:
            ((d['is_profile_complete'] as num?)?.toInt() ?? 0) == 1,
        isPlus: ((d['is_plus'] as num?)?.toInt() ?? 0) == 1,
        plusPlanId: d['plus_plan_id'] as String?,
        plusStartedAtUtc: rawPlusStarted != null
            ? DateTime.tryParse(rawPlusStarted)?.toUtc()
            : null,
        plusExpiresAtUtc:
            rawPlusExp != null ? DateTime.tryParse(rawPlusExp)?.toUtc() : null,
        isOfficial: (((d['is_official'] as num?)?.toInt() ?? 0) == 1) ||
            (mirror?.isVerifiedBadge ?? false),
        role: mirror?.role,
        createdAtUtc: mirror?.createdAtUtc,
        studentVerifiedAtUtc: mirror?.studentVerifiedAtUtc,
        studentVerificationMethod: mirror?.studentVerificationMethod,
        studentInstitutionDomain: mirror?.studentInstitutionDomain,
      );
    } catch (_) {
      return _readProfileMirror(userId);
    }
  }

  @override
  Future<void> writeProfile(UserProfile profile) async {
    await _writeProfileMirror(profile);
    final db = await _db();
    if (db == null) return;
    try {
      await db.customInsert(
        '''
        INSERT INTO cached_user_profiles (
          user_id, username, display_name, avatar_url, local_avatar_path,
          email, birth_date, public_key, username_changed_at, is_profile_complete,
          is_plus, plus_plan_id, plus_started_at, plus_expires_at, is_official, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(user_id) DO UPDATE SET
          username = COALESCE(excluded.username, cached_user_profiles.username),
          display_name = COALESCE(excluded.display_name, cached_user_profiles.display_name),
          avatar_url = COALESCE(excluded.avatar_url, cached_user_profiles.avatar_url),
          local_avatar_path = COALESCE(excluded.local_avatar_path, cached_user_profiles.local_avatar_path),
          email = COALESCE(excluded.email, cached_user_profiles.email),
          birth_date = COALESCE(excluded.birth_date, cached_user_profiles.birth_date),
          public_key = COALESCE(excluded.public_key, cached_user_profiles.public_key),
          username_changed_at = COALESCE(excluded.username_changed_at, cached_user_profiles.username_changed_at),
          is_profile_complete = CASE
            WHEN excluded.is_profile_complete = 1 THEN 1
            ELSE cached_user_profiles.is_profile_complete
          END,
          is_plus = excluded.is_plus,
          plus_plan_id = excluded.plus_plan_id,
          plus_started_at = COALESCE(excluded.plus_started_at, cached_user_profiles.plus_started_at),
          plus_expires_at = excluded.plus_expires_at,
          is_official = excluded.is_official,
          updated_at = excluded.updated_at
        ''',
        variables: <Variable<Object>>[
          Variable<String>(profile.userId),
          _nullableText(profile.username),
          _nullableText(profile.fullName),
          _nullableText(profile.avatarUrl),
          _nullableText(profile.localAvatarPath),
          _nullableText(profile.email),
          _nullableText(profile.birthDateIso),
          _nullableText(profile.publicKeyBase64),
          _nullableText(
              profile.usernameChangedAtUtc?.toUtc().toIso8601String()),
          Variable<int>(profile.isProfileComplete ? 1 : 0),
          Variable<int>(profile.isPlus ? 1 : 0),
          _nullableText(profile.plusPlanId),
          _nullableText(profile.plusStartedAtUtc?.toUtc().toIso8601String()),
          _nullableText(profile.plusExpiresAtUtc?.toUtc().toIso8601String()),
          Variable<int>(profile.isVerifiedBadge ? 1 : 0),
          Variable<int>(DateTime.now().toUtc().millisecondsSinceEpoch),
        ],
      );
    } catch (_) {}
  }

  @override
  Future<void> deleteProfile(String userId) async {
    await _deleteProfileMirror(userId);
    final db = await _db();
    if (db == null) return;
    try {
      await db.customUpdate(
        'DELETE FROM cached_user_profiles WHERE user_id = ?',
        variables: <Variable<Object>>[Variable<String>(userId)],
      );
    } catch (_) {}
  }

  @override
  Future<String?> cacheAvatarFile({
    required String userId,
    required String avatarUrl,
  }) async {
    final trimmed = avatarUrl.trim();
    if (trimmed.isEmpty || kIsWeb) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return null;
    }

    try {
      final baseDir = _avatarDirResolver != null
          ? await _avatarDirResolver()
          : await getApplicationSupportDirectory();
      final avatarDir = Directory(
        '${baseDir.path}${Platform.pathSeparator}avatar_cache',
      );
      if (!avatarDir.existsSync()) {
        avatarDir.createSync(recursive: true);
      }

      final safeUser = userId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final urlHash = _fnv1aHex(trimmed);
      final target = File(
        '${avatarDir.path}${Platform.pathSeparator}${safeUser}_$urlHash.img',
      );
      if (target.existsSync() && target.lengthSync() > 0) {
        return target.path;
      }

      final bytes = _httpDownloader != null
          ? await _httpDownloader(uri)
          : await _downloadBytes(uri);
      if (bytes == null || bytes.isEmpty) return null;

      await target.writeAsBytes(bytes, flush: true);

      try {
        await for (final entity in avatarDir.list(followLinks: false)) {
          if (entity is File &&
              entity.path != target.path &&
              entity.uri.pathSegments.last.startsWith('${safeUser}_')) {
            await entity.delete();
          }
        }
      } catch (_) {}

      return target.path;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String?> saveAvatarBytes({
    required String userId,
    required String avatarUrl,
    required Uint8List bytes,
  }) async {
    if (kIsWeb || bytes.isEmpty) return null;
    try {
      final baseDir = _avatarDirResolver != null
          ? await _avatarDirResolver()
          : await getApplicationSupportDirectory();
      final avatarDir = Directory(
        '${baseDir.path}${Platform.pathSeparator}avatar_cache',
      );
      if (!avatarDir.existsSync()) {
        avatarDir.createSync(recursive: true);
      }
      final safeUser = userId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final urlHash = _fnv1aHex(avatarUrl.trim());
      final target = File(
        '${avatarDir.path}${Platform.pathSeparator}${safeUser}_$urlHash.img',
      );
      await target.writeAsBytes(bytes, flush: true);
      try {
        await for (final entity in avatarDir.list(followLinks: false)) {
          if (entity is File &&
              entity.path != target.path &&
              entity.uri.pathSegments.last.startsWith('${safeUser}_')) {
            await entity.delete();
          }
        }
      } catch (_) {}
      return target.path;
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> _downloadBytes(Uri uri) =>
      HiqeoMediaCacheService.instance.downloadBytes(uri.toString());

  String _fnv1aHex(String input) {
    var hash = 0x811c9dc5;
    for (final b in utf8.encode(input)) {
      hash ^= b;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  @override
  Future<void> clearUser(String userId) async {
    await _deleteProfileMirror(userId);
    final db = await _db();
    if (db == null) return;
    try {
      await db.customUpdate(
        'DELETE FROM cached_user_profiles WHERE user_id = ?',
        variables: <Variable<Object>>[Variable<String>(userId)],
      );
    } catch (_) {}
  }

  Future<void> close() async {
    final db = _openedDb;
    _openedDb = null;
    _openCompleter = null;
    await db?.close();
  }
}

/// Implementasi cache akun dalam memori untuk pengujian unit dan widget.
class InMemoryOfflineAccountCache implements OfflineAccountCache {
  final Map<String, UserProfile> profiles = <String, UserProfile>{};
  final Map<String, String> cachedAvatarPaths = <String, String>{};

  @override
  Future<UserProfile?> readProfile(String userId) async => profiles[userId];

  @override
  Future<void> writeProfile(UserProfile profile) async {
    final existing = profiles[profile.userId];
    profiles[profile.userId] = profile.copyWith(
      username: profile.username ?? existing?.username,
      fullName: profile.fullName ?? existing?.fullName,
      avatarUrl: profile.avatarUrl ?? existing?.avatarUrl,
      localAvatarPath: profile.localAvatarPath ?? existing?.localAvatarPath,
      email: profile.email ?? existing?.email,
      birthDate: profile.birthDate ?? existing?.birthDate,
      publicKeyBase64: profile.publicKeyBase64 ?? existing?.publicKeyBase64,
      usernameChangedAtUtc:
          profile.usernameChangedAtUtc ?? existing?.usernameChangedAtUtc,
      plusStartedAtUtc: profile.plusStartedAtUtc ?? existing?.plusStartedAtUtc,
      isOfficial: profile.isVerifiedBadge || (existing?.isVerifiedBadge ?? false),
      role: profile.role ?? existing?.role,
      createdAtUtc: profile.createdAtUtc ?? existing?.createdAtUtc,
      isProfileComplete:
          profile.isProfileComplete || (existing?.isProfileComplete ?? false),
    );
  }

  @override
  Future<void> deleteProfile(String userId) async {
    profiles.remove(userId);
  }

  @override
  Future<String?> cacheAvatarFile({
    required String userId,
    required String avatarUrl,
  }) async {
    return cachedAvatarPaths[userId];
  }

  @override
  Future<String?> saveAvatarBytes({
    required String userId,
    required String avatarUrl,
    required Uint8List bytes,
  }) async {
    return cachedAvatarPaths[userId];
  }

  @override
  Future<void> clearUser(String userId) async {
    profiles.remove(userId);
  }
}
