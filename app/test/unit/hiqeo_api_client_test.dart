import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nama_app/infrastructure/api/hiqeo_api_client.dart';
import 'package:nama_app/infrastructure/crypto/crypto_interfaces.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemorySecretStore implements SecretValueStore {
  final Map<String, String> values = <String, String>{};

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('single-flight 401 refresh rotates tokens and retries requests once',
      () async {
    final store = _MemorySecretStore();
    var refreshCalls = 0;
    final profileAuthHeaders = <String>[];

    final mockHttp = MockClient((request) async {
      if (request.url.path == '/v1/auth/refresh') {
        refreshCalls++;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['refreshToken'], 'refresh-old');
        return http.Response(
          jsonEncode(<String, Object?>{
            'accessToken': 'access-new',
            'refreshToken': 'refresh-new',
          }),
          200,
        );
      }
      if (request.url.path == '/v1/profiles/me') {
        final authHeader = request.headers['Authorization'] ?? '';
        profileAuthHeaders.add(authHeader);
        if (authHeader == 'Bearer access-old') {
          return http.Response(
            jsonEncode(<String, Object?>{'code': 'UNAUTHORIZED'}),
            401,
          );
        }
        return http.Response(
          jsonEncode(<String, Object?>{
            'profile': <String, Object?>{'id': 'user-1', 'username': 'pendaki'},
          }),
          200,
        );
      }
      return http.Response('not found', 404);
    });

    final client = HiqeoApiClient(
      httpClient: mockHttp,
      secureStore: store,
      baseUrlProvider: () => 'https://api.hiqeo.app',
    );
    await client.saveSession(
      accessToken: 'access-old',
      refreshToken: 'refresh-old',
      userJson: <String, dynamic>{'id': 'user-1'},
    );

    final results = await Future.wait<Map<String, dynamic>>(<Future<Map<String, dynamic>>>[
      client.getJson('/v1/profiles/me'),
      client.getJson('/v1/profiles/me'),
    ]);

    expect(refreshCalls, 1);
    expect(client.accessToken, 'access-new');
    expect(client.refreshToken, 'refresh-new');
    expect(profileAuthHeaders, contains('Bearer access-new'));
    expect((results[0]['profile'] as Map)['username'], 'pendaki');
    expect((results[1]['profile'] as Map)['username'], 'pendaki');
  });

  test('retries transient 503 and falls back to offline cache when unreachable',
      () async {
    final store = _MemorySecretStore();
    var attempts = 0;
    var failOffline = false;

    final mockHttp = MockClient((request) async {
      attempts++;
      if (failOffline) {
        throw const SocketException('No route to host');
      }
      if (attempts == 1) {
        return http.Response(
          jsonEncode(<String, Object?>{'code': 'BUSY'}),
          503,
        );
      }
      return http.Response(
        jsonEncode(<String, Object?>{
          'mountains': <String>['Semeru', 'Rinjani'],
        }),
        200,
      );
    });

    final client = HiqeoApiClient(
      httpClient: mockHttp,
      secureStore: store,
      baseUrlProvider: () => 'https://api.hiqeo.app',
    );

    final fresh = await client.getJson(
      '/v1/catalog/mountains',
      cacheKey: 'catalog_mountains',
      cacheTtl: const Duration(hours: 1),
      auth: false,
    );
    expect(attempts, 2);
    expect(fresh['mountains'], <String>['Semeru', 'Rinjani']);

    failOffline = true;
    final cached = await client.getJson(
      '/v1/catalog/mountains',
      cacheKey: 'catalog_mountains',
      cacheTtl: const Duration(hours: 1),
      auth: false,
    );
    expect(cached['mountains'], <String>['Semeru', 'Rinjani']);
  });
}
