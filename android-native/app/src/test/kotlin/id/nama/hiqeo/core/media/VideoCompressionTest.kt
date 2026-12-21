package id.nama.hiqeo.core.media

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Port `wave_e_ui_sorting_media_viewer_test.dart`: profil 1080p untuk HD pendek, 720p adaptif ≤ 25 MB. */
class VideoCompressionTest {
    @Test
    fun hdPendekMemakai1080pDanPanjangTurunKe720p() {
        val shortHd = computeVideoCompressionProfile(durationSec = 20, sourceWidth = 1920, sourceHeight = 1080)
        assertEquals(1080, shortHd.targetShortSidePx)
        assertEquals(3_800_000, shortHd.targetVideoBitrateBps)
        assertEquals(25 * 1024 * 1024, shortHd.maxBytes)

        val longHd = computeVideoCompressionProfile(durationSec = 60, sourceWidth = 1920, sourceHeight = 1080)
        assertEquals(720, longHd.targetShortSidePx)
        assertTrue(longHd.targetVideoBitrateBps in 2_500_000..4_000_000)
        assertEquals(3_000_000, longHd.targetVideoBitrateBps)
    }

    @Test
    fun tanpaDimensiDanDurasiDiLuarBatas() {
        // Tanpa dimensi sumber dianggap 720p; durasi dijepit 1–60 detik.
        assertEquals(720, computeVideoCompressionProfile(durationSec = 5).targetShortSidePx)
        assertEquals(computeVideoCompressionProfile(60, 1080, 1920), computeVideoCompressionProfile(600, 1080, 1920))
        assertEquals(computeVideoCompressionProfile(1, 1080, 1920), computeVideoCompressionProfile(0, 1080, 1920))
        // Sumber potret 1080×1920: sisi pendek 1080 tetap HD.
        assertEquals(1080, computeVideoCompressionProfile(10, 1080, 1920).targetShortSidePx)
        assertEquals(720, computeVideoCompressionProfile(10, 640, 360).targetShortSidePx)
    }
}
