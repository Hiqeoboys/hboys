import '../../features/auth/domain/auth_service.dart';
import '../../features/auth/domain/profile_repository.dart';
import '../../features/auth/domain/username_policy.dart';
import 'hiqeo_api_client.dart';

class HiqeoIdentityRepository implements ProfileRepository, KeyDirectory {
  HiqeoIdentityRepository(this._api);

  final HiqeoApiClient _api;

  @override
  Future<UserProfile?> currentProfile() async {
    if (!_api.hasSession) return null;
    try {
      final res = await _api.getJson(
        '/v1/profiles/me',
        cacheKey: 'profile_me',
      );
      final raw = res['profile'];
      if (raw is! Map) return null;
      final map = Map<String, dynamic>.from(raw);
      await _api.updateCachedUserJson(map);
      return profileFromMap(map);
    } on HiqeoApiException catch (e) {
      throw AccountException(e.code, e.message);
    }
  }

  @override
  Future<UsernameAvailabilityResult> checkUsernameAvailability(
    String username,
  ) async {
    final validation = UsernamePolicy.validate(
      username,
      userEmail: _api.currentUser?.email,
    );
    if (!validation.isValid) {
      return UsernameAvailabilityResult(
        available: false,
        reason: validation.isReserved ? 'blocked' : 'invalid_format',
      );
    }
    try {
      final res = await _api.getJson(
        '/v1/profiles/username-availability',
        query: <String, String>{'username': validation.normalized},
        auth: _api.hasSession,
      );
      return UsernameAvailabilityResult(
        available: res['available'] == true,
        reason: res['reason']?.toString(),
      );
    } on HiqeoApiException catch (e) {
      throw AccountException(e.code, e.message);
    }
  }

  @override
  Future<UserProfile> registerProfile({
    required String username,
    required String publicKeyBase64,
  }) async {
    try {
      final res = await _api.postJson(
        '/v1/profiles/register',
        body: <String, Object?>{
          'username': username.trim().toLowerCase(),
          'publicKeyBase64': publicKeyBase64,
        },
      );
      final raw = res['profile'] as Map;
      final map = Map<String, dynamic>.from(raw);
      await _api.updateCachedUserJson(map);
      return profileFromMap(map);
    } on HiqeoApiException catch (e) {
      throw AccountException(e.code, e.message);
    }
  }

  @override
  Future<UserProfile> setUsername(String newUsername) async {
    try {
      final res = await _api.postJson(
        '/v1/profiles/username',
        body: <String, Object?>{'username': newUsername.trim().toLowerCase()},
      );
      final raw = res['profile'] as Map;
      final map = Map<String, dynamic>.from(raw);
      await _api.updateCachedUserJson(map);
      return profileFromMap(map);
    } on HiqeoApiException catch (e) {
      throw AccountException(e.code, e.message);
    }
  }

  @override
  Future<UserProfile> updateAvatarUrl(String avatarUrl) =>
      _patchProfile(<String, Object?>{'avatar_url': avatarUrl.trim()});

  @override
  Future<UserProfile> updateFullName(String fullName) =>
      _patchProfile(<String, Object?>{'full_name': fullName.trim()});

  @override
  Future<UserProfile> updateBirthDate(DateTime birthDate) => _patchProfile(
        <String, Object?>{
          'birth_date': UserProfile.formatBirthDateIso(birthDate),
        },
      );

  Future<UserProfile> _patchProfile(Map<String, Object?> body) async {
    try {
      final res = await _api.patchJson('/v1/profiles/me', body: body);
      final raw = res['profile'] as Map;
      final map = Map<String, dynamic>.from(raw);
      await _api.updateCachedUserJson(map);
      return profileFromMap(map);
    } on HiqeoApiException catch (e) {
      throw AccountException(e.code, e.message);
    }
  }

  @override
  Future<DirectoryEntry?> findByUsername(String username) async {
    try {
      final res = await _api.postJson(
        '/v1/profiles/lookup',
        body: <String, Object?>{'username': username.trim()},
      );
      final entry = res['entry'];
      if (entry is! Map) return null;
      return DirectoryEntry(
        userId: entry['userId']?.toString() ?? '',
        username: entry['username']?.toString() ?? '',
        publicKeyBase64: entry['publicKeyBase64']?.toString() ?? '',
      );
    } catch (_) {
      return null;
    }
  }

  static UserProfile profileFromMap(Map<String, dynamic> map) {
    DateTime? parseDt(Object? raw) =>
        raw is String ? DateTime.tryParse(raw)?.toUtc() : null;

    final role = map['role']?.toString().trim();
    final rawOfficial = map['is_official'] ?? map['isOfficial'];
    final isOfficial = rawOfficial == true ||
        rawOfficial == 1 ||
        rawOfficial?.toString().toLowerCase() == 'true' ||
        (role != null && role.toLowerCase() == 'admin');

    return UserProfile(
      userId: map['id']?.toString() ?? '',
      username: map['username']?.toString(),
      publicKeyBase64: map['public_key']?.toString(),
      fullName: map['full_name']?.toString(),
      avatarUrl: map['avatar_url']?.toString(),
      email: map['email']?.toString(),
      birthDate: UserProfile.parseBirthDateIso(map['birth_date']?.toString()),
      usernameChangedAtUtc: parseDt(map['username_changed_at']),
      isPlus: map['is_plus'] == true,
      plusPlanId: map['plus_plan_id']?.toString(),
      plusStartedAtUtc: parseDt(map['plus_started_at']),
      plusExpiresAtUtc: parseDt(map['plus_expires_at']),
      isOfficial: isOfficial,
      role: (role != null && role.isNotEmpty) ? role : null,
      createdAtUtc: parseDt(map['created_at']),
      studentVerifiedAtUtc: parseDt(map['student_verified_at']),
      studentVerificationMethod: map['student_verification_method']?.toString(),
      studentInstitutionDomain: map['student_institution_domain']?.toString(),
    );
  }
}
