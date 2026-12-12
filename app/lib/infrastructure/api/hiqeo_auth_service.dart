import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config/hiqeo_api_config.dart';
import '../../core/monitoring/sentry_service.dart';
import '../../features/auth/domain/auth_service.dart' as domain;
import 'hiqeo_api_client.dart';

class HiqeoAuthService implements domain.AuthService {
  HiqeoAuthService(
    this._api, {
    GoogleSignIn? googleSignIn,
    bool? isIosOverride,
    String? iosClientIdOverride,
  })  : _googleSignIn = googleSignIn,
        _isIosOverride = isIosOverride,
        _iosClientIdOverride = iosClientIdOverride;

  final HiqeoApiClient _api;
  GoogleSignIn? _googleSignIn;
  final bool? _isIosOverride;
  final String? _iosClientIdOverride;

  bool get _isIos => _isIosOverride ?? (!kIsWeb && Platform.isIOS);

  String get _resolvedIosClientId =>
      (_iosClientIdOverride ?? HiqeoApiConfig.googleIosClientId).trim();

  GoogleSignIn get _effectiveGoogleSignIn {
    final existing = _googleSignIn;
    if (existing != null) return existing;
    if (_isIos && _resolvedIosClientId.isEmpty) {
      throw const domain.AccountException(
        'GOOGLE_IOS_CLIENT_ID_MISSING',
        'Login Google di iOS belum aktif karena GOOGLE_IOS_CLIENT_ID belum tersedia.',
      );
    }
    return _googleSignIn = GoogleSignIn(
      clientId: _isIos && _resolvedIosClientId.isNotEmpty ? _resolvedIosClientId : null,
      serverClientId: HiqeoApiConfig.googleWebClientId.isNotEmpty
          ? HiqeoApiConfig.googleWebClientId
          : HiqeoApiConfig.defaultGoogleWebClientId,
      scopes: const <String>['email', 'profile'],
    );
  }

  @override
  bool get isConfigured => _api.isConfigured;

  @override
  domain.AuthUser? get currentUser => _api.currentUser;

  @override
  Stream<domain.AuthUser?> get authStateChanges => _api.authStateChanges;

  @override
  Future<void> signIn(domain.AuthProviderKind provider) async {
    if (provider == domain.AuthProviderKind.google) {
      await _signInWithGoogle();
      return;
    }
    final url = Uri.parse('${_api.baseUrl}/v1/auth/oauth/start').replace(
      queryParameters: <String, String>{
        'provider': 'apple',
        'redirect_to': HiqeoApiConfig.oauthRedirect,
      },
    );
    final ok = await launchUrl(url, mode: LaunchMode.externalApplication);
    if (!ok) {
      throw const domain.AccountException(
        'AUTH_LAUNCH_FAILED',
        'Browser login Apple tidak dapat dibuka.',
      );
    }
  }

  Future<void> _signInWithGoogle() async {
    try {
      final googleUser = await _effectiveGoogleSignIn.signIn();
      if (googleUser == null) {
        throw const domain.AccountException(
          'AUTH_CANCELLED',
          'Login Google dibatalkan pengguna',
        );
      }
      final auth = await googleUser.authentication;
      final idToken = auth.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw const domain.AccountException(
          'GOOGLE_ID_TOKEN_MISSING',
          'ID Token Google tidak diterima.',
        );
      }
      final res = await _api.postJson(
        '/v1/auth/google',
        body: <String, Object?>{'idToken': idToken},
        auth: false,
      );
      await _persistAuthResponse(res, domain.AuthProviderKind.google);
    } on PlatformException catch (error, stackTrace) {
      unawaited(
        HiqeoMonitoring.captureException(
          error,
          stackTrace,
          context: 'hiqeo_auth.google_platform',
        ),
      );
      if (error.code == 'sign_in_canceled') {
        throw const domain.AccountException('AUTH_CANCELLED', 'Login dibatalkan.');
      }
      throw domain.AccountException(
        'GOOGLE_SIGN_IN_FAILED',
        'Login Google gagal: ${error.message ?? error.code}',
      );
    }
  }

  Future<bool> handleOAuthCallbackUri(Uri uri) async {
    if (!HiqeoApiConfig.isOAuthCallback(uri)) return false;
    final code = uri.queryParameters['code']?.trim() ?? '';
    if (code.isEmpty) return false;
    final res = await _api.postJson(
      '/v1/auth/oauth/exchange',
      body: <String, Object?>{'code': code},
      auth: false,
    );
    await _persistAuthResponse(res, null);
    return true;
  }

  Future<void> _persistAuthResponse(
    Map<String, dynamic> res,
    domain.AuthProviderKind? provider,
  ) async {
    final accessToken = res['accessToken']?.toString() ?? '';
    final refreshToken = res['refreshToken']?.toString() ?? '';
    final userRaw = res['user'];
    final userJson = userRaw is Map<String, dynamic>
        ? Map<String, dynamic>.from(userRaw)
        : <String, dynamic>{};
    if (provider != null) {
      userJson['provider'] = provider.name;
    }
    if (accessToken.isEmpty || refreshToken.isEmpty) {
      throw const domain.AccountException(
        'AUTH_RESPONSE_INVALID',
        'Respon token server tidak valid.',
      );
    }
    await _api.saveSession(
      accessToken: accessToken,
      refreshToken: refreshToken,
      userJson: userJson,
    );
  }

  @override
  Future<void> switchAccount(domain.AuthProviderKind provider) async {
    if (provider == domain.AuthProviderKind.google) {
      try {
        await _effectiveGoogleSignIn.signOut();
      } catch (_) {}
      await _signInWithGoogle();
      return;
    }
    await signOut();
    await signIn(provider);
  }

  @override
  Future<List<domain.LinkedIdentity>> linkedIdentities() async {
    if (!_api.hasSession) return const <domain.LinkedIdentity>[];
    try {
      final res = await _api.getJson(
        '/v1/auth/identities',
        cacheKey: 'auth_identities',
      );
      final list = res['identities'];
      if (list is! List) return const <domain.LinkedIdentity>[];
      return list
          .whereType<Map>()
          .map((m) {
            final p = m['provider']?.toString().toLowerCase();
            final kind = p == 'apple'
                ? domain.AuthProviderKind.apple
                : (p == 'google' ? domain.AuthProviderKind.google : null);
            if (kind == null) return null;
            return domain.LinkedIdentity(
              provider: kind,
              email: m['email']?.toString(),
              identityId: m['id']?.toString(),
            );
          })
          .whereType<domain.LinkedIdentity>()
          .toList(growable: false);
    } catch (_) {
      return const <domain.LinkedIdentity>[];
    }
  }

  @override
  Future<void> linkProvider(domain.AuthProviderKind provider) async {
    if (!_api.hasSession) {
      throw const domain.AuthFailure(
        domain.AuthFailureCode.server,
        'Masuk ke akun terlebih dahulu sebelum menautkan akun.',
      );
    }
    if (provider == domain.AuthProviderKind.google) {
      final googleUser = await _effectiveGoogleSignIn.signIn();
      if (googleUser == null) {
        throw const domain.AuthFailure(
          domain.AuthFailureCode.cancelled,
          'Penautan dibatalkan.',
        );
      }
      final auth = await googleUser.authentication;
      final idToken = auth.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw const domain.AuthFailure(
          domain.AuthFailureCode.server,
          'ID Token Google kosong.',
        );
      }
      try {
        await _api.postJson(
          '/v1/auth/link',
          body: <String, Object?>{'provider': 'google', 'idToken': idToken},
        );
      } on HiqeoApiException catch (e) {
        if (e.statusCode == 409) {
          throw domain.AuthFailure(
            domain.AuthFailureCode.identityAlreadyLinked,
            e.message,
          );
        }
        throw domain.AuthFailure(domain.AuthFailureCode.server, e.message);
      }
      return;
    }

    throw const domain.AuthFailure(
      domain.AuthFailureCode.notConfigured,
      'Penautan Apple pada Android dilakukan via halaman web.',
    );
  }

  @override
  Future<void> signOut() async {
    final rt = _api.refreshToken;
    try {
      await _api.postJson(
        '/v1/auth/logout',
        body: <String, Object?>{'refreshToken': rt},
        auth: false,
      );
    } catch (_) {}
    try {
      await _effectiveGoogleSignIn.signOut();
    } catch (_) {}
    await _api.clearSession();
  }

  @override
  Future<void> deleteAccount() async {
    await _api.deleteJson('/v1/auth/account');
    try {
      await _effectiveGoogleSignIn.signOut();
    } catch (_) {}
    await _api.clearSession();
  }
}
