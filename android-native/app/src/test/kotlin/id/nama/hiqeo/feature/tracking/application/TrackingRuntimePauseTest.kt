package id.nama.hiqeo.feature.tracking.application

import id.nama.hiqeo.feature.tracking.FakeClock
import id.nama.hiqeo.feature.tracking.MemoryCheckpointStore
import id.nama.hiqeo.feature.tracking.domain.TrackingRuntimeUpdate
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionStatus
import id.nama.hiqeo.feature.tracking.inMemoryDb
import id.nama.hiqeo.feature.tracking.pointAt
import id.nama.hiqeo.feature.tracking.roomRepo
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.time.Duration
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

// Vektor uji dari app/test/unit/tracking_runtime_pause_test.dart.
@RunWith(RobolectricTestRunner::class)
class TrackingRuntimePauseTest {
    private class FakeLocation : TrackingLocationSource {
        val fixes = MutableSharedFlow<TrackPoint>(extraBufferCapacity = 16)
        var access = TrackingAccess.Granted

        override fun checkAccess() = access
        override fun positions(interval: Duration) = fixes
    }

    private object FakeBattery : BatteryReader {
        override fun levelPercent() = 80
        override fun isCharging() = false
    }

    private suspend fun until(condition: () -> Boolean) = withTimeout(5_000) {
        while (!condition()) delay(10)
    }

    @Test
    fun jedaMenghentikanTitikDanLanjutMelanjutkan() = runBlocking {
        val db = inMemoryDb()
        val repo = roomRepo(db)
        val recording = RecordingSession.startNew(repo, MemoryCheckpointStore(), FakeClock(), id = "sesi-jeda")
        val location = FakeLocation()
        val updates = CopyOnWriteArrayList<TrackingRuntimeUpdate>()
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        val runtime = TrackingRuntime(recording, location, FakeBattery, scope, { updates += it }, { fail(it.message) })

        runtime.start()
        assertFalse(runtime.isPaused)
        assertFalse(updates.last().isPaused)
        until { location.fixes.subscriptionCount.value > 0 }
        location.fixes.emit(pointAt(0))
        location.fixes.emit(pointAt(5))
        until { recording.pointCount >= 2 }
        val before = recording.pointCount

        runtime.pause()
        assertTrue(runtime.isPaused)
        assertTrue(updates.last().isPaused)
        assertEquals(0, location.fixes.subscriptionCount.value)
        location.fixes.emit(pointAt(10))
        delay(100)
        assertEquals(before, recording.pointCount)

        runtime.resume()
        assertFalse(runtime.isPaused)
        assertFalse(updates.last().isPaused)
        until { location.fixes.subscriptionCount.value > 0 }
        location.fixes.emit(pointAt(60))
        until { recording.pointCount > before }

        runtime.stop()
        assertEquals(TrackingSessionStatus.Completed, repo.findSession("sesi-jeda")!!.status)
        assertEquals(0, location.fixes.subscriptionCount.value)
        scope.cancel()
        db.close()
    }

    @Test
    fun izinDicabutSaatLanjutTidakMembuatCrash() = runBlocking {
        val db = inMemoryDb()
        val recording = RecordingSession.startNew(roomRepo(db), MemoryCheckpointStore(), FakeClock(), id = "sesi-izin")
        val location = FakeLocation()
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        val runtime = TrackingRuntime(recording, location, FakeBattery, scope, {}, {})
        runtime.start()
        runtime.pause()
        location.access = TrackingAccess.Denied
        try {
            runtime.resume()
            fail("resume harus menolak tanpa izin")
        } catch (e: TrackingAccessException) {
            assertEquals(TrackingAccess.Denied, e.access)
        }
        assertTrue(runtime.isPaused)
        runtime.stop()
        scope.cancel()
        db.close()
    }
}
