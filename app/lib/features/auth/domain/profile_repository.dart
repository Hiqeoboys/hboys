import 'package:flutter/foundation.dart';

import '../../../core/ui/prism/hiqeo_avatar_border_painters.dart';

@immutable
class UsernameAvailabilityResult {
  const UsernameAvailabilityResult({
    required this.available,
    this.reason,
  });

  final bool available;
  final String? reason;
}

class UserProfile {
  const UserProfile({
    required this.userId,
    this.username,
    this.publicKeyBase64,
    this.fullName,
    this.avatarUrl,
    this.localAvatarPath,
    this.email,
    this.birthDate,
    this.usernameChangedAtUtc,
    bool? isProfileComplete,
    this.isPlus = false,
    this.plusPlanId,
    this.plusStartedAtUtc,
    this.plusExpiresAtUtc,
    this.isOfficial = false,
    this.role,
    this.createdAtUtc,
    this.studentVerifiedAtUtc,
    this.studentVerificationMethod,
    this.studentInstitutionDomain,
  }) : _isProfileCompleteOverride = isProfileComplete;

  final String userId;
  final String? username;

  /// Kunci publik X25519 perangkat, base64. Bukan kunci rahasia.
  final String? publicKeyBase64;

  final String? fullName;
  final String? avatarUrl;

  /// Path berkas avatar lokal yang disimpan untuk tampilan offline.
  final String? localAvatarPath;

  final String? email;
  final DateTime? birthDate;

  /// Tanggal lahir terformat ISO-8601 (`YYYY-MM-DD`) atau `null`.
  String? get birthDateIso => formatBirthDateIso(birthDate);

  static String? formatBirthDateIso(DateTime? date) {
    if (date == null) return null;
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static DateTime? parseBirthDateIso(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final parsed = DateTime.tryParse(raw.trim());
    if (parsed == null) return null;
    return DateTime(parsed.year, parsed.month, parsed.day);
  }

  /// Waktu terakhir username diganti lewat RPC `set_username` (null jika belum
  /// pernah mengganti).
  final DateTime? usernameChangedAtUtc;

  final bool? _isProfileCompleteOverride;

  /// Menandakan pengguna sudah melengkapi profil (memiliki username) sehingga
  /// saat offline banner/teks "Username belum dibuat" / "Lengkapi akun" tidak
  /// muncul keliru.
  bool get isProfileComplete =>
      _isProfileCompleteOverride ??
      (username != null && username!.trim().isNotEmpty);

  /// Status Hiqeo Plus yang disinkronkan dari server & dicache lokal.
  final bool isPlus;
  final String? plusPlanId;
  final DateTime? plusStartedAtUtc;
  final DateTime? plusExpiresAtUtc;
  final bool isOfficial;
  final String? role;
  final DateTime? createdAtUtc;
  final DateTime? studentVerifiedAtUtc;
  final String? studentVerificationMethod;
  final String? studentInstitutionDomain;

  bool get isVerifiedBadge =>
      isOfficial || (role?.trim().toLowerCase() == 'admin');

  bool get isStudentVerified => studentVerifiedAtUtc != null;

  bool get isUltima =>
      resolveAvatarBorderTier(
        isPlus: isPlus,
        planId: plusPlanId,
        isLifetime: isPlus && plusExpiresAtUtc == null,
        expiresAtUtc: plusExpiresAtUtc,
      ) ==
      HiqeoAvatarBorderTier.ultima;

  HiqeoAvatarBorderTier get borderTier => resolveAvatarBorderTier(
        isPlus: isPlus,
        planId: plusPlanId,
        isLifetime: isPlus && plusExpiresAtUtc == null,
        expiresAtUtc: plusExpiresAtUtc,
      );

  String? get effectiveBorderPlanId => canonicalPlanIdForTier(borderTier);

  /// Bingkai gradien 2dp hanya untuk pengguna Hiqeo Plus Pelajar/Mahasiswa
  /// atau Tahunan (termasuk Founding/Ultima aktif), bukan Starter atau gratis.
  static bool isPlusRimEligible({
    required bool isPlus,
    String? plusPlanId,
    DateTime? plusExpiresAtUtc,
    DateTime? nowUtc,
    bool isLifetime = false,
    bool isFounder = false,
  }) =>
      tierHasCustomBorder(
        resolveAvatarBorderTier(
          isPlus: isPlus,
          planId: plusPlanId,
          isLifetime: isLifetime,
          isFounder: isFounder,
          expiresAtUtc: plusExpiresAtUtc,
          nowUtc: nowUtc,
        ),
      );

  bool get hasPlusRim => isPlusRimEligible(
        isPlus: isPlus,
        plusPlanId: plusPlanId,
        plusExpiresAtUtc: plusExpiresAtUtc,
        isLifetime: isUltima,
      );

  UserProfile copyWith({
    String? userId,
    String? username,
    String? publicKeyBase64,
    String? fullName,
    String? avatarUrl,
    String? localAvatarPath,
    String? email,
    DateTime? birthDate,
    DateTime? usernameChangedAtUtc,
    bool? isProfileComplete,
    bool? isPlus,
    String? plusPlanId,
    DateTime? plusStartedAtUtc,
    DateTime? plusExpiresAtUtc,
    bool? isOfficial,
    String? role,
    DateTime? createdAtUtc,
    DateTime? studentVerifiedAtUtc,
    String? studentVerificationMethod,
    String? studentInstitutionDomain,
    bool clearPlusExpiresAt = false,
  }) {
    return UserProfile(
      userId: userId ?? this.userId,
      username: username ?? this.username,
      publicKeyBase64: publicKeyBase64 ?? this.publicKeyBase64,
      fullName: fullName ?? this.fullName,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      localAvatarPath: localAvatarPath ?? this.localAvatarPath,
      email: email ?? this.email,
      birthDate: birthDate ?? this.birthDate,
      usernameChangedAtUtc: usernameChangedAtUtc ?? this.usernameChangedAtUtc,
      isProfileComplete: isProfileComplete ?? _isProfileCompleteOverride,
      isPlus: isPlus ?? this.isPlus,
      plusPlanId: plusPlanId ?? this.plusPlanId,
      plusStartedAtUtc: plusStartedAtUtc ?? this.plusStartedAtUtc,
      plusExpiresAtUtc:
          clearPlusExpiresAt ? null : (plusExpiresAtUtc ?? this.plusExpiresAtUtc),
      isOfficial: isOfficial ?? this.isOfficial,
      role: role ?? this.role,
      createdAtUtc: createdAtUtc ?? this.createdAtUtc,
      studentVerifiedAtUtc: studentVerifiedAtUtc ?? this.studentVerifiedAtUtc,
      studentVerificationMethod:
          studentVerificationMethod ?? this.studentVerificationMethod,
      studentInstitutionDomain:
          studentInstitutionDomain ?? this.studentInstitutionDomain,
    );
  }
}

class DirectoryEntry {
  const DirectoryEntry({
    required this.userId,
    required this.username,
    required this.publicKeyBase64,
  });

  final String userId;
  final String username;
  final String publicKeyBase64;
}

abstract interface class ProfileRepository {
  Future<UserProfile?> currentProfile();

  /// Mengecek ketersediaan username secara realtime di server (`check_username_available`).
  Future<UsernameAvailabilityResult> checkUsernameAvailability(String username);

  /// Mendaftarkan username publik dan kunci publik perangkat.
  Future<UserProfile> registerProfile({
    required String username,
    required String publicKeyBase64,
  });

  /// Mengubah username lewat RPC server `set_username` yang menegakkan format,
  /// moderasi `blocked_terms`, keunikan case-insensitive, dan jeda 7 hari.
  Future<UserProfile> setUsername(String newUsername);

  /// Memperbarui URL foto profil publik via RPC `update_my_avatar`.
  Future<UserProfile> updateAvatarUrl(String avatarUrl);

  /// Memperbarui nama tampilan / nama akun (`profiles.full_name`).
  Future<UserProfile> updateFullName(String fullName);

  /// Memperbarui tanggal lahir pengguna (`profiles.birth_date`).
  Future<UserProfile> updateBirthDate(DateTime birthDate);
}

/// Pencarian direktori kunci selalu dengan kecocokan persis, bukan pencarian
/// bebas. Server membatasi hasil ke satu profil.
abstract interface class KeyDirectory {
  Future<DirectoryEntry?> findByUsername(String username);
}
