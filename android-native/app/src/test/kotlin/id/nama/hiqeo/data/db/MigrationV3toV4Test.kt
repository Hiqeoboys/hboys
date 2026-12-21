package id.nama.hiqeo.data.db

import android.database.sqlite.SQLiteDatabase
import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import java.io.File
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/**
 * DB v3 dibangun dari skema ekspor nyata (`3.json`) dan diisi data di keenam tabel, lalu dibuka dengan Room v4.
 * Room memvalidasi skema v4 saat dibuka; tes ini juga mencocokkan kolom hasil migrasi dengan `4.json`.
 */
@RunWith(RobolectricTestRunner::class)
class MigrationV3toV4Test {
    private fun schema(version: Int): JsonObject =
        Json.parseToJsonElement(File("schemas/id.nama.hiqeo.data.db.HiqeoDatabase/$version.json").readText()).jsonObject["database"]!!.jsonObject

    private fun createV3(file: File) {
        val schema = schema(3)
        assertEquals(3, schema["version"]!!.jsonPrimitive.content.toInt())
        SQLiteDatabase.openOrCreateDatabase(file, null).use { db ->
            for (entity in schema["entities"]!!.jsonArray.map { it.jsonObject }) {
                val table = entity["tableName"]!!.jsonPrimitive.content
                db.execSQL(entity["createSql"]!!.jsonPrimitive.content.replace("\${TABLE_NAME}", table))
                entity["indices"]?.jsonArray?.forEach { db.execSQL(it.jsonObject["createSql"]!!.jsonPrimitive.content.replace("\${TABLE_NAME}", table)) }
            }
            schema["setupQueries"]!!.jsonArray.forEach { db.execSQL(it.jsonPrimitive.content) }
            db.execSQL(
                "INSERT INTO sessions (id, started_at_utc, ended_at_utc, trail_id, distance_m, moving_seconds, elevation_gain_m, elevation_loss_m, status) " +
                    "VALUES ('sesi-lama', '2026-06-01T01:00:00.000Z', '2026-06-01T06:00:00.000Z', 'merbabu_suwanting', 5400.5, 14400, 1200.0, 300.0, 'completed')",
            )
            db.execSQL(
                "INSERT INTO track_points (session_id, lat, lon, altitude_m, accuracy_m, speed_mps, recorded_at_utc) " +
                    "VALUES ('sesi-lama', -7.45, 110.43, 1600.0, 5.0, 1.1, '2026-06-01T01:00:00.000Z')",
            )
            db.execSQL(
                "INSERT INTO session_metadata (session_id, reached_summit, mountain_name, owner_user_id, offline_map_downloaded, backtracking_seconds) " +
                    "VALUES ('sesi-lama', 1, 'Gunung Merbabu', 'u-1', 1, 720)",
            )
            db.execSQL(
                "INSERT INTO sos_events (id, author_id, category_code, lat, lon, accuracy_m, battery_percent, created_at_utc, received_at_utc) " +
                    "VALUES ('sos-lama', 'u-1', 1, -7.454, 110.44, 12, 45, '2026-06-01T03:00:00.000Z', '2026-06-01T03:00:00.000Z')",
            )
            db.execSQL(
                "INSERT INTO sos_sync_queue (sos_id, action, payload_json, queued_at_utc, attempts) " +
                    "VALUES ('sos-lama', 'activate', '{\"id\":\"sos-lama\"}', '2026-06-01T03:00:01.000Z', 2)",
            )
            db.execSQL(
                "INSERT INTO emergency_contacts (id, user_id, name, phone_e164, channel, consent_status, created_at_utc) " +
                    "VALUES ('kontak-1', 'u-1', 'Ibu', '+6281234567890', 'whatsapp', 'granted', '2026-05-01T00:00:00.000Z')",
            )
            db.version = 3
        }
    }

    @Test
    fun migrasiMempertahankanDataDanCocokDenganSkemaV4() = runBlocking {
        val context = ApplicationProvider.getApplicationContext<android.content.Context>()
        val file = context.getDatabasePath("migration-v4-test.db").apply {
            parentFile?.mkdirs()
            delete()
        }
        createV3(file)

        val db = Room.databaseBuilder(context, HiqeoDatabase::class.java, file.absolutePath)
            .addMigrations(HiqeoDatabase.MIGRATION_1_2, HiqeoDatabase.MIGRATION_2_3, HiqeoDatabase.MIGRATION_3_4)
            .allowMainThreadQueries()
            .build()
        try {
            val tracking = db.trackingDao()
            assertEquals(5400.5, tracking.sessionById("sesi-lama")!!.distanceM, 0.0)
            assertEquals(1, tracking.points("sesi-lama").size)
            val meta = tracking.metadata("sesi-lama")!!
            assertEquals("Gunung Merbabu", meta.mountainName)
            assertTrue(meta.offlineMapDownloaded)
            assertEquals(720, meta.backtrackingSeconds)

            val safety = db.safetyDao()
            assertEquals(45, safety.sosEvent("sos-lama")!!.batteryPercent)
            assertEquals(2, safety.queueItem("sos-lama")!!.attempts)
            assertEquals(listOf("Ibu"), safety.contacts("u-1").map { it.name })

            // Kolom tiap tabel sama dengan skema ekspor v4 (nama, tipe, NOT NULL, default).
            val sql = db.openHelper.readableDatabase
            for (entity in schema(4)["entities"]!!.jsonArray.map { it.jsonObject }) {
                val table = entity["tableName"]!!.jsonPrimitive.content
                val expected = entity["fields"]!!.jsonArray.map { it.jsonObject }.associate { f ->
                    f["columnName"]!!.jsonPrimitive.content to listOf(
                        f["affinity"]!!.jsonPrimitive.content,
                        f["notNull"]?.jsonPrimitive?.content ?: "false", // Room menghilangkan notNull=false dari ekspor.
                        f["defaultValue"]?.jsonPrimitive?.content,
                    )
                }
                val actual = mutableMapOf<String, List<String?>>()
                sql.query("PRAGMA table_info(`$table`)").use { c ->
                    while (c.moveToNext()) {
                        actual[c.getString(1)] = listOf(c.getString(2), (c.getInt(3) == 1).toString(), c.getString(4))
                    }
                }
                assertEquals("Skema $table", expected, actual)
            }

            // Tabel baru kosong dan bisa dipakai.
            assertEquals(0, safety.hiqeoContacts("u-1").size)
            safety.upsertHiqeoContact(LocalHiqeoEmergencyContactEntity("c-1", "u-1", "u-2", "rani", "Rani", createdAtUtcMillis = 1_000L))
            assertEquals("pending", safety.hiqeoContacts("u-1").single().consentStatus)
        } finally {
            db.close()
            file.delete()
        }
    }
}
