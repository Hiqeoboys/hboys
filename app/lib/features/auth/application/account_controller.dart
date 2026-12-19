import 'dart:async';
import 'dart:convert';
import 'dart:io' show File;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../core/monitoring/sentry_service.dart';
import '../../../core/utils/clock.dart';
import '../../../core/utils/connectivity_utils.dart';
import '../../../infrastructure/auth/active_account_scope.dart';
import '../../../infrastructure/cache/hiqeo_media_cache_service.dart';
import '../../../infrastructure/cache/offline_account_cache.dart';
import '../../../infrastructure/cache/public_profile_cache_service.dart';
import '../../../infrastructure/crypto/crypto_interfaces.dart';
import '../../../infrastructure/database/repositories/drift_tracking_repository.dart';
import '../../../infrastructure/notifications/device_notification_group_store.dart';
import '../../../infrastructure/notifications/push_notification_service.dart';
import '../../../infrastructure/storage/media_url_normalizer.dart';
import '../../../infrastructure/storage/r2_media_service.dart';
import '../../../infrastructure/storage/r2_uploader.dart';
import '../../../infrastructure/api/app_presence_service.dart';
import '../../../infrastructure/api/hiqeo_backend_services.dart';
import '../../home/beranda_page.dart';
import '../../map/application/offline_map_access_guard.dart';
import '../../notifications/data/user_notifications_service.dart';
import '../../plus/application/plus_controller.dart';
import '../../plus/infrastructure/hiqeo_cloud_backup_service.dart';
import '../../preparation/application/packing_list_store.dart';
import '../../profile/application/body_metrics_store.dart';
import '../../safety/application/emergency_contact_sync_service.dart';
import '../../social/data/chat_mute_service.dart';
import '../../social/data/community_service.dart';
import '../../social/data/friends_service.dart';
import '../../social/data/social_unread_store.dart';
import '../../tracking/application/active_hike_session_store.dart';
import '../../tracking/application/hike_sync_outbox_worker.dart';
import '../../tracking/application/tracking_controller.dart';
import '../domain/auth_service.dart';
import '../domain/profile_repository.dart';
import '../domain/username_policy.dart';

class AccountController extends ChangeNotifier {
  AccountController({
    required AuthService authService,
    required ProfileRepository profileRepository,
    required KeyDirectory keyDirectory,
    required IdentityService identity,
    OfflineAccountCache? cache,
    PlusController? plusController,
    Stream<bool>? connectivityStream,
    Clock clock = const SystemClock(),
  })  : _auth = authService,
        _profiles = profileRepository,
        _identity = identity,
        _cache = cache,
        _plusController = plusController,
        _injectedConnectivityStream = connectivityStream,
        _clock = clock;

  static const int maxAccountNameLength = 40;
  static final Map<String, bool> _localAvatarExistsCache = <String, bool>{};

  /// Menghindari `File.existsSync()` berulang di dalam widget `build()` saat scroll.
  static File? cachedLocalAvatarFile(String? path) {
    if (kIsWeb || path == null) return null;
    final trimmed = path.trim();
    if (trimmed.isEmpty) return null;
    final exists =
        _localAvatarExistsCache[trimmed] ?? File(trimmed).existsSync();
    _localAvatarExistsCache[trimmed] = exists;
    return exists ? File(trimmed) : null;
  }

  static void evictLocalAvatarFileCache([String? path]) {
    if (path == null) {
      _localAvatarExistsCache.clear();
    } else {
      _localAvatarExistsCache.remove(path.trim());
    }
  }

  final AuthService _auth;
  final ProfileRepository _profiles;
  final IdentityService _identity;
  final OfflineAccountCache? _cache;
  final PlusController? _plusController;
  final Stream<bool>? _injectedConnectivityStream;
  final Clock _clock;

  StreamSubscription<AuthUser?>? _authSubscription;
  StreamSubscription<bool>? _connectivitySubscription;

  bool _initialized = false;
  bool _disposed = false;
  int _generation = 0;
  bool _isOnline = true;
  bool _syncingOnReconnect = false;
  String? _cloudBackupSyncedUserId;
  String? _inFlightHandleUserKey;
  Future<void>? _handleUserFuture;
  String? _lastHandledUserId;
  DateTime? _lastHandledAtUtc;

  AuthUser? _user;
  UserProfile? _profile;
  bool _loading = false;
  bool _busy = false;
  bool _profileResolved = false;
  bool _verifiedProfileIncompleteOnline = false;
  List<LinkedIdentity> _linkedIdentities = const <LinkedIdentity>[];
  AuthProviderKind? _linkingProvider;
  String? _linkingError;
  String? _linkingNotice;
  String? _error;
  String? _notice;

  bool get isConfigured => _auth.isConfigured;
  bool get isLoading => _loading;
  bool get isBusy => _busy;
  bool get isOnline => _isOnline;
  bool get isProfileResolved => _profileResolved;
  AuthUser? get user => _user;
  UserProfile? get profile => _profile;
  String? get localAvatarPath => _profile?.localAvatarPath;
  List<LinkedIdentity> get linkedIdentities => _linkedIdentities;
  AuthProviderKind? get linkingProvider => _linkingProvider;
  String? get linkingError => _linkingError;
  String? get linkingNotice => _linkingNotice;

  bool isProviderLinked(AuthProviderKind provider) {
    if (_linkedIdentities.any((item) => item.provider == provider)) {
      return true;
    }
    return _user?.provider == provider;
  }

  /// True jika user sudah login dan profil terverifikasi online belum lengkap
  /// (username atau nama tampilan belum diisi). Tidak pernah memicu ulang alur
  /// onboarding ketika perangkat sedang offline atau data cache sudah lengkap.
  bool get needsProfileOnboarding {
    if (_user == null || _loading || !_profileResolved || !_isOnline) {
      return false;
    }
    final p = _profile;
    if (p?.isProfileComplete == true) return false;
    if (!_verifiedProfileIncompleteOnline) return false;
    final hasUsername = p?.username?.trim().isNotEmpty == true;
    final hasFullName = p?.fullName?.trim().isNotEmpty == true;
    return !hasUsername || !hasFullName;
  }

  bool get needsUsername {
    if (_user == null || _loading || !_isOnline) return false;
    final p = _profile;
    if (p == null) return _verifiedProfileIncompleteOnline;
    if (p.isProfileComplete) return false;
    return _verifiedProfileIncompleteOnline &&
        (p.username == null || p.username!.isEmpty);
  }

  bool get hasNonCompliantUsername {
    final current = _profile?.username;
    if (current == null || current.isEmpty) return false;
    return !UsernamePolicy.validate(current, userEmail: _user?.email).isValid;
  }

  int get usernameCooldownDaysRemaining => UsernamePolicy.cooldownDaysRemaining(
        usernameChangedAtUtc: _profile?.usernameChangedAtUtc,
        nowUtc: _clock.nowUtc(),
        currentUsername: _profile?.username,
      );

  String? get error => _error;
  String? get notice => _notice;

  /// Hidrasi dari cache SQLite lokal SAJA tanpa panggilan jaringan.
  /// Dipakai saat startup offline-first agar Beranda langsung terisi pada frame pertama.
  Future<void> hydrateLocalCacheOnly() async {
    final current = _auth.currentUser;
    if (current == null || _disposed) return;
    ActiveAccountScope.setActiveUserId(current.id);
    _user ??= current;
    await _hydrateFromLocalCache(current, _generation);
  }

  void initialize() {
    if (_initialized) return;
    _initialized = true;
    _startConnectivityListener();
    _authSubscription = _auth.authStateChanges.listen(
      (user) => unawaited(_handleUser(user)),
      onError: (Object error, StackTrace stackTrace) {
        _error = _friendly(error);
        _notify();
      },
    );
    final current = _auth.currentUser;
    ActiveAccountScope.setActiveUserId(current?.id);
    if (current != null) unawaited(_handleUser(current));
  }

  Future<void> _resetLocalAccountState({
    required String? nextUserId,
    String? previousUserId,
  }) async {
    ActiveAccountScope.setActiveUserId(nextUserId);
    await _plusController?.clearAccountPlus();
    await OfflineMapAccessGuard.instance.resetForAccountChange(
      nextUserId: nextUserId,
      previousUserId: previousUserId,
    );
    BerandaPage.clearAccountCaches();
    SocialUnreadStore.instance.clearForAccountChange(userId: previousUserId);
    CommunityService.instance.clearForAccountChange(userId: previousUserId);
    if (HiqeoBackendServices.isAvailable) {
      unawaited(HiqeoBackendServices.wsClient.disconnect());
    }
    TrackingController.instance.resetForAccountChange();
    unawaited(DeviceNotificationGroupStore.instance.clearAll());
    await Future.wait<void>(<Future<void>>[
      PackingListStore.instance.resetForAccountChange(),
      GroupHikePlanStore.instance.resetForAccountChange(),
      BodyMetricsStore.instance.resetForAccountChange(),
    ]);
    DriftTrackingRepository.notifyExternalChange();
  }

  void _startConnectivityListener() {
    final injected = _injectedConnectivityStream;
    if (injected != null) {
      _connectivitySubscription = injected.listen(_handleConnectivityChanged);
      return;
    }
    try {
      // Pada unit test murni Dart tanpa ServicesBinding, lewati plugin
      // connectivity_plus agar tidak melempar galat binding saat listen/cancel.
      ServicesBinding.instance;
      final connectivity = Connectivity();
      unawaited(() async {
        try {
          final current = await connectivity.checkConnectivity();
          if (!_disposed) {
            _isOnline = hasInternetTransport(current);
          }
        } catch (_) {}
      }());
      _connectivitySubscription = connectivity.onConnectivityChanged
          .map(hasInternetTransport)
          .listen(_handleConnectivityChanged, onError: (_) {});
    } catch (_) {
      // Abaikan bila plugin connectivity atau binding Flutter belum aktif.
    }
  }

  void _handleConnectivityChanged(bool online) {
    final wasOffline = !_isOnline;
    _isOnline = online;
    if (online && wasOffline) {
      HiqeoMediaCacheService.instance.clearFailureCooldowns();
      if (_user != null && !_syncingOnReconnect) {
        unawaited(_syncAfterReconnect());
      }
    }
  }

  void clearError() {
    if (_error == null) return;
    _error = null;
    _notify();
  }

  void clearNotice() {
    if (_notice == null) return;
    _notice = null;
    _notify();
  }

  Future<void> _syncAfterReconnect() async {
    if (_disposed || _user == null || _syncingOnReconnect) return;
    _syncingOnReconnect = true;
    _error = null;
    final gen = _generation;
    try {
      await _fetchProfileFromServer(_user!, gen);
      if (HiqeoBackendServices.isAvailable) {
        unawaited(HikeSyncOutboxWorker.instance.syncBidirectional());
      }
    } finally {
      _syncingOnReconnect = false;
      _notify();
    }
  }

  Future<void> signIn(AuthProviderKind provider) async {
    if (!isConfigured || _busy) return;
    _busy = true;
    _error = null;
    _notice = null;
    _notify();
    try {
      await _auth.signIn(provider);
      if (_auth.currentUser == null) {
        _notice =
            'Selesaikan login di browser. Aplikasi akan terbuka kembali otomatis.';
      }
    } catch (error, stackTrace) {
      if (error is AccountException && error.code == 'AUTH_CANCELLED') {
        // Pengguna membatalkan alur login; jangan tampilkan pesan kesalahan.
      } else {
        unawaited(
          HiqeoMonitoring.captureException(
            error,
            stackTrace,
            context: 'auth.sign_in',
          ),
        );
        _error = _friendly(error);
      }
    } finally {
      _busy = false;
      _notify();
    }
  }

  /// Memaksa pemilih akun penyedia identitas muncul agar pengguna bisa beralih
  /// ke akun lain.
  Future<void> switchAccount(AuthProviderKind provider) async {
    if (!isConfigured || _busy) return;
    _busy = true;
    _error = null;
    _notice = null;
    _notify();
    final prevUserId = _user?.id;
    try {
      if (_isOnline && HiqeoBackendServices.isAvailable && prevUserId != null) {
        try {
          await HikeSyncOutboxWorker.instance
              .flushPending()
              .timeout(const Duration(seconds: 6));
        } catch (_) {}
      }
      await _auth.switchAccount(provider);
      final afterUser = _auth.currentUser;
      if (afterUser?.id != prevUserId) {
        if (HiqeoBackendServices.isAvailable) {
          AppPresenceService.instance.stop();
          unawaited(ChatMuteService.instance.setActiveUser(afterUser?.id));
          UserNotificationsService.instance.clear();
          FriendsService.instance.clear();
        }
        _cloudBackupSyncedUserId = null;
        await _resetLocalAccountState(
          nextUserId: afterUser?.id,
          previousUserId: prevUserId,
        );
      }
    } catch (error, stackTrace) {
      if (error is AccountException && error.code == 'AUTH_CANCELLED') {
        // Pengguna membatalkan pemilihan akun; tidak menampilkan galat.
      } else {
        unawaited(
          HiqeoMonitoring.captureException(
            error,
            stackTrace,
            context: 'auth.switch_account',
          ),
        );
        _error = _friendly(error);
      }
    } finally {
      _busy = false;
      _notify();
    }
  }

  /// Mengganti username lewat RPC server `set_username`. Mengembalikan `null`
  /// bila berhasil, atau pesan galat bahasa Indonesia bila ditolak.
  Future<String?> changeUsername(String input) async {
    if (_user == null) {
      return 'Masuk ke akun terlebih dahulu.';
    }
    final validation = UsernamePolicy.validate(
      input,
      userEmail: _user?.email,
    );
    if (!validation.isValid) {
      return validation.errorMessage ?? 'Format username tidak sesuai.';
    }
    final remaining = usernameCooldownDaysRemaining;
    if (remaining > 0) {
      return 'Username baru bisa diganti lagi dalam $remaining hari';
    }
    if (_busy) return 'Sedang memproses permintaan lain.';

    final userId = _user!.id;
    _busy = true;
    _error = null;
    _notice = null;
    _notify();
    try {
      // Jika profil belum pernah punya kunci publik, daftarkan sekalian.
      if (_profile == null ||
          _profile!.publicKeyBase64 == null ||
          _profile!.publicKeyBase64!.isEmpty) {
        final publicKey = await _identity.publicKey();
        final registered = await _profiles.registerProfile(
          username: validation.normalized,
          publicKeyBase64: base64Encode(publicKey),
        );
        if (_user?.id != userId) return null;
        _profile = _mergeWithLocalProfile(registered, authUser: _user);
        await _persistProfileAndPlus(_profile!);
        _notice = 'Username @${registered.username} berhasil disimpan.';
        return null;
      }

      final updated = await _profiles.setUsername(validation.normalized);
      if (_user?.id != userId) return null;
      _profile = _mergeWithLocalProfile(updated, authUser: _user);
      await _persistProfileAndPlus(_profile!);
      _notice = 'Username berhasil diganti menjadi @${updated.username}.';
      return null;
    } catch (error, stackTrace) {
      debugPrint('[HiqeoAuth] changeUsername failed: $error\n$stackTrace');
      unawaited(
        HiqeoMonitoring.captureException(
          error,
          stackTrace,
          context: 'account.change_username',
        ),
      );
      final String msg;
      if (error is AccountException) {
        final mapped = UsernamePolicy.mapServerError(error.code);
        msg = mapped.code != 'server_error' ? mapped.message : error.message;
      } else {
        msg = _friendly(error);
      }
      _error = msg;
      return msg;
    } finally {
      _busy = false;
      _notify();
    }
  }

  /// Mengecek ketersediaan username untuk formulir onboarding / ganti username.
  Future<UsernameAvailabilityResult> checkUsernameAvailability(
    String rawInput,
  ) async {
    final validation = UsernamePolicy.validate(
      rawInput,
      userEmail: _user?.email,
    );
    if (!validation.isValid) {
      return UsernameAvailabilityResult(
        available: false,
        reason: validation.isReserved ? 'blocked' : 'invalid_format',
      );
    }
    try {
      return await _profiles.checkUsernameAvailability(validation.normalized);
    } catch (error, stackTrace) {
      debugPrint(
        '[HiqeoAuth] checkUsernameAvailability failed for "${validation.normalized}": '
        '$error\n$stackTrace',
      );
      if (_isOnline) {
        unawaited(
          HiqeoMonitoring.captureException(
            error,
            stackTrace,
            context: 'account.check_username',
          ),
        );
      }
      return const UsernameAvailabilityResult(
        available: false,
        reason: 'network_error',
      );
    }
  }

  /// Menyelesaikan onboarding profil pengguna baru (nama tampilan + username +
  /// foto profil opsional).
  Future<String?> completeOnboardingProfile({
    required String fullName,
    required String username,
    DateTime? birthDate,
    Uint8List? avatarWebpBytes,
    R2Uploader? avatarUploader,
  }) async {
    final user = _user;
    if (user == null) return 'Masuk ke akun terlebih dahulu.';
    final nameErr = UsernamePolicy.validateDisplayName(
      fullName,
      userEmail: user.email,
    );
    if (nameErr != null) return nameErr;
    final usernameVal = UsernamePolicy.validate(
      username,
      userEmail: user.email,
    );
    if (!usernameVal.isValid) {
      return usernameVal.errorMessage ?? 'Format username tidak sesuai.';
    }
    if (_busy) return 'Sedang memproses permintaan lain.';

    _busy = true;
    _error = null;
    _notice = null;
    _notify();
    try {
      final publicKey = await _identity.publicKey();
      var savedProfile = await _profiles.registerProfile(
        username: usernameVal.normalized,
        publicKeyBase64: base64Encode(publicKey),
      );
      if (_user?.id != user.id) return null;

      savedProfile = await _profiles.updateFullName(fullName.trim());
      if (_user?.id != user.id) return null;

      DateTime? normalizedBirthDate;
      if (birthDate != null) {
        normalizedBirthDate =
            DateTime(birthDate.year, birthDate.month, birthDate.day);
        try {
          savedProfile = await _profiles.updateBirthDate(normalizedBirthDate);
        } catch (_) {
          // Simpan di cache lokal meski migrasi kolom server belum diterapkan.
        }
        if (_user?.id != user.id) return null;
      }

      String? uploadedUrl = savedProfile.avatarUrl;
      String? localAvatarPath = savedProfile.localAvatarPath;
      if (avatarWebpBytes != null && avatarWebpBytes.isNotEmpty) {
        final publicUrl = avatarUploader != null
            ? await avatarUploader.upload(
                kind: R2Kind.avatar,
                bytes: avatarWebpBytes,
                contentType: 'image/webp',
              )
            : await R2MediaService.instance.uploadPreparedAvatarWebp(
                avatarWebpBytes,
                userId: user.id,
              );
        savedProfile = await _profiles.updateAvatarUrl(publicUrl);
        uploadedUrl = publicUrl;
        localAvatarPath = await _cache?.saveAvatarBytes(
          userId: user.id,
          avatarUrl: publicUrl,
          bytes: avatarWebpBytes,
        );
        if (localAvatarPath != null) {
          evictLocalAvatarFileCache(localAvatarPath);
        }
      }

      if (_user?.id != user.id) return null;
      _profile = _mergeWithLocalProfile(savedProfile, authUser: user).copyWith(
        username: usernameVal.normalized,
        fullName: fullName.trim(),
        birthDate: normalizedBirthDate ?? savedProfile.birthDate,
        avatarUrl: uploadedUrl,
        localAvatarPath: localAvatarPath,
        isProfileComplete: true,
        isOfficial: savedProfile.isOfficial ||
            (UsernamePolicy.isOfficialEmail(user.email) &&
                usernameVal.normalized == UsernamePolicy.officialUsername),
      );
      _profileResolved = true;
      _verifiedProfileIncompleteOnline = false;
      SocialUnreadStore.instance.clearForAccountChange();
      await _persistProfileAndPlus(_profile!);
      return null;
    } catch (error, stackTrace) {
      debugPrint('[HiqeoAuth] completeOnboardingProfile failed: $error\n$stackTrace');
      unawaited(
        HiqeoMonitoring.captureException(
          error,
          stackTrace,
          context: 'account.complete_onboarding',
        ),
      );
      final String msg;
      if (error is AccountException) {
        final mapped = UsernamePolicy.mapServerError(error.code);
        msg = mapped.code != 'server_error' ? mapped.message : error.message;
      } else {
        msg = _friendly(error);
      }
      _error = msg;
      return msg;
    } finally {
      _busy = false;
      _notify();
    }
  }

  /// Memperbarui daftar penyedia login (Google/Apple) yang tertaut ke akun ini.
  Future<void> refreshLinkedIdentities() async {
    if (_user == null) {
      if (_linkedIdentities.isNotEmpty) {
        _linkedIdentities = const <LinkedIdentity>[];
        _notify();
      }
      return;
    }
    try {
      final identities = await _auth.linkedIdentities();
      if (_disposed) return;
      if (!listEquals(identities, _linkedIdentities)) {
        _linkedIdentities = identities;
        _notify();
      }
    } catch (_) {}
  }

  /// Menautkan akun Google atau Apple tambahan ke akun yang sedang masuk tanpa
  /// menghapus data atau mengeluarkan sesi saat ini.
  Future<bool> linkProvider(AuthProviderKind provider) async {
    if (!isConfigured || _user == null || _linkingProvider != null) {
      return false;
    }
    _linkingProvider = provider;
    _linkingError = null;
    _linkingNotice = null;
    _notify();
    try {
      await _auth.linkProvider(provider);
      await refreshLinkedIdentities();
      if (!_disposed) {
        final label = provider == AuthProviderKind.apple ? 'Apple' : 'Google';
        _linkingNotice = isProviderLinked(provider)
            ? 'Akun $label berhasil ditautkan.'
            : 'Selesaikan penautan akun $label di browser. Aplikasi akan terbuka kembali otomatis.';
      }
      return true;
    } on AuthFailure catch (failure) {
      if (failure.code != AuthFailureCode.cancelled && !_disposed) {
        _linkingError = failure.message;
      }
      return false;
    } catch (error) {
      if (!_disposed) {
        _linkingError = _friendly(error);
      }
      return false;
    } finally {
      _linkingProvider = null;
      _notify();
    }
  }

  void clearLinkingMessages() {
    if (_linkingError == null && _linkingNotice == null) return;
    _linkingError = null;
    _linkingNotice = null;
    _notify();
  }

  /// Mengunggah foto profil WebP 1:1 (maks 512px) ke R2 (`avatars/{uid}.webp`)
  /// lalu memperbarui `profiles.avatar_url` & cache lokal.
  Future<String?> updateProfilePhoto(
    Uint8List webpBytes, {
    R2Uploader? uploader,
  }) async {
    final user = _user;
    if (user == null) return 'Masuk ke akun terlebih dahulu.';
    if (_busy) return 'Sedang memproses permintaan lain.';

    _busy = true;
    _error = null;
    _notice = null;
    _notify();
    try {
      final prevAvatarUrl = _profile?.avatarUrl;
      final publicUrl = uploader != null
          ? await uploader.upload(
              kind: R2Kind.avatar,
              bytes: webpBytes,
              contentType: 'image/webp',
            )
          : await R2MediaService.instance.uploadPreparedAvatarWebp(
              webpBytes,
              userId: user.id,
            );
      final updated = await _profiles.updateAvatarUrl(publicUrl);
      if (_user?.id != user.id) return null;
      PublicProfileCacheService.evictAvatarFromImageCache(prevAvatarUrl);
      final localPath = await _cache?.saveAvatarBytes(
        userId: user.id,
        avatarUrl: publicUrl,
        bytes: webpBytes,
      );
      if (localPath != null) evictLocalAvatarFileCache(localPath);
      _profile = _mergeWithLocalProfile(updated, authUser: user).copyWith(
        avatarUrl: publicUrl,
        localAvatarPath: localPath,
      );
      await _persistProfileAndPlus(_profile!);
      _notice = 'Foto profil berhasil diperbarui.';
      return null;
    } catch (error) {
      final msg = error is StateError ? error.message : _friendly(error);
      _error = msg;
      return msg;
    } finally {
      _busy = false;
      _notify();
    }
  }

  /// Memperbarui nama tampilan / nama akun (`profiles.full_name`) sekaligus
  /// cache lokal & state in-memory agar Beranda, Profil, dan chat langsung
  /// menampilkan nama terbaru tanpa restart.
  Future<String?> updateFullName(String input) async {
    final user = _user;
    if (user == null) return 'Masuk ke akun terlebih dahulu.';
    final trimmed = input.trim();
    final nameErr = UsernamePolicy.validateDisplayName(
      trimmed,
      userEmail: user.email,
    );
    if (nameErr != null) {
      return nameErr;
    }
    if (_busy) return 'Sedang memproses permintaan lain.';

    _busy = true;
    _error = null;
    _notice = null;
    _notify();
    try {
      final updated = await _profiles.updateFullName(trimmed);
      if (_user?.id != user.id) return null;
      _profile = _mergeWithLocalProfile(updated, authUser: user).copyWith(
        fullName: trimmed,
      );
      await _persistProfileAndPlus(_profile!);
      _notice = 'Nama akun berhasil diperbarui.';
      return null;
    } catch (error) {
      final msg = error is AccountException ? error.message : _friendly(error);
      _error = msg;
      return msg;
    } finally {
      _busy = false;
      _notify();
    }
  }

  /// Memperbarui tanggal lahir pengguna (`profiles.birth_date`) sekaligus cache lokal.
  Future<String?> updateBirthDate(DateTime birthDate) async {
    final user = _user;
    if (user == null) return 'Masuk ke akun terlebih dahulu.';
    if (_busy) return 'Sedang memproses permintaan lain.';

    final normalized = DateTime(birthDate.year, birthDate.month, birthDate.day);
    _busy = true;
    _error = null;
    _notice = null;
    _notify();
    try {
      final updated = await _profiles.updateBirthDate(normalized);
      if (_user?.id != user.id) return null;
      _profile = _mergeWithLocalProfile(updated, authUser: user).copyWith(
        birthDate: normalized,
      );
      await _persistProfileAndPlus(_profile!);
      _notice = 'Tanggal lahir berhasil diperbarui.';
      return null;
    } catch (error) {
      final msg = error is AccountException ? error.message : _friendly(error);
      _error = msg;
      return msg;
    } finally {
      _busy = false;
      _notify();
    }
  }

  Future<void> signOut() async {
    if (_busy) return;
    _busy = true;
    _error = null;
    _notify();
    try {
      final prevUserId = _user?.id;
      if (_isOnline && HiqeoBackendServices.isAvailable) {
        // Dorong seluruh outbox lokal yang masih pending sebelum sesi auth dihapus.
        try {
          await HikeSyncOutboxWorker.instance
              .flushPending()
              .timeout(const Duration(seconds: 6));
        } catch (_) {}
      }
      if (HiqeoBackendServices.isAvailable) {
        AppPresenceService.instance.stop();
        unawaited(ChatMuteService.instance.clearLocal(userId: prevUserId));
        UserNotificationsService.instance.clear();
        FriendsService.instance.clear(userId: prevUserId);
        CommunityService.instance.clearForAccountChange(userId: prevUserId);
      }
      await PushNotificationService.instance.clearTokenForCurrentUser();
      await _auth.signOut();
      await EmergencyContactSyncService.instance.disposeChannel();
      _lastHandledUserId = null;
      _lastHandledAtUtc = null;
      _cloudBackupSyncedUserId = null;
      if (prevUserId != null) {
        await _cache?.clearUser(prevUserId);
      }
      await _plusController?.clearAccountPlus();
      await ActiveHikeSessionStore.instance.clear();
      _generation++;
      _user = null;
      _profile = null;
      _profileResolved = false;
      _linkedIdentities = const <LinkedIdentity>[];
      _linkingProvider = null;
      _linkingError = null;
      _linkingNotice = null;
      await _resetLocalAccountState(
        nextUserId: null,
        previousUserId: prevUserId,
      );
      HiqeoMonitoring.clearUserContext();
      _notice = 'Sudah keluar.';
    } catch (error) {
      _error = _friendly(error);
    } finally {
      _busy = false;
      _notify();
    }
  }

  /// Menghapus akun dan seluruh datanya di server via RPC `delete_my_account`,
  /// lalu mereset sesi di pengendali akun.
  Future<bool> deleteAccount() async {
    if (_busy) return false;
    _busy = true;
    _error = null;
    _notify();
    try {
      final prevUserId = _user?.id;
      if (HiqeoBackendServices.isAvailable) {
        AppPresenceService.instance.stop();
        unawaited(ChatMuteService.instance.clearLocal(userId: prevUserId));
        UserNotificationsService.instance.clear();
        FriendsService.instance.clear(userId: prevUserId);
        CommunityService.instance.clearForAccountChange(userId: prevUserId);
      }
      await PushNotificationService.instance.clearTokenForCurrentUser();
      await _auth.deleteAccount();
      await EmergencyContactSyncService.instance.disposeChannel();
      _lastHandledUserId = null;
      _lastHandledAtUtc = null;
      _cloudBackupSyncedUserId = null;
      if (prevUserId != null) {
        await _cache?.clearUser(prevUserId);
      }
      await _plusController?.clearAccountPlus();
      await ActiveHikeSessionStore.instance.clear();
      _generation++;
      _user = null;
      _profile = null;
      _profileResolved = false;
      _linkedIdentities = const <LinkedIdentity>[];
      _linkingProvider = null;
      _linkingError = null;
      _linkingNotice = null;
      await _resetLocalAccountState(
        nextUserId: null,
        previousUserId: prevUserId,
      );
      HiqeoMonitoring.clearUserContext();
      _notice = 'Akun dan seluruh data berhasil dihapus.';
      return true;
    } catch (error) {
      _error = _friendly(error);
      return false;
    } finally {
      _busy = false;
      _notify();
    }
  }

  Future<void> registerUsername(String input) async {
    if (_busy || _user == null) return;
    final normalized = normalizeUsername(input);
    if (!isValidUsername(normalized)) {
      _error =
          'Username harus 3-20 karakter: huruf kecil, angka, titik, garis bawah.';
      _notify();
      return;
    }
    final userId = _user!.id;
    _busy = true;
    _error = null;
    _notify();
    try {
      final publicKey = await _identity.publicKey();
      final profile = await _profiles.registerProfile(
        username: normalized,
        publicKeyBase64: base64Encode(publicKey),
      );
      if (_user?.id != userId) return;
      _profile = _mergeWithLocalProfile(profile, authUser: _user);
      SocialUnreadStore.instance.clearForAccountChange();
      await _persistProfileAndPlus(_profile!);
      _notice = 'Username @${profile.username} terdaftar.';
    } catch (error) {
      _error = _friendly(error);
    } finally {
      _busy = false;
      _notify();
    }
  }

  DateTime? _lastSilentRefreshAtUtc;

  /// Menyegarkan `/v1/profiles/me` di latar tanpa menampilkan status sibuk
  /// agar perubahan status akun (mis. lencana verified/admin atau tier Plus)
  /// langsung terlihat saat pengguna membuka halaman Profil.
  Future<void> refreshProfileSilently({
    Duration minInterval = const Duration(seconds: 30),
  }) async {
    final user = _user;
    if (_disposed || user == null || !_isOnline || _busy || _loading) return;
    final now = _clock.nowUtc();
    if (_lastSilentRefreshAtUtc != null &&
        now.difference(_lastSilentRefreshAtUtc!).abs() < minInterval) {
      return;
    }
    _lastSilentRefreshAtUtc = now;
    try {
      await _fetchProfileFromServer(user, _generation);
      _notify();
    } catch (_) {}
  }

  Future<void> refresh() async {
    if (_busy) return;
    _busy = true;
    _error = null;
    _notify();
    try {
      if (_user != null) {
        await _fetchProfileFromServer(_user!, _generation);
      }
    } finally {
      _busy = false;
      _notify();
    }
  }

  Future<void> _handleUser(AuthUser? user) {
    final targetKey = user?.id ?? '__null__';
    if (_inFlightHandleUserKey == targetKey && _handleUserFuture != null) {
      return _handleUserFuture!;
    }
    if (user != null &&
        _user?.id == user.id &&
        _profileResolved &&
        _profile != null &&
        _lastHandledUserId == user.id &&
        _lastHandledAtUtc != null &&
        DateTime.now().toUtc().difference(_lastHandledAtUtc!) <
            const Duration(seconds: 20)) {
      return Future<void>.value();
    }
    final future = _runHandleUser(user);
    _inFlightHandleUserKey = targetKey;
    _handleUserFuture = future;
    return future.whenComplete(() {
      if (identical(_handleUserFuture, future)) {
        _inFlightHandleUserKey = null;
        _handleUserFuture = null;
      }
    });
  }

  Future<void> _runHandleUser(AuthUser? user) async {
    final generation = ++_generation;
    final previousUserId = _user?.id;
    final switchingFromOtherUser =
        previousUserId != null && previousUserId != user?.id;
    final switchingUser = previousUserId != user?.id;
    _user = user;
    _error = null;
    _notice = null;

    if (user == null) {
      _lastHandledUserId = null;
      _lastHandledAtUtc = null;
      if (HiqeoBackendServices.isAvailable) {
        AppPresenceService.instance.stop();
        UserNotificationsService.instance.clear();
        FriendsService.instance.clear(userId: previousUserId);
        unawaited(EmergencyContactSyncService.instance.disposeChannel());
      }
      final trackingActive = TrackingController.instance.isRecording ||
          TrackingController.instance.isPaused;
      if (trackingActive) {
        // Offline mountain safety: keep active hike recording & cached profile
        // intact across transient token/session nulls.
        _loading = false;
        _notify();
        return;
      }
      _profile = null;
      _profileResolved = false;
      _verifiedProfileIncompleteOnline = false;
      _linkedIdentities = const <LinkedIdentity>[];
      _linkingProvider = null;
      _linkingError = null;
      _linkingNotice = null;
      _loading = false;
      await _resetLocalAccountState(
        nextUserId: null,
        previousUserId: previousUserId,
      );
      HiqeoMonitoring.clearUserContext();
      _notify();
      return;
    }

    _lastHandledUserId = user.id;
    _lastHandledAtUtc = DateTime.now().toUtc();

    if (switchingFromOtherUser) {
      if (HiqeoBackendServices.isAvailable) {
        AppPresenceService.instance.stop();
        unawaited(ChatMuteService.instance.setActiveUser(user.id));
        UserNotificationsService.instance.clear();
        FriendsService.instance.clear(userId: previousUserId);
        unawaited(EmergencyContactSyncService.instance.disposeChannel());
      }
      _cloudBackupSyncedUserId = null;
      _profile = null;
      _profileResolved = false;
      _verifiedProfileIncompleteOnline = false;
      _linkedIdentities = const <LinkedIdentity>[];
      _linkingProvider = null;
      _linkingError = null;
      _linkingNotice = null;
      await _resetLocalAccountState(
        nextUserId: user.id,
        previousUserId: previousUserId,
      );
    } else {
      if (switchingUser) {
        _profile = null;
        _profileResolved = false;
        _verifiedProfileIncompleteOnline = false;
        _linkedIdentities = const <LinkedIdentity>[];
        _linkingProvider = null;
        _linkingError = null;
        _linkingNotice = null;
        if (_plusController != null &&
            (_plusController.accountUserId == null ||
                _plusController.accountUserId != user.id)) {
          await _plusController.clearAccountPlus();
        }
        SocialUnreadStore.instance.clearForAccountChange();
        CommunityService.instance.clearForAccountChange();
      }
      ActiveAccountScope.setActiveUserId(user.id);
      await OfflineMapAccessGuard.instance.syncScopeOnSignIn(user.id);
    }

    // Daftarkan token FCM ke `profiles.fcm_token` setelah login berhasil.
    unawaited(PushNotificationService.instance.registerForCurrentUser());
    if (HiqeoBackendServices.isAvailable) {
      AppPresenceService.instance.start();
      unawaited(ChatMuteService.instance.setActiveUser(user.id).then((_) => ChatMuteService.instance.loadAll(forceRemote: true)));
      unawaited(UserNotificationsService.instance.loadNotifications());
      UserNotificationsService.instance.ensureRealtimeSubscribed();
    }

    // 1. Hidrasi instan dari cache lokal (offline-first, tanpa delay)
    final hydratedFromCache = await _hydrateFromLocalCache(user, generation);
    if (generation != _generation) return;
    _syncMonitoringUser(user: user, profile: _profile);

    // Hanya tampilkan indikator loading penuh bila cache lokal masih kosong.
    _loading = !hydratedFromCache;
    _notify();

    // Bila jelas offline dan tidak ada server, pertahankan seluruh cache lokal apa adanya.
    if (!_isOnline) {
      if (hydratedFromCache || _profile != null) {
        _profileResolved = true;
      }
      _loading = false;
      _notify();
      return;
    }

    // 2. Sinkronkan dari server Hiqeo di latar tanpa mengosongkan state cache bila gagal
    try {
      await _fetchProfileFromServer(user, generation);
      if (generation != _generation) return;
      _profileResolved = true;
      unawaited(refreshLinkedIdentities());
      if (HiqeoBackendServices.isAvailable) {
        unawaited(HikeSyncOutboxWorker.instance.syncBidirectional());
      }
    } catch (error, stackTrace) {
      // Jangan pernah mengosongkan profil lokal saat offline.
      if (_isOnline) {
        unawaited(
          HiqeoMonitoring.captureException(
            error,
            stackTrace,
            context: 'auth.fetch_profile',
          ),
        );
      }
      if (generation == _generation) {
        if (hydratedFromCache || _profile != null) {
          _profileResolved = true;
        } else {
          _error = _friendly(error);
        }
      }
    } finally {
      if (generation == _generation) {
        _loading = false;
        _notify();
      }
    }
  }

  Future<bool> _hydrateFromLocalCache(AuthUser user, int generation) async {
    final cache = _cache;
    if (cache == null) return false;
    try {
      final cachedProfile = await cache.readProfile(user.id);
      if (generation != _generation) return false;

      var hasAny = false;
      if (cachedProfile != null) {
        _profile = cachedProfile;
        if (cachedProfile.isProfileComplete &&
            (cachedProfile.fullName?.trim().isNotEmpty == true)) {
          _profileResolved = true;
        }
        hasAny = true;
        try {
          await _plusController?.syncAccountPlus(
            userId: cachedProfile.userId,
            isPlus: cachedProfile.isPlus,
            planId: cachedProfile.plusPlanId,
            startedAtUtc: cachedProfile.plusStartedAtUtc,
            expiresAtUtc: cachedProfile.plusExpiresAtUtc,
          );
        } catch (_) {}
      }
      if (HiqeoBackendServices.isAvailable) {
        unawaited(
          FriendsService.instance.loadCached(userIdOverride: user.id),
        );
      }
      if (hasAny) {
        _notify();
      }
      return hasAny;
    } catch (_) {
      return false;
    }
  }

  Future<UserProfile?> _fetchProfileFromServer(
    AuthUser user,
    int generation,
  ) async {
    final remoteProfile = await _profiles.currentProfile();
    if (generation != _generation) return null;
    if (remoteProfile == null) {
      // Hanya tandai butuh onboarding bila benar-benar terverifikasi online
      // dan belum ada profil lengkap tersimpan di cache lokal.
      if (_profile == null || !_profile!.isProfileComplete) {
        if (_isOnline) {
          _verifiedProfileIncompleteOnline = true;
        }
        _profile = null;
        await _plusController?.clearAccountPlus();
      } else {
        _verifiedProfileIncompleteOnline = false;
      }
      return null;
    }

    final merged = _mergeWithLocalProfile(remoteProfile, authUser: user);
    _profile = merged;
    final hasUsername = merged.username?.trim().isNotEmpty == true;
    final hasFullName = merged.fullName?.trim().isNotEmpty == true;
    _verifiedProfileIncompleteOnline =
        !merged.isProfileComplete && (!hasUsername || !hasFullName);

    if (merged.publicKeyBase64 != null && merged.publicKeyBase64!.isNotEmpty) {
      final publicKey = await _identity.publicKey();
      if (generation != _generation) return null;
      final localB64 = base64Encode(publicKey);
      final mismatch = !_sameKey(merged.publicKeyBase64!, localB64);
      if (mismatch &&
          merged.username != null &&
          merged.username!.trim().isNotEmpty) {
        try {
          final synced = await _profiles.registerProfile(
            username: merged.username!,
            publicKeyBase64: localB64,
          );
          _profile = _mergeWithLocalProfile(synced, authUser: user);
        } catch (_) {}
      }
    }

    await _persistProfileAndPlus(merged);

    // Unduh file gambar avatar ke penyimpanan lokal agar tetap tampil offline.
    final effectiveAvatarUrl = (merged.avatarUrl?.trim().isNotEmpty == true)
        ? merged.avatarUrl!.trim()
        : user.avatarUrl?.trim();
    if (effectiveAvatarUrl != null &&
        effectiveAvatarUrl.isNotEmpty &&
        _cache != null) {
      unawaited(
        _cacheAvatarFile(
          userId: user.id,
          avatarUrl: effectiveAvatarUrl,
          generation: generation,
        ),
      );
    }

    return merged;
  }

  Future<void> _cacheAvatarFile({
    required String userId,
    required String avatarUrl,
    required int generation,
  }) async {
    final path = await _cache?.cacheAvatarFile(
      userId: userId,
      avatarUrl: avatarUrl,
    );
    if (path == null ||
        path.isEmpty ||
        generation != _generation ||
        _disposed) {
      return;
    }
    final current = _profile;
    if (current == null || current.userId != userId) return;
    if (current.localAvatarPath == path) return;
    evictLocalAvatarFileCache(path);
    final updated = current.copyWith(localAvatarPath: path);
    _profile = updated;
    await _cache?.writeProfile(updated);
    _notify();
  }

  UserProfile _mergeWithLocalProfile(
    UserProfile incoming, {
    AuthUser? authUser,
  }) {
    final rawExisting = _profile;
    final existing =
        (rawExisting != null && rawExisting.userId == incoming.userId)
            ? rawExisting
            : null;
    final resolvedUsername = incoming.username?.trim().isNotEmpty == true
        ? incoming.username
        : existing?.username;
    // Prioritas ketat: data server terbaru -> cache Hiqeo lokal -> fallback Google/Apple mentah.
    final resolvedName = incoming.fullName?.trim().isNotEmpty == true
        ? incoming.fullName
        : (existing?.fullName?.trim().isNotEmpty == true
            ? existing!.fullName
            : authUser?.displayName);
    final resolvedAvatar = incoming.avatarUrl?.trim().isNotEmpty == true
        ? incoming.avatarUrl
        : (existing?.avatarUrl?.trim().isNotEmpty == true
            ? existing!.avatarUrl
            : authUser?.avatarUrl);
    final resolvedEmail = incoming.email?.trim().isNotEmpty == true
        ? incoming.email
        : (existing?.email?.trim().isNotEmpty == true
            ? existing!.email
            : authUser?.email);
    final resolvedComplete = incoming.isProfileComplete ||
        (existing?.isProfileComplete == true) ||
        (resolvedUsername?.trim().isNotEmpty == true &&
            resolvedName?.trim().isNotEmpty == true);
    final resolvedRole = incoming.role?.trim().isNotEmpty == true
        ? incoming.role
        : (existing?.role?.trim().isNotEmpty == true
            ? existing!.role
            : authUser?.role);
    final resolvedOfficial = incoming.isVerifiedBadge ||
        (authUser?.isVerifiedBadge ?? false) ||
        (resolvedRole?.trim().toLowerCase() == 'admin');
    return incoming.copyWith(
      username: resolvedUsername,
      fullName: resolvedName,
      avatarUrl: resolvedAvatar,
      localAvatarPath: incoming.localAvatarPath ?? existing?.localAvatarPath,
      email: resolvedEmail,
      birthDate: incoming.birthDate ?? existing?.birthDate,
      isProfileComplete: resolvedComplete,
      isOfficial: resolvedOfficial,
      role: resolvedRole,
      createdAtUtc: incoming.createdAtUtc ??
          existing?.createdAtUtc ??
          authUser?.createdAtUtc,
      studentVerifiedAtUtc:
          incoming.studentVerifiedAtUtc ?? existing?.studentVerifiedAtUtc,
      studentVerificationMethod:
          incoming.studentVerificationMethod ?? existing?.studentVerificationMethod,
      studentInstitutionDomain:
          incoming.studentInstitutionDomain ?? existing?.studentInstitutionDomain,
    );
  }

  void _syncMonitoringUser({AuthUser? user, UserProfile? profile}) {
    final uid = profile?.userId ?? user?.id;
    if (uid == null || uid.trim().isEmpty) return;
    final tierName = profile?.borderTier.name;
    final tier = (tierName == null || tierName == 'none') ? 'free' : tierName;
    HiqeoMonitoring.setUserContext(
      id: uid,
      username: profile?.username ?? user?.displayName,
      tier: tier,
    );
  }

  Future<void> _persistProfileAndPlus(UserProfile profile) async {
    _syncMonitoringUser(user: _user, profile: profile);
    unawaited(
      PublicProfileCacheService.instance.putAll(<PublicProfile>[
        PublicProfile(
          userId: profile.userId,
          username: profile.username,
          fullName: profile.fullName,
          avatarUrl: MediaUrlNormalizer.normalize(profile.avatarUrl),
          isOfficial: profile.isVerifiedBadge ||
              UsernamePolicy.isOfficialUsername(profile.username),
          hasPlusRim: profile.hasPlusRim,
          plusPlanId: profile.effectiveBorderPlanId,
        ),
      ]),
    );
    await _cache?.writeProfile(profile);
    await _plusController?.syncAccountPlus(
      userId: profile.userId,
      isPlus: profile.isPlus,
      planId: profile.plusPlanId,
      startedAtUtc: profile.plusStartedAtUtc,
      expiresAtUtc: profile.plusExpiresAtUtc,
    );
    if (profile.isPlus) {
      unawaited(
        _plusController?.refreshSubscriptionHistory(userId: profile.userId),
      );
    }
    if (profile.isPlus &&
        _isOnline &&
        _cloudBackupSyncedUserId != profile.userId) {
      _cloudBackupSyncedUserId = profile.userId;
      unawaited(
        HiqeoCloudBackupService.instance.syncAndRestore(
          hasPlusOverride: true,
        ),
      );
    }
  }

  bool _sameKey(String a, String b) {
    try {
      return base64Encode(base64Decode(a)) == base64Encode(base64Decode(b));
    } on FormatException {
      return false;
    }
  }

  String _friendly(Object error) {
    if (error is AccountException) return error.message;
    if (error is TimeoutException) {
      return 'Koneksi habis waktu. Periksa jaringan dan coba lagi.';
    }
    return 'Terjadi kesalahan. Periksa koneksi lalu coba lagi.';
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_authSubscription?.cancel());
    unawaited(_connectivitySubscription?.cancel());
    super.dispose();
  }
}
