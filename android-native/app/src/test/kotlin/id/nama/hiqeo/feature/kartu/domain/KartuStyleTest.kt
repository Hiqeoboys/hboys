package id.nama.hiqeo.feature.kartu.domain

import id.nama.hiqeo.feature.achievements.domain.HIQEO_BADGE_BY_ID
import java.time.Instant
import kotlin.math.abs
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class KartuStyleTest {
    private val hike = KartuSubject.Hike(KartuData("s", Instant.EPOCH, "Gunung Merbabu", null, 12_400.0, 8_280, 680.0))
    private val badge = KartuSubject.Badge(HIQEO_BADGE_BY_ID.values.first())

    @Test
    fun rasioMenjagaSisiPendek1080DanMembatasiFotoPanorama() {
        assertEquals(1080 to 1350, KartuRatio.Portrait.size(null))
        assertEquals(1080 to 1920, KartuRatio.Story.size(null))
        assertEquals(1080 to 1080, KartuRatio.Square.size(null))
        assertEquals(1920 to 1080, KartuRatio.Wide.size(null))
        // "Asli" mengikuti foto, dibatasi 0,45..2,2, dan kembali ke 4:5 tanpa foto.
        assertEquals(1440 to 1080, KartuRatio.Original.size(4f / 3f))
        assertEquals(2376 to 1080, KartuRatio.Original.size(8f))
        assertEquals(1080 to 2400, KartuRatio.Original.size(0.1f))
        assertEquals(1080 to 1350, KartuRatio.Original.size(null))
        assertEquals("rasio tetap tidak terpengaruh foto", 1080 to 1080, KartuRatio.Square.size(3f))
    }

    private fun PhotoFrame.cropIn(frameW: Float, frameH: Float) = crop(IMAGE_W, IMAGE_H, frameW, frameH)

    private fun assertCovers(frame: PhotoFrame, frameW: Float, frameH: Float) {
        val crop = frame.cropIn(frameW, frameH)
        assertTrue("$crop", crop.left >= 0f && crop.top >= 0f)
        assertTrue("$crop", crop.left + crop.width <= IMAGE_W + 0.5f && crop.top + crop.height <= IMAGE_H + 0.5f)
        assertEquals("foto tidak gepeng", frameW / frameH, crop.width / crop.height, 0.001f)
    }

    @Test
    fun fotoSelaluMenutupBingkaiDiSemuaRasioDanGestur() {
        for (ratio in KartuRatio.entries) {
            val (w, h) = ratio.size(IMAGE_W / IMAGE_H).let { it.first.toFloat() to it.second.toFloat() }
            for (start in listOf(PhotoFrame(), PhotoFrame(2f, 0f, 1f), PhotoFrame(99f, 3f, -3f))) {
                assertCovers(start, w, h)
                for ((pan, zoom) in listOf(5_000f to 1f, -5_000f to 3f, 40f to 0.01f, 0f to 50f)) {
                    val moved = start.moved(IMAGE_W, IMAGE_H, w, h, w * 0.2f, h * 0.7f, pan, -pan, zoom)
                    assertCovers(moved, w, h)
                    assertTrue(moved.zoom in 1f..PhotoFrame.MAX_ZOOM)
                }
            }
        }
    }

    @Test
    fun titikFotoDiBawahJariIkutJari() {
        val (w, h) = 800f to 1000f
        val before = PhotoFrame(2f)
        val after = before.moved(IMAGE_W, IMAGE_H, w, h, focalX = 300f, focalY = 420f, panX = 25f, panY = -30f, zoomBy = 1.3f)
        fun PhotoFrame.pointAt(x: Float, y: Float) = cropIn(w, h).let { it.left + x * it.width / w to it.top + y * it.height / h }
        val (x0, y0) = before.pointAt(300f, 420f)
        val (x1, y1) = after.pointAt(325f, 390f)
        assertEquals(x0, x1, 0.5f)
        assertEquals(y0, y1, 0.5f)
    }

    @Test
    fun menarikMelewatiTepiTidakMeninggalkanJarakMati() {
        val (w, h) = 800f to 1000f
        fun PhotoFrame.drag(x: Float) = moved(IMAGE_W, IMAGE_H, w, h, 0f, 0f, x, 0f, 1f)
        val edge = PhotoFrame(2f).drag(10_000f)
        assertEquals(0f, edge.cropIn(w, h).left, 0.01f)
        assertEquals("tarikan berlebih tidak disimpan", edge, edge.drag(10_000f))
        assertTrue("balik arah langsung bergerak", edge.drag(-10f).cropIn(w, h).left > 1f)
    }

    private fun StatsFrame.on(x: Float, y: Float) = left(CARD_W) + x * scale to top(CARD_H) + y * scale

    private fun StatsFrame.drag(x: Float, y: Float) = moved(CARD_W, CARD_H, 0f, 0f, x, y, 1f)

    @Test
    fun statistikBawaanTidakMenggeserKartu() {
        assertEquals(0f, StatsFrame().left(CARD_W), 0f)
        assertEquals(0f, StatsFrame().top(CARD_H), 0f)
        assertEquals("gestur kosong tidak mengubah apa pun", StatsFrame(), StatsFrame().moved(CARD_W, CARD_H, 300f, 420f, 0f, 0f, 1f))
    }

    @Test
    fun statistikDiBawahJariIkutJari() {
        val before = StatsFrame(1.2f, 0.05f, -0.1f)
        val after = before.moved(CARD_W, CARD_H, focalX = 300f, focalY = 420f, panX = 25f, panY = -30f, zoomBy = 1.3f)
        // Titik lapis yang tadinya tepat di bawah jari.
        val x = (300f - before.left(CARD_W)) / before.scale
        val y = (420f - before.top(CARD_H)) / before.scale
        assertEquals(325f, after.on(x, y).first, 0.05f)
        assertEquals(390f, after.on(x, y).second, 0.05f)
        assertEquals(1.56f, after.scale, 0.0001f)
    }

    @Test
    fun statistikTidakBisaHilangDariKartu() {
        for (start in listOf(StatsFrame(), StatsFrame(0.5f, 0.4f, -0.4f), StatsFrame(2.4f, -1f, 1f))) for ((pan, zoom) in listOf(9_000f to 1f, -9_000f to 9f, 60f to 0.01f)) {
            val moved = start.moved(CARD_W, CARD_H, CARD_W * 0.2f, CARD_H * 0.7f, pan, -pan, zoom)
            assertTrue("$moved", moved.scale in StatsFrame.MIN_SCALE..StatsFrame.MAX_SCALE)
            val inside = moved.left(CARD_W) <= CARD_W / 2 + 0.1f && moved.left(CARD_W) + CARD_W * moved.scale >= CARD_W / 2 - 0.1f
            assertTrue("$moved tidak menyentuh tengah kartu", inside || moved.scale < 1f && moved.x in -0.5f..0.5f)
        }
        val edge = StatsFrame().drag(9_000f, 0f)
        assertEquals("tarikan berlebih tidak disimpan", edge, edge.drag(9_000f, 0f))
        assertTrue("balik arah langsung bergerak", edge.drag(-10f, 0f).x < edge.x)
    }

    @Test
    fun warnaStatistikPilihanPenggunaDipakaiApaAdanya() {
        val ink = 0xFF123456.toInt()
        val accent = 0xFFABCDEF.toInt()
        for (preset in KartuPreset.entries) for (photo in listOf(false, true)) {
            assertEquals("$preset", ink to accent, KartuStyle(preset, ink = ink, accent = accent).colors(photo))
        }
    }

    @Test
    fun gantiPresetMenyimpanTeksDanMelepasWarna() {
        val edited = KartuStyle(title = "Puncak pertama", subtitle = "Bersama Bapak", ink = 1, accent = 2, background = 3, ratio = KartuRatio.Story, frame = PhotoFrame(2f), stats = StatsFrame(1.4f, 0.1f))
        val next = edited.withPreset(KartuPreset.MattePrint)
        assertEquals(edited.copy(preset = KartuPreset.MattePrint, ink = null, accent = null), next)
        assertNull(next.ink)
    }

    @Test
    fun teksKosongBerartiTanpaTeksDanNullBerartiBawaan() {
        assertEquals("Gunung Merbabu", KartuStyle().title(hike))
        assertEquals("", KartuStyle(title = "  ").title(hike))
        assertEquals(badge.badge.storyCardCaption, KartuStyle(KartuPreset.Badge).subtitle(badge))
        assertEquals("Milikku", KartuStyle(KartuPreset.Badge, subtitle = " Milikku ").subtitle(badge))
    }

    @Test
    fun warnaBawaanTetapTerbacaDiLatarPolosDanPilihanPenggunaDipertahankan() {
        val white = 0xFFFFFFFF.toInt()
        val night = 0xFF0C1B33.toInt()
        fun ratio(a: Int, b: Int) = (maxOf(luminance(a), luminance(b)) + 0.05) / (minOf(luminance(a), luminance(b)) + 0.05)
        for (preset in KartuPreset.entries.filter { it.inkOn == InkOn.Backdrop }) for (solid in listOf(white, night, 0xFFD8EE1B.toInt(), 0xFFC84E1A.toInt())) {
            val (ink, accent) = KartuStyle(preset, background = solid).colors(hasPhoto = false)
            assertTrue("$preset teks", ratio(ink, solid) >= 4.0)
            assertTrue("$preset aksen", ratio(accent, solid) >= 2.0)
        }
        // Warna polos diabaikan saat ada foto; kertas matte menentukan tintanya sendiri.
        assertEquals(KartuPreset.VerticalIndex.ink, KartuStyle(KartuPreset.VerticalIndex, background = white).colors(hasPhoto = true).first)
        assertNotEquals(KartuStyle(KartuPreset.MattePrint, accent = night).colors(false).first, KartuStyle(KartuPreset.MattePrint, accent = white).colors(false).first)
        assertEquals(white to white, KartuStyle(KartuPreset.VerticalIndex, ink = white, accent = white, background = white).colors(false))
    }

    @Test
    fun profilKetinggianTidakDikarangSaatDataTidakAda() {
        assertEquals(emptyList<Float>(), hike.data.elevationBuckets(12))
        val profile = List(40) { KartuProfilePoint(it / 39.0, 1_800.0 + it * 20) }
        val buckets = hike.data.copy(profile = profile).elevationBuckets(12)
        assertEquals(12, buckets.size)
        assertTrue(abs(buckets.first() - 0.14f) < 0.001f && buckets.last() == 1f)
        assertEquals(List(6) { 0.4f }, hike.data.copy(profile = profile.map { it.copy(altitudeM = 900.0) }).elevationBuckets(6))
    }

    private companion object {
        const val IMAGE_W = 2160f
        const val IMAGE_H = 1620f
        const val CARD_W = 800f
        const val CARD_H = 1000f
    }
}
