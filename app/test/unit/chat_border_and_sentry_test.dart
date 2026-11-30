import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/core/monitoring/sentry_service.dart';
import 'package:nama_app/core/ui/prism/hiqeo_user_avatar.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/auth/domain/profile_repository.dart';
import 'package:nama_app/infrastructure/cache/public_profile_cache_service.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Unified Avatar Border Tier Resolution', () {
    test('maps ultima/founding, annual, student, starter, and free consistently', () {
      expect(
        resolveAvatarBorderTier(isPlus: true, planId: 'ultima'),
        HiqeoAvatarBorderTier.ultima,
      );
      expect(
        resolveAvatarBorderTier(isPlus: true, planId: 'founding'),
        HiqeoAvatarBorderTier.ultima,
      );
      expect(
        resolveAvatarBorderTier(isPlus: true, planId: 'lifetime'),
        HiqeoAvatarBorderTier.ultima,
      );
      expect(
        resolveAvatarBorderTier(isPlus: false, planId: null, isLifetime: true),
        HiqeoAvatarBorderTier.ultima,
      );
      expect(
        resolveAvatarBorderTier(isPlus: true, planId: 'annual', isFounder: true),
        HiqeoAvatarBorderTier.ultima,
      );
      expect(canonicalPlanIdForTier(HiqeoAvatarBorderTier.ultima), 'ultima');

      expect(
        resolveAvatarBorderTier(isPlus: true, planId: 'annual'),
        HiqeoAvatarBorderTier.annual,
      );
      expect(
        resolveAvatarBorderTier(isPlus: true, planId: 'tahunan'),
        HiqeoAvatarBorderTier.annual,
      );
      expect(
        resolveAvatarBorderTier(isPlus: true, planId: 'yearly'),
        HiqeoAvatarBorderTier.annual,
      );
      expect(canonicalPlanIdForTier(HiqeoAvatarBorderTier.annual), 'annual');

      expect(
        resolveAvatarBorderTier(isPlus: true, planId: 'student_annual'),
        HiqeoAvatarBorderTier.student,
      );
      expect(
        resolveAvatarBorderTier(isPlus: true, planId: 'mahasiswa'),
        HiqeoAvatarBorderTier.student,
      );
      expect(
        resolveAvatarBorderTier(isPlus: true, planId: 'student'),
        HiqeoAvatarBorderTier.student,
      );
      expect(
        canonicalPlanIdForTier(HiqeoAvatarBorderTier.student),
        'student_annual',
      );

      expect(
        resolveAvatarBorderTier(isPlus: true, planId: 'starter'),
        HiqeoAvatarBorderTier.starter,
      );
      expect(
        resolveAvatarBorderTier(isPlus: true, planId: 'trip_pass_3d'),
        HiqeoAvatarBorderTier.starter,
      );
      expect(canonicalPlanIdForTier(HiqeoAvatarBorderTier.starter), isNull);

      expect(
        resolveAvatarBorderTier(isPlus: false, planId: 'ultima'),
        HiqeoAvatarBorderTier.none,
      );
      expect(
        resolveAvatarBorderTier(isPlus: true, planId: 'free'),
        HiqeoAvatarBorderTier.none,
      );
      expect(
        resolveAvatarBorderTier(
          isPlus: true,
          planId: 'annual',
          expiresAtUtc: DateTime.utc(2020, 1, 1),
          nowUtc: DateTime.utc(2026, 1, 1),
        ),
        HiqeoAvatarBorderTier.none,
      );
    });

    test('UserProfile and remote row resolvers match resolveAvatarBorderTier', () {
      const foundingProfile = UserProfile(
        userId: 'u1',
        isPlus: true,
        plusPlanId: null,
        plusExpiresAtUtc: null,
      );
      expect(foundingProfile.borderTier, HiqeoAvatarBorderTier.ultima);
      expect(foundingProfile.isUltima, isTrue);
      expect(foundingProfile.effectiveBorderPlanId, 'ultima');
      expect(foundingProfile.hasPlusRim, isTrue);

      const starterProfile = UserProfile(
        userId: 'u2',
        isPlus: true,
        plusPlanId: 'trip_pass_3d',
      );
      expect(starterProfile.borderTier, HiqeoAvatarBorderTier.starter);
      expect(starterProfile.effectiveBorderPlanId, isNull);
      expect(starterProfile.hasPlusRim, isFalse);

      final chatSenderRow = resolveAvatarTierFromRemoteRow(
        const <String, dynamic>{
          'sender_has_plus_rim': true,
          'sender_plus_plan_id': 'mahasiswa',
        },
        planKey: 'sender_plus_plan_id',
        rimKey: 'sender_has_plus_rim',
      );
      expect(chatSenderRow.tier, HiqeoAvatarBorderTier.student);
      expect(chatSenderRow.hasPlusRim, isTrue);
      expect(chatSenderRow.canonicalPlanId, 'student_annual');

      final founderRow = resolveAvatarTierFromRemoteRow(
        const <String, dynamic>{
          'is_plus': true,
          'is_founder': true,
          'plus_plan_id': 'annual',
        },
      );
      expect(founderRow.tier, HiqeoAvatarBorderTier.ultima);
      expect(founderRow.hasPlusRim, isTrue);
      expect(founderRow.canonicalPlanId, 'ultima');

      final subscriptionTierRow = resolveAvatarTierFromRemoteRow(
        const <String, dynamic>{
          'is_plus': true,
          'subscription_tier': 'yearly',
        },
      );
      expect(subscriptionTierRow.tier, HiqeoAvatarBorderTier.annual);
      expect(subscriptionTierRow.canonicalPlanId, 'annual');

      final ultimaFlagRow = resolveAvatarTierFromRemoteRow(
        const <String, dynamic>{
          'has_plus_rim': false,
          'is_ultima': true,
        },
      );
      expect(ultimaFlagRow.tier, HiqeoAvatarBorderTier.ultima);
      expect(ultimaFlagRow.canonicalPlanId, 'ultima');
    });
  });

  group('PublicProfileCacheService Tier Regressions', () {
    const uid1 = '11111111-1111-4111-8111-111111111111';
    const uid2 = '22222222-2222-4222-8222-222222222222';
    const uid3 = '33333333-3333-4333-8333-333333333333';

    test('partial seed does not stamp updatedAtUtc and triggers remote hydration', () async {
      final fetchedBatches = <List<String>>[];
      final cache = PublicProfileCacheService(
        onEvictImageUrl: (_) {},
        remoteFetcher: (ids) async {
          fetchedBatches.add(ids);
          return <PublicProfile>[
            for (final id in ids)
              PublicProfile(
                userId: id,
                username: 'founder_user',
                fullName: 'Pendaki Ultima',
                hasPlusRim: true,
                plusPlanId: 'ultima',
                updatedAtUtc: DateTime.now().toUtc(),
              ),
          ];
        },
      );

      await cache.putAll(
        const <PublicProfile>[
          PublicProfile(
            userId: uid1,
            username: 'founder_user',
            fullName: 'Pendaki Ultima',
          ),
        ],
        persistToDisk: false,
      );

      final seeded = cache.getCached(uid1)!;
      expect(seeded.updatedAtUtc, isNull);
      expect(seeded.hasCompleteTierInfo, isFalse);
      expect(seeded.isTierStale(DateTime.now().toUtc()), isTrue);
      expect(cache.resolveBorderTier(uid1), HiqeoAvatarBorderTier.none);

      await cache.fetchProfiles(<String>[uid1]);
      expect(fetchedBatches, hasLength(1));
      expect(cache.resolveBorderTier(uid1), HiqeoAvatarBorderTier.ultima);
      expect(cache.hasCompleteTier(uid1), isTrue);
    });

    test('incomplete legacy hasPlusRim: true without plusPlanId is stale and upgrades cleanly', () async {
      final cache = PublicProfileCacheService(
        onEvictImageUrl: (_) {},
        remoteFetcher: (ids) async => const <PublicProfile>[
          PublicProfile(
            userId: uid1,
            hasPlusRim: true,
            plusPlanId: 'student_annual',
          ),
        ],
      );

      await cache.putAll(
        <PublicProfile>[
          PublicProfile(
            userId: uid1,
            username: 'student_user',
            hasPlusRim: true,
            plusPlanId: null,
            updatedAtUtc: DateTime.now().toUtc(),
          ),
        ],
        persistToDisk: false,
      );

      final legacy = cache.getCached(uid1)!;
      expect(legacy.hasCompleteTierInfo, isFalse);
      expect(legacy.isTierStale(DateTime.now().toUtc()), isTrue);
      expect(cache.resolveBorderTier(uid1), HiqeoAvatarBorderTier.none);

      await cache.fetchProfiles(<String>[uid1]);
      expect(cache.resolveBorderTier(uid1), HiqeoAvatarBorderTier.student);
      expect(cache.hasCompleteTier(uid1), isTrue);
    });

    test('ensureLoaded batches multiple requests in one microtask', () async {
      final fetchedBatches = <List<String>>[];
      final completer = Completer<void>();
      final cache = PublicProfileCacheService(
        onEvictImageUrl: (_) {},
        remoteFetcher: (ids) async {
          fetchedBatches.add(ids);
          if (!completer.isCompleted) completer.complete();
          return <PublicProfile>[
            for (final id in ids)
              PublicProfile(
                userId: id,
                hasPlusRim: true,
                plusPlanId: 'annual',
                updatedAtUtc: DateTime.now().toUtc(),
              ),
          ];
        },
      );

      cache.ensureLoaded(uid1);
      cache.ensureLoaded(uid2);
      cache.ensureLoaded(uid3);
      cache.ensureLoaded(uid2); // Duplicate ignored in batch.

      await completer.future;
      await Future<void>.delayed(Duration.zero);

      expect(fetchedBatches, hasLength(1));
      expect(fetchedBatches.single.toSet(), <String>{uid1, uid2, uid3});
      expect(cache.resolveBorderTier(uid1), HiqeoAvatarBorderTier.annual);
      expect(cache.resolveBorderTier(uid2), HiqeoAvatarBorderTier.annual);
      expect(cache.resolveBorderTier(uid3), HiqeoAvatarBorderTier.annual);
    });
  });

  group('HiqeoUserAvatar Reactive Border Updates', () {
    const uid = '44444444-4444-4444-8444-444444444444';

    tearDown(() {
      PublicProfileCacheService.instance.clearMemory();
    });

    testWidgets('updates border reactively when PublicProfileCacheService updates', (tester) async {
      PublicProfileCacheService.instance.clearMemory();
      await PublicProfileCacheService.instance.putAll(
        const <PublicProfile>[
          PublicProfile(
            userId: uid,
            username: 'hiker_rim',
            fullName: 'Hiker Rim',
          ),
        ],
        persistToDisk: false,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: hiqeoLightTheme,
          home: const Scaffold(
            body: Center(
              child: HiqeoUserAvatar(
                key: ValueKey<String>('test-msg-avatar'),
                userId: uid,
                displayName: 'Hiker Rim',
                size: 32,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const ValueKey<String>('hiqeo-avatar-plus-rim')), findsNothing);

      await PublicProfileCacheService.instance.putAll(
        const <PublicProfile>[
          PublicProfile(
            userId: uid,
            hasPlusRim: true,
            plusPlanId: 'ultima',
          ),
        ],
        persistToDisk: false,
      );
      await tester.pump();

      expect(
        find.byKey(const ValueKey<String>('hiqeo-avatar-plus-rim')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('hiqeo-border-frame-ultima')),
        findsOneWidget,
      );

      await PublicProfileCacheService.instance.putAll(
        const <PublicProfile>[
          PublicProfile(
            userId: uid,
            hasPlusRim: true,
            plusPlanId: 'student_annual',
          ),
        ],
        persistToDisk: false,
      );
      await tester.pump();

      expect(
        find.byKey(const ValueKey<String>('hiqeo-border-frame-ultima')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('hiqeo-border-frame-student')),
        findsOneWidget,
      );
    });
  });

  group('HiqeoMonitoring (Sentry Integration)', () {
    test('initAndRun disables cleanly when DSN is empty and no-op hooks do not throw', () async {
      var ran = false;
      await HiqeoMonitoring.initAndRun(
        dsnOverride: '',
        appRunner: () {
          ran = true;
        },
      );

      expect(ran, isTrue);
      expect(HiqeoMonitoring.isEnabled, isFalse);

      HiqeoMonitoring.setUserContext(
        id: 'user-123',
        username: '@pendaki',
        tier: 'ultima',
      );
      HiqeoMonitoring.addNavigationBreadcrumb('/grup');
      await HiqeoMonitoring.captureException(
        StateError('offline simulated'),
        StackTrace.current,
        context: 'sos.upsert_event',
        extras: const <String, Object?>{'sos_id': 's1'},
      );
      HiqeoMonitoring.clearUserContext();
    });

    test('scrubSentryEvent retains only user id/username/tier and redacts secrets & private chat content', () {
      final event = SentryEvent(
        user: SentryUser(
          id: 'u-42',
          username: 'kalla',
          email: 'secret@example.com',
          ipAddress: '192.168.1.9',
          name: 'Kalla Fullname',
          data: <String, dynamic>{'tier': 'ultima', 'phone': '+62812345678'},
        ),
        request: SentryRequest(
          url: 'https://api.hiqeo.app/v1/chat?access_token=abc123&room=r1',
          queryString: 'fcm_token=fcm999&limit=20',
          cookies: 'sid=supercookie',
          headers: <String, String>{
            'Authorization': 'Bearer secret.jwt.token',
            'X-Safe': 'ok',
          },
          data: <String, dynamic>{
            'password': 'hunter2',
            'chat_message': 'Ketemu di pos 3 jam 5 pagi',
            'safe_field': 'hello',
          },
        ),
        tags: <String, String>{
          'fcm_token': 'fcm-device-secret',
          'hiqeo.context': 'chat.send',
        },
        message: SentryMessage(
          'Auth failed with Bearer abc.def.ghi and eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjMifQ.sig123',
        ),
        breadcrumbs: <Breadcrumb>[
          Breadcrumb(
            message: 'POST failed token=my_secret_val',
            data: <String, dynamic>{
              'reply_to_content': 'Pesan pribadi',
              'route': '/chat',
            },
          ),
        ],
        exceptions: <SentryException>[
          SentryException(
            type: 'AuthException',
            value: 'password=topsecret failed',
          ),
        ],
      );
      event.contexts['hiqeo_extras'] = <String, dynamic>{
        'message_content': 'Isi obrolan privat',
        'emergency_message': 'Tolong di puncak',
        'sos_id': 'sos-uuid-1',
      };

      final scrubbed = HiqeoMonitoring.scrubSentryEvent(event, Hint())!;

      expect(scrubbed.user?.id, 'u-42');
      expect(scrubbed.user?.username, 'kalla');
      expect(scrubbed.user?.email, isNull);
      expect(scrubbed.user?.ipAddress, isNull);
      expect(scrubbed.user?.name, isNull);
      expect(scrubbed.user?.data, <String, dynamic>{'tier': 'ultima'});

      expect(scrubbed.request?.cookies, isNull);
      expect(
        scrubbed.request?.url,
        'https://api.hiqeo.app/v1/chat?access_token=[REDACTED]&room=r1',
      );
      expect(scrubbed.request?.queryString, 'fcm_token=[REDACTED]&limit=20');
      expect(scrubbed.request?.headers['Authorization'], '[REDACTED]');
      expect(scrubbed.request?.headers['X-Safe'], 'ok');
      final reqData = scrubbed.request?.data as Map;
      expect(reqData['password'], '[REDACTED]');
      expect(reqData['chat_message'], '[REDACTED]');
      expect(reqData['safe_field'], 'hello');

      expect(scrubbed.tags?['fcm_token'], '[REDACTED]');
      expect(scrubbed.tags?['hiqeo.context'], 'chat.send');

      expect(
        scrubbed.message?.formatted,
        'Auth failed with Bearer [REDACTED] and [REDACTED_JWT]',
      );

      final bc = scrubbed.breadcrumbs!.single;
      expect(bc.message, 'POST failed token=[REDACTED]');
      expect(bc.data?['reply_to_content'], '[REDACTED]');
      expect(bc.data?['route'], '/chat');

      expect(scrubbed.exceptions!.single.value, 'password=[REDACTED] failed');

      final ctx = scrubbed.contexts['hiqeo_extras'] as Map<String, dynamic>;
      expect(ctx['message_content'], '[REDACTED]');
      expect(ctx['emergency_message'], '[REDACTED]');
      expect(ctx['sos_id'], 'sos-uuid-1');

      final emailOnlyUserEvent = SentryEvent(
        user: SentryUser(email: 'only@example.com', ipAddress: '10.0.0.1'),
      );
      final stripped = HiqeoMonitoring.scrubSentryEvent(
        emailOnlyUserEvent,
        Hint(),
      )!;
      expect(stripped.user, isNull);
    });

    test('scrubSentryEvent redacts email, phone, lat/lon, birth_date, OAuth code, Discord & Telegram tokens', () {
      final piiEvent = SentryEvent(
        request: SentryRequest(
          url: 'https://discord.com/api/webhooks/123456/secretHook?code=oauth_code_123&next=/admin',
          data: <String, dynamic>{
            'email': 'hiker@hiqeo.id',
            'phone_e164': '+6281234567890',
            'lat': -7.4551,
            'lon': 110.4402,
            'birth_date': '1999-05-01',
          },
        ),
        message: SentryMessage(
          'Alert bot12345678:AAH_abcdefghijklmnopqrstuvwxyz12 to hiker@hiqeo.id (+6281234567890)',
        ),
      );
      final scrubbed = HiqeoMonitoring.scrubSentryEvent(piiEvent, Hint())!;
      expect(
        scrubbed.request?.url,
        '[REDACTED_WEBHOOK]?code=[REDACTED]&next=/admin',
      );
      final data = scrubbed.request?.data as Map;
      expect(data['email'], '[REDACTED]');
      expect(data['phone_e164'], '[REDACTED]');
      expect(data['lat'], '[REDACTED]');
      expect(data['lon'], '[REDACTED]');
      expect(data['birth_date'], '[REDACTED]');
      expect(
        scrubbed.message?.formatted,
        'Alert [REDACTED_BOT_TOKEN] to [REDACTED_EMAIL] ([REDACTED_PHONE])',
      );
    });
  });
}
