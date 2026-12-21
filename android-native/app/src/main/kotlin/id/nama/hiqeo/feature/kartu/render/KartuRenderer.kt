package id.nama.hiqeo.feature.kartu.render

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.net.Uri
import androidx.exifinterface.media.ExifInterface
import id.nama.hiqeo.core.media.exifMatrix
import id.nama.hiqeo.core.media.sampleSizeFor
import id.nama.hiqeo.feature.kartu.domain.KartuData
import id.nama.hiqeo.feature.kartu.domain.KartuPreset
import id.nama.hiqeo.feature.kartu.domain.ShareCardAccountTier
import id.nama.hiqeo.feature.kartu.domain.shouldShowHiqeoBranding
import id.nama.hiqeo.feature.kartu.render.presets.drawGiantMetricPreset
import id.nama.hiqeo.feature.kartu.render.presets.drawMattePrintPreset
import id.nama.hiqeo.feature.kartu.render.presets.drawRouteSilhouettePreset
import id.nama.hiqeo.feature.kartu.render.presets.drawVerticalIndexPreset
import java.io.IOException
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

const val KARTU_WIDTH = 1080
const val KARTU_HEIGHT = 1350

/**
 * Jalur render Canvas/Bitmap tunggal (K15): dipakai bersama oleh pratinjau, ekspor PNG, dan tes Robolectric.
 */
object KartuRenderer {
    fun render(
        data: KartuData,
        preset: KartuPreset,
        tier: ShareCardAccountTier,
        backdrop: Bitmap? = null,
    ): Bitmap {
        val bitmap = Bitmap.createBitmap(KARTU_WIDTH, KARTU_HEIGHT, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val showBrand = shouldShowHiqeoBranding(preset, tier)
        when (preset) {
            KartuPreset.VerticalIndex -> drawVerticalIndexPreset(canvas, data, backdrop, showBrand)
            KartuPreset.RouteSilhouette -> drawRouteSilhouettePreset(canvas, data, backdrop, showBrand)
            KartuPreset.GiantMetric -> drawGiantMetricPreset(canvas, data, backdrop, showBrand)
            KartuPreset.MattePrint -> drawMattePrintPreset(canvas, data, backdrop)
        }
        return bitmap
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
    targetWidth: Int = KARTU_WIDTH,
    targetHeight: Int = KARTU_HEIGHT,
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
    targetWidth: Int = KARTU_WIDTH,
    targetHeight: Int = KARTU_HEIGHT,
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

internal fun drawBackdropCover(canvas: Canvas, backdrop: Bitmap, dest: RectF) {
    val srcW = backdrop.width.toFloat()
    val srcH = backdrop.height.toFloat()
    if (srcW <= 0f || srcH <= 0f || dest.width() <= 0f || dest.height() <= 0f) return
    val targetRatio = dest.width() / dest.height()
    val srcRatio = srcW / srcH
    val srcRect = if (srcRatio > targetRatio) {
        val cropW = (srcH * targetRatio).roundToInt().coerceIn(1, backdrop.width)
        val left = (backdrop.width - cropW) / 2
        Rect(left, 0, left + cropW, backdrop.height)
    } else {
        val cropH = (srcW / targetRatio).roundToInt().coerceIn(1, backdrop.height)
        val top = (backdrop.height - cropH) / 2
        Rect(0, top, backdrop.width, top + cropH)
    }
    val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    canvas.drawBitmap(backdrop, srcRect, dest, paint)
}

internal fun drawVerticalScrim(canvas: Canvas, rect: RectF, topColor: Int, midColor: Int, bottomColor: Int) {
    val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        shader = LinearGradient(
            rect.left,
            rect.top,
            rect.left,
            rect.bottom,
            intArrayOf(topColor, midColor, bottomColor),
            floatArrayOf(0f, 0.48f, 1f),
            Shader.TileMode.CLAMP,
        )
    }
    canvas.drawRect(rect, paint)
}

internal fun drawRoutePolyline(
    canvas: Canvas,
    data: KartuData,
    box: RectF,
    strokeColor: Int,
    strokeWidth: Float = 8f,
    glowColor: Int? = null,
    padding: Float = 24f,
) {
    val pts = KartuData.fitRouteToRect(data.route, box.left, box.top, box.width(), box.height(), padding)
    if (pts.size < 2) return
    val path = Path().apply {
        moveTo(pts[0].x, pts[0].y)
        for (i in 1 until pts.size) lineTo(pts[i].x, pts[i].y)
    }
    if (glowColor != null) {
        val glowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            color = glowColor
            this.strokeWidth = strokeWidth * 2.4f
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
        canvas.drawPath(path, glowPaint)
    }
    val linePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        color = strokeColor
        this.strokeWidth = strokeWidth
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }
    canvas.drawPath(path, linePaint)

    val dotPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.FILL
        color = strokeColor
    }
    canvas.drawCircle(pts.first().x, pts.first().y, strokeWidth * 0.95f, dotPaint)
    canvas.drawCircle(pts.last().x, pts.last().y, strokeWidth * 1.15f, dotPaint)
}

internal fun textPaint(
    color: Int,
    sizePx: Float,
    bold: Boolean = false,
    align: Paint.Align = Paint.Align.LEFT,
    letterSpacing: Float = 0f,
    monospace: Boolean = false,
): Paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
    this.color = color
    textSize = sizePx
    textAlign = align
    this.letterSpacing = letterSpacing
    typeface = Typeface.create(if (monospace) Typeface.MONOSPACE else Typeface.SANS_SERIF, if (bold) Typeface.BOLD else Typeface.NORMAL)
}

internal fun drawBrandMark(canvas: Canvas, x: Float, y: Float, color: Int, align: Paint.Align = Paint.Align.RIGHT) {
    val paint = textPaint(color, sizePx = 28f, bold = true, align = align, letterSpacing = 0.24f)
    canvas.drawText("HIQEO", x, y, paint)
}

internal fun fitSingleLine(text: String, paint: Paint, maxWidth: Float): String {
    if (text.isEmpty() || paint.measureText(text) <= maxWidth) return text
    val ellipsis = "…"
    val available = (maxWidth - paint.measureText(ellipsis)).coerceAtLeast(0f)
    val count = paint.breakText(text, true, available, null)
    return if (count <= 0) ellipsis else text.substring(0, count).trimEnd() + ellipsis
}

internal fun argb(alpha: Int, rgb: Int): Int = Color.argb(alpha, Color.red(rgb), Color.green(rgb), Color.blue(rgb))
