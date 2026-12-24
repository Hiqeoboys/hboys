package id.nama.hiqeo.feature.kartu.domain

import id.nama.hiqeo.feature.achievements.domain.BadgeDefinition
import id.nama.hiqeo.feature.achievements.domain.DualLayerStreakSummary
import kotlin.math.max
import kotlin.math.pow
import kotlin.math.roundToInt

const val KARTU_SHORT_SIDE = 1080
const val KARTU_TITLE_MAX = 48
const val KARTU_SUBTITLE_MAX = 110

/** Rasio ekspor. Sisi pendek selalu 1080 px, jadi kartu mendatar tidak mengecil seperti ekspor Flutter (1080 × 608). */
enum class KartuRatio(val label: String, val hint: String, private val fixed: Float?) {
    Portrait("4:5", "Feed", 4f / 5f),
    Story("9:16", "Story", 9f / 16f),
    ThreeFour("3:4", "Grid", 3f / 4f),
    Square("1:1", "Persegi", 1f),
    FourThree("4:3", "Mendatar", 4f / 3f),
    Wide("16:9", "Lebar", 16f / 9f),
    Original("Asli", "Ikut foto", null),
    ;

    /** [photoAspect] = lebar / tinggi foto. "Asli" dibatasi agar panorama tetap berbentuk kartu; tanpa foto kembali ke 4:5. */
    fun aspect(photoAspect: Float?): Float = fixed ?: photoAspect?.takeIf { it.isFinite() && it > 0f }?.coerceIn(0.45f, 2.2f) ?: (4f / 5f)

    /** Ukuran ekspor (lebar, tinggi) dalam piksel. */
    fun size(photoAspect: Float?): Pair<Int, Int> {
        val aspect = aspect(photoAspect)
        return if (aspect <= 1f) KARTU_SHORT_SIDE to (KARTU_SHORT_SIDE / aspect).roundToInt() else (KARTU_SHORT_SIDE * aspect).roundToInt() to KARTU_SHORT_SIDE
    }
}

/** Bagian foto (piksel foto) yang mengisi bingkai. */
data class PhotoCrop(val left: Float, val top: Float, val width: Float, val height: Float)

/**
 * Posisi foto latar: [zoom] terhadap ukuran cover dan titik tengah 0..1 pada foto. Tidak bergantung ukuran bingkai, jadi
 * pratinjau, thumbnail, dan ekspor memakai nilai yang sama. Batasnya port `CropViewportMath`: tepi foto tidak pernah masuk bingkai.
 */
data class PhotoFrame(val zoom: Float = 1f, val centerX: Float = 0.5f, val centerY: Float = 0.5f) {
    fun crop(imageW: Float, imageH: Float, frameW: Float, frameH: Float): PhotoCrop {
        val scale = max(frameW / imageW, frameH / imageH) * zoom.coerceIn(1f, MAX_ZOOM)
        val width = frameW / scale
        val height = frameH / scale
        return PhotoCrop(
            (centerX * imageW - width / 2).coerceIn(0f, max(0f, imageW - width)),
            (centerY * imageH - height / 2).coerceIn(0f, max(0f, imageH - height)),
            width,
            height,
        )
    }

    /**
     * Satu langkah gestur. [focalX]/[focalY] adalah titik jari sebelum bergerak (relatif terhadap bingkai); titik foto di
     * bawahnya ikut ke posisi jari yang baru. Yang disimpan adalah hasil yang sudah dibatasi, jadi menarik melewati tepi
     * tidak meninggalkan jarak mati saat arah dibalik.
     */
    fun moved(imageW: Float, imageH: Float, frameW: Float, frameH: Float, focalX: Float, focalY: Float, panX: Float, panY: Float, zoomBy: Float): PhotoFrame {
        val before = crop(imageW, imageH, frameW, frameH)
        val scale = frameW / before.width
        val nextZoom = (zoom.coerceIn(1f, MAX_ZOOM) * zoomBy).coerceIn(1f, MAX_ZOOM)
        val nextScale = scale * nextZoom / zoom.coerceIn(1f, MAX_ZOOM)
        val left = before.left + focalX / scale - (focalX + panX) / nextScale
        val top = before.top + focalY / scale - (focalY + panY) / nextScale
        val raw = PhotoFrame(nextZoom, (left + frameW / nextScale / 2) / imageW, (top + frameH / nextScale / 2) / imageH)
        val bounded = raw.crop(imageW, imageH, frameW, frameH)
        return PhotoFrame(nextZoom, (bounded.left + bounded.width / 2) / imageW, (bounded.top + bounded.height / 2) / imageH)
    }

    companion object {
        const val MAX_ZOOM = 4.5f
    }
}

/**
 * Posisi lapis statistik: [scale] terhadap ukuran preset, [x] dan [y] geseran titik tengahnya sebagai pecahan lebar dan
 * tinggi kartu. Tidak bergantung ukuran bingkai, jadi pratinjau, thumbnail, dan ekspor memakai nilai yang sama.
 */
data class StatsFrame(val scale: Float = 1f, val x: Float = 0f, val y: Float = 0f) {
    /** Sudut kiri atas lapis statistik pada kartu selebar [w] dan setinggi [h]. */
    fun left(w: Float): Float = w * (0.5f + x - scale / 2)
    fun top(h: Float): Float = h * (0.5f + y - scale / 2)

    /**
     * Satu langkah gestur, dengan arti parameter yang sama seperti [PhotoFrame.moved]. Titik tengah kartu selalu berada di
     * dalam lapis ini, atau titik tengah lapis di dalam kartu bila diperkecil, jadi statistik tidak bisa hilang dari kartu.
     */
    fun moved(w: Float, h: Float, focalX: Float, focalY: Float, panX: Float, panY: Float, zoomBy: Float): StatsFrame {
        val next = (scale * zoomBy).coerceIn(MIN_SCALE, MAX_SCALE)
        val grow = next / scale
        val limit = 0.5f * max(1f, next)
        return StatsFrame(
            next,
            ((focalX + panX - grow * (focalX - left(w))) / w - 0.5f + next / 2).coerceIn(-limit, limit),
            ((focalY + panY - grow * (focalY - top(h))) / h - 0.5f + next / 2).coerceIn(-limit, limit),
        )
    }

    companion object {
        const val MIN_SCALE = 0.4f
        const val MAX_SCALE = 2.5f
    }
}

/** Isi kartu. Ketiganya memakai editor, penggambar, dan alur simpan/bagikan yang sama. */
sealed interface KartuSubject {
    val presets: List<KartuPreset>
    val defaultTitle: String

    data class Hike(val data: KartuData) : KartuSubject {
        override val presets get() = HIKE_PRESETS
        override val defaultTitle get() = data.mountainTitle
    }

    data class Badge(val badge: BadgeDefinition) : KartuSubject {
        override val presets get() = listOf(KartuPreset.Badge)
        override val defaultTitle get() = badge.name
    }

    data class Streak(val summary: DualLayerStreakSummary) : KartuSubject {
        override val presets get() = listOf(KartuPreset.Streak)
        override val defaultTitle get() = "Minggu Beruntun"
    }
}

/** Preset sesi, tanpa dua kartu pencapaian. */
val HIKE_PRESETS: List<KartuPreset> = KartuPreset.entries - setOf(KartuPreset.Badge, KartuPreset.Streak)

/** Null berarti mengikuti bawaan [preset]; teks kosong berarti memang tanpa teks. [background] adalah warna polos pengganti gradien; diabaikan saat ada foto. */
data class KartuStyle(
    val preset: KartuPreset = HIKE_PRESETS.first(),
    val ratio: KartuRatio = KartuRatio.Portrait,
    val title: String? = null,
    val subtitle: String? = null,
    val ink: Int? = null,
    val accent: Int? = null,
    val background: Int? = null,
    val frame: PhotoFrame = PhotoFrame(),
    val stats: StatsFrame = StatsFrame(),
) {
    /** Teks, rasio, latar, dan posisi tetap; warna teks dan aksen kembali ke bawaan karena disetel per preset. */
    fun withPreset(next: KartuPreset) = copy(preset = next, ink = null, accent = null)

    fun title(subject: KartuSubject): String = title?.trim() ?: subject.defaultTitle

    fun subtitle(subject: KartuSubject): String = subtitle?.trim() ?: (subject as? KartuSubject.Badge)?.badge?.storyCardCaption ?: preset.defaultSubtitle.orEmpty()

    /** Warna teks dan aksen yang benar-benar dipakai. Warna pilihan pengguna tidak pernah diubah; hanya bawaan yang menyesuaikan latar. */
    fun colors(hasPhoto: Boolean): Pair<Int, Int> {
        val solid = background.takeUnless { hasPhoto }
        val accent = accent ?: preset.accent
        val ink = ink ?: when {
            preset.inkOn == InkOn.Accent -> readableInkOn(accent)
            preset.inkOn == InkOn.Backdrop && solid != null -> readableInkOn(solid)
            else -> preset.ink
        }
        val hidden = this.accent == null && preset.inkOn == InkOn.Backdrop && solid != null && contrast(accent, solid) < 2.0
        return ink to if (hidden) ink else accent
    }
}

/** Tinta gelap atau terang yang terbaca di atas [surface] (`readableInkOn` Flutter). */
fun readableInkOn(surface: Int): Int = if (luminance(surface) > 0.42) 0xFF0E131B.toInt() else 0xFFF8FAFC.toInt()

/** Luminans relatif WCAG. */
fun luminance(color: Int): Double {
    fun channel(shift: Int): Double {
        val c = (color shr shift and 0xFF) / 255.0
        return if (c <= 0.03928) c / 12.92 else ((c + 0.055) / 1.055).pow(2.4)
    }
    return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
}

private fun contrast(a: Int, b: Int): Double {
    val la = luminance(a) + 0.05
    val lb = luminance(b) + 0.05
    return max(la, lb) / minOf(la, lb)
}
