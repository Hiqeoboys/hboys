package id.nama.hiqeo.feature.safety.ui

import androidx.compose.ui.graphics.luminance
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SosBackActionTest {
    /** Back hanya boleh langsung menutup layar saat tidak ada SOS yang berjalan. */
    @Test
    fun backTidakPernahMenutupLayarDiamDiamSaatSosBerjalan() {
        assertEquals(SosBackAction.Leave, sosBackAction(SosPhase.Idle))
        assertEquals(SosBackAction.Confirm, sosBackAction(SosPhase.Countdown))
        assertEquals(SosBackAction.Confirm, sosBackAction(SosPhase.Sending))
        assertEquals(SosBackAction.Confirm, sosBackAction(SosPhase.Active))
        assertEquals(SosBackAction.LeaveWhenDone, sosBackAction(SosPhase.Cancelling))
        assertEquals(listOf(SosPhase.Idle), SosPhase.entries.filter { sosBackAction(it) == SosBackAction.Leave })
    }

    /** Pil SOS Lacak Live dan pil status SOS: teks putih minimal 4,5:1 di kedua tema. */
    @Test
    fun teksPutihDiAtasMerahSosLolosAA() {
        assertTrue(1.05 / (SOS_RED.luminance() + 0.05) >= 4.5)
    }
}
