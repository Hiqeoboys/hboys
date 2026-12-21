package id.nama.hiqeo.data.db

import androidx.room.Database
import androidx.room.RoomDatabase
import androidx.room.TypeConverters
import androidx.room.migration.Migration
import androidx.sqlite.db.SupportSQLiteDatabase

/** DAO ditambahkan di fase yang memakai tabelnya (tracking Fase 3, SOS dan kontak Fase 4, kontak akun Hiqeo Fase 5). */
@Database(
    entities = [
        SessionEntity::class,
        TrackPointEntity::class,
        SosEventEntity::class,
        EmergencyContactEntity::class,
        SessionMetadataEntity::class,
        SosSyncQueueEntity::class,
        LocalHiqeoEmergencyContactEntity::class,
    ],
    version = 4,
    exportSchema = true,
)
@TypeConverters(Converters::class)
abstract class HiqeoDatabase : RoomDatabase() {
    abstract fun trackingDao(): TrackingDao
    abstract fun safetyDao(): SafetyDao

    companion object {
        /** v1 ke v2: tambah `session_metadata`. Tabel lain tidak disentuh, jadi sesi dan titik tetap utuh. */
        val MIGRATION_1_2 = object : Migration(1, 2) {
            override fun migrate(db: SupportSQLiteDatabase) {
                db.execSQL(
                    "CREATE TABLE IF NOT EXISTS `session_metadata` (`session_id` TEXT NOT NULL, " +
                        "`reached_summit` INTEGER NOT NULL DEFAULT 0, `mountain_name` TEXT, `trail_name` TEXT, " +
                        "`activity_type` TEXT NOT NULL DEFAULT 'hiking', `owner_user_id` TEXT, `local_uuid` TEXT, " +
                        "`sync_status` TEXT NOT NULL DEFAULT 'pending', `synced_at_utc` INTEGER, `mountain_id` TEXT, " +
                        "`max_elevation_m` REAL, `calories_kcal` REAL, `steps` INTEGER, `trail_distance_m` REAL, " +
                        "`start_distance_m` REAL, `summit_distance_m` REAL, `start_tolerance_m` REAL, " +
                        "`summit_tolerance_m` REAL, `leaderboard_eligible` INTEGER NOT NULL DEFAULT 0, " +
                        "`source` TEXT NOT NULL DEFAULT 'hiqeo', `offline_map_downloaded` INTEGER NOT NULL DEFAULT 0, " +
                        "`offline_duration_seconds` INTEGER NOT NULL DEFAULT 0, " +
                        "`backtracking_seconds` INTEGER NOT NULL DEFAULT 0, `monotonic_moving_seconds` INTEGER, " +
                        "PRIMARY KEY(`session_id`))",
                )
                db.execSQL("CREATE INDEX IF NOT EXISTS `idx_session_metadata_owner` ON `session_metadata` (`owner_user_id`)")
                db.execSQL("CREATE INDEX IF NOT EXISTS `idx_session_metadata_sync` ON `session_metadata` (`sync_status`)")
            }
        }

        /** v2 ke v3: tambah `sos_sync_queue`. `sos_events` dan `emergency_contacts` tidak diubah. */
        val MIGRATION_2_3 = object : Migration(2, 3) {
            override fun migrate(db: SupportSQLiteDatabase) {
                db.execSQL(
                    "CREATE TABLE IF NOT EXISTS `sos_sync_queue` (`sos_id` TEXT NOT NULL, `action` TEXT NOT NULL, " +
                        "`payload_json` TEXT NOT NULL, `queued_at_utc` TEXT NOT NULL, `attempts` INTEGER NOT NULL DEFAULT 0, " +
                        "PRIMARY KEY(`sos_id`), FOREIGN KEY(`sos_id`) REFERENCES `sos_events`(`id`) ON UPDATE NO ACTION ON DELETE CASCADE )",
                )
            }
        }

        /** v3 ke v4: tambah `local_hiqeo_emergency_contacts`. Tabel lain tidak disentuh. */
        val MIGRATION_3_4 = object : Migration(3, 4) {
            override fun migrate(db: SupportSQLiteDatabase) {
                db.execSQL(
                    "CREATE TABLE IF NOT EXISTS `local_hiqeo_emergency_contacts` (`id` TEXT NOT NULL, `user_id` TEXT NOT NULL, " +
                        "`contact_user_id` TEXT NOT NULL, `contact_username` TEXT NOT NULL, `display_name` TEXT NOT NULL, " +
                        "`consent_status` TEXT NOT NULL DEFAULT 'pending', `consent_at_utc` INTEGER, `created_at_utc` INTEGER NOT NULL, " +
                        "PRIMARY KEY(`id`))",
                )
            }
        }
    }
}
