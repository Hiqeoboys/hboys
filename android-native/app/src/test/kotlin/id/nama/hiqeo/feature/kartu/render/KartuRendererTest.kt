package id.nama.hiqeo.feature.kartu.render

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.net.Uri
import androidx.exifinterface.media.ExifInterface
import androidx.test.core.app.ApplicationProvider
import id.nama.hiqeo.feature.achievements.domain.BadgeTier
import id.nama.hiqeo.feature.achievements.domain.DualLayerStreakSummary
import id.nama.hiqeo.feature.achievements.domain.HIQEO_BADGE_BY_ID
import id.nama.hiqeo.feature.kartu.domain.HIKE_PRESETS
import id.nama.hiqeo.feature.kartu.domain.KartuData
import id.nama.hiqeo.feature.kartu.domain.KartuPreset
import id.nama.hiqeo.feature.kartu.domain.KartuProfilePoint
import id.nama.hiqeo.feature.kartu.domain.KartuRatio
import id.nama.hiqeo.feature.kartu.domain.KartuStyle
import id.nama.hiqeo.feature.kartu.domain.KartuSubject
import id.nama.hiqeo.feature.kartu.domain.NormalizedPoint
import id.nama.hiqeo.feature.kartu.domain.PhotoFrame
import id.nama.hiqeo.feature.kartu.domain.ShareCardAccountTier
import id.nama.hiqeo.feature.kartu.domain.StatsFrame
import id.nama.hiqeo.feature.kartu.render.presets.pointAlong
import java.io.File
import java.io.FileOutputStream
import java.time.Instant
import kotlin.math.abs
import kotlin.math.sin
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class KartuRendererTest {
    private val context = ApplicationProvider.getApplicationContext<Context>()
    private val full = KartuData(
        sessionId = "sess-render",
        startedAtUtc = Instant.parse("2026-12-19T01:30:00Z"),
        mountainName = "Gunung Merbabu via Selo",
        trailName = "Selo",
        distanceM = 12_400.0,
        movingSeconds = 8_280,
        elevationGainM = 680.0,
        maxElevationM = 3_145.0,
        route = List(60) { NormalizedPoint(0.1f + it * 0.013f, 0.85f - it * 0.011f + 0.08f * sin(it / 5f)) },
        profile = List(60) { KartuProfilePoint(it / 59.0, 1_830.0 + 1_300 * sin(it / 24.0)) },
        steps = 18_240,
        caloriesKcal = 912.0,
    )
    private val empty = full.copy(mountainName = null, trailName = null, distanceM = 0.0, movingSeconds = 0, elevationGainM = 0.0, maxElevationM = null, route = emptyList(), profile = emptyList(), steps = null, caloriesKcal = null)

    private fun render(data: KartuData, style: KartuStyle, photo: Bitmap? = null, scale: Float = SMALL, only: CardLayer? = null) =
        KartuRenderer.render(context, KartuSubject.Hike(data), style, ShareCardAccountTier.Free, photo, scale, only)

    /** Kiri merah, kanan biru, supaya posisi foto terbaca dari warnanya. */
    private fun splitPhoto() = Bitmap.createBitmap(400, 200, Bitmap.Config.ARGB_8888).also {
        val canvas = Canvas(it)
        canvas.drawColor(Color.RED)
        canvas.clipRect(200, 0, 400, 200)
        canvas.drawColor(Color.BLUE)
    }

    @Test
    fun semuaPresetTergambarBerbedaDiSemuaRasio() {
        for (ratio in KartuRatio.entries) {
            val (w, h) = ratio.size(null)
            val cards = HIKE_PRESETS.map { preset ->
                render(empty, KartuStyle(preset, ratio))
                render(full, KartuStyle(preset, ratio)).also {
                    assertEquals(w * SMALL, it.width.toFloat(), 1f)
                    assertEquals(h * SMALL, it.height.toFloat(), 1f)
                }
            }
            for (i in cards.indices) for (j in 0 until i) assertFalse("${HIKE_PRESETS[i]} = ${HIKE_PRESETS[j]}", cards[i].sameAs(cards[j]))
        }
        val export = render(full, KartuStyle(), scale = 1f)
        assertEquals(1080 to 1350, export.width to export.height)
    }

    /** Meniru pratinjau editor: lapis latar diam, lapis statistik digeser dan diskalakan sebagai gambar jadi. */
    private fun preview(style: KartuStyle, scale: Float): Bitmap {
        val card = render(full, style, scale = scale, only = CardLayer.Base)
        val stats = render(full, style, scale = scale, only = CardLayer.Stats)
        Canvas(card).apply {
            translate(style.stats.left(card.width.toFloat()), style.stats.top(card.height.toFloat()))
            scale(style.stats.scale, style.stats.scale)
            drawBitmap(stats, 0f, 0f, Paint(Paint.FILTER_BITMAP_FLAG))
        }
        return card
    }

    /** Selisih rata-rata per kanal, 0..255. */
    private fun difference(a: Bitmap, b: Bitmap): Double {
        fun pixels(image: Bitmap) = IntArray(image.width * image.height).also { image.getPixels(it, 0, image.width, 0, 0, image.width, image.height) }
        val left = pixels(a)
        val right = pixels(b)
        return left.indices.sumOf { i -> listOf(0, 8, 16).sumOf { abs((left[i] shr it and 0xFF) - (right[i] shr it and 0xFF)) } } / (left.size * 3.0)
    }

    @Test
    fun posisiSkalaDanWarnaStatistikSamaDiPratinjauDanEkspor() {
        val moved = StatsFrame(0.7f, 0.12f, -0.18f)
        for (preset in HIKE_PRESETS) {
            val style = KartuStyle(preset, ink = 0xFFFDE68A.toInt(), accent = 0xFF2DD4BF.toInt(), stats = moved)
            val exported = render(full, style, scale = PREVIEW)
            val gap = difference(preview(style, PREVIEW), exported)
            // Ambangnya jauh di bawah selisih bila posisinya tidak ikut diekspor.
            val unmoved = difference(render(full, style.copy(stats = StatsFrame()), scale = PREVIEW), exported)
            assertTrue("$preset berbeda $gap, tanpa geseran $unmoved", gap < 1.5 && unmoved > gap * 3)
        }
    }

    @Test
    fun warnaKustomBenarBenarTergambar() {
        val magenta = 0xFFE011D0.toInt()
        fun count(style: KartuStyle) = render(full, style, only = CardLayer.Stats).let { image ->
            var hits = 0
            for (x in 0 until image.width) for (y in 0 until image.height) if (image.getPixel(x, y) == magenta) hits++
            hits
        }
        for (preset in HIKE_PRESETS) {
            assertEquals("$preset", 0, count(KartuStyle(preset)))
            // Warna kertas ada di lapis latar, jadi preset matte diuji lewat warna teksnya.
            assertTrue("$preset", count(KartuStyle(preset, ink = magenta, accent = magenta)) > 0)
        }
    }

    @Test
    fun lapisAtasDitambahFotoSamaDenganEkspor() {
        val photo = splitPhoto()
        for (preset in HIKE_PRESETS) {
            val style = KartuStyle(preset, frame = PhotoFrame(1.4f, 0.4f, 0.5f))
            val overlay = render(full, style, photo, only = CardLayer.Base)
            Canvas(overlay).drawBitmap(render(full, style, photo, only = CardLayer.Stats), 0f, 0f, null)
            val exported = render(full, style, photo)
            // Warna foto hanya boleh datang dari lapis foto; lapis atas menyisakan tempat untuknya.
            assertFalse("$preset", overlay.sameAs(exported))
            val window = photoWindow(preset, overlay.width.toFloat(), overlay.height.toFloat())
            val pixels = IntArray(overlay.width * overlay.height).also { overlay.getPixels(it, 0, overlay.width, 0, 0, overlay.width, overlay.height) }
            assertTrue("$preset tidak menyisakan area foto", pixels.count { Color.alpha(it) < 250 } > window.width() * window.height() * 0.15f)
        }
    }

    @Test
    fun kartuLencanaDanStreakMengikutiDatanya() {
        fun card(subject: KartuSubject, ratio: KartuRatio) = KartuRenderer.render(context, subject, KartuStyle(subject.presets.single(), ratio), ShareCardAccountTier.Free, scale = SMALL)
        val now = Instant.parse("2026-12-21T05:00:00Z")
        val badges = BadgeTier.entries.map { tier -> KartuSubject.Badge(HIQEO_BADGE_BY_ID.values.first { it.tier == tier }) }
        val streaks = listOf(0, 7, 128).map { KartuSubject.Streak(DualLayerStreakSummary.empty(now).copy(weeklyCurrent = it, monthlyCurrent = it / 4)) }
        for (ratio in KartuRatio.entries) for (group in listOf(badges, streaks)) {
            val cards = group.map { card(it, ratio) }
            for (i in cards.indices) for (j in 0 until i) assertFalse("${group[i]} = ${group[j]}", cards[i].sameAs(cards[j]))
        }
    }

    @Test
    fun puncakDitempatkanMenurutPanjangRuteBukanIndeksTitik() {
        val route = listOf(NormalizedPoint(0f, 0f), NormalizedPoint(1f, 0f), NormalizedPoint(2f, 0f), NormalizedPoint(10f, 0f))
        assertEquals(5f, pointAlong(route, 0.5f).x, 0.001f)
        assertEquals(0f, pointAlong(route, 0f).x, 0.001f)
        assertEquals(10f, pointAlong(route, 1f).x, 0.001f)
        assertEquals("titik kembar tidak membagi nol", 1f, pointAlong(listOf(route[1], route[1]), 0.5f).x, 0.001f)
    }

    @Test
    fun menggeserFotoMengubahBagianYangTampil() {
        val photo = splitPhoto()
        fun middle(centerX: Float) = render(full, KartuStyle(KartuPreset.MattePrint, frame = PhotoFrame(2f, centerX, 0.5f)), photo).let { it.getPixel(it.width / 2, it.height / 2) }
        assertTrue(Color.red(middle(0f)) > 200 && Color.blue(middle(0f)) < 50)
        assertTrue(Color.blue(middle(1f)) > 200 && Color.red(middle(1f)) < 50)
    }

    @Test
    fun computeBackdropSampleSizeAmanUntukFotoBesarDanRotasiExif() {
        // 48 MP portrait (6000x8000): sample >= 4.
        assertTrue(computeBackdropSampleSize(6000, 8000) >= 4)
        // 12 MP landscape (4032x3024) normal: sample >= 2.
        assertEquals(2, computeBackdropSampleSize(4032, 3024))
        // 12 MP landscape dengan EXIF ROTATE_90 (jadi 3024x4032 portrait): target 1440x1440 -> sample 2.
        assertEquals(2, computeBackdropSampleSize(4032, 3024, orientation = ExifInterface.ORIENTATION_ROTATE_90))
        // Panorama ekstrem (16000x1200): tetap dibatasi agar sisi terpanjang <= 2880.
        val panoSample = computeBackdropSampleSize(16000, 1200)
        assertTrue(16000 / panoSample <= 1440 * 2)
        // Foto kecil tidak di-downsample.
        assertEquals(1, computeBackdropSampleSize(800, 600))
    }

    @Test
    fun decodeBackdropBitmapMembacaBerkasGambarDenganAman() = runBlocking {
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

    private companion object {
        const val SMALL = 0.2f
        const val PREVIEW = 0.4f
    }
}
