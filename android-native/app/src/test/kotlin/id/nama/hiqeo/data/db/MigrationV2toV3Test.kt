package id.nama.hiqeo.data.db

import android.database.sqlite.SQLiteDatabase
import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import java.io.File
import java.time.Instant
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/**
 * DB v2 dibangun dari skema ekspor nyata (`schemas/.../2.json`) dan diisi data di kelima tabel, lalu dibuka dengan Room v3.
 * Room memvalidasi seluruh skema v3 saat dibuka, jadi `MIGRATION_2_3` yang tidak cocok langsung gagal di sini.
 */
@RunWith(RobolectricTestRunner::class)
class MigrationV2toV3Test {
    private fun createV2(file: File) {
        val schema = Json.parseToJsonElement(File("schemas/id.nama.hiqeo.data.db.HiqeoDatabase/2.json").readText()).jsonObject["database"]!!.jsonObject
        assertEquals(2, schema["version"]!!.jsonPrimitive.content.toInt())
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
            db.execSQL("INSERT INTO session_metadata (session_id, reached_summit, mountain_name) VALUES ('sesi-lama', 1, 'Gunung Merbabu')")
            db.execSQL(
                "INSERT INTO sos_events (id, author_id, category_code, lat, lon, accuracy_m, battery_percent, created_at_utc, received_at_utc) " +
                    "VALUES ('sos-lama', 'u-1', 1, -7.454, 110.44, 12, 45, '2026-06-01T03:00:00.000Z', '2026-06-01T03:00:00.000Z')",
            )
            db.execSQL(
                "INSERT INTO emergency_contacts (id, user_id, name, phone_e164, channel, consent_status, created_at_utc) " +
                    "VALUES ('kontak-1', 'u-1', 'Ibu', '+6281234567890', 'whatsapp', 'granted', '2026-05-01T00:00:00.000Z')",
            )
            db.version = 2
        }
    }

    @Test
    fun migrasiMempertahankanDataDanMenambahAntreanSos() = runBlocking {
        val context = ApplicationProvider.getApplicationContext<android.content.Context>()
        val file = context.getDatabasePath("migration-v3-test.db").apply {
            parentFile?.mkdirs()
            delete()
        }
        createV2(file)

        val db = Room.databaseBuilder(context, HiqeoDatabase::class.java, file.absolutePath)
            .addMigrations(HiqeoDatabase.MIGRATION_1_2, HiqeoDatabase.MIGRATION_2_3, HiqeoDatabase.MIGRATION_3_4)
            .allowMainThreadQueries()
            .build()
        try {
            val tracking = db.trackingDao()
            assertEquals(5400.5, tracking.sessionById("sesi-lama")!!.distanceM, 0.0)
            assertEquals(1, tracking.points("sesi-lama").size)
            assertEquals("Gunung Merbabu", tracking.metadata("sesi-lama")!!.mountainName)

            val safety = db.safetyDao()
            val sos = safety.sosEvent("sos-lama")!!
            assertEquals("active", sos.status)
            assertEquals(45, sos.batteryPercent)
            assertEquals(listOf("Ibu"), safety.contacts("u-1").map { it.name })

            // Antrean baru kosong, bisa dipakai, dan ikut terhapus bersama sos_events (FK cascade).
            assertNull(safety.queueItem("sos-lama"))
            safety.upsertQueue(SosSyncQueueEntity("sos-lama", SosSyncQueueEntity.ACTION_ACTIVATE, "{}", Instant.parse("2026-06-01T03:00:01Z")))
            assertEquals(0, safety.queueItem("sos-lama")!!.attempts)
            db.openHelper.writableDatabase.execSQL("DELETE FROM sos_events WHERE id = 'sos-lama'")
            assertNull(safety.queueItem("sos-lama"))
        } finally {
            db.close()
            file.delete()
        }
    }
}
