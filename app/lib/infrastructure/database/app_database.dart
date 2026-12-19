import 'package:drift/drift.dart';

part 'app_database.g.dart';

@DataClassName('SessionRow')
@TableIndex(name: 'sessions_started', columns: {#startedAtUtc})
class Sessions extends Table {
  TextColumn get id => text()();
  DateTimeColumn get startedAtUtc => dateTime()();
  DateTimeColumn get endedAtUtc => dateTime().nullable()();
  TextColumn get groupId => text().nullable()();
  TextColumn get trailId => text().nullable()();
  RealColumn get distanceM => real().withDefault(const Constant(0.0))();
  IntColumn get movingSeconds => integer().withDefault(const Constant(0))();
  RealColumn get elevationGainM => real().withDefault(const Constant(0.0))();
  RealColumn get elevationLossM => real().withDefault(const Constant(0.0))();
  TextColumn get status => text().withDefault(const Constant('active'))();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<String> get customConstraints => [
        'CHECK (distance_m >= 0)',
        'CHECK (moving_seconds >= 0)',
        'CHECK (elevation_gain_m >= 0)',
        'CHECK (elevation_loss_m >= 0)',
        "CHECK (status IN ('active', 'completed'))",
      ];
}

@DataClassName('TrackPointRow')
@TableIndex(
  name: 'track_points_session_time',
  columns: {#sessionId, #recordedAtUtc},
)
class TrackPoints extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get sessionId =>
      text().references(Sessions, #id, onDelete: KeyAction.cascade)();
  RealColumn get lat => real()();
  RealColumn get lon => real()();
  RealColumn get altitudeM => real().nullable()();
  RealColumn get accuracyM => real()();
  RealColumn get speedMps => real().nullable()();
  DateTimeColumn get recordedAtUtc => dateTime()();

  @override
  List<String> get customConstraints => [
        'CHECK (lat BETWEEN -90 AND 90)',
        'CHECK (lon BETWEEN -180 AND 180)',
      ];
}

@DataClassName('SosEventRow')
@TableIndex(name: 'sos_status_created', columns: {#status, #createdAtUtc})
class SosEvents extends Table {
  TextColumn get id => text()();
  TextColumn get authorId => text()();
  TextColumn get groupId => text().nullable()();
  IntColumn get categoryCode => integer()();
  RealColumn get lat => real()();
  RealColumn get lon => real()();
  IntColumn get accuracyM => integer().nullable()();
  IntColumn get batteryPercent => integer().nullable()();
  DateTimeColumn get createdAtUtc => dateTime()();
  DateTimeColumn get receivedAtUtc => dateTime()();
  TextColumn get status => text().withDefault(const Constant('active'))();
  DateTimeColumn get cancelledAtUtc => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<String> get customConstraints => [
        'CHECK (lat BETWEEN -90 AND 90)',
        'CHECK (lon BETWEEN -180 AND 180)',
        "CHECK (status IN ('active', 'cancelled', 'resolved'))",
      ];
}

@DataClassName('ContactRow')
@TableIndex(name: 'contacts_user', columns: {#userId})
class EmergencyContacts extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text()();
  TextColumn get name => text().withLength(min: 1)();
  TextColumn get phoneE164 => text().withLength(min: 9, max: 16)();
  TextColumn get channel => text().withDefault(const Constant('sms'))();
  TextColumn get consentStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get consentAtUtc => dateTime().nullable()();
  DateTimeColumn get createdAtUtc => dateTime()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<String> get customConstraints => [
        "CHECK (channel IN ('sms', 'whatsapp'))",
        "CHECK (consent_status IN ('pending', 'granted', 'revoked'))",
      ];
}

@DriftDatabase(
  tables: [
    TrackPoints,
    Sessions,
    SosEvents,
    EmergencyContacts,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            // Bangun ulang `sos_events` tanpa foreign key `REFERENCES groups(id)`
            // agar penyisipan SOS tetap valid setelah tabel `groups` dihapus.
            final existingSos = await customSelect(
              "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'sos_events'",
            ).getSingleOrNull();
            if (existingSos != null) {
              await customStatement('''
                CREATE TABLE sos_events_v2 (
                  id TEXT NOT NULL PRIMARY KEY,
                  author_id TEXT NOT NULL,
                  group_id TEXT,
                  category_code INTEGER NOT NULL,
                  lat REAL NOT NULL,
                  lon REAL NOT NULL,
                  accuracy_m INTEGER,
                  battery_percent INTEGER,
                  created_at_utc INTEGER NOT NULL,
                  received_at_utc INTEGER NOT NULL,
                  status TEXT NOT NULL DEFAULT 'active',
                  cancelled_at_utc INTEGER,
                  CHECK (lat BETWEEN -90 AND 90),
                  CHECK (lon BETWEEN -180 AND 180),
                  CHECK (status IN ('active', 'cancelled', 'resolved'))
                )
              ''');
              await customStatement('''
                INSERT INTO sos_events_v2 (
                  id, author_id, group_id, category_code, lat, lon,
                  accuracy_m, battery_percent, created_at_utc, received_at_utc,
                  status, cancelled_at_utc
                )
                SELECT
                  id, author_id, group_id, category_code, lat, lon,
                  accuracy_m, battery_percent, created_at_utc, received_at_utc,
                  status, cancelled_at_utc
                FROM sos_events
              ''');
              await customStatement('DROP TABLE sos_events');
              await customStatement(
                'ALTER TABLE sos_events_v2 RENAME TO sos_events',
              );
              await customStatement(
                'CREATE INDEX IF NOT EXISTS sos_status_created '
                'ON sos_events (status, created_at_utc)',
              );
            }

            // Hapus seluruh tabel grup chat & Hiqeo Mesh (anak sebelum induk).
            const legacyTables = <String>[
              'local_group_messages',
              'local_member_locations',
              'cached_group_members',
              'cached_invitations',
              'cached_remote_groups',
              'local_mesh_acks',
              'members',
              'invitations',
              'media',
              'messages',
              'outbox',
              'groups',
            ];
            for (final table in legacyTables) {
              await customStatement('DROP TABLE IF EXISTS $table');
            }
          }
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA busy_timeout = 5000');
          await customStatement('PRAGMA journal_mode = WAL');
          await customStatement('PRAGMA synchronous = NORMAL');
          await customStatement('PRAGMA foreign_keys = ON');

          await customStatement('''
            CREATE TABLE IF NOT EXISTS cached_public_profiles (
              user_id TEXT PRIMARY KEY,
              username TEXT,
              full_name TEXT,
              avatar_url TEXT,
              last_seen_at TEXT,
              is_official INTEGER NOT NULL DEFAULT 0,
              has_plus_rim INTEGER,
              plus_plan_id TEXT,
              updated_at INTEGER NOT NULL
            )
          ''');
          final cachedPubCols =
              await customSelect('PRAGMA table_info(cached_public_profiles)')
                  .get();
          final existingPubColNames =
              cachedPubCols.map((row) => row.read<String>('name')).toSet();
          if (!existingPubColNames.contains('is_official')) {
            await customStatement(
              'ALTER TABLE cached_public_profiles ADD COLUMN is_official INTEGER NOT NULL DEFAULT 0',
            );
          }
          if (!existingPubColNames.contains('has_plus_rim')) {
            await customStatement(
              'ALTER TABLE cached_public_profiles ADD COLUMN has_plus_rim INTEGER',
            );
          }
          if (!existingPubColNames.contains('plus_plan_id')) {
            await customStatement(
              'ALTER TABLE cached_public_profiles ADD COLUMN plus_plan_id TEXT',
            );
          }

          await customStatement('''
            CREATE TABLE IF NOT EXISTS cached_user_profiles (
              user_id TEXT PRIMARY KEY,
              username TEXT,
              display_name TEXT,
              avatar_url TEXT,
              local_avatar_path TEXT,
              email TEXT,
              birth_date TEXT,
              public_key TEXT,
              username_changed_at TEXT,
              is_profile_complete INTEGER NOT NULL DEFAULT 0,
              is_plus INTEGER NOT NULL DEFAULT 0,
              plus_plan_id TEXT,
              plus_started_at TEXT,
              plus_expires_at TEXT,
              is_official INTEGER NOT NULL DEFAULT 0,
              updated_at INTEGER NOT NULL
            )
          ''');
          final cachedUserCols =
              await customSelect('PRAGMA table_info(cached_user_profiles)')
                  .get();
          final existingUserColNames =
              cachedUserCols.map((row) => row.read<String>('name')).toSet();
          if (!existingUserColNames.contains('plus_started_at')) {
            await customStatement(
              'ALTER TABLE cached_user_profiles ADD COLUMN plus_started_at TEXT',
            );
          }
          if (!existingUserColNames.contains('is_official')) {
            await customStatement(
              'ALTER TABLE cached_user_profiles ADD COLUMN is_official INTEGER NOT NULL DEFAULT 0',
            );
          }
          if (!existingUserColNames.contains('birth_date')) {
            await customStatement(
              'ALTER TABLE cached_user_profiles ADD COLUMN birth_date TEXT',
            );
          }

          await customStatement('''
            CREATE TABLE IF NOT EXISTS session_metadata (
              session_id TEXT PRIMARY KEY,
              reached_summit INTEGER NOT NULL DEFAULT 0,
              mountain_name TEXT,
              trail_name TEXT,
              activity_type TEXT NOT NULL DEFAULT 'hiking',
              owner_user_id TEXT,
              local_uuid TEXT,
              sync_status TEXT NOT NULL DEFAULT 'pending',
              synced_at_utc INTEGER,
              mountain_id TEXT,
              max_elevation_m REAL,
              calories_kcal REAL,
              steps INTEGER,
              trail_distance_m REAL,
              start_distance_m REAL,
              summit_distance_m REAL,
              start_tolerance_m REAL,
              summit_tolerance_m REAL,
              leaderboard_eligible INTEGER NOT NULL DEFAULT 0,
              source TEXT NOT NULL DEFAULT 'hiqeo',
              offline_map_downloaded INTEGER NOT NULL DEFAULT 0,
              offline_duration_seconds INTEGER NOT NULL DEFAULT 0,
              backtracking_seconds INTEGER NOT NULL DEFAULT 0,
              monotonic_moving_seconds INTEGER
            )
          ''');
          final metaCols =
              await customSelect('PRAGMA table_info(session_metadata)').get();
          final metaColNames = <String>{
            for (final row in metaCols) row.read<String>('name'),
          };
          if (!metaColNames.contains('activity_type')) {
            await customStatement(
              "ALTER TABLE session_metadata ADD COLUMN activity_type TEXT NOT NULL DEFAULT 'hiking'",
            );
          }
          if (!metaColNames.contains('owner_user_id')) {
            try {
              await customStatement(
                'ALTER TABLE session_metadata ADD COLUMN owner_user_id TEXT',
              );
            } catch (_) {}
          }
          if (!metaColNames.contains('local_uuid')) {
            try {
              await customStatement(
                'ALTER TABLE session_metadata ADD COLUMN local_uuid TEXT',
              );
            } catch (_) {}
          }
          if (!metaColNames.contains('sync_status')) {
            try {
              await customStatement(
                "ALTER TABLE session_metadata ADD COLUMN sync_status TEXT NOT NULL DEFAULT 'pending'",
              );
            } catch (_) {}
          }
          if (!metaColNames.contains('synced_at_utc')) {
            try {
              await customStatement(
                'ALTER TABLE session_metadata ADD COLUMN synced_at_utc INTEGER',
              );
            } catch (_) {}
          }
          if (!metaColNames.contains('mountain_id')) {
            try {
              await customStatement(
                'ALTER TABLE session_metadata ADD COLUMN mountain_id TEXT',
              );
            } catch (_) {}
          }
          if (!metaColNames.contains('max_elevation_m')) {
            try {
              await customStatement(
                'ALTER TABLE session_metadata ADD COLUMN max_elevation_m REAL',
              );
            } catch (_) {}
          }
          if (!metaColNames.contains('calories_kcal')) {
            try {
              await customStatement(
                'ALTER TABLE session_metadata ADD COLUMN calories_kcal REAL',
              );
            } catch (_) {}
          }
          if (!metaColNames.contains('steps')) {
            try {
              await customStatement(
                'ALTER TABLE session_metadata ADD COLUMN steps INTEGER',
              );
            } catch (_) {}
          }
          for (final colDef in const <String>[
            'trail_distance_m REAL',
            'start_distance_m REAL',
            'summit_distance_m REAL',
            'start_tolerance_m REAL',
            'summit_tolerance_m REAL',
            'leaderboard_eligible INTEGER NOT NULL DEFAULT 0',
            "source TEXT NOT NULL DEFAULT 'hiqeo'",
            'offline_map_downloaded INTEGER NOT NULL DEFAULT 0',
            'offline_duration_seconds INTEGER NOT NULL DEFAULT 0',
            'backtracking_seconds INTEGER NOT NULL DEFAULT 0',
            'monotonic_moving_seconds INTEGER',
          ]) {
            final colName = colDef.split(' ').first;
            if (!metaColNames.contains(colName)) {
              try {
                await customStatement(
                  'ALTER TABLE session_metadata ADD COLUMN $colDef',
                );
              } catch (_) {}
            }
          }
          try {
            await customStatement(
              'CREATE INDEX IF NOT EXISTS idx_session_metadata_owner ON session_metadata (owner_user_id)',
            );
            await customStatement(
              'CREATE INDEX IF NOT EXISTS idx_session_metadata_sync ON session_metadata (sync_status)',
            );
          } catch (_) {}

          await customStatement('''
            CREATE TABLE IF NOT EXISTS local_hiqeo_emergency_contacts (
              id TEXT PRIMARY KEY,
              user_id TEXT NOT NULL,
              contact_user_id TEXT NOT NULL,
              contact_username TEXT NOT NULL,
              display_name TEXT NOT NULL,
              consent_status TEXT NOT NULL DEFAULT 'pending',
              consent_at_utc INTEGER,
              created_at_utc INTEGER NOT NULL
            )
          ''');

          await customStatement('''
            CREATE TABLE IF NOT EXISTS cached_mountain_trail_guides (
              trail_id TEXT PRIMARY KEY,
              mountain_name TEXT NOT NULL,
              route_name TEXT NOT NULL,
              gpx_filename TEXT NOT NULL,
              distance_km REAL,
              max_elevation_m INTEGER,
              elevation_gain_m INTEGER,
              estimated_ascent_minutes INTEGER,
              estimated_descent_minutes INTEGER,
              waypoint_names_json TEXT NOT NULL DEFAULT '[]',
              gpx_synced_at TEXT,
              trail_status TEXT NOT NULL DEFAULT 'open',
              trail_status_note TEXT,
              difficulty_level TEXT,
              beginner_friendly INTEGER,
              htm_estimate TEXT,
              htm_note TEXT,
              booking_type TEXT,
              booking_url TEXT,
              booking_label TEXT,
              guide_policy TEXT,
              requirements_json TEXT NOT NULL DEFAULT '[]',
              water_source_info TEXT,
              facilities_info TEXT,
              safety_notes TEXT,
              verified_at TEXT,
              updated_at TEXT,
              cached_at INTEGER NOT NULL,
              is_from_server INTEGER NOT NULL DEFAULT 1
            )
          ''');
        },
      );
}
