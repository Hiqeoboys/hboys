import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthUser;

import '../../core/config/supabase_config.dart';
import '../../features/auth/application/account_controller.dart';
import '../../features/auth/domain/auth_service.dart';
import '../../features/auth/domain/profile_repository.dart';
import '../../features/plus/plus_dependencies.dart';
import '../cache/offline_account_cache.dart';
import '../crypto/crypto_interfaces.dart';
import '../crypto/cryptography_identity_service.dart';
import '../crypto/flutter_secure_value_store.dart';
import 'secure_supabase_storage.dart';
import 'supabase_auth_service.dart';
import 'supabase_identity_repository.dart';

/// Titik rakit Supabase. Tidak ada panggilan jaringan saat dibuat; panggilan
/// hanya terjadi setelah pengguna menekan tombol atau sesi aktif dipulihkan.
class SupabaseServices {
  SupabaseServices._();

  static String? initializationError;
  static AccountController? _sharedAccountController;
  static SqliteOfflineAccountCache? _sharedCache;

  static bool get isAvailable {
    if (!SupabaseConfig.isConfigured || initializationError != null) {
      return false;
    }
    try {
      Supabase.instance.client;
      return true;
    } catch (_) {
      return false;
    }
  }

  static SupabaseClient? get clientOrNull =>
      isAvailable ? Supabase.instance.client : null;

  /// Cek sesi tersimpan lokal saja (tanpa panggilan jaringan ke server).
  static bool get hasLocalSession =>
      clientOrNull?.auth.currentSession != null ||
      _sharedAccountController?.profile != null;

  static Future<void> initialize() async {
    await SupabaseConfig.loadEnv();
    if (!SupabaseConfig.isConfigured) return;
    try {
      const store = FlutterSecureValueStore();
      await Supabase.initialize(
        url: SupabaseConfig.url,
        // ignore: deprecated_member_use
        anonKey: SupabaseConfig.effectiveKey,
        httpClient: _HiqeoSupabaseHttpClient(),
        authOptions: const FlutterAuthClientOptions(
          authFlowType: AuthFlowType.pkce,
          localStorage: SecureSupabaseLocalStorage(store),
          pkceAsyncStorage: SecureGotrueAsyncStorage(store),
          detectSessionInUriPredicate: SupabaseConfig.isOAuthCallback,
        ),
      );
    } catch (error) {
      initializationError =
          'Inisialisasi Supabase gagal: ${error.runtimeType}';
    }
  }

  /// Menghidrasi profil dari cache SQLite lokal TANPA memicu panggilan jaringan.
  static Future<void> warmUpLocalAccountCache() async {
    if (!isAvailable) return;
    final controller = _sharedAccountController ??= createAccountController();
    await controller.hydrateLocalCacheOnly();
  }

  /// Menyalakan listener auth dan sinkronisasi server di latar
  /// setelah pengguna masuk ke Beranda.
  static void startBackgroundAccountSync() {
    sharedAccountController?.initialize();
  }

  /// Mengembalikan instance tunggal [AccountController] bila Supabase aktif
  /// agar Beranda, Sosial, Profil, dan HiqeoShell berbagi cache lokal SQLite
  /// yang sama tanpa duplikasi koneksi.
  ///
  /// Bila Supabase tidak aktif (mis. build tanpa kredensial atau widget test),
  /// mengembalikan `null` sehingga pemanggil dapat membuat controller terisolasi.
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
    final client = Supabase.instance.client;
    const store = FlutterSecureValueStore();
    final identity = CryptographyIdentityService(store: store);
    final repository = SupabaseIdentityRepository(client);
    return AccountController(
      authService: SupabaseAuthService(client),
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
      'Supabase belum dikonfigurasi.',
    );
  }

  @override
  Future<void> switchAccount(AuthProviderKind provider) async {
    throw const AccountException(
      'AUTH_DISABLED',
      'Supabase belum dikonfigurasi.',
    );
  }

  @override
  Future<List<LinkedIdentity>> linkedIdentities() async =>
      const <LinkedIdentity>[];

  @override
  Future<void> linkProvider(AuthProviderKind provider) async {
    throw const AccountException(
      'AUTH_DISABLED',
      'Supabase belum dikonfigurasi.',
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
      'Supabase belum dikonfigurasi.',
    );
  }

  @override
  Future<UserProfile> setUsername(String newUsername) async {
    throw const AccountException(
      'AUTH_DISABLED',
      'Supabase belum dikonfigurasi.',
    );
  }

  @override
  Future<UserProfile> updateAvatarUrl(String avatarUrl) async {
    throw const AccountException(
      'AUTH_DISABLED',
      'Supabase belum dikonfigurasi.',
    );
  }

  @override
  Future<UserProfile> updateFullName(String fullName) async {
    throw const AccountException(
      'AUTH_DISABLED',
      'Supabase belum dikonfigurasi.',
    );
  }

  @override
  Future<UserProfile> updateBirthDate(DateTime birthDate) async {
    throw const AccountException(
      'AUTH_DISABLED',
      'Supabase belum dikonfigurasi.',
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

/// HTTP client wrapper untuk Supabase SDK dengan read timeout 15 detik dan
/// proteksi refresh token (408/429 dipetakan ke 503) agar sinyal gunung buruk
/// tidak memutus sesi akun secara keliru.
class _HiqeoSupabaseHttpClient extends http.BaseClient {
  _HiqeoSupabaseHttpClient() : _inner = http.Client();

  static const Duration _requestTimeout = Duration(seconds: 15);
  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await _inner.send(request).timeout(_requestTimeout);
    final isTokenRefresh = request.url.path.contains('/auth/v1/token') &&
        request.url.queryParameters['grant_type'] == 'refresh_token';
    if (isTokenRefresh &&
        (response.statusCode == 408 || response.statusCode == 429)) {
      unawaited(response.stream.drain<void>().catchError((_) {}));
      return http.StreamedResponse(
        const Stream<List<int>>.empty(),
        503,
        request: request,
        headers: response.headers,
        reasonPhrase: 'Service Unavailable (transient refresh protection)',
      );
    }
    return response;
  }

  @override
  void close() => _inner.close();
}
