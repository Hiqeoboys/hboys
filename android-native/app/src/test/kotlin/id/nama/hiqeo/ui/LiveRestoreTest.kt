package id.nama.hiqeo.ui

import id.nama.hiqeo.feature.tracking.application.TrackingPhase
import id.nama.hiqeo.feature.tracking.application.TrackingUiState
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LiveRestoreTest {
    private val restore = LiveRestore()
    private val recording = TrackingUiState(phase = TrackingPhase.Recording)

    @Test
    fun membukaLiveSekaliSaja() {
        restore.onRecovered(TrackingUiState(phase = TrackingPhase.Preparing))
        assertTrue(restore.pending.value)
        restore.consume()
        // Pengguna pindah tab, lalu aplikasi kembali ke depan.
        restore.onRecovered(recording)
        assertFalse(restore.pending.value)
    }

    @Test
    fun sesiYangDimulaiBelakanganTidakMenarikPengguna() {
        restore.onRecovered(TrackingUiState())
        restore.onRecovered(recording)
        assertFalse(restore.pending.value)
    }

    @Test
    fun menungguSampaiGpsDanIzinSiap() {
        restore.onRecovered(TrackingUiState(notice = "Sesi aktif ditemukan."))
        assertFalse(restore.pending.value)
        restore.onRecovered(recording)
        assertTrue(restore.pending.value)
    }
}
