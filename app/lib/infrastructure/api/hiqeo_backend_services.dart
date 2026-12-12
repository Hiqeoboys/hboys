import 'dart:async';
import 'dart:typed_data';

import '../../core/config/hiqeo_api_config.dart';
import '../../features/auth/application/account_controller.dart';
import '../../features/auth/domain/auth_service.dart';
import '../../features/auth/domain/profile_repository.dart';
import '../../features/plus/plus_dependencies.dart';
import '../cache/offline_account_cache.dart';
import '../crypto/crypto_interfaces.dart';
import '../crypto/cryptography_identity_service.dart';
import '../crypto/flutter_secure_value_store.dart';
import 'hiqeo_api_client.dart';
import 'hiqeo_auth_service.dart';
import 'hiqeo_identity_repository.dart';
import 'hiqeo_ws_client.dart';

/// Titik rakit backend AWS mandiri Hiqeo.
class HiqeoBackendServices {
  HiqeoBackendServices._();

  static String? initializationError;
  static HiqeoApiClient? _apiClient;
  static HiqeoAuthService? _authService;
  static HiqeoWsClient? _wsClient;
  static AccountController? _sharedAccountController;
  static SqliteOfflineAccountCache? _sharedCache;

  static HiqeoApiClient get apiClient => _apiClient ??= HiqeoApiClient();
  static HiqeoAuthService get authService =>
      _authService ??= HiqeoAuthService(apiClient);
  static HiqeoWsClient get wsClient => _wsClient ??= HiqeoWsClient(apiClient);

  static bool get isAvailable =>
      HiqeoApiConfig.isConfigured && initializationError == null;

  static bool get isSignedIn =>
      isAvailable && apiClient.currentUser != null && apiClient.hasSession;

  static String? get currentUserIdOrNull => apiClient.currentUser?.id;

  static bool get hasLocalSession =>
      apiClient.hasSession || _sharedAccountController?.profile != null;

  static Future<void> initialize() async {
    await HiqeoApiConfig.loadEnv();
    if (!HiqeoApiConfig.isConfigured) return;
    try {
      await apiClient.initializeFromStorage();
    } catch (error) {
      initializationError = 'Inisialisasi API Hiqeo gagal: ${error.runtimeType}';
    }
  }

  static Future<void> warmUpLocalAccountCache() async {
    if (!isAvailable) return;
    final controller = _sharedAccountController ??= createAccountController();
    await controller.hydrateLocalCacheOnly();
  }

  static void startBackgroundAccountSync() {
    sharedAccountController?.initialize();
    if (isSignedIn) {
      unawaited(wsClient.connect());
    }
  }

  static Future<bool> handleDeepLink(Uri uri) async {
    if (!isAvailable) return false;
    final handled = await authService.handleOAuthCallbackUri(uri);
    if (handled) {
      unawaited(wsClient.connect());
    }
    return handled;
  }

  static AccountController? get sharedAccountController {
    if (!isAvailable) return null;
    final existing = _sharedAccountController;
    if (existing != null) return existing;
    final created = createAccountController();
    created.initialize();
    _sharedAccountController = created;
    return created;
  }

  static OfflineAccountCache get sharedCache =>
      _sharedCache ??= SqliteOfflineAccountCache();

  static AccountController createAccountController() {
    if (!isAvailable) return _disabledController();
    const store = FlutterSecureValueStore();
    final identity = CryptographyIdentityService(store: store);
    final repository = HiqeoIdentityRepository(apiClient);
    return AccountController(
      authService: authService,
      profileRepository: repository,
      keyDirectory: repository,
      identity: identity,
      cache: sharedCache,
      plusController: PlusDependencies.controller,
    );
  }

  static AccountController _disabledController() {
    return AccountController(
      authService: _DisabledAuthService(),
      profileRepository: _DisabledProfileRepository(),
      keyDirectory: _DisabledKeyDirectory(),
      identity: _DisabledIdentity(),
    );
  }
}

class _DisabledAuthService implements AuthService {
  @override
  bool get isConfigured => false;

  @override
  AuthUser? get currentUser => null;

  @override
  Stream<AuthUser?> get authStateChanges => const Stream.empty();

  @override
  Future<void> signIn(AuthProviderKind provider) async {
    throw const AccountException(
      'AUTH_DISABLED',
      'Endpoint API Hiqeo belum dikonfigurasi.',
    );
  }

  @override
  Future<void> switchAccount(AuthProviderKind provider) async {
    throw const AccountException(
      'AUTH_DISABLED',
      'Endpoint API Hiqeo belum dikonfigurasi.',
    );
  }

  @override
  Future<List<LinkedIdentity>> linkedIdentities() async =>
      const <LinkedIdentity>[];

  @override
  Future<void> linkProvider(AuthProviderKind provider) async {
    throw const AccountException(
      'AUTH_DISABLED',
      'Endpoint API Hiqeo belum dikonfigurasi.',
    );
  }

  @override
  Future<void> signOut() async {}

  @override
  Future<void> deleteAccount() async {}
}

class _DisabledProfileRepository implements ProfileRepository {
  @override
  Future<UserProfile?> currentProfile() async => null;

  @override
  Future<UsernameAvailabilityResult> checkUsernameAvailability(
    String username,
  ) async =>
      const UsernameAvailabilityResult(
        available: false,
        reason: 'AUTH_DISABLED',
      );

  @override
  Future<UserProfile> registerProfile({
    required String username,
    required String publicKeyBase64,
  }) async {
    throw const AccountException(
      'AUTH_DISABLED',
      'Endpoint API Hiqeo belum dikonfigurasi.',
    );
  }

  @override
  Future<UserProfile> setUsername(String newUsername) async {
    throw const AccountException(
      'AUTH_DISABLED',
      'Endpoint API Hiqeo belum dikonfigurasi.',
    );
  }

  @override
  Future<UserProfile> updateAvatarUrl(String avatarUrl) async {
    throw const AccountException(
      'AUTH_DISABLED',
      'Endpoint API Hiqeo belum dikonfigurasi.',
    );
  }

  @override
  Future<UserProfile> updateFullName(String fullName) async {
    throw const AccountException(
      'AUTH_DISABLED',
      'Endpoint API Hiqeo belum dikonfigurasi.',
    );
  }

  @override
  Future<UserProfile> updateBirthDate(DateTime birthDate) async {
    throw const AccountException(
      'AUTH_DISABLED',
      'Endpoint API Hiqeo belum dikonfigurasi.',
    );
  }
}

class _DisabledKeyDirectory implements KeyDirectory {
  @override
  Future<DirectoryEntry?> findByUsername(String username) async => null;
}

class _DisabledIdentity implements IdentityService {
  @override
  Future<Uint8List> publicKey() async => Uint8List(0);
}
