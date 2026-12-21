package id.nama.hiqeo.feature.tracking.application

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SessionSignalsTest {
    private var now = 0L
    private var online = true
    private val signals = SessionSignals(elapsedMs = { now }, isOnline = { online })

    private fun tick(seconds: Int, paused: Boolean = false, descent: Boolean = false) {
        now += seconds * 1000L
        signals.onUpdate(paused, descent)
    }

    @Test
    fun jedaTidakDihitungDanOfflineMengikutiSampel15Detik() {
        signals.reset(offlineMapDownloaded = true)
        online = false
        signals.onUpdate(paused = false, descentActive = false) // Sampel pertama: offline.
        tick(10)
        online = true
        tick(5) // Sampel kedua (15 detik): online, 5 detik ini masih terhitung offline.
        tick(10)
        tick(30, paused = true)
        tick(5, descent = true)
        assertEquals(30, signals.activeSecondsOrNull)
        assertEquals(15, signals.offlineSeconds)
        assertEquals(5, signals.backtrackingSeconds)
        assertTrue(signals.offlineMapDownloaded)
    }

    @Test
    fun sesiDipulihkanTidakPunyaJamAktif() {
        signals.reset(offlineMapDownloaded = false, recovered = true)
        signals.onUpdate(paused = false, descentActive = false)
        tick(60)
        assertNull(signals.activeSecondsOrNull)
        signals.reset(offlineMapDownloaded = false)
        assertNull(signals.activeSecondsOrNull) // Nol berarti tidak ada data, bukan 0 detik.
    }
}
