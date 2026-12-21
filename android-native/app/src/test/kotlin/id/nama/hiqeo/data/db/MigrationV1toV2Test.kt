package id.nama.hiqeo.data.db

import android.database.sqlite.SQLiteDatabase
import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import java.io.File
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
 * Membangun DB v1 dari skema ekspor nyata (`schemas/.../1.json`), mengisi data, lalu membukanya dengan Room v2.
 * Room memvalidasi seluruh skema v2 saat dibuka, jadi migrasi yang tidak cocok langsung gagal di sini.
 */
@RunWith(RobolectricTestRunner::class)
class MigrationV1toV2Test {
    private fun createV1(file: File) {
        val schema = Json.parseToJsonElement(File("schemas/id.nama.hiqeo.data.db.HiqeoDatabase/1.json").readText()).jsonObject["database"]!!.jsonObject
        assertEquals(1, schema["version"]!!.jsonPrimitive.content.toInt())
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
            db.execSQL("INSERT INTO sessions (id, started_at_utc) VALUES ('sesi-aktif', '2026-06-02T01:00:00.000Z')")
            db.execSQL(
                "INSERT INTO track_points (session_id, lat, lon, altitude_m, accuracy_m, speed_mps, recorded_at_utc) " +
                    "VALUES ('sesi-lama', -7.45, 110.43, 1600.0, 5.0, 1.1, '2026-06-01T01:00:00.000Z')",
            )
            db.execSQL(
                "INSERT INTO track_points (session_id, lat, lon, accuracy_m, recorded_at_utc) " +
                    "VALUES ('sesi-lama', -7.451, 110.431, 6.0, '2026-06-01T01:00:10.000Z')",
            )
            db.version = 1
        }
    }

    @Test
    fun migrasiMempertahankanSessionsDanTrackPoints() = runBlocking {
        val context = ApplicationProvider.getApplicationContext<android.content.Context>()
        val file = context.getDatabasePath("migration-test.db").apply {
            parentFile?.mkdirs()
            delete()
        }
        createV1(file)

        val db = Room.databaseBuilder(context, HiqeoDatabase::class.java, file.absolutePath)
            .addMigrations(HiqeoDatabase.MIGRATION_1_2, HiqeoDatabase.MIGRATION_2_3, HiqeoDatabase.MIGRATION_3_4)
            .allowMainThreadQueries()
            .build()
        try {
            val dao = db.trackingDao()
            val lama = dao.sessionById("sesi-lama")!!
            assertEquals("merbabu_suwanting", lama.trailId)
            assertEquals(5400.5, lama.distanceM, 0.0)
            assertEquals(14400, lama.movingSeconds)
            assertEquals("completed", lama.status)
            assertEquals("2026-06-01T06:00:00Z", lama.endedAtUtc.toString())
            assertEquals("active", dao.sessionById("sesi-aktif")!!.status)

            val points = dao.points("sesi-lama")
            assertEquals(2, points.size)
            assertEquals(1600.0, points[0].altitudeM!!, 0.0)
            assertNull(points[1].altitudeM)

            // Tabel baru kosong dan bisa dipakai; baris lama tanpa metadata dibaca dengan default drift.
            assertNull(dao.metadata("sesi-lama"))
            dao.upsertMetadata(SessionMetadataEntity(sessionId = "sesi-lama", reachedSummit = true))
            assertEquals(true, dao.metadata("sesi-lama")!!.reachedSummit)
            assertEquals(2, dao.points("sesi-lama").size)
        } finally {
            db.close()
            file.delete()
        }
    }
}
