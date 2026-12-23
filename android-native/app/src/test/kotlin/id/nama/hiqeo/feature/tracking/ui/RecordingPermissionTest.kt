package id.nama.hiqeo.feature.tracking.ui

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class RecordingPermissionTest {
    private val granted = PermissionAnswer(granted = true, canAsk = false)
    private val denied = PermissionAnswer(granted = false, canAsk = true)
    private val blocked = PermissionAnswer(granted = false, canAsk = false)

    private fun dialog(location: PermissionAnswer = granted, locationOn: Boolean = true, steps: PermissionAnswer = granted, couldAskSteps: Boolean = false) =
        recordingDialog(location, locationOn, steps, couldAskSteps)

    @Test
    fun lokasiWajibDanPunyaJalanKeluarSendiri() {
        assertNull(dialog())
        assertEquals(RecordingDialog.LocationDenied, dialog(location = denied))
        assertEquals(RecordingDialog.LocationBlocked, dialog(location = blocked))
        assertEquals(RecordingDialog.LocationDisabled, dialog(locationOn = false))
        // Lokasi dibahas dulu; sensor langkah tidak relevan bila rekaman belum bisa dimulai.
        assertEquals(RecordingDialog.LocationBlocked, dialog(location = blocked, locationOn = false, steps = denied))
    }

    @Test
    fun penolakanLangkahDijelaskanHanyaSaatBaruTerjadi() {
        assertEquals(RecordingDialog.StepsDenied, dialog(steps = denied))
        assertEquals(RecordingDialog.StepsBlocked, dialog(steps = blocked, couldAskSteps = true))
        // Sudah ditolak permanen sejak lama: langsung merekam.
        assertNull(dialog(steps = blocked))
    }
}
