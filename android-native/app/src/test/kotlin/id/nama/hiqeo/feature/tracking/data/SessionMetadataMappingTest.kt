package id.nama.hiqeo.feature.tracking.data

import id.nama.hiqeo.data.db.SessionMetadataEntity
import id.nama.hiqeo.feature.tracking.MemoryCheckpointStore
import id.nama.hiqeo.feature.tracking.TRACK_T0
import id.nama.hiqeo.feature.tracking.domain.TrackingPauseInterval
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionCheckpoint
import id.nama.hiqeo.testDataStore
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class SessionMetadataMappingTest {
    @get:Rule
    val tmp = TemporaryFolder()

    @Test
    fun mergeMengikutiOnConflictDrift() {
        val existing = SessionMetadataEntity(
            sessionId = "s",
            reachedSummit = true,
            mountainName = "Gunung Merbabu",
            localUuid = "uuid-lama",
            maxElevationM = 3100.0,
            leaderboardEligible = true,
            offlineDurationSeconds = 50,
        )
        val incoming = SessionMetadataEntity(sessionId = "s", localUuid = "uuid-baru", maxElevationM = 2900.0, syncStatus = "synced", offlineDurationSeconds = 10)
        val merged = mergeMetadata(existing, incoming)
        assertTrue(merged.reachedSummit)
        assertEquals("Gunung Merbabu", merged.mountainName)
        assertEquals("uuid-lama", merged.localUuid)
        assertEquals(3100.0, merged.maxElevationM!!, 0.0)
        assertEquals("synced", merged.syncStatus)
        assertTrue(merged.leaderboardEligible)
        assertEquals(50, merged.offlineDurationSeconds)

        val jog = mergeMetadata(existing, incoming.copy(activityType = TrackingSession.ACTIVITY_JOGGING))
        assertFalse(jog.reachedSummit)
        assertNull(jog.mountainName)
        assertNull(jog.maxElevationM)
        assertFalse(jog.leaderboardEligible)
        assertEquals(TrackingSession.ACTIVITY_JOGGING, jog.activityType)
    }

    @Test
    fun ownerKosongDiisiPemilikAktif() {
        val meta = TrackingSession(id = "s", startedAtUtc = TRACK_T0, ownerUserId = "  ").toIncomingMetadata("u-1")
        assertEquals("u-1", meta.ownerUserId)
        assertNull(normalizeOwner("  "))
    }

    @Test
    fun checkpointJsonPulangPergiDanDataStore() = runBlocking {
        val cp = TrackingSessionCheckpoint.start("sesi-1", "hiking", TRACK_T0.toEpochMilli(), "u-1")
            .pauseAt(TRACK_T0.toEpochMilli() + 30_000)
            .resumeAt(TRACK_T0.toEpochMilli() + 90_000)
        assertEquals(listOf(TrackingPauseInterval(TRACK_T0.toEpochMilli() + 30_000, TRACK_T0.toEpochMilli() + 90_000)), cp.pauseIntervals)
        assertEquals(cp, TrackingSessionCheckpoint.fromJson(cp.toJson()))
        assertNull(TrackingSessionCheckpoint.fromJson("{bukan json"))

        val store = DataStoreCheckpointStore(testDataStore(tmp.newFolder()))
        store.save(cp)
        assertEquals(cp, store.load("sesi-1"))
        assertNull(store.load("sesi-lain"))
        store.clear("sesi-lain")
        assertEquals(cp, store.load(null))
        store.clear("sesi-1")
        assertNull(store.load(null))
        // Pemalsu memori dipakai tes lain; pastikan perilakunya sama dengan DataStore.
        val memory = MemoryCheckpointStore().apply { save(cp) }
        assertNull(memory.load("sesi-lain"))
    }
}
