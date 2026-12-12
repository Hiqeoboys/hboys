import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Konfigurasi publik endpoint API Hiqeo AWS & kunci publik client.
/// Secret server (JWT secret, R2 secret, service account) dilarang masuk ke aplikasi.
class HiqeoApiConfig {
  static const String _defineApiBaseUrl =
      String.fromEnvironment('HIQEO_API_BASE_URL');
  static const String _defineGoogleWebClientId =
      String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');
  static const String _defineGoogleIosClientId =
      String.fromEnvironment('GOOGLE_IOS_CLIENT_ID');
  static const String _defineMapboxAccessToken =
      String.fromEnvironment('MAPBOX_ACCESS_TOKEN');
  static const bool _defineAppleEnabled =
      bool.fromEnvironment('ENABLE_APPLE_SIGN_IN');

  static final Map<String, String> _runtimeEnv = <String, String>{};
  static bool _envLoaded = false;

  static Future<void> loadEnv() async {
    if (_envLoaded) return;
    _envLoaded = true;
    if (apiBaseUrl.isEmpty) {
      try {
        final raw = await rootBundle.loadString('.env');
        parseEnvString(raw);
      } catch (_) {
        // Produksi memasok konfigurasi via --dart-define / --dart-define-from-file.
      }
    }
    if (kDebugMode && apiBaseUrl.isEmpty) {
      debugPrint(
        '[HiqeoApiConfig] HIQEO_API_BASE_URL kosong. Jalankan build dengan '
        '--dart-define=HIQEO_API_BASE_URL=https://api.hiqeo.com',
      );
    }
  }

  static void parseEnvString(String raw) {
    for (final line in raw.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
      final eq = trimmed.indexOf('=');
      if (eq <= 0) continue;
      final key = trimmed.substring(0, eq).trim();
      final upperKey = key.toUpperCase();
      if (upperKey.contains('SECRET') ||
          upperKey.contains('SERVICE_ROLE') ||
          upperKey.contains('PRIVATE_KEY') ||
          upperKey.contains('R2_ACCESS') ||
          upperKey.contains('WEBHOOK')) {
        continue;
      }
      var value = trimmed.substring(eq + 1).trim();
      if (value.length >= 2 &&
          ((value.startsWith('"') && value.endsWith('"')) ||
              (value.startsWith("'") && value.endsWith("'")))) {
        value = value.substring(1, value.length - 1);
      }
      if (upperKey == 'MAPBOX_ACCESS_TOKEN' && value.startsWith('sk.')) {
        continue;
      }
      if (value.isNotEmpty) {
        _runtimeEnv[key] = value;
      }
    }
  }

  @visibleForTesting
  static void resetForTest() {
    _runtimeEnv.clear();
    _envLoaded = false;
  }

  static String get apiBaseUrl {
    final raw = _defineApiBaseUrl.isNotEmpty
        ? _defineApiBaseUrl
        : (_runtimeEnv['HIQEO_API_BASE_URL'] ?? '');
    return raw.trim().replaceAll(RegExp(r'/+$'), '');
  }

  static String get wsBaseUrl {
    final base = apiBaseUrl;
    if (base.startsWith('https://')) {
      return 'wss://${base.substring(8)}';
    }
    if (base.startsWith('http://')) {
      return 'ws://${base.substring(7)}';
    }
    return base;
  }

  static const String defaultGoogleWebClientId =
      '447033994713-egutiu8viek4lravfih8innpoo8begbd.apps.googleusercontent.com';

  static String get googleWebClientId {
    if (_defineGoogleWebClientId.isNotEmpty) return _defineGoogleWebClientId;
    final fromEnv = _runtimeEnv['GOOGLE_WEB_CLIENT_ID'];
    if (fromEnv != null && fromEnv.isNotEmpty) return fromEnv;
    return defaultGoogleWebClientId;
  }

  static String get googleIosClientId => _defineGoogleIosClientId.isNotEmpty
      ? _defineGoogleIosClientId
      : (_runtimeEnv['GOOGLE_IOS_CLIENT_ID'] ?? '');

  static String get mapboxAccessToken => _defineMapboxAccessToken.isNotEmpty
      ? _defineMapboxAccessToken
      : (_runtimeEnv['MAPBOX_ACCESS_TOKEN'] ?? '');

  static bool get isAppleConfigured =>
      _defineAppleEnabled || _runtimeEnv['ENABLE_APPLE_SIGN_IN'] == 'true';

  static const String oauthRedirect = 'id.nama.namaapp://login-callback';

  static bool isOAuthCallback(Uri uri) =>
      uri.scheme == 'id.nama.namaapp' && uri.host == 'login-callback';

  static bool get isConfigured => apiBaseUrl.isNotEmpty;
}

const String kPrivacyPolicyUrl = String.fromEnvironment(
  'PRIVACY_POLICY_URL',
  defaultValue: 'https://hiqeo.app/privasi',
);
