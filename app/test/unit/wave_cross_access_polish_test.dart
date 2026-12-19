import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/design/widgets/account_badges.dart';
import 'package:nama_app/design/widgets/line_icons.dart';
import 'package:nama_app/features/auth/domain/auth_service.dart';
import 'package:nama_app/features/home/expandable_features_card.dart';
import 'package:nama_app/features/plus/application/plus_controller.dart';
import 'package:nama_app/features/plus/application/plus_scope.dart';
import 'package:nama_app/features/plus/domain/plus_entitlement.dart';
import 'package:nama_app/features/plus/domain/plus_plan.dart';
import 'package:nama_app/features/plus/domain/plus_remote_config.dart';
import 'package:nama_app/features/plus/domain/plus_repositories.dart';
import 'package:nama_app/features/plus/domain/plus_subscription_history.dart';
import 'package:nama_app/features/plus/presentation/widgets/piko_plus_gateway_sheet.dart';
import 'package:nama_app/features/plus/presentation/widgets/plus_subscription_history_card.dart';
import 'package:nama_app/features/social/data/social_unread_store.dart';
import 'package:nama_app/infrastructure/api/hiqeo_identity_repository.dart';

class _StubConfigRepo implements PlusRemoteConfigRepository {
  @override
  Future<PlusRemoteConfig> fetch({required DateTime fetchedAtUtc}) async =>
      PlusRemoteConfig(
        plans: const <PlusPlan>[],
        graceDays: 3,
        flags: const PlusFeatureFlags(),
        fetchedAtUtc: fetchedAtUtc,
      );
}

class _StubConfigStore implements PlusConfigStore {
  @override
  Future<PlusRemoteConfig?> read() async => null;

  @override
  Future<void> write(PlusRemoteConfig config) async {}
}

class _StubEntitlementStore implements EntitlementLocalStore {
  @override
  Future<void> clearToken() async {}

  @override
  Future<DateTime?> readLastSeenUtc() async => null;

  @override
  Future<String?> readToken() async => null;

  @override
  Future<void> writeLastSeenUtc(DateTime utc) async {}

  @override
  Future<void> writeToken(String token) async {}
}

class _StubVerifier implements EntitlementVerifier {
  @override
  Future<EntitlementPayload?> verify(String token) async => null;
}

class _StubBilling implements PlusBillingRepository {
  @override
  Future<PlusBillingResult> purchase(String planId) async =>
      const PlusBillingResult.cancelled();

  @override
  Future<PlusBillingResult> restore() async =>
      const PlusBillingResult.nothingToRestore();
}

Future<PlusController> _makeController({String? activePlanId}) async {
  final controller = PlusController(
    configRepository: _StubConfigRepo(),
    configStore: _StubConfigStore(),
    entitlementStore: _StubEntitlementStore(),
    verifier: _StubVerifier(),
    billing: _StubBilling(),
  );
  await controller.loadCached();
  if (activePlanId != null) {
    await controller.syncAccountPlus(
      userId: 'user-starter',
      isPlus: true,
      planId: activePlanId,
      expiresAtUtc: DateTime.now().toUtc().add(const Duration(days: 3)),
    );
  }
  return controller;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Isu #1 & #2: PikoPlusGatewaySheet kompak & tier-aware', () {
    testWidgets('Starter membuka fitur Mahasiswa/Tahunan menampilkan copy tier upgrade & tombol Nanti saja',
        (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final plus = await _makeController(activePlanId: 'trip_pass_3d');

      await tester.pumpWidget(
        PlusScope(
          controller: plus,
          child: MaterialApp(
            theme: hiqeoLightTheme,
            home: const Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: PikoPlusGatewaySheet(
                  isSignedIn: true,
                  featureName: 'Analitik Lanjutan',
                  requireFullPlan: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Tingkatkan untuk Analitik Lanjutan'), findsOneWidget);
      expect(find.text('Khusus Hiqeo Plus Mahasiswa & Tahunan'), findsOneWidget);
      expect(find.text('Tingkatkan ke Mahasiswa / Tahunan'), findsOneWidget);
      expect(find.text('Nanti saja'), findsOneWidget);

      final stack = tester.widget<Stack>(
        find.byKey(const ValueKey<String>('piko-plus-gateway-stack')),
      );
      expect(stack.clipBehavior, Clip.none);
    });
  });

  group('Isu #3: SOS Darurat centered di Fitur Lainnya', () {
    testWidgets('Tile centered merender Row rata tengah untuk SOS Darurat',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: hiqeoLightTheme,
          home: Scaffold(
            body: ExpandableFeaturesCard(
              initiallyExpanded: true,
              features: <FeatureEntry>[
                FeatureEntry(
                  tileKey: const ValueKey<String>('tile-a'),
                  icon: HiqeoIcons.mountain,
                  lucideIcon: LucideIcons.award,
                  title: 'Pencapaian & Streak',
                  onTap: () {},
                ),
                FeatureEntry(
                  tileKey: const ValueKey<String>('tile-b'),
                  icon: HiqeoIcons.mountain,
                  lucideIcon: LucideIcons.crown,
                  title: 'Hiqeo Plus',
                  onTap: () {},
                ),
                FeatureEntry(
                  tileKey: const ValueKey<String>('home-feature-sos'),
                  icon: HiqeoIcons.warning,
                  lucideIcon: LucideIcons.siren,
                  title: 'SOS Darurat',
                  centered: true,
                  onTap: () {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      final sosTile = find.byKey(const ValueKey<String>('home-feature-sos'));
      expect(sosTile, findsOneWidget);
      final row = tester.widget<Row>(
        find.descendant(of: sosTile, matching: find.byType(Row)).first,
      );
      expect(row.mainAxisAlignment, MainAxisAlignment.center);
    });
  });

  group('Isu #6: SocialUnreadStore isolasi userId & createdAt akun baru', () {
    test('tidak membawa unread dot dari akun lama ke akun baru dan mengabaikan pesan sebelum createdAt',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        // Kunci lama tanpa userId harus diabaikan & dibersihkan.
        'hiqeo_last_read_community_room-1': 1000,
      });

      var activeUserId = 'user-old';
      DateTime? accountCreatedAt = DateTime.utc(2025, 1, 1);
      final msgTime = DateTime.utc(2026, 6, 1, 10, 0);

      var rowsToReturn = <Map<String, dynamic>>[
        <String, dynamic>{
          'room_kind': 'community',
          'room_id': 'room-1',
          'message_id': 'msg-1',
          'sender_id': 'other-user',
          'sender_name': 'Pendaki',
          'message_type': 'text',
          'content': 'Halo gunung',
          'created_at': msgTime.toIso8601String(),
        },
      ];

      final store = SocialUnreadStore(
        fetcher: () async => rowsToReturn,
        currentUserIdProvider: () => activeUserId,
        accountCreatedAtProvider: () => accountCreatedAt,
        roomReadSyncer: ({
          required String roomKind,
          required String roomId,
          required DateTime lastReadAtUtc,
          String? lastMessageId,
        }) async {},
      );

      // Akun lama mendapat unread dot.
      await store.refresh();
      expect(store.hasAnyUnread, isTrue);
      expect(store.communityPreview('room-1')?.hasUnread, isTrue);

      // Logout / daftar akun baru dibuat SETELAH msgTime.
      store.clearForAccountChange(userId: activeUserId);
      expect(store.hasAnyUnread, isFalse);
      expect(store.communityPreview('room-1'), isNull);

      activeUserId = 'user-new';
      accountCreatedAt = DateTime.utc(2026, 6, 2, 0, 0);
      await store.refresh();

      // Pesan lama sebelum akun baru dibuat tidak boleh menandai unread.
      expect(store.hasAnyUnread, isFalse);
      expect(store.communityPreview('room-1')?.hasUnread, isFalse);

      // Pesan baru setelah akun baru dibuat menandai unread & kunci lokal memuat userId.
      rowsToReturn = <Map<String, dynamic>>[
        <String, dynamic>{
          'room_kind': 'community',
          'room_id': 'room-1',
          'message_id': 'msg-2',
          'sender_id': 'other-user',
          'sender_name': 'Pendaki',
          'message_type': 'text',
          'content': 'Pesan baru',
          'created_at': DateTime.utc(2026, 6, 2, 12, 0).toIso8601String(),
        },
      ];
      await store.refresh();
      expect(store.hasAnyUnread, isTrue);

      await store.markCommunityRead('room-1', lastMessageId: 'msg-2');
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString('hiqeo_last_read_msg_community_u_user-new_room-1'),
        'msg-2',
      );
      expect(prefs.containsKey('hiqeo_last_read_community_room-1'), isFalse);
    });

    test('refresh in-flight dari akun lama tidak menulis unread ke akun baru',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      var activeUserId = 'user-a';
      final gate = Completer<List<Map<String, dynamic>>>();

      final store = SocialUnreadStore(
        fetcher: () => gate.future,
        currentUserIdProvider: () => activeUserId,
        accountCreatedAtProvider: () => DateTime.utc(2025, 1, 1),
      );

      final inflight = store.refresh();
      // User A logout & ganti ke User B sebelum fetch selesai.
      store.clearForAccountChange(userId: 'user-a');
      activeUserId = 'user-b';

      gate.complete(<Map<String, dynamic>>[
        <String, dynamic>{
          'room_kind': 'community',
          'room_id': 'room-a',
          'message_id': 'msg-a',
          'sender_id': 'other',
          'created_at': DateTime.utc(2026, 6, 5).toIso8601String(),
        },
      ]);
      await inflight;

      expect(store.hasAnyUnread, isFalse);
      expect(store.communityPreview('room-a'), isNull);
    });
  });

  group('Isu #7: Kontras teks Berakhir pada Riwayat berlangganan', () {
    testWidgets('status Berakhir memakai warna hitam kontras tinggi di tema terang & gelap',
        (WidgetTester tester) async {
      final entry = PlusSubscriptionHistoryEntry(
        id: 'hist-1',
        planId: 'starter',
        planTitle: 'Paket Starter',
        status: PlusSubscriptionHistoryStatus.expired,
        startedAtUtc: DateTime.utc(2026, 1, 1),
        expiresAtUtc: DateTime.utc(2026, 1, 4),
      );

      for (final theme in <ThemeData>[hiqeoLightTheme, hiqeoDarkTheme]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: PlusSubscriptionHistoryCard(
                entries: <PlusSubscriptionHistoryEntry>[entry],
              ),
            ),
          ),
        );
        await tester.pump();

        final label = tester.widget<Text>(find.text('Berakhir'));
        expect(label.style?.color, const Color(0xFF111827));
      }
    });
  });

  group('Isu #8: Ceklis verified/admin (@kalopsia) konsisten', () {
    test('profileFromMap dan OfficialVerifiedBadge.shouldShow aktif untuk admin & is_official',
        () {
      final adminProfile = HiqeoIdentityRepository.profileFromMap(
        <String, dynamic>{
          'id': 'u-kalopsia',
          'username': 'kalopsia',
          'full_name': 'Kalopsia',
          'role': 'admin',
          'is_official': false,
          'created_at': '2026-01-10T00:00:00Z',
        },
      );
      expect(adminProfile.isOfficial, isTrue);
      expect(adminProfile.isVerifiedBadge, isTrue);
      expect(adminProfile.createdAtUtc, DateTime.utc(2026, 1, 10));

      const authUser = AuthUser(
        id: 'u-kalopsia',
        isOfficial: true,
        role: 'admin',
      );
      expect(
        OfficialVerifiedBadge.shouldShow(
          isOfficial: false,
          username: 'kalopsia',
          authUserIsOfficial: authUser.isOfficial,
          authUserRole: authUser.role,
        ),
        isTrue,
      );
      expect(
        OfficialVerifiedBadge.shouldShow(
          isOfficial: false,
          username: 'kalopsia',
          cachedIsOfficial: true,
        ),
        isTrue,
      );
      expect(
        OfficialVerifiedBadge.shouldShow(
          isOfficial: false,
          role: 'user',
          username: 'pendaki_biasa',
        ),
        isFalse,
      );
    });
  });
}
