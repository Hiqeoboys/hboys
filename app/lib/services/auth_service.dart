import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../core/config/hiqeo_api_config.dart';
import '../core/monitoring/sentry_service.dart';
import '../features/auth/domain/auth_service.dart';
import '../infrastructure/api/hiqeo_api_client.dart';
import '../infrastructure/api/hiqeo_backend_services.dart';

/// Layanan autentikasi Google native untuk Hiqeo (terhubung ke Fastify AWS).
class AuthService {
  AuthService({
    HiqeoApiClient? apiClient,
    GoogleSignIn? googleSignIn,
    bool? isIosOverride,
    String? iosClientIdOverride,
  })  : _apiClient = apiClient,
        _googleSignIn = googleSignIn,
        _isIosOverride = isIosOverride,
        _iosClientIdOverride = iosClientIdOverride;

  static final AuthService instance = AuthService();

  final HiqeoApiClient? _apiClient;
  GoogleSignIn? _googleSignIn;
  final bool? _isIosOverride;
  final String? _iosClientIdOverride;

  HiqeoApiClient get _api => _apiClient ?? HiqeoBackendServices.apiClient;
  bool get _isIos => _isIosOverride ?? (!kIsWeb && Platform.isIOS);

  String get _resolvedIosClientId =>
      (_iosClientIdOverride ?? HiqeoApiConfig.googleIosClientId).trim();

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
      serverClientId: HiqeoApiConfig.googleWebClientId.isNotEmpty
          ? HiqeoApiConfig.googleWebClientId
          : HiqeoApiConfig.defaultGoogleWebClientId,
      scopes: const <String>['email', 'profile'],
    );
  }

  AuthUser? get currentUser => _api.currentUser;
  Stream<AuthUser?> get onAuthStateChange => _api.authStateChanges;

  Future<Map<String, dynamic>> signInWithGoogle() async {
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
      if (idToken == null || idToken.isEmpty) {
        throw const AccountException(
          'GOOGLE_ID_TOKEN_MISSING',
          'ID Token Google tidak diterima. Pastikan Web Client ID sudah benar',
        );
      }

      final res = await _api.postJson(
        '/v1/auth/google',
        body: <String, Object?>{'idToken': idToken},
        auth: false,
      );
      final access = res['accessToken']?.toString() ?? '';
      final refresh = res['refreshToken']?.toString() ?? '';
      final userRaw = res['user'];
      final userJson = userRaw is Map<String, dynamic>
          ? Map<String, dynamic>.from(userRaw)
          : <String, dynamic>{};
      userJson['provider'] = 'google';
      await _api.saveSession(
        accessToken: access,
        refreshToken: refresh,
        userJson: userJson,
      );
      return res;
    } on AccountException {
      rethrow;
    } on PlatformException catch (error, stackTrace) {
      final mapped = mapGooglePlatformException(error);
      if (mapped.code != 'AUTH_CANCELLED') {
        unawaited(
          HiqeoMonitoring.captureException(
            error,
            stackTrace,
            context: 'hiqeo_auth.google_signin',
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
    } on HiqeoApiException catch (error, stackTrace) {
      unawaited(
        HiqeoMonitoring.captureException(
          error,
          stackTrace,
          context: 'hiqeo_auth.google_signin',
          extras: <String, Object?>{'code': error.code},
        ),
      );
      throw AccountException('AUTH_FAILED', 'Login gagal: ${error.message}');
    } catch (error, stackTrace) {
      unawaited(
        HiqeoMonitoring.captureException(
          error,
          stackTrace,
          context: 'hiqeo_auth.google_signin',
        ),
      );
      throw AccountException('AUTH_FAILED', 'Login Google gagal: $error');
    }
  }

  Future<Map<String, dynamic>> switchGoogleAccount() async {
    _ensureIosClientIdConfigured();
    try {
      await _effectiveGoogleSignIn.disconnect();
    } catch (_) {
      try {
        await _effectiveGoogleSignIn.signOut();
      } catch (_) {}
    }
    try {
      await _api.clearSession();
    } catch (_) {}
    return signInWithGoogle();
  }

  Future<void> signOut() async {
    try {
      await _api.postJson(
        '/v1/auth/logout',
        body: <String, Object?>{'refreshToken': _api.refreshToken},
        auth: false,
      );
    } catch (_) {}
    await _api.clearSession();
    if (_googleSignIn != null || !_isIos || _resolvedIosClientId.isNotEmpty) {
      try {
        await _effectiveGoogleSignIn.signOut();
      } catch (_) {}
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
