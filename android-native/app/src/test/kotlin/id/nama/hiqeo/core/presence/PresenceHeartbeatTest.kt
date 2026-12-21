package id.nama.hiqeo.core.presence

import id.nama.hiqeo.core.network.ApiException
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Port `wave1_backend_cache_presence_test.dart`: "throttles rapid pings unless force=true and stops timer cleanly". */
@OptIn(ExperimentalCoroutinesApi::class)
class PresenceHeartbeatTest {
    @Test
    fun pingBeruntunDibatasiKecualiForce() = runTest {
        var pings = 0
        val heartbeat = PresenceHeartbeat(ping = { pings++ }, scope = backgroundScope, now = { testScheduler.currentTime })
        assertTrue(heartbeat.pingNow())
        assertFalse(heartbeat.pingNow())
        assertTrue(heartbeat.pingNow(force = true))
        assertEquals(2, pings)
        advanceTimeBy(30_001)
        assertTrue(heartbeat.pingNow())
        assertEquals(3, pings)
    }

    @Test
    fun timerTiap150DetikDanBerhentiBersih() = runTest {
        var pings = 0
        val heartbeat = PresenceHeartbeat(ping = { pings++ }, scope = backgroundScope, now = { testScheduler.currentTime })
        heartbeat.start()
        heartbeat.start()
        runCurrent()
        assertEquals(1, pings)
        advanceTimeBy(150_000)
        runCurrent()
        assertEquals(2, pings)
        heartbeat.stop()
        assertFalse(heartbeat.isStarted)
        advanceTimeBy(600_000)
        runCurrent()
        assertEquals(2, pings)
    }

    @Test
    fun galatJaringanTidakMenghitungSebagaiPing() = runTest {
        var fail = true
        var pings = 0
        val heartbeat = PresenceHeartbeat(
            ping = { if (fail) throw ApiException(0, "NETWORK_UNREACHABLE", "offline") else pings++ },
            scope = backgroundScope,
            now = { testScheduler.currentTime },
        )
        assertFalse(heartbeat.pingNow())
        fail = false
        // Ping gagal tidak memulai jeda 30 detik.
        assertTrue(heartbeat.pingNow())
        assertEquals(1, pings)
    }
}
