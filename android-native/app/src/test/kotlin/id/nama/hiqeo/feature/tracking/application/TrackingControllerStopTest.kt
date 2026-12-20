package id.nama.hiqeo.feature.tracking.application

import id.nama.hiqeo.data.db.HiqeoDatabase
import id.nama.hiqeo.feature.tracking.FakeClock
import id.nama.hiqeo.feature.tracking.MemoryCheckpointStore
import id.nama.hiqeo.feature.tracking.TRACK_T0
import id.nama.hiqeo.feature.tracking.data.RoomTrackingRepository
import id.nama.hiqeo.feature.tracking.domain.SHORT_SESSION_DISCARDED_MESSAGE
import id.nama.hiqeo.feature.tracking.domain.TrackingRuntimeUpdate
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionStatus
import id.nama.hiqeo.feature.tracking.inMemoryDb
import id.nama.hiqeo.feature.tracking.roomRepo
import id.nama.hiqeo.ui.glass.PowerProfile
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

// Vektor batas jarak dari app/test/unit/session_distance_validator_test.dart (alur TrackingController.stop).
@RunWith(RobolectricTestRunner::class)
class TrackingControllerStopTest {
    private lateinit var db: HiqeoDatabase
    private lateinit var repo: RoomTrackingRepository
    private val store = MemoryCheckpointStore()
    private var savedCallbacks = 0
    private var serviceStarts = 0
    private lateinit var controller: TrackingController

    private class FakeHost : TrackingSessionHost {
        var stopCalls = 0
        override val stepCount: Int? = null
        override suspend fun pause() = Unit
        override suspend fun resume() = Unit
        override suspend fun stop(): TrackingSession? {
            stopCalls++
            return null
        }
    }

    private fun newController(scope: CoroutineScope) = TrackingController(
        repository = repo,
        checkpointStore = store,
        currentUserId = { "u-min-dist-test" },
        startService = { serviceStarts++ },
        afterSessionSaved = { savedCallbacks++ },
        clock = FakeClock(TRACK_T0.plusSeconds(920)),
        scope = scope,
    )

    @Before
    fun setUp() {
        db = inMemoryDb()
        repo = roomRepo(db) { "u-min-dist-test" }
        controller = newController(CoroutineScope(Dispatchers.Unconfined))
    }

    @After
    fun tearDown() = db.close()

    private suspend fun record(id: String, activity: String, distanceM: Double): FakeHost {
        val session = TrackingSession(
            id = id,
            startedAtUtc = TRACK_T0,
            distanceM = distanceM,
            movingSeconds = 900,
            activityType = activity,
            mountainName = if (activity == TrackingSession.ACTIVITY_HIKING) "Gunung Manglayang" else null,
        )
        repo.saveSession(session)
        val host = FakeHost()
        controller.start(activity, null, null)
        controller.attachHost(host, emptyList())
        controller.onRuntimeUpdate(TrackingRuntimeUpdate(session, null, 12, PowerProfile.Normal, null, isPaused = false))
        return host
    }

    @Test
    fun hiking1000mDanJogging499mDibuang() = runBlocking {
        val hikeHost = record("hike-short-1000", TrackingSession.ACTIVITY_HIKING, 1000.0)
        assertEquals(TrackingStopOutcome.DiscardedTooShort, controller.stop(reachedSummit = true))
        assertEquals(1, hikeHost.stopCalls)
        assertEquals(TrackingPhase.Idle, controller.state.value.phase)
        assertEquals(SHORT_SESSION_DISCARDED_MESSAGE, controller.state.value.notice)
        assertNull(repo.findSession("hike-short-1000"))

        record("jog-short-499", TrackingSession.ACTIVITY_JOGGING, 499.0)
        assertEquals(TrackingStopOutcome.DiscardedTooShort, controller.stop())
        assertTrue(repo.pendingSyncSessions(includeFailed = true).isEmpty())
        assertEquals(0, savedCallbacks)
    }

    @Test
    fun jogging500mDanHiking1001mDisimpanDanMasukAntrean() = runBlocking {
        record("jog-valid-500", TrackingSession.ACTIVITY_JOGGING, 500.0)
        assertEquals(TrackingStopOutcome.Saved, controller.stop())
        controller.reset()
        record("hike-valid-1001", TrackingSession.ACTIVITY_HIKING, 1001.0)
        assertEquals(TrackingStopOutcome.Saved, controller.stop())

        val jog = repo.findSession("jog-valid-500")!!
        assertEquals(TrackingSessionStatus.Completed, jog.status)
        assertTrue(!jog.localUuid.isNullOrBlank())
        assertEquals("u-min-dist-test", jog.ownerUserId)
        assertEquals(TrackingSession.SYNC_PENDING, jog.syncStatus)
        assertNull(jog.mountainName)
        assertEquals(setOf("jog-valid-500", "hike-valid-1001"), repo.pendingSyncSessions().map { it.id }.toSet())
        assertEquals(2, savedCallbacks)
        assertNull(store.value)
    }

    @Test
    fun stopTanpaServiceDiabaikan() = runBlocking {
        assertEquals(TrackingStopOutcome.Ignored, controller.stop())
    }

    private val timeoutMs = TrackingController.SERVICE_ATTACH_TIMEOUT.inWholeMilliseconds

    @Test
    fun startTanpaHostDikirimUlangSekaliLaluError() = runTest {
        controller = newController(backgroundScope)
        controller.start(TrackingSession.ACTIVITY_JOGGING, null, null)
        assertEquals(1, serviceStarts)
        // Instance lama sempat membaca permintaan lalu mati sebelum attach: permintaan tidak hilang.
        assertNotNull(controller.pendingStartRequest())

        advanceTimeBy(timeoutMs + 1)
        runCurrent()
        assertEquals(2, serviceStarts)
        assertEquals(TrackingPhase.Preparing, controller.state.value.phase)
        assertNotNull(controller.pendingStartRequest())

        advanceTimeBy(timeoutMs + 1)
        runCurrent()
        assertEquals(2, serviceStarts)
        assertEquals(TrackingPhase.Error, controller.state.value.phase)
        assertNotNull(controller.state.value.error)
        assertNull(controller.pendingStartRequest())

        // Error tidak aktif: Start bisa ditekan lagi.
        controller.start(TrackingSession.ACTIVITY_JOGGING, null, null)
        assertEquals(3, serviceStarts)
        assertEquals(TrackingPhase.Preparing, controller.state.value.phase)
    }

    @Test
    fun hostLamaYangBerhentiTidakMenimpaStartBaru() = runTest {
        controller = newController(backgroundScope)
        val old = record("jog-short-100", TrackingSession.ACTIVITY_JOGGING, 100.0)
        assertEquals(TrackingStopOutcome.DiscardedTooShort, controller.stop())

        // Start ditekan sebelum onDestroy instance lama sempat berjalan.
        controller.start(TrackingSession.ACTIVITY_JOGGING, null, null)
        val startsAfterTap = serviceStarts
        controller.detachHost(old)
        assertEquals(TrackingPhase.Preparing, controller.state.value.phase)
        assertNull(controller.state.value.notice)
        assertEquals(TrackingSession.ACTIVITY_JOGGING, controller.pendingStartRequest()?.first)

        controller.attachHost(FakeHost(), emptyList())
        assertNull(controller.pendingStartRequest())
        advanceTimeBy(3 * timeoutMs)
        runCurrent()
        assertEquals(startsAfterTap, serviceStarts)
        assertEquals(TrackingPhase.Preparing, controller.state.value.phase)
    }

    @Test
    fun startServiceDitolakSistemLangsungError() = runTest {
        controller = TrackingController(
            repository = repo,
            checkpointStore = store,
            currentUserId = { null },
            startService = { throw IllegalStateException("ForegroundServiceStartNotAllowedException") },
            afterSessionSaved = {},
            scope = backgroundScope,
        )
        controller.start(TrackingSession.ACTIVITY_JOGGING, null, null)
        assertEquals(TrackingPhase.Error, controller.state.value.phase)
        assertNull(controller.pendingStartRequest())
    }
}
