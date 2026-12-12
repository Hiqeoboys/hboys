import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nama_app/features/plus/domain/plus_entitlement.dart';
import 'package:nama_app/infrastructure/api/hiqeo_api_client.dart';
import 'package:nama_app/infrastructure/crypto/crypto_interfaces.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemStore implements SecretValueStore {
  final Map<String, String> _data = <String, String>{};

  @override
  Future<void> delete(String key) async => _data.remove(key);

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, String value) async => _data[key] = value;
}

String _makeJwt({required DateTime expUtc}) {
  final hdr = base64Url.encode(utf8.encode('{"alg":"HS256"}')).replaceAll('=', '');
  final payload = base64Url
      .encode(
        utf8.encode(
          jsonEncode(<String, Object?>{
            'sub': 'u-sync-1',
            'exp': expUtc.millisecondsSinceEpoch ~/ 1000,
          }),
        ),
      )
      .replaceAll('=', '');
  return '$hdr.$payload.sig';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Offline Sync, JWT Refresh (>15m) & Plus Eligibility', () {
    test(
        'ensureFreshAccessToken me-refresh JWT kedaluwarsa, menolak jika tanpa refresh token, & mencegah double refresh',
        () async {
      final expiredJwt = _makeJwt(
        expUtc: DateTime.now().toUtc().subtract(const Duration(minutes: 20)),
      );
      final freshJwt = _makeJwt(
        expUtc: DateTime.now().toUtc().add(const Duration(minutes: 15)),
      );

      // 1. Tanpa refresh token + access token kedaluwarsa -> wajib false
      final storeNoRefresh = _MemStore();
      final clientNoRefresh = HiqeoApiClient(
        httpClient: MockClient((_) async => http.Response('{}', 200)),
        secureStore: storeNoRefresh,
        baseUrlProvider: () => 'https://api.hiqeo.test',
      );
      await clientNoRefresh.saveSession(
        accessToken: expiredJwt,
        refreshToken: '',
      );
      expect(await clientNoRefresh.ensureFreshAccessToken(), isFalse);

      // 2. Dengan refresh token -> refresh single-flight dipanggil sekali lalu sinkronisasi berjalan
      var refreshCalls = 0;
      var syncCalls = 0;
      final store = _MemStore();
      final client = HiqeoApiClient(
        httpClient: MockClient((req) async {
          if (req.url.path == '/v1/auth/refresh') {
            refreshCalls++;
            await Future<void>.delayed(const Duration(milliseconds: 20));
            return http.Response(
              jsonEncode(<String, Object?>{
                'accessToken': freshJwt,
                'refreshToken': 'refresh-rotated-1',
              }),
              200,
            );
          }
          if (req.url.path == '/v1/hikes/sync') {
            syncCalls++;
            expect(req.headers['Authorization'], 'Bearer $freshJwt');
            return http.Response(jsonEncode(<String, Object?>{'ok': true}), 200);
          }
          return http.Response('{}', 404);
        }),
        secureStore: store,
        baseUrlProvider: () => 'https://api.hiqeo.test',
      );
      await client.saveSession(
        accessToken: expiredJwt,
        refreshToken: 'refresh-init-1',
      );

      final refreshed = await Future.wait<bool>(<Future<bool>>[
        client.ensureFreshAccessToken(),
        client.ensureFreshAccessToken(),
      ]);
      expect(refreshed, <bool>[true, true]);
      expect(refreshCalls, 1);

      final syncRes = await client.postJson(
        '/v1/hikes/sync',
        body: <String, Object?>{'local_uuid': 'hike-offline-1'},
      );
      expect(syncRes['ok'], isTrue);
      expect(syncCalls, 1);
    });

    test('respons 502 HTML non-JSON dipetakan ke HiqeoApiException tanpa FormatException',
        () async {
      final freshJwt = _makeJwt(
        expUtc: DateTime.now().toUtc().add(const Duration(minutes: 15)),
      );
      final client = HiqeoApiClient(
        httpClient: MockClient(
          (_) async => http.Response('<html><body>502 Bad Gateway</body></html>', 502),
        ),
        secureStore: _MemStore(),
        baseUrlProvider: () => 'https://api.hiqeo.test',
      );
      await client.saveSession(accessToken: freshJwt, refreshToken: 'r-1');

      await expectLater(
        client.getJson('/v1/leaderboards', retry: false),
        throwsA(
          isA<HiqeoApiException>()
              .having((e) => e.statusCode, 'statusCode', 502)
              .having((e) => e.code, 'code', 'HTTP_502'),
        ),
      );
    });

    test(
        'kelayakan Leaderboard Plus akurat untuk student_annual, annual, lifetime/ultima (expiresAt null) vs free/starter',
        () {
      final now = DateTime.utc(2026, 12, 5, 10, 0);
      final future = now.add(const Duration(days: 180));

      for (final plan in <String>[
        'student_annual',
        'student_alam',
        'annual',
        'tahunan',
        'plus_annual',
      ]) {
        final access = evaluatePlusAccess(
          payload: EntitlementPayload(
            version: 1,
            subject: 'u-1',
            planId: plan,
            issuedAtUtc: now,
            expiresAtUtc: future,
          ),
          nowUtc: now,
          graceDays: 3,
        );
        expect(access.hasFullSocialAccess, isTrue, reason: 'plan=$plan');
      }

      for (final plan in <String>[
        'lifetime',
        'ultima',
        'founding',
        'founder',
        'plus_ultima',
        'plus_founding',
        'lifetime_ultima',
      ]) {
        expect(PlusAccess.isLifetimePlanId(plan), isTrue, reason: plan);
        final access = evaluatePlusAccess(
          payload: EntitlementPayload(
            version: 1,
            subject: 'u-1',
            planId: plan,
            issuedAtUtc: now,
            expiresAtUtc: null,
          ),
          nowUtc: now,
          graceDays: 3,
        );
        expect(access.isUltima, isTrue, reason: plan);
        expect(access.hasFullSocialAccess, isTrue, reason: plan);
      }

      for (final blockedPlan in <String>['free', 'starter', 'monthly', 'trip7d']) {
        final access = evaluatePlusAccess(
          payload: EntitlementPayload(
            version: 1,
            subject: 'u-1',
            planId: blockedPlan,
            issuedAtUtc: now,
            expiresAtUtc: future,
          ),
          nowUtc: now,
          graceDays: 3,
        );
        expect(access.hasFullSocialAccess, isFalse, reason: blockedPlan);
      }
    });
  });
}
