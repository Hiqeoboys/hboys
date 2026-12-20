package id.nama.hiqeo.data.db

import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import java.time.Instant
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class HiqeoDatabaseTest {
    private lateinit var db: HiqeoDatabase

    @Before
    fun open() {
        db = Room.inMemoryDatabaseBuilder(ApplicationProvider.getApplicationContext(), HiqeoDatabase::class.java)
            .allowMainThreadQueries()
            .build()
    }

    @After
    fun close() = db.close()

    @Test
    fun tablesAndIndexesMatchDriftSchema() {
        assertEquals(
            setOf(
                "id", "started_at_utc", "ended_at_utc", "group_id", "trail_id", "distance_m",
                "moving_seconds", "elevation_gain_m", "elevation_loss_m", "status",
            ),
            columns("sessions"),
        )
        assertEquals(
            setOf("id", "session_id", "lat", "lon", "altitude_m", "accuracy_m", "speed_mps", "recorded_at_utc"),
            columns("track_points"),
        )
        assertEquals(
            setOf(
                "id", "author_id", "group_id", "category_code", "lat", "lon", "accuracy_m", "battery_percent",
                "created_at_utc", "received_at_utc", "status", "cancelled_at_utc",
            ),
            columns("sos_events"),
        )
        assertEquals(
            setOf("id", "user_id", "name", "phone_e164", "channel", "consent_status", "consent_at_utc", "created_at_utc"),
            columns("emergency_contacts"),
        )
        assertTrue("sessions_started" in indexes("sessions"))
        assertTrue("track_points_session_time" in indexes("track_points"))
        assertTrue("sos_status_created" in indexes("sos_events"))
        assertTrue("contacts_user" in indexes("emergency_contacts"))
    }

    @Test
    fun defaultsMatchDrift() {
        val sql = db.openHelper.writableDatabase
        sql.execSQL("INSERT INTO sessions (id, started_at_utc) VALUES ('s1', '2026-12-20T01:00:00.000Z')")
        sql.execSQL("INSERT INTO emergency_contacts (id, user_id, name, phone_e164, created_at_utc) VALUES ('c1', 'u1', 'Ibu', '+6281234567890', '2026-12-20T01:00:00.000Z')")
        sql.query("SELECT status, distance_m, moving_seconds FROM sessions").use {
            it.moveToFirst()
            assertEquals("active", it.getString(0))
            assertEquals(0.0, it.getDouble(1), 0.0)
            assertEquals(0, it.getInt(2))
        }
        sql.query("SELECT channel, consent_status FROM emergency_contacts").use {
            it.moveToFirst()
            assertEquals("sms", it.getString(0))
            assertEquals("pending", it.getString(1))
        }
    }

    @Test
    fun deletingSessionCascadesToTrackPoints() {
        val sql = db.openHelper.writableDatabase
        sql.execSQL("INSERT INTO sessions (id, started_at_utc) VALUES ('s1', '2026-12-20T01:00:00.000Z')")
        sql.execSQL(
            "INSERT INTO track_points (session_id, lat, lon, accuracy_m, recorded_at_utc) " +
                "VALUES ('s1', -6.9, 107.6, 5.0, '2026-12-20T01:00:01.000Z')",
        )
        sql.execSQL("DELETE FROM sessions WHERE id = 's1'")
        sql.query("SELECT COUNT(*) FROM track_points").use {
            it.moveToFirst()
            assertEquals(0, it.getInt(0))
        }
    }

    @Test
    fun instantsUseDriftIsoTextWithFixedMillis() {
        val converters = Converters()
        assertEquals("2026-12-20T01:02:03.000Z", converters.fromInstant(Instant.parse("2026-12-20T01:02:03Z")))
        assertEquals(Instant.parse("2026-12-20T01:02:03.123Z"), converters.toInstant("2026-12-20T01:02:03.123Z"))
        // Drift menulis mikrodetik bila ada.
        assertEquals(Instant.parse("2026-12-20T01:02:03.123456Z"), converters.toInstant("2026-12-20T01:02:03.123456Z"))
        val earlier = converters.fromInstant(Instant.parse("2026-12-20T01:02:03Z"))!!
        val later = converters.fromInstant(Instant.parse("2026-12-20T01:02:03.500Z"))!!
        assertTrue("urutan teks harus kronologis", earlier < later)
    }

    @Test
    fun entitiesEnforceDriftCheckConstraints() {
        val now = Instant.now()
        assertThrows(IllegalArgumentException::class.java) { SessionEntity("s", now, distanceM = -1.0) }
        assertThrows(IllegalArgumentException::class.java) { SessionEntity("s", now, status = "paused") }
        assertThrows(IllegalArgumentException::class.java) {
            TrackPointEntity(sessionId = "s", lat = 91.0, lon = 0.0, accuracyM = 5.0, recordedAtUtc = now)
        }
        assertThrows(IllegalArgumentException::class.java) {
            SosEventEntity("e", "u", categoryCode = 1, lat = 0.0, lon = 181.0, createdAtUtc = now, receivedAtUtc = now)
        }
        assertThrows(IllegalArgumentException::class.java) {
            SosEventEntity("e", "u", categoryCode = 1, lat = 0.0, lon = 0.0, createdAtUtc = now, receivedAtUtc = now, status = "sent")
        }
        assertThrows(IllegalArgumentException::class.java) {
            EmergencyContactEntity("c", "u", "Ibu", phoneE164 = "+6281", createdAtUtc = now)
        }
        assertThrows(IllegalArgumentException::class.java) {
            EmergencyContactEntity("c", "u", "Ibu", phoneE164 = "+6281234567890", channel = "email", createdAtUtc = now)
        }
    }

    private fun columns(table: String): Set<String> =
        db.openHelper.writableDatabase.query("PRAGMA table_info($table)").use { c ->
            buildSet { while (c.moveToNext()) add(c.getString(c.getColumnIndexOrThrow("name"))) }
        }

    private fun indexes(table: String): Set<String> =
        db.openHelper.writableDatabase.query("PRAGMA index_list($table)").use { c ->
            buildSet { while (c.moveToNext()) add(c.getString(c.getColumnIndexOrThrow("name"))) }
        }
}
