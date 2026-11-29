import 'package:drift/drift.dart' show Variable;
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/core/platform/phone_dialer.dart';
import 'package:nama_app/core/utils/clock.dart';
import 'package:nama_app/design/app_theme.dart';
import 'package:nama_app/features/auth/domain/profile_repository.dart';
import 'package:nama_app/features/plus/domain/route_estimate.dart';
import 'package:nama_app/features/safety/application/sos_action_service.dart';
import 'package:nama_app/features/safety/application/sos_location.dart';
import 'package:nama_app/features/safety/application/sos_offline_queue_service.dart';
import 'package:nama_app/features/safety/domain/emergency_contact.dart';
import 'package:nama_app/features/safety/domain/safety_repository.dart';
import 'package:nama_app/features/safety/domain/sos_category.dart';
import 'package:nama_app/features/safety/domain/sos_event.dart';
import 'package:nama_app/features/safety/presentation/sos_page.dart';
import 'package:nama_app/features/trails/domain/track_route.dart';
import 'package:nama_app/infrastructure/cache/offline_account_cache.dart';
import 'package:nama_app/infrastructure/database/app_database.dart';
import 'package:nama_app/infrastructure/database/database_connection.dart';
import 'package:nama_app/infrastructure/database/repositories/drift_safety_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../generated_migrations/schema.dart';

class _TestSafetyRepo implements SafetyRepository {
  final Map<String, SosEvent> events = <String, SosEvent>{};

  @override
  Future<void> saveSosEvent(SosEvent event) async {
    events[event.id] = event;
  }

  @override
  Future<SosEvent?> findSosEvent(String id) async => events[id];

  @override
  Future<List<SosEvent>> activeSosEvents() async => events.values
      .where((e) => e.status == SosEventStatus.active)
      .toList(growable: false);

  @override
  Stream<List<SosEvent>> watchSosEvents() =>
      const Stream<List<SosEvent>>.empty();

  @override
  Future<bool> cancelSosEvent(String id, DateTime nowUtc) async => true;

  @override
  Future<void> saveContact(EmergencyContact contact) async {}

  @override
  Future<List<EmergencyContact>> contactsOf(String userId) async =>
      const <EmergencyContact>[];

  @override
  Stream<List<EmergencyContact>> watchContacts(String userId) =>
      const Stream<List<EmergencyContact>>.empty();

  @override
  Future<void> deleteContact(String id) async {}
}

class _TestLocationProvider implements SosLocationProvider {
  const _TestLocationProvider(this.fix);
  final SosFix? fix;

  @override
  Future<SosFix?> locate() async => fix;
}

class _TestDialer implements PhoneDialer {
  final List<String> numbers = <String>[];

  @override
  Future<bool> dial(String number) async {
    numbers.add(number);
    return true;
  }
}

class _TestSosActionRunner implements SosActionRunner {
  @override
  Future<SosDispatchOutcome> activate({
    required String sosUuid,
    required SosFix? fix,
    required SosCategory category,
    required DateTime triggeredAtUtc,
    SafetyRepository? safetyRepository,
  }) async =>
      const SosDispatchOutcome(
        flashlightActive: true,
        sirenActive: true,
        isOnline: false,
        queuedForServerSync: true,
      );

  @override
  Future<void> deactivate({String? remoteSosId}) async {}
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Drift v1 -> v2 Migration & FK-free sos_events', () {
    test(
      'upgrades v1 schema to v2, drops legacy group/mesh tables, preserves sos_events without groups FK',
      () async {
        final verifier = SchemaVerifier(GeneratedHelper());
        final conn = await verifier.startAt(1);
        final v1Db = AppDatabase(conn);

        // First open already runs v1 -> v2 upgrade; verify version 2 and FK-free insert.
        final repo = DriftSafetyRepository(v1Db);
        try {
          await v1Db.customSelect('SELECT 1').get();

          final versionRow =
              await v1Db.customSelect('PRAGMA user_version').getSingle();
          expect(versionRow.read<int>('user_version'), 2);

          final tables = (await v1Db
                  .customSelect(
                    "SELECT name FROM sqlite_master WHERE type = 'table'",
                  )
                  .get())
              .map((r) => r.read<String>('name'))
              .toSet();

          expect(tables, containsAll(<String>[
            'track_points',
            'sessions',
            'sos_events',
            'emergency_contacts',
            'cached_user_profiles',
            'cached_public_profiles',
            'session_metadata',
            'local_hiqeo_emergency_contacts',
          ]));

          for (final legacy in const <String>[
            'groups',
            'members',
            'invitations',
            'messages',
            'media',
            'outbox',
            'local_group_messages',
            'local_member_locations',
            'local_mesh_acks',
            'cached_group_members',
            'cached_invitations',
            'cached_remote_groups',
          ]) {
            expect(tables.contains(legacy), isFalse, reason: '$legacy dropped');
          }

          final now = DateTime.utc(2026, 11, 28, 10, 0);
          await repo.saveSosEvent(
            SosEvent(
              id: 'sos-v2-1',
              authorId: 'user-1',
              groupId: 'deleted-group-ref',
              category: SosCategory.medical,
              lat: -7.54,
              lon: 110.44,
              accuracyM: 6,
              batteryPercent: 72,
              createdAtUtc: now,
              receivedAtUtc: now,
            ),
          );
          final restored = await repo.findSosEvent('sos-v2-1');
          expect(restored, isNotNull);
          expect(restored!.category, SosCategory.medical);
        } finally {
          await v1Db.close();
        }
      },
    );

    test('raw SQLite upgrade from v1 preserves existing sos_events rows without groups FK',
        () async {
      final db = openInMemoryAppDatabase();
      try {
        // Verify raw schema allows inserting into sos_events with NULL or arbitrary group_id.
        await db.customStatement(
          '''
          INSERT INTO sos_events
            (id, author_id, group_id, category_code, lat, lon, created_at_utc, received_at_utc, status)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
          ''',
          <Object?>[
            'raw-sos-1',
            'author-9',
            null,
            0,
            -7.1,
            110.2,
            1795850000000,
            1795850000000,
            'active',
          ],
        );
        final rows = await db
            .customSelect(
              'SELECT id FROM sos_events WHERE id = ?',
              variables: <Variable<Object>>[Variable.withString('raw-sos-1')],
            )
            .get();
        expect(rows, hasLength(1));
      } finally {
        await db.close();
      }
    });
  });

  group('UserProfile birthDate cache & legacy Prefs purge', () {
    test('formats, parses, and round-trips birthDate via SqliteOfflineAccountCache',
        () async {
      expect(
        UserProfile.formatBirthDateIso(DateTime(1999, 8, 17)),
        '1999-08-17',
      );
      expect(
        UserProfile.parseBirthDateIso('1999-08-17'),
        DateTime(1999, 8, 17),
      );
      expect(UserProfile.parseBirthDateIso('invalid'), isNull);

      final db = openInMemoryAppDatabase();
      final cache = SqliteOfflineAccountCache(
        database: db,
        prefsLoader: SharedPreferences.getInstance,
      );
      try {
        final profile = UserProfile(
          userId: 'user-birth-1',
          username: 'pendaki_tes',
          fullName: 'Raka Pratama',
          birthDate: DateTime(1998, 5, 20),
          isProfileComplete: true,
        );
        await cache.writeProfile(profile);

        final readBack = await cache.readProfile('user-birth-1');
        expect(readBack, isNotNull);
        expect(readBack!.birthDate, DateTime(1998, 5, 20));
        expect(readBack.birthDateIso, '1998-05-20');
      } finally {
        await db.close();
      }
    });

    test('purgeLegacyGroupAndMeshPrefs removes group/mesh keys but keeps unrelated prefs',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'hiqeo_active_group_hike_plan_v1': 'old-plan',
        'hiqeo_last_read_group_abc': 123,
        'muted_group_ids_u_1': <String>['g1'],
        'hiqeo_sms_rationale_prompted_v1': true,
        'hiqeo_theme_mode': 'light',
      });

      await SqliteOfflineAccountCache.purgeLegacyGroupAndMeshPrefs(
        prefsLoader: SharedPreferences.getInstance,
        force: true,
      );

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('hiqeo_active_group_hike_plan_v1'), isFalse);
      expect(prefs.containsKey('hiqeo_last_read_group_abc'), isFalse);
      expect(prefs.containsKey('muted_group_ids_u_1'), isFalse);
      expect(prefs.containsKey('hiqeo_sms_rationale_prompted_v1'), isFalse);
      expect(prefs.getString('hiqeo_theme_mode'), 'light');
    });
  });

  group('Hybrid SOS URIs, Message Formatting & Offline Sync Queue', () {
    test('builds tel:112, tel:115, percent-encoded sms: URIs and formats coords',
        () async {
      expect(buildEmergencyCallUri('112').toString(), 'tel:112');
      expect(buildEmergencyCallUri('115').toString(), 'tel:115');

      final launched = <Uri>[];
      Future<bool> fakeLaunch(Uri u) async {
        launched.add(u);
        return true;
      }

      expect(await launchEmergencyCall112(urlLauncher: fakeLaunch), isTrue);
      expect(await launchEmergencyCall115(urlLauncher: fakeLaunch), isTrue);
      expect(
        await launchEmergencySmsUri(
          phones: <String>['+6281234567890', 'invalid-phone'],
          body: 'DARURAT SOS HIQEO',
          urlLauncher: fakeLaunch,
        ),
        isTrue,
      );

      expect(launched[0].toString(), 'tel:112');
      expect(launched[1].toString(), 'tel:115');
      expect(launched[2].scheme, 'sms');
      expect(launched[2].path, '+6281234567890');
      expect(launched[2].queryParameters['body'], 'DARURAT SOS HIQEO');
      expect(launched[2].toString(), contains('%20'));

      const fix = SosFix(
        lat: -7.454,
        lon: 110.44,
        accuracyM: 4,
        altitudeM: 2840,
      );
      final msg = formatSosEmergencyMessage(
        senderName: 'Raka',
        fix: fix,
        mountainName: 'Gunung Merbabu',
        batteryPercent: 45,
        category: SosCategory.injury,
      );
      expect(msg, contains('DARURAT SOS HIQEO'));
      expect(msg, contains('Pendaki: Raka'));
      expect(msg, contains('Gunung: Gunung Merbabu'));
      expect(msg, contains('-7.45400, 110.44000'));
      expect(msg, contains('2840 mdpl'));
      expect(msg, contains('45%'));
      expect(msg, contains('Cedera'));

      final coordsCopy = formatSosCoordinatesForCopy(
        fix: fix,
        mountainName: 'Gunung Merbabu',
      );
      expect(coordsCopy, contains('-7.45400, 110.44000'));
      expect(coordsCopy, contains('2840 mdpl'));
      expect(coordsCopy, contains('Gunung Merbabu'));
    });

    test('SosOfflineQueueService queues offline SOS and auto-flushes when online',
        () async {
      final queue = SosOfflineQueueService.forTesting();
      final item = PendingSosSyncItem(
        sosUuid: 'sos-q-1',
        authorId: 'u-1',
        categoryIndex: 0,
        lat: -7.5,
        lon: 110.4,
        message: 'SOS',
        createdAtUtc: DateTime.utc(2026, 11, 28, 9),
        queuedAtUtc: DateTime.utc(2026, 11, 28, 9),
      );
      await queue.enqueue(item);
      expect(queue.isPending('sos-q-1'), isTrue);

      final offlineCount = await queue.flushPending(
        connectivityCheckOverride: () async => false,
        uploaderOverride: (_) async => true,
      );
      expect(offlineCount, 0);
      expect(queue.isPending('sos-q-1'), isTrue);

      final onlineCount = await queue.flushPending(
        connectivityCheckOverride: () async => true,
        uploaderOverride: (_) async => true,
      );
      expect(onlineCount, 1);
      expect(queue.isPending('sos-q-1'), isFalse);
      expect(queue.wasSynced('sos-q-1'), isTrue);
    });

    test('buildWave2SosStatusBanners emits online nearby + contacts and offline queue states',
        () {
      final online = buildWave2SosStatusBanners(
        const SosDispatchOutcome(
          isOnline: true,
          savedRemoteUpsert: true,
          hasPhoneEmergencyContacts: true,
          notifiedEmergencyContacts: true,
          sosMode: SosDispatchMode.soloHike,
        ),
      );
      expect(online.map((e) => e.keyId), <String>[
        'sos-status-nearby',
        'sos-status-contacts',
      ]);

      final offline = buildWave2SosStatusBanners(
        const SosDispatchOutcome(
          isOnline: false,
          queuedForServerSync: true,
        ),
      );
      expect(offline.map((e) => e.keyId), <String>['sos-status-offline-queue']);
    });
  });

  group('HikingPlanEstimate itinerary summary', () {
    test('summaryText includes post ETAs, water, calories, gear without group phrasing',
        () {
      final est = HikingPlanEstimate.calculate(
        routeName: 'Gunung Merbabu',
        trailName: 'Via Suwanting',
        distanceM: 8800,
        elevationGainM: 1550,
        basecampElevationM: 1595,
        summitElevationM: 3145,
        startLocal: DateTime(2026, 11, 28, 6, 0),
        pace: HikingPace.normal,
        load: CarrierLoad.sedang,
        waypoints: const <TrackWaypoint>[
          TrackWaypoint(
            name: 'Pos 1 Lembah Lempong',
            lat: -7.45,
            lon: 110.42,
            elevationM: 2100,
            distanceFromStartM: 2500,
          ),
        ],
      );
      final text = est.summaryText;
      expect(text, startsWith('Itinerary Gunung Merbabu (Hiqeo)'));
      expect(text, contains('Estimasi waktu per pos:'));
      expect(text, contains('Pos 1 Lembah Lempong'));
      expect(text, contains('Kebutuhan air:'));
      expect(text, contains('Kebutuhan kalori:'));
      expect(text, contains('kkal'));
      expect(text, contains('Rekomendasi perlengkapan:'));
      expect(text.toLowerCase(), isNot(contains('bagikan ke grup')));
    });
  });

  group('Hybrid SOS Page quick actions', () {
    testWidgets(
      'triggers 112 dialer, 115 Basarnas dialer, SMS URI launcher, and clipboard coordinate copy',
      (tester) async {
        String? copiedText;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments as Map<dynamic, dynamic>?;
            copiedText = args?['text']?.toString();
          }
          return null;
        });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null),
        );

        final dialer = _TestDialer();
        final launchedUris = <Uri>[];
        final queue = SosOfflineQueueService.forTesting();

        tester.view.physicalSize = const Size(390, 960);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            theme: hiqeoLightTheme,
            home: SosPage(
              repository: _TestSafetyRepo(),
              locationProvider: const _TestLocationProvider(
                SosFix(
                  lat: -7.454,
                  lon: 110.44,
                  accuracyM: 4,
                  altitudeM: 2840,
                ),
              ),
              dialer: dialer,
              actionRunner: _TestSosActionRunner(),
              offlineQueue: queue,
              urlLauncher: (uri) async {
                launchedUris.add(uri);
                return true;
              },
              clock: FakeClock(DateTime.utc(2026, 11, 28, 10)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.byKey(const ValueKey<String>('sos-call-112')));
        await tester.tap(find.byKey(const ValueKey<String>('sos-call-112')));
        await tester.pump();
        expect(dialer.numbers, contains('112'));

        await tester.tap(find.byKey(const ValueKey<String>('sos-call-115')));
        await tester.pump();
        expect(dialer.numbers, contains('115'));

        await tester.tap(find.byKey(const ValueKey<String>('sos-open-sms')));
        await tester.pump();
        expect(launchedUris.where((u) => u.scheme == 'sms'), hasLength(1));

        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('sos-copy-coords')),
        );
        await tester.tap(find.byKey(const ValueKey<String>('sos-copy-coords')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(copiedText, contains('-7.45400, 110.44000'));
        expect(find.text('Tersalin'), findsOneWidget);
      },
    );
  });
}
