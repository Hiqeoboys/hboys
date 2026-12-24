package id.nama.hiqeo.feature.recap.data

import java.io.File
import java.io.IOException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class RecapVideoExporterTest {
    @get:Rule
    val folder = TemporaryFolder()

    @Test
    fun berkasSetengahJadiDihapusSaatDibatalkanAtauGagal() = runBlocking {
        val cancelled = File(folder.root, "batal.mp4")
        val started = CompletableDeferred<Unit>()
        val job = launch {
            cancelled.writeOrDelete {
                it.writeText("separuh")
                started.complete(Unit)
                awaitCancellation()
            }
        }
        started.await()
        assertTrue(cancelled.exists())
        job.cancelAndJoin()
        assertFalse(cancelled.exists())

        val failed = File(folder.root, "gagal.mp4")
        runCatching { failed.writeOrDelete { it.writeText("separuh"); throw IOException("penuh") } }
        assertFalse(failed.exists())

        val done = File(folder.root, "jadi.mp4")
        done.writeOrDelete { it.writeText("utuh") }
        assertEquals("utuh", done.readText())
    }

    @Test
    fun bagianVideoTepatDiFramePertamaDanTerakhir() {
        val last = VIDEO_MS / 1000 * VIDEO_FPS - 1
        assertEquals(0f, videoFraction(0))
        assertEquals(1f, videoFraction(last * 1_000_000L / VIDEO_FPS), 1e-5f)
        assertEquals(1f, videoFraction(VIDEO_MS * 1000))
    }
}
