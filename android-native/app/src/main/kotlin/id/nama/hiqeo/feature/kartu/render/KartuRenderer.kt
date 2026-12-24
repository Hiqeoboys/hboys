package id.nama.hiqeo.feature.kartu.render

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import android.net.Uri
import androidx.core.graphics.createBitmap
import androidx.core.graphics.withClip
import androidx.exifinterface.media.ExifInterface
import id.nama.hiqeo.core.media.exifMatrix
import id.nama.hiqeo.core.media.sampleSizeFor
import id.nama.hiqeo.feature.kartu.domain.KartuData
import id.nama.hiqeo.feature.kartu.domain.KartuPreset
import id.nama.hiqeo.feature.kartu.domain.KartuStyle
import id.nama.hiqeo.feature.kartu.domain.KartuSubject
import id.nama.hiqeo.feature.kartu.domain.ShareCardAccountTier
import id.nama.hiqeo.feature.kartu.render.presets.drawBadgeCard
import id.nama.hiqeo.feature.kartu.render.presets.drawCockpitHud
import id.nama.hiqeo.feature.kartu.render.presets.drawEditorialStem
import id.nama.hiqeo.feature.kartu.render.presets.drawElevationTable
import id.nama.hiqeo.feature.kartu.render.presets.drawGiantMetric
import id.nama.hiqeo.feature.kartu.render.presets.drawHeroNumeral
import id.nama.hiqeo.feature.kartu.render.presets.drawKineticDash
import id.nama.hiqeo.feature.kartu.render.presets.drawMattePaper
import id.nama.hiqeo.feature.kartu.render.presets.drawMattePrint
import id.nama.hiqeo.feature.kartu.render.presets.drawModularDeck
import id.nama.hiqeo.feature.kartu.render.presets.drawPeakWindow
import id.nama.hiqeo.feature.kartu.render.presets.drawRouteReceipt
import id.nama.hiqeo.feature.kartu.render.presets.drawRouteSilhouette
import id.nama.hiqeo.feature.kartu.render.presets.drawSlicedBands
import id.nama.hiqeo.feature.kartu.render.presets.drawStreakCard
import id.nama.hiqeo.feature.kartu.render.presets.drawVerticalIndex
import id.nama.hiqeo.feature.kartu.render.presets.drawWaypointLine
import id.nama.hiqeo.feature.kartu.render.presets.matteWindow
import java.io.IOException
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Sasaran decode foto latar: cukup tajam untuk semua rasio saat diperbesar, kira-kira 14 MB di memori. */
private const val PHOTO_TARGET = 1440

/** Lapis di atas foto: [Base] memenuhi kartu dan diam, [Stats] mengikuti [KartuStyle.stats]. */
enum class CardLayer { Base, Stats }

/**
 * Jalur render Canvas/Bitmap tunggal (K15) untuk pratinjau, thumbnail, ekspor PNG, dan tes. Kartu selalu tersusun dari tiga
 * lapis: foto, latar beserta tirainya, lalu statistik. Karena itu pratinjau bisa menggeser foto atau statistik sendiri tanpa
 * menggambar ulang, dan hasilnya tetap sama dengan berkas ekspor.
 */
object KartuRenderer {
    /** [scale] < 1 untuk thumbnail. [only] menghasilkan satu lapis transparan untuk pratinjau; [CardLayer.Stats] di posisi bawaan. */
    fun render(
        context: Context,
        subject: KartuSubject,
        style: KartuStyle,
        tier: ShareCardAccountTier,
        photo: Bitmap? = null,
        scale: Float = 1f,
        only: CardLayer? = null,
    ): Bitmap {
        val (width, height) = style.ratio.size(photo?.let { it.width.toFloat() / it.height })
        val bitmap = createBitmap((width * scale).roundToInt(), (height * scale).roundToInt())
        val canvas = Canvas(bitmap)
        canvas.scale(scale, scale)
        val w = width.toFloat()
        val h = height.toFloat()
        if (photo != null && only == null) canvas.drawPhoto(photo, style, w, h)
        val card = CardCanvas(context, canvas, w, h, style, subject, tier, hasPhoto = photo != null)
        if (only != CardLayer.Stats) card.drawBase()
        if (only == CardLayer.Base) return bitmap
        if (only == null) {
            canvas.translate(style.stats.left(w), style.stats.top(h))
            canvas.scale(style.stats.scale, style.stats.scale)
        }
        when (subject) {
            is KartuSubject.Hike -> card.drawHike(subject.data)
            is KartuSubject.Badge -> card.drawBadgeCard(subject.badge)
            is KartuSubject.Streak -> card.drawStreakCard(subject.summary)
        }
        return bitmap
    }
}

/** Latar, tirai, dan kertas. Fungsi preset hanya menggambar statistik, karena hanya itu yang ikut digeser. */
private fun CardCanvas.drawBase() {
    when (style.preset) {
        KartuPreset.MattePrint -> return drawMattePaper()
        // Foto diberi lapisan warna preset, jadi kartunya tetap satu nada.
        KartuPreset.KineticDash -> return if (hasPhoto) fill(RectF(0f, 0f, w, h), style.preset.backdrop[0].alpha(0.72f)) else backdrop()
        else -> if (!hasPhoto) backdrop()
    }
    when (style.preset) {
        KartuPreset.RouteSilhouette -> scrim(0.24f, 0.06f, 0.66f)
        KartuPreset.VerticalIndex -> scrim(0.42f, 0.34f, 0.56f)
        KartuPreset.GiantMetric -> scrim(0.36f, 0.14f, 0.34f)
        KartuPreset.PeakWindow -> scrim(0.1f, 0.05f, 0.14f)
        KartuPreset.EditorialStem -> scrim(0.26f, 0.1f, 0.68f)
        KartuPreset.HeroNumeral -> scrim(0.1f, 0.14f, 0.7f)
        KartuPreset.CockpitHud -> scrim(0.14f, 0.04f, 0.2f)
        KartuPreset.WaypointLine -> {
            scrim(0.4f, 0.16f, 0.4f)
            if (solid == null) fill(RectF(0f, h - u * 0.17f, w, h), 0x7A07090D)
        }
        KartuPreset.ElevationTable -> scrim(0.6f, 0.34f, 0.3f)
        KartuPreset.RouteReceipt -> scrim(0.3f, 0.36f, 0.42f)
        KartuPreset.SlicedBands -> scrim(0.34f, 0.3f, 0.42f)
        KartuPreset.Badge -> if (hasPhoto) scrim(0.36f, 0.3f, 0.6f)
        KartuPreset.Streak -> if (hasPhoto) scrim(0.42f, 0.42f, 0.56f)
        // Panelnya sendiri sudah pekat.
        KartuPreset.ModularDeck, KartuPreset.MattePrint, KartuPreset.KineticDash -> Unit
    }
}

private fun CardCanvas.drawHike(data: KartuData) = when (style.preset) {
    KartuPreset.RouteSilhouette -> drawRouteSilhouette(data)
    KartuPreset.VerticalIndex -> drawVerticalIndex(data)
    KartuPreset.GiantMetric -> drawGiantMetric(data)
    KartuPreset.MattePrint -> drawMattePrint(data)
    KartuPreset.PeakWindow -> drawPeakWindow(data)
    KartuPreset.EditorialStem -> drawEditorialStem(data)
    KartuPreset.HeroNumeral -> drawHeroNumeral(data)
    KartuPreset.ModularDeck -> drawModularDeck(data)
    KartuPreset.CockpitHud -> drawCockpitHud(data)
    KartuPreset.WaypointLine -> drawWaypointLine(data)
    KartuPreset.ElevationTable -> drawElevationTable(data)
    KartuPreset.KineticDash -> drawKineticDash(data)
    KartuPreset.RouteReceipt -> drawRouteReceipt(data)
    KartuPreset.SlicedBands -> drawSlicedBands(data)
    KartuPreset.Badge, KartuPreset.Streak -> error("${style.preset} bukan preset sesi")
}

/** Area kartu yang diisi foto, dalam satuan [w] × [h]. */
internal fun photoWindow(preset: KartuPreset, w: Float, h: Float): RectF = if (preset == KartuPreset.MattePrint) matteWindow(w, h) else RectF(0f, 0f, w, h)

/** Foto tampil hitam-putih di preset ini. */
internal val KartuPreset.monochrome: Boolean get() = this == KartuPreset.ElevationTable || this == KartuPreset.KineticDash

private fun Canvas.drawPhoto(photo: Bitmap, style: KartuStyle, w: Float, h: Float) {
    val window = photoWindow(style.preset, w, h)
    val crop = style.frame.crop(photo.width.toFloat(), photo.height.toFloat(), window.width(), window.height())
    val scale = window.width() / crop.width
    val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    if (style.preset.monochrome) paint.colorFilter = ColorMatrixColorFilter(ColorMatrix().apply { setSaturation(0f) })
    withClip(window) {
        drawBitmap(photo, Matrix().apply { setScale(scale, scale); postTranslate(window.left - crop.left * scale, window.top - crop.top * scale) }, paint)
    }
}

internal fun isAxisSwapped(orientation: Int): Boolean = orientation == ExifInterface.ORIENTATION_ROTATE_90 ||
    orientation == ExifInterface.ORIENTATION_ROTATE_270 ||
    orientation == ExifInterface.ORIENTATION_TRANSPOSE ||
    orientation == ExifInterface.ORIENTATION_TRANSVERSE

/** Hitung `inSampleSize` aman agar foto beresolusi besar (48–108 MP / panorama) tidak memicu OOM. */
internal fun computeBackdropSampleSize(
    srcWidth: Int,
    srcHeight: Int,
    targetWidth: Int = PHOTO_TARGET,
    targetHeight: Int = PHOTO_TARGET,
    orientation: Int = ExifInterface.ORIENTATION_NORMAL,
): Int {
    if (srcWidth <= 0 || srcHeight <= 0) return 1
    val swapped = isAxisSwapped(orientation)
    val reqW = if (swapped) targetHeight else targetWidth
    val reqH = if (swapped) targetWidth else targetHeight
    var sample = min(sampleSizeFor(srcWidth, reqW), sampleSizeFor(srcHeight, reqH)).coerceAtLeast(1)
    val maxDecodedSide = max(targetWidth, targetHeight) * 2
    while (max(srcWidth / sample, srcHeight / sample) > maxDecodedSide) {
        sample *= 2
    }
    return sample
}

/** Decode foto latar dari Photo Picker dengan downsampling aman dan rotasi EXIF. */
suspend fun decodeBackdropBitmap(
    context: Context,
    uri: Uri,
    targetWidth: Int = PHOTO_TARGET,
    targetHeight: Int = PHOTO_TARGET,
): Bitmap = withContext(Dispatchers.Default) {
    val resolver = context.contentResolver
    fun open() = resolver.openInputStream(uri) ?: throw IOException("Foto latar tidak bisa dibuka.")
    val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    open().use { BitmapFactory.decodeStream(it, null, bounds) }
    if (bounds.outWidth <= 0 || bounds.outHeight <= 0) throw IOException("Berkas bukan gambar.")
    val orientation = runCatching {
        open().use { ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL) }
    }.getOrDefault(ExifInterface.ORIENTATION_NORMAL)
    val options = BitmapFactory.Options().apply {
        inSampleSize = computeBackdropSampleSize(bounds.outWidth, bounds.outHeight, targetWidth, targetHeight, orientation)
    }
    val decoded = open().use { BitmapFactory.decodeStream(it, null, options) } ?: throw IOException("Foto gagal dibaca.")
    val swapped = isAxisSwapped(orientation)
    val rotW = if (swapped) decoded.height else decoded.width
    val rotH = if (swapped) decoded.width else decoded.height
    val coverScale = max(targetWidth.toFloat() / rotW, targetHeight.toFloat() / rotH)
    val maxSideCap = (max(targetWidth, targetHeight) * 1.5f) / max(rotW, rotH)
    val scale = min(1f, min(maxSideCap, max(coverScale, 0.25f)))
    val matrix = exifMatrix(orientation, scale)
    val transformed = if (orientation == ExifInterface.ORIENTATION_NORMAL && scale >= 0.999f) {
        decoded
    } else {
        Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, matrix, true).also {
            if (it !== decoded) decoded.recycle()
        }
    }
    transformed
}
