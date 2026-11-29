import 'dart:io';

import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nama_app/features/safety/domain/sos_category.dart';
import 'package:nama_app/features/safety/domain/sos_event.dart';
import 'package:nama_app/infrastructure/database/app_database.dart';
import 'package:nama_app/infrastructure/database/database_connection.dart';
import 'package:nama_app/infrastructure/database/repositories/drift_safety_repository.dart';

import '../generated_migrations/schema.dart';

final t0 = DateTime.utc(2027, 6, 1, 8);

const List<String> _expectedDriftTables = <String>[
  'track_points',
  'sessions',
  'sos_events',
  'emergency_contacts',
];

const List<String> _expectedRawCacheTables = <String>[
  'cached_public_profiles',
  'cached_user_profiles',
  'session_metadata',
  'local_hiqeo_emergency_contacts',
];

const List<String> _removedGroupAndMeshTables = <String>[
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
];

const List<String> _expectedIndexes = <String>[
  'sessions_started',
  'track_points_session_time',
  'sos_status_created',
  'contacts_user',
];

void main() {
  late SchemaVerifier verifier;

  setUpAll(() => verifier = SchemaVerifier(GeneratedHelper()));

  test('migrasi v1 -> v2 menghapus tabel grup/mesh & melepas FK sos_events',
      () async {
    final connection = await verifier.startAt(1);
    final rawExecutor = connection;
    final db = AppDatabase(rawExecutor);
    try {
      final tables = await db
          .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
          .get();
      final tableNames =
          tables.map((row) => row.read<String>('name')).toSet();

      expect(tableNames, containsAll(_expectedDriftTables));
      expect(tableNames, containsAll(_expectedRawCacheTables));
      for (final legacy in _removedGroupAndMeshTables) {
        expect(tableNames.contains(legacy), isFalse);
      }

      final version =
          await db.customSelect('PRAGMA user_version').getSingle();
      expect(version.read<int>('user_version'), 2);
    } finally {
      await db.close();
    }
  });

  test('database baru berisi tabel inti, indeks, foreign key, dan versi 2',
      () async {
    final db = openInMemoryAppDatabase();
    try {
      final tables = await db
          .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
          .get();
      final tableNames =
          tables.map((row) => row.read<String>('name')).toSet();
      expect(tableNames, containsAll(_expectedDriftTables));
      expect(tableNames, containsAll(_expectedRawCacheTables));
      for (final legacy in _removedGroupAndMeshTables) {
        expect(tableNames.contains(legacy), isFalse);
      }

      final indexes = await db
          .customSelect("SELECT name FROM sqlite_master WHERE type = 'index'")
          .get();
      final indexNames =
          indexes.map((row) => row.read<String>('name')).toSet();
      expect(indexNames, containsAll(_expectedIndexes));

      final version =
          await db.customSelect('PRAGMA user_version').getSingle();
      expect(version.read<int>('user_version'), 2);

      final foreignKeys =
          await db.customSelect('PRAGMA foreign_keys').getSingle();
      expect(foreignKeys.read<int>('foreign_keys'), 1);
    } finally {
      await db.close();
    }
  });

  test('data SOS bertahan setelah file database ditutup dan dibuka ulang',
      () async {
    final dir = await Directory.systemTemp.createTemp('nama_migrasi_');
    final file = File('${dir.path}/app.sqlite');

    var db = openAppDatabase(file);
    try {
      final repo = DriftSafetyRepository(db);
      await repo.saveSosEvent(
        SosEvent(
          id: 'sos-persist-1',
          authorId: 'user-1',
          category: SosCategory.injury,
          lat: -7.454,
          lon: 110.44,
          accuracyM: 5,
          batteryPercent: 80,
          createdAtUtc: t0,
          receivedAtUtc: t0,
        ),
      );
      await db.close();

      db = openAppDatabase(file);
      final reopened = DriftSafetyRepository(db);
      final restored = await reopened.findSosEvent('sos-persist-1');
      expect(restored, isNotNull);
      expect(restored!.authorId, 'user-1');
      expect(restored.category, SosCategory.injury);

      final version =
          await db.customSelect('PRAGMA user_version').getSingle();
      expect(version.read<int>('user_version'), 2);
    } finally {
      await db.close();
      await dir.delete(recursive: true);
    }
  });
}
