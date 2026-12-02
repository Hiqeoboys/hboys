import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthUser;

import '../core/config/supabase_config.dart';
import '../core/monitoring/sentry_service.dart';
import '../features/auth/domain/auth_service.dart';

/// Layanan autentikasi native untuk aplikasi Hiqeo.
///
/// Menyediakan alur masuk native Google di Android (dan iOS), keluar sesi
/// dari Google maupun Supabase secara serempak, serta stream pemantauan sesi
/// [onAuthStateChange].
class AuthService {
  AuthService({
    SupabaseClient? client,
    GoogleSignIn? googleSignIn,
    bool? isIosOverride,
    String? iosClientIdOverride,
  })  : _client = client,
        _googleSignIn = googleSignIn,
        _isIosOverride = isIosOverride,
        _iosClientIdOverride = iosClientIdOverride;

  static final AuthService instance = AuthService();

  final SupabaseClient? _client;
  GoogleSignIn? _googleSignIn;
  final bool? _isIosOverride;
  final String? _iosClientIdOverride;

  SupabaseClient get _effectiveClient => _client ?? Supabase.instance.client;

  bool get _isIos => _isIosOverride ?? (!kIsWeb && Platform.isIOS);

  String get _resolvedIosClientId =>
      (_iosClientIdOverride ?? SupabaseConfig.googleIosClientId).trim();

  void _ensureIosClientIdConfigured() {
    if (!_isIos || _googleSignIn != null) return;
    if (_resolvedIosClientId.isEmpty) {
      throw const AccountException(
        'GOOGLE_IOS_CLIENT_ID_MISSING',
        'Login Google di iOS belum aktif karena konfigurasi GOOGLE_IOS_CLIENT_ID belum tersedia di build ini. Silakan perbarui aplikasi atau hubungi dukungan Hiqeo.',
      );
    }
  }

  GoogleSignIn get _effectiveGoogleSignIn {
    final existing = _googleSignIn;
    if (existing != null) return existing;
    final iosClientId = _isIos ? _resolvedIosClientId : '';
    return _googleSignIn = GoogleSignIn(
      clientId: _isIos && iosClientId.isNotEmpty ? iosClientId : null,
      serverClientId: SupabaseConfig.googleWebClientId.isNotEmpty
          ? SupabaseConfig.googleWebClientId
          : SupabaseConfig.defaultGoogleWebClientId,
      scopes: const <String>['email', 'profile'],
    );
  }

  /// Pengguna Supabase saat ini.
  User? get currentUser {
    try {
      return _effectiveClient.auth.currentUser;
    } catch (_) {
      return null;
    }
  }

  /// Stream perubahan status autentikasi Supabase.
  Stream<AuthState> get onAuthStateChange {
    return _effectiveClient.auth.onAuthStateChange;
  }

  /// Masuk dengan akun Google secara native (Android & iOS).
  Future<AuthResponse> signInWithGoogle() async {
    try {
      _ensureIosClientIdConfigured();
      final googleSignIn = _effectiveGoogleSignIn;
      final googleUser = await googleSignIn.signIn();
      if (googleUser == null) {
        throw const AccountException(
          'AUTH_CANCELLED',
          'Login Google dibatalkan pengguna',
        );
      }

      final googleAuth = await googleUser.authentication;
      final idToken = googleAuth.idToken;
      final accessToken = googleAuth.accessToken;

      if (idToken == null || idToken.isEmpty) {
        throw const AccountException(
          'GOOGLE_ID_TOKEN_MISSING',
          'ID Token Google tidak diterima. Pastikan Web Client ID sudah benar',
        );
      }

      return await _effectiveClient.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
        accessToken: accessToken,
      );
    } on AccountException {
      rethrow;
    } on PlatformException catch (error, stackTrace) {
      final mapped = mapGooglePlatformException(error);
      if (mapped.code != 'AUTH_CANCELLED') {
        unawaited(
          HiqeoMonitoring.captureException(
            error,
            stackTrace,
            context: 'supabase_auth.google_signin',
            extras: <String, Object?>{'error_code': mapped.code},
          ),
        );
      }
      throw mapped;
    } on SocketException {
      throw const AccountException(
        'NETWORK_ERROR',
        'Tidak ada koneksi internet. Periksa jaringan Anda lalu coba lagi',
      );
    } on AuthException catch (error, stackTrace) {
      unawaited(
        HiqeoMonitoring.captureException(
          error,
          stackTrace,
          context: 'supabase_auth.google_signin',
          extras: <String, Object?>{'code': error.code},
        ),
      );
      final msg = error.message.toLowerCase();
      if (msg.contains('nonce')) {
        throw const AccountException(
          'NONCE_CHECK_FAILED',
          'Supabase menolak token karena verifikasi nonce. Aktifkan opsi "Skip nonce checks" pada konfigurasi Google Provider di Dashboard Supabase.',
        );
      }
      if (msg.contains('access_denied') || msg.contains('not a test user')) {
        throw const AccountException(
          'GOOGLE_TEST_USER_REQUIRED',
          'Akun Google ini belum terdaftar sebagai Test User di Google Cloud Console (status aplikasi masih Testing). Tambahkan email Anda di OAuth Consent Screen > Test Users.',
        );
      }
      throw AccountException(
        'AUTH_FAILED',
        'Login Supabase gagal: ${error.message}',
      );
    } catch (error, stackTrace) {
      final text = error.toString().toLowerCase();
      if (!text.contains('12501') && !text.contains('apiexception: 12501')) {
        unawaited(
          HiqeoMonitoring.captureException(
            error,
            stackTrace,
            context: 'supabase_auth.google_signin',
          ),
        );
      }
      if (text.contains('10:') || text.contains('apiexception: 10')) {
        throw const AccountException(
          'GOOGLE_DEVELOPER_ERROR',
          'Konfigurasi OAuth Android belum cocok (ApiException: 10). Pastikan SHA-1 debug/release dan package id.nama.nama_app terdaftar di Google Cloud Console',
        );
      }
      if (text.contains('12500') || text.contains('apiexception: 12500')) {
        throw const AccountException(
          'GOOGLE_SIGN_IN_FAILED',
          'Layanan Google Sign-In menolak konfigurasi (ApiException: 12500). Periksa email dukungan di OAuth Consent Screen dan Web Client ID',
        );
      }
      if (text.contains('12501') || text.contains('apiexception: 12501')) {
        throw const AccountException(
          'AUTH_CANCELLED',
          'Login Google dibatalkan pengguna',
        );
      }
      if (text.contains('network_error') || text.contains('7:')) {
        throw const AccountException(
          'NETWORK_ERROR',
          'Tidak ada koneksi internet. Periksa jaringan Anda lalu coba lagi',
        );
      }
      throw AccountException(
        'AUTH_FAILED',
        'Login Google gagal: $error',
      );
    }
  }

  /// Memaksa Google Sign-In menampilkan pemilih akun dengan memutus sesi
  /// lokal terlebih dahulu, lalu memulai alur masuk baru.
  Future<AuthResponse> switchGoogleAccount() async {
    _ensureIosClientIdConfigured();
    try {
      await _effectiveGoogleSignIn.disconnect();
    } catch (_) {
      try {
        await _effectiveGoogleSignIn.signOut();
      } catch (_) {}
    }
    try {
      await _effectiveClient.auth.signOut();
    } catch (_) {}
    return signInWithGoogle();
  }

  /// Keluar dari Google dan Supabase secara bersamaan.
  Future<void> signOut() async {
    try {
      await _effectiveClient.auth.signOut();
      if (_googleSignIn != null || !_isIos || _resolvedIosClientId.isNotEmpty) {
        try {
          await _effectiveGoogleSignIn.signOut();
        } catch (_) {
          // Abaikan bila sesi GoogleSignIn lokal tidak ada
        }
      }
    } on AuthException catch (error, stackTrace) {
      unawaited(
        HiqeoMonitoring.captureException(
          error,
          stackTrace,
          context: 'supabase_auth.sign_out',
          extras: <String, Object?>{'code': error.code},
        ),
      );
      throw AccountException(
        'SIGN_OUT_FAILED',
        'Keluar gagal: ${error.message}',
      );
    }
  }

  AccountException mapGooglePlatformException(PlatformException error) {
    final code = error.code;
    final details =
        '${error.message ?? ''} ${error.details ?? ''}'.toLowerCase();
    if (code == GoogleSignIn.kSignInCanceledError ||
        details.contains('12501') ||
        details.contains('cancel')) {
      return const AccountException(
        'AUTH_CANCELLED',
        'Login Google dibatalkan pengguna',
      );
    }
    if (code == GoogleSignIn.kNetworkError || details.contains('7:')) {
      return const AccountException(
        'NETWORK_ERROR',
        'Tidak ada koneksi internet. Periksa jaringan Anda lalu coba lagi',
      );
    }
    if (details.contains('10:') || details.contains('apiexception: 10')) {
      return const AccountException(
        'GOOGLE_DEVELOPER_ERROR',
        'Konfigurasi OAuth Android belum cocok (ApiException: 10). Pastikan SHA-1 debug/release dan package id.nama.nama_app terdaftar di Google Cloud Console',
      );
    }
    if (details.contains('12500') || details.contains('apiexception: 12500')) {
      return const AccountException(
        'GOOGLE_SIGN_IN_FAILED',
        'Layanan Google Sign-In menolak konfigurasi (ApiException: 12500). Periksa email dukungan di OAuth Consent Screen dan Web Client ID',
      );
    }
    if (details.contains('test user') || details.contains('access_denied')) {
      return const AccountException(
        'GOOGLE_TEST_USER_REQUIRED',
        'Akun Google ini belum terdaftar sebagai Test User di Google Cloud Console (status aplikasi masih Testing). Tambahkan email Anda di OAuth Consent Screen > Test Users',
      );
    }
    if (details.contains('gidclientid') ||
        details.contains('no active configuration') ||
        details.contains('url schemes')) {
      return const AccountException(
        'GOOGLE_IOS_CONFIG_ERROR',
        'Konfigurasi Google Sign-In iOS belum cocok (Client ID / URL Scheme). Perbarui aplikasi atau hubungi dukungan Hiqeo.',
      );
    }
    return AccountException(
      'AUTH_FAILED',
      'Login Google gagal (${error.code}): ${error.message ?? "kesalahan sistem"}',
    );
  }
}
