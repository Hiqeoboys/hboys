package id.nama.hiqeo.feature.kartu.render

import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import androidx.exifinterface.media.ExifInterface
import androidx.test.core.app.ApplicationProvider
import id.nama.hiqeo.feature.kartu.domain.KartuData
import id.nama.hiqeo.feature.kartu.domain.KartuPreset
import id.nama.hiqeo.feature.kartu.domain.NormalizedPoint
import id.nama.hiqeo.feature.kartu.domain.ShareCardAccountTier
import java.io.File
import java.io.FileOutputStream
import java.time.Instant
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class KartuRendererTest {
    private fun sampleData(withRoute: Boolean) = KartuData(
        sessionId = "sess-render",
        startedAtUtc = Instant.parse("2026-12-19T01:30:00Z"),
        mountainName = "Gunung Merbabu via Selo",
        trailName = "Selo",
        distanceM = 12_400.0,
        movingSeconds = 8_280,
        elevationGainM = 680.0,
        maxElevationM = 3_145.0,
        route = if (withRoute) {
            listOf(
                NormalizedPoint(0.12f, 0.85f),
                NormalizedPoint(0.35f, 0.62f),
                NormalizedPoint(0.60f, 0.44f),
                NormalizedPoint(0.86f, 0.18f),
            )
        } else {
            emptyList()
        },
    )

    @Test
    fun keempatPresetMenghasilkanBitmap1080x1350() {
        val data = sampleData(withRoute = true)
        val backdrop = Bitmap.createBitmap(640, 480, Bitmap.Config.ARGB_8888)
        try {
            for (preset in KartuPreset.entries) {
                for (tier in listOf(ShareCardAccountTier.Free, ShareCardAccountTier.Annual)) {
                    val plain = KartuRenderer.render(data, preset, tier)
                    assertEquals(KARTU_WIDTH, plain.width)
                    assertEquals(KARTU_HEIGHT, plain.height)
                    assertEquals(Bitmap.Config.ARGB_8888, plain.config)
                    plain.recycle()

                    val withPhoto = KartuRenderer.render(data, preset, tier, backdrop = backdrop)
                    assertEquals(KARTU_WIDTH, withPhoto.width)
                    assertEquals(KARTU_HEIGHT, withPhoto.height)
                    withPhoto.recycle()
                }
            }
        } finally {
            backdrop.recycle()
        }
    }

    @Test
    fun sesiTanpaTitikRuteTidakCrashDiSemuaPreset() {
        val emptyData = sampleData(withRoute = false)
        for (preset in KartuPreset.entries) {
            val bitmap = KartuRenderer.render(emptyData, preset, ShareCardAccountTier.Anon)
            assertEquals(KARTU_WIDTH, bitmap.width)
            assertEquals(KARTU_HEIGHT, bitmap.height)
            bitmap.recycle()
        }
    }

    @Test
    fun computeBackdropSampleSizeAmanUntukFotoBesarDanRotasiExif() {
        // 48 MP portrait (6000x8000): sample >= 4.
        assertTrue(computeBackdropSampleSize(6000, 8000) >= 4)
        // 12 MP landscape (4032x3024) normal: sample >= 2.
        assertEquals(2, computeBackdropSampleSize(4032, 3024))
        // 12 MP landscape dengan EXIF ROTATE_90 (jadi 3024x4032 portrait): target 1080x1350 -> sample 2.
        assertEquals(2, computeBackdropSampleSize(4032, 3024, orientation = ExifInterface.ORIENTATION_ROTATE_90))
        // Panorama ekstrem (16000x1200): tetap dibatasi agar sisi terpanjang <= 2700.
        val panoSample = computeBackdropSampleSize(16000, 1200)
        assertTrue(16000 / panoSample <= KARTU_HEIGHT * 2)
        // Foto kecil tidak di-downsample.
        assertEquals(1, computeBackdropSampleSize(800, 600))
    }

    @Test
    fun decodeBackdropBitmapMembacaBerkasGambarDenganAman() = runBlocking {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val file = File(context.cacheDir, "test_backdrop.png")
        val src = Bitmap.createBitmap(200, 100, Bitmap.Config.ARGB_8888)
        FileOutputStream(file).use { out ->
            src.compress(Bitmap.CompressFormat.PNG, 100, out)
        }
        src.recycle()
        try {
            val decoded = decodeBackdropBitmap(context, Uri.fromFile(file))
            assertTrue(decoded.width > 0 && decoded.height > 0)
            decoded.recycle()
        } finally {
            file.delete()
        }
    }
}
