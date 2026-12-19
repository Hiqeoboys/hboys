import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/config/hiqeo_api_config.dart';
import '../../features/auth/domain/auth_service.dart';
import '../auth/active_account_scope.dart';
import '../crypto/crypto_interfaces.dart';
import '../crypto/flutter_secure_value_store.dart';

class HiqeoApiException implements Exception {
  const HiqeoApiException({
    required this.statusCode,
    required this.code,
    required this.message,
  });

  final int statusCode;
  final String code;
  final String message;

  bool get isNetworkOrTimeout => statusCode == 0 || statusCode == 504;

  @override
  String toString() => 'HiqeoApiException($statusCode, $code): $message';
}

/// Klien HTTP terpusat ke Fastify Backend di AWS EC2:
/// - Auto-refresh JWT single-flight pada respons 401
/// - Timeout wajar (15s request / 30s R2 PUT)
/// - Retry dengan exponential backoff untuk gangguan jaringan/5xx
/// - Offline-first cache fallback berbasis SharedPreferences saat di gunung tanpa sinyal
class HiqeoApiClient {
  HiqeoApiClient({
    http.Client? httpClient,
    SecretValueStore? secureStore,
    String Function()? baseUrlProvider,
    Future<SharedPreferences> Function()? prefsProvider,
    Duration requestTimeout = const Duration(seconds: 15),
  })  : _http = httpClient ?? http.Client(),
        _store = secureStore ?? const FlutterSecureValueStore(),
        _baseUrlProvider = baseUrlProvider ?? (() => HiqeoApiConfig.apiBaseUrl),
        _prefsProvider = prefsProvider ?? SharedPreferences.getInstance,
        _requestTimeout = requestTimeout;

  static const String _accessKey = 'hiqeo_jwt_access_token_v1';
  static const String _refreshKey = 'hiqeo_jwt_refresh_token_v1';
  static const String _userKey = 'hiqeo_auth_user_json_v1';
  static const String _cachePrefix = 'hiqeo_offline_api_cache_';

  final http.Client _http;
  final SecretValueStore _store;
  final String Function() _baseUrlProvider;
  final Future<SharedPreferences> Function() _prefsProvider;
  final Duration _requestTimeout;

  final StreamController<AuthUser?> _authController =
      StreamController<AuthUser?>.broadcast();

  String? _accessToken;
  String? _refreshToken;
  AuthUser? _currentUser;
  Map<String, dynamic>? _cachedProfileJson;
  Future<bool>? _refreshInFlight;
  bool _hydrated = false;

  String get baseUrl => _baseUrlProvider().trim().replaceAll(RegExp(r'/+$'), '');
  bool get isConfigured => baseUrl.isNotEmpty;
  String? get accessToken => _accessToken;
  String? get refreshToken => _refreshToken;
  AuthUser? get currentUser => _currentUser;
  Map<String, dynamic>? get cachedProfileJson => _cachedProfileJson;
  bool get hasSession =>
      _currentUser != null &&
      ((_accessToken?.isNotEmpty ?? false) || (_refreshToken?.isNotEmpty ?? false));

  Stream<AuthUser?> get authStateChanges => _authController.stream;

  Future<void> initializeFromStorage() async {
    if (_hydrated) return;
    _hydrated = true;
    try {
      _accessToken = await _store.read(_accessKey);
      _refreshToken = await _store.read(_refreshKey);
      final rawUser = await _store.read(_userKey);
      if (rawUser != null && rawUser.isNotEmpty) {
        final decoded = jsonDecode(rawUser);
        if (decoded is Map<String, dynamic>) {
          _cachedProfileJson = decoded;
          _currentUser = _userFromJson(decoded);
          ActiveAccountScope.setActiveUserId(_currentUser?.id);
        }
      }
    } catch (err) {
      if (kDebugMode) {
        debugPrint('[HiqeoApiClient] storage hydrate skipped: $err');
      }
    }
  }

  Future<void> saveSession({
    required String accessToken,
    required String refreshToken,
    Map<String, dynamic>? userJson,
  }) async {
    _hydrated = true;
    _accessToken = accessToken;
    _refreshToken = refreshToken;
    await _store.write(_accessKey, accessToken);
    await _store.write(_refreshKey, refreshToken);
    if (userJson != null) {
      _cachedProfileJson = userJson;
      await _store.write(_userKey, jsonEncode(userJson));
      final parsed = _userFromJson(userJson);
      _currentUser = parsed;
      ActiveAccountScope.setActiveUserId(parsed?.id);
      _authController.add(parsed);
    }
  }

  Future<void> updateCachedUserJson(Map<String, dynamic> userJson) async {
    _cachedProfileJson = userJson;
    await _store.write(_userKey, jsonEncode(userJson));
    final parsed = _userFromJson(userJson);
    if (parsed != null) {
      final userChanged = parsed.id != _currentUser?.id;
      _currentUser = parsed;
      if (userChanged) {
        ActiveAccountScope.setActiveUserId(parsed.id);
        _authController.add(parsed);
      }
    }
  }

  Future<void> clearSession() async {
    final prevUserId = _currentUser?.id;
    _hydrated = true;
    _accessToken = null;
    _refreshToken = null;
    _currentUser = null;
    _cachedProfileJson = null;
    await _store.delete(_accessKey);
    await _store.delete(_refreshKey);
    await _store.delete(_userKey);
    try {
      final prefs = await _prefsProvider();
      final keysToRemove = prefs.getKeys().where((k) {
        if (!k.startsWith(_cachePrefix)) return false;
        if (k.contains('social_latest_unread') || k.contains('profile_me')) {
          return true;
        }
        if (prevUserId != null &&
            prevUserId.isNotEmpty &&
            k.contains(prevUserId)) {
          return true;
        }
        return false;
      }).toList(growable: false);
      for (final key in keysToRemove) {
        await prefs.remove(key);
      }
    } catch (_) {}
    ActiveAccountScope.setActiveUserId(null);
    _authController.add(null);
  }

  Future<Map<String, dynamic>> getJson(
    String path, {
    Map<String, String>? query,
    String? cacheKey,
    Duration? cacheTtl,
    bool auth = true,
    bool retry = true,
  }) async {
    final scopedCacheKey = cacheKey != null
        ? ActiveAccountScope.namespacedKey('$_cachePrefix$cacheKey')
        : null;

    try {
      final decoded = await _requestJson(
        'GET',
        path,
        query: query,
        auth: auth,
        retry: retry,
      );
      if (scopedCacheKey != null) {
        unawaited(_writeOfflineCache(scopedCacheKey, decoded));
      }
      return decoded;
    } on HiqeoApiException catch (err) {
      if (scopedCacheKey != null &&
          (err.isNetworkOrTimeout || err.statusCode >= 500)) {
        final fallback = await _readOfflineCache(
          scopedCacheKey,
          maxAge: cacheTtl,
        );
        if (fallback != null) {
          return fallback;
        }
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> postJson(
    String path, {
    Map<String, Object?>? body,
    bool auth = true,
    bool retry = false,
  }) =>
      _requestJson('POST', path, body: body, auth: auth, retry: retry);

  Future<Map<String, dynamic>> putJson(
    String path, {
    Map<String, Object?>? body,
    bool auth = true,
    bool retry = true,
  }) =>
      _requestJson('PUT', path, body: body, auth: auth, retry: retry);

  Future<Map<String, dynamic>> patchJson(
    String path, {
    Map<String, Object?>? body,
    bool auth = true,
  }) =>
      _requestJson('PATCH', path, body: body, auth: auth, retry: false);

  Future<Map<String, dynamic>> deleteJson(
    String path, {
    Map<String, Object?>? body,
    bool auth = true,
  }) =>
      _requestJson('DELETE', path, body: body, auth: auth, retry: false);

  Future<void> uploadBytesPut({
    required String uploadUrl,
    required Uint8List bytes,
    required Map<String, String> headers,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final res = await _http
        .put(Uri.parse(uploadUrl), headers: headers, body: bytes)
        .timeout(timeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw HiqeoApiException(
        statusCode: res.statusCode,
        code: 'R2_UPLOAD_FAILED',
        message: 'Gagal mengunggah media ke R2 (${res.statusCode}).',
      );
    }
  }

  /// Mengambil payload biner/teks mentah dengan dukungan ETag (`If-None-Match`) dan gzip.
  Future<({int statusCode, Uint8List bodyBytes, Map<String, String> headers})>
      getRawBytesWithHeaders(
    String path, {
    Map<String, String>? headers,
    bool auth = false,
    Duration timeout = const Duration(seconds: 25),
  }) async {
    if (!isConfigured) {
      throw const HiqeoApiException(
        statusCode: 0,
        code: 'API_NOT_CONFIGURED',
        message: 'Konfigurasi server Hiqeo belum lengkap.',
      );
    }
    await initializeFromStorage();
    final reqHeaders = <String, String>{
      'Accept-Encoding': 'gzip',
      if (headers != null) ...headers,
      if (auth && _accessToken != null && _accessToken!.isNotEmpty)
        'Authorization': 'Bearer $_accessToken',
    };
    final res = await _http
        .get(_buildUri(path, null), headers: reqHeaders)
        .timeout(timeout);
    var bodyBytes = res.bodyBytes;
    final encoding = res.headers['content-encoding']?.toLowerCase() ?? '';
    if (encoding.contains('gzip') &&
        bodyBytes.length >= 2 &&
        bodyBytes[0] == 0x1f &&
        bodyBytes[1] == 0x8b) {
      bodyBytes = Uint8List.fromList(gzip.decode(bodyBytes));
    }
    return (
      statusCode: res.statusCode,
      bodyBytes: bodyBytes,
      headers: res.headers,
    );
  }

  Future<Map<String, dynamic>> _requestJson(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, Object?>? body,
    required bool auth,
    required bool retry,
  }) async {
    await initializeFromStorage();
    if (!isConfigured) {
      throw const HiqeoApiException(
        statusCode: 0,
        code: 'API_NOT_CONFIGURED',
        message: 'HIQEO_API_BASE_URL belum dikonfigurasi.',
      );
    }

    final uri = _buildUri(path, query);
    final maxAttempts = retry ? 3 : 1;
    var allowRefreshRetry = auth;

    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      try {
        final sentToken = _accessToken;
        final headers = <String, String>{
          'Accept': 'application/json',
          if (body != null) 'Content-Type': 'application/json',
          if (auth && sentToken != null && sentToken.isNotEmpty)
            'Authorization': 'Bearer $sentToken',
        };

        final response = await _sendRaw(method, uri, headers, body)
            .timeout(_requestTimeout);

        if (response.statusCode == 401 && allowRefreshRetry) {
          allowRefreshRetry = false;
          final existingRefresh = _refreshInFlight;
          if (existingRefresh != null) {
            final refreshed = await existingRefresh;
            if (refreshed) {
              attempt = -1;
              continue;
            }
          } else if (_accessToken != sentToken &&
              _accessToken != null &&
              _accessToken!.isNotEmpty) {
            attempt = -1;
            continue;
          } else if (_refreshToken?.isNotEmpty ?? false) {
            final refreshed = await _refreshSessionSingleFlight();
            if (refreshed) {
              attempt = -1;
              continue;
            }
          }
          throw const HiqeoApiException(
            statusCode: 401,
            code: 'SESSION_EXPIRED',
            message: 'Sesi berakhir. Silakan masuk kembali.',
          );
        }

        if (_isRetryableStatus(response.statusCode) &&
            attempt + 1 < maxAttempts) {
          await Future<void>.delayed(_backoffDelay(attempt));
          continue;
        }

        return _decodeResponse(response);
      } on TimeoutException {
        if (attempt + 1 < maxAttempts) {
          await Future<void>.delayed(_backoffDelay(attempt));
          continue;
        }
        throw const HiqeoApiException(
          statusCode: 504,
          code: 'REQUEST_TIMEOUT',
          message: 'Koneksi ke server habis waktu.',
        );
      } on SocketException catch (e) {
        if (attempt + 1 < maxAttempts) {
          await Future<void>.delayed(_backoffDelay(attempt));
          continue;
        }
        throw HiqeoApiException(
          statusCode: 0,
          code: 'NETWORK_UNREACHABLE',
          message: 'Tidak ada koneksi internet (${e.message}).',
        );
      } on http.ClientException catch (e) {
        if (attempt + 1 < maxAttempts) {
          await Future<void>.delayed(_backoffDelay(attempt));
          continue;
        }
        throw HiqeoApiException(
          statusCode: 0,
          code: 'CLIENT_NETWORK_ERROR',
          message: e.message,
        );
      }
    }

    throw const HiqeoApiException(
      statusCode: 0,
      code: 'UNKNOWN_NETWORK_ERROR',
      message: 'Permintaan jaringan gagal.',
    );
  }

  Future<http.Response> _sendRaw(
    String method,
    Uri uri,
    Map<String, String> headers,
    Map<String, Object?>? body,
  ) {
    final encoded = body != null ? jsonEncode(body) : null;
    switch (method) {
      case 'GET':
        return _http.get(uri, headers: headers);
      case 'POST':
        return _http.post(uri, headers: headers, body: encoded);
      case 'PUT':
        return _http.put(uri, headers: headers, body: encoded);
      case 'PATCH':
        return _http.patch(uri, headers: headers, body: encoded);
      case 'DELETE':
        return _http.delete(uri, headers: headers, body: encoded);
      default:
        throw UnsupportedError('HTTP method $method');
    }
  }

  /// Memastikan access token belum kedaluwarsa sebelum permintaan penting,
  /// seperti sinkronisasi sesi offline setelah kembali online.
  Future<bool> ensureFreshAccessToken({
    Duration minRemaining = const Duration(seconds: 90),
  }) async {
    if (!_hydrated) {
      await initializeFromStorage();
    }
    final inFlight = _refreshInFlight;
    if (inFlight != null) {
      return await inFlight;
    }
    final token = _accessToken;
    final refresh = _refreshToken;
    if ((token == null || token.isEmpty) &&
        (refresh == null || refresh.isEmpty)) {
      return false;
    }
    if (token != null &&
        token.isNotEmpty &&
        !_isJwtExpiringSoon(token, minRemaining: minRemaining)) {
      return true;
    }
    if (refresh == null || refresh.isEmpty) {
      return false;
    }
    return _refreshSessionSingleFlight();
  }

  static bool _isJwtExpiringSoon(
    String jwt, {
    required Duration minRemaining,
  }) {
    try {
      final parts = jwt.split('.');
      if (parts.length < 2) return true;
      final normalized = base64Url.normalize(parts[1]);
      final decoded = jsonDecode(utf8.decode(base64Url.decode(normalized)));
      if (decoded is! Map<String, dynamic>) return true;
      final exp = decoded['exp'];
      if (exp is! num) return true;
      final expiresAt = DateTime.fromMillisecondsSinceEpoch(
        exp.toInt() * 1000,
        isUtc: true,
      );
      return expiresAt.difference(DateTime.now().toUtc()) <= minRemaining;
    } catch (_) {
      return true;
    }
  }

  Future<bool> _refreshSessionSingleFlight() async {
    final existing = _refreshInFlight;
    if (existing != null) return existing;

    final future = _performRefresh();
    _refreshInFlight = future;
    try {
      return await future;
    } finally {
      _refreshInFlight = null;
    }
  }

  Future<bool> _performRefresh() async {
    final currentRefresh = _refreshToken;
    if (currentRefresh == null || currentRefresh.isEmpty) return false;
    try {
      final uri = _buildUri('/v1/auth/refresh', null);
      final res = await _http
          .post(
            uri,
            headers: const <String, String>{
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode(<String, String>{'refreshToken': currentRefresh}),
          )
          .timeout(_requestTimeout);

      if (res.statusCode == 401 || res.statusCode == 403) {
        await clearSession();
        return false;
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return false;
      }
      final data = jsonDecode(res.body);
      if (data is! Map<String, dynamic>) return false;
      final access = data['accessToken']?.toString() ?? '';
      final refresh = data['refreshToken']?.toString() ?? '';
      if (access.isEmpty || refresh.isEmpty) return false;

      final userMap = data['user'] is Map<String, dynamic>
          ? data['user'] as Map<String, dynamic>
          : _cachedProfileJson;
      await saveSession(
        accessToken: access,
        refreshToken: refresh,
        userJson: userMap,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Map<String, dynamic> _decodeResponse(http.Response res) {
    Map<String, dynamic> parsed = <String, dynamic>{};
    if (res.body.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          parsed = decoded;
        } else {
          parsed = <String, dynamic>{'data': decoded};
        }
      } on FormatException {
        if (res.statusCode >= 200 && res.statusCode < 300) {
          throw HiqeoApiException(
            statusCode: res.statusCode,
            code: 'INVALID_JSON_RESPONSE',
            message: 'Respons server tidak valid.',
          );
        }
        parsed = const <String, dynamic>{};
      }
    }
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return parsed;
    }
    throw HiqeoApiException(
      statusCode: res.statusCode,
      code: parsed['code']?.toString() ?? 'HTTP_${res.statusCode}',
      message: parsed['message']?.toString() ?? 'Permintaan gagal (${res.statusCode}).',
    );
  }

  Uri _buildUri(String path, Map<String, String>? query) {
    final cleanPath = path.startsWith('/') ? path : '/$path';
    final uri = Uri.parse('$baseUrl$cleanPath');
    if (query == null || query.isEmpty) return uri;
    return uri.replace(queryParameters: query);
  }

  bool _isRetryableStatus(int code) =>
      code == 408 || code == 429 || code == 502 || code == 503 || code == 504;

  Duration _backoffDelay(int attempt) {
    final ms = 250 * (1 << (attempt * 2));
    return Duration(milliseconds: ms);
  }

  Future<void> _writeOfflineCache(
    String storageKey,
    Map<String, dynamic> payload,
  ) async {
    try {
      final prefs = await _prefsProvider();
      await prefs.setString(
        storageKey,
        jsonEncode(<String, Object?>{
          'ts': DateTime.now().toUtc().millisecondsSinceEpoch,
          'payload': payload,
        }),
      );
    } catch (_) {
      // Cache non-kritis.
    }
  }

  Future<Map<String, dynamic>?> _readOfflineCache(
    String storageKey, {
    Duration? maxAge,
  }) async {
    try {
      final prefs = await _prefsProvider();
      final raw = prefs.getString(storageKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final ts = decoded['ts'];
      if (maxAge != null && ts is int) {
        final age = DateTime.now().toUtc().millisecondsSinceEpoch - ts;
        if (age > maxAge.inMilliseconds) return null;
      }
      final payload = decoded['payload'];
      return payload is Map<String, dynamic> ? payload : null;
    } catch (_) {
      return null;
    }
  }

  AuthUser? _userFromJson(Map<String, dynamic> map) {
    final id = map['id']?.toString().trim() ?? '';
    if (id.isEmpty) return null;
    final providerStr = map['provider']?.toString().toLowerCase();
    final role = map['role']?.toString().trim();
    final rawOfficial = map['is_official'] ?? map['isOfficial'];
    final isOfficial = rawOfficial == true ||
        rawOfficial == 1 ||
        rawOfficial?.toString().toLowerCase() == 'true' ||
        (role != null && role.toLowerCase() == 'admin');
    final rawCreated = map['created_at'] ?? map['createdAt'];
    final createdAtUtc = rawCreated is String
        ? DateTime.tryParse(rawCreated)?.toUtc()
        : null;
    return AuthUser(
      id: id,
      email: map['email']?.toString(),
      displayName: map['full_name']?.toString() ?? map['username']?.toString(),
      avatarUrl: map['avatar_url']?.toString(),
      provider: providerStr == 'apple'
          ? AuthProviderKind.apple
          : (providerStr == 'google' ? AuthProviderKind.google : null),
      isOfficial: isOfficial,
      role: (role != null && role.isNotEmpty) ? role : null,
      createdAtUtc: createdAtUtc,
    );
  }
}
