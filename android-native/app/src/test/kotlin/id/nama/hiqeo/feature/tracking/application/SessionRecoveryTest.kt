package id.nama.hiqeo.feature.tracking.application

import id.nama.hiqeo.data.db.HiqeoDatabase
import id.nama.hiqeo.feature.tracking.FakeClock
import id.nama.hiqeo.feature.tracking.MemoryCheckpointStore
import id.nama.hiqeo.feature.tracking.TRACK_T0
import id.nama.hiqeo.feature.tracking.data.RoomTrackingRepository
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionStatus
import id.nama.hiqeo.feature.tracking.inMemoryDb
import id.nama.hiqeo.feature.tracking.pointAt
import id.nama.hiqeo.feature.tracking.roomRepo
import java.time.Duration
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

// Vektor uji dari app/test/unit/session_recovery_test.dart.
@RunWith(RobolectricTestRunner::class)
class SessionRecoveryTest {
    private lateinit var db: HiqeoDatabase
    private lateinit var repo: RoomTrackingRepository
    private val store = MemoryCheckpointStore()
    private val clock = FakeClock()

    @Before
    fun setUp() {
        db = inMemoryDb()
        repo = roomRepo(db)
    }

    @After
    fun tearDown() = db.close()

    private fun recovery() = SessionRecovery(repo, store)

    @Test
    fun memulihkanSesiAktifDanMelanjutkanMetrik() = runBlocking {
        val recording = RecordingSession.startNew(repo, store, clock, trailId = "jalur-a", id = "sesi-1")
        for (s in 0L..60L step 5) recording.onFix(pointAt(s))
        val beforeKill = recording.snapshot!!
        assertEquals(13, recording.pointCount)
        assertEquals(72.0, beforeKill.distanceM, 2.0)

        val recovered = recovery().recoverActive()
        assertNotNull(recovered)
        assertEquals("sesi-1", recovered!!.session.id)
        assertEquals("jalur-a", recovered.session.trailId)
        assertEquals(13, recovered.points.size)
        assertEquals(beforeKill.distanceM, recovered.lastSnapshot!!.distanceM, 0.001)
        assertEquals(beforeKill.movingTime.seconds, recovered.lastSnapshot!!.movingTime.seconds)

        val resumed = RecordingSession.resume(repo, store, recovered, clock)
        val next = resumed.onFix(pointAt(65))
        assertTrue(next!!.distanceM > beforeKill.distanceM)
        assertEquals(14, repo.points("sesi-1").size)
    }

    @Test
    fun menyimpanTitikDiterimaDanMenolakTitikBuruk() = runBlocking {
        val recording = RecordingSession.startNew(repo, store, clock, id = "sesi-2")
        recording.onFix(pointAt(0))
        assertNull(recording.onFix(pointAt(5, accuracy = 90.0)))
        assertEquals(0.0, repo.findSession("sesi-2")!!.distanceM, 0.0)
        assertEquals(1, repo.points("sesi-2").size)
    }

    @Test
    fun sesiSelesaiTidakDipulihkan() = runBlocking {
        val recording = RecordingSession.startNew(repo, store, clock, id = "sesi-3")
        recording.onFix(pointAt(0))
        clock.now = TRACK_T0.plus(Duration.ofMinutes(5))
        val finished = recording.finish()
        assertEquals(TrackingSessionStatus.Completed, finished.status)
        assertEquals(TRACK_T0.plus(Duration.ofMinutes(5)), finished.endedAtUtc)
        assertNull(recovery().recoverActive())
        assertEquals(TrackingSessionStatus.Completed, repo.findSession("sesi-3")!!.status)
    }

    @Test
    fun memulihkanSesiTanpaTitik() = runBlocking {
        repo.saveSession(TrackingSession(id = "sesi-4", startedAtUtc = TRACK_T0, groupId = "g1"))
        val recovered = recovery().recoverActive()!!
        assertTrue(recovered.points.isEmpty())
        assertNull(recovered.lastSnapshot)
        val resumed = RecordingSession.resume(repo, store, recovered, clock)
        assertEquals(0.0, resumed.onFix(pointAt(0))!!.distanceM, 0.0)
        assertEquals(1, repo.points("sesi-4").size)
    }

    @Test
    fun memilihSesiAktifTerbaru() = runBlocking {
        repo.saveSession(TrackingSession(id = "lama", startedAtUtc = TRACK_T0))
        repo.saveSession(TrackingSession(id = "baru", startedAtUtc = TRACK_T0.plusSeconds(60)))
        repo.saveSession(TrackingSession(id = "selesai", startedAtUtc = TRACK_T0.plusSeconds(120), status = TrackingSessionStatus.Completed))
        assertEquals("baru", recovery().recoverActive()!!.session.id)
    }

    @Test
    fun titikTersimpanDiputarUlangTanpaDitolak() = runBlocking {
        val recording = RecordingSession.startNew(repo, store, clock, id = "sesi-5")
        for (s in 0L..30L step 5) recording.onFix(pointAt(s))
        val before = recording.snapshot!!
        val recovered = recovery().recoverActive()!!
        assertEquals(before.distanceM, recovered.lastSnapshot!!.distanceM, 0.001)
        assertEquals(before.gainM, recovered.lastSnapshot!!.gainM, 0.001)
    }

    @Test
    fun jedaTersimpanDiCheckpointDanBertahanSaatPulih() = runBlocking {
        val recording = RecordingSession.startNew(repo, store, clock, id = "sesi-jeda")
        recording.onFix(pointAt(0))
        clock.now = TRACK_T0.plusSeconds(30)
        recording.pauseRecording(clock())
        val recovered = recovery().recoverActive()!!
        assertTrue(recovered.checkpoint.isPaused)
        assertEquals(30_000L, recovered.checkpoint.activeDurationMs)
    }
}
