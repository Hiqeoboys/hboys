package id.nama.hiqeo.ui.components

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Aturan `SnackbarEffect` tanpa Compose: pesan dikosongkan saat tampil. */
@OptIn(ExperimentalCoroutinesApi::class)
class ShowEachTest {
    @Test
    fun pesanSamaMunculLagiDanPengosonganTidakMenutupSnackbar() = runTest {
        val message = MutableStateFlow<String?>(null)
        val shown = mutableListOf<String>()
        var closed = 0
        backgroundScope.launch {
            showEach(message, { message.value = null }) {
                shown += it
                try {
                    awaitCancellation()
                } finally {
                    closed++
                }
            }
        }
        message.value = "Tidak ada koneksi internet."
        runCurrent()
        assertEquals(listOf("Tidak ada koneksi internet."), shown)
        // Sudah kosong selagi snackbar masih tampil, jadi layar yang dibuat ulang tidak menampilkannya lagi.
        assertNull(message.value)
        assertEquals(0, closed)

        message.value = "Tidak ada koneksi internet."
        runCurrent()
        assertEquals(2, shown.size)
        assertEquals(1, closed)
        assertNull(message.value)
    }
}
