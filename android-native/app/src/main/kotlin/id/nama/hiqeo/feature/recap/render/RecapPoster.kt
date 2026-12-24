package id.nama.hiqeo.feature.recap.render

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Typeface
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.text.TextUtils
import androidx.core.content.res.ResourcesCompat
import id.nama.hiqeo.R
import id.nama.hiqeo.core.format.formatDayMonth
import id.nama.hiqeo.core.format.formatDurationShort
import id.nama.hiqeo.core.format.formatKm
import id.nama.hiqeo.core.format.groupDigits
import id.nama.hiqeo.feature.kartu.domain.KartuData
import id.nama.hiqeo.feature.recap.domain.AnnualRecap
import id.nama.hiqeo.feature.recap.domain.Archetype
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.dotMatrixCells
import id.nama.hiqeo.ui.components.liftMeshRoles
import id.nama.hiqeo.ui.components.meshBitmap
import id.nama.hiqeo.ui.components.spec
import kotlin.math.roundToInt

const val POSTER_WIDTH = 1080
const val POSTER_HEIGHT = 1920

enum class RecapPosterVariant(val label: String) { Ridge("Setahun"), Archetype("Arketipe"), Hardest("Terberat") }

/** Satu palet mesh per arketipe, sama di layar dan poster. */
internal val Archetype.palette: MeshPalette
    get() = when (this) {
        Archetype.Rhythm -> MeshPalette.JadePulse
        Archetype.Dawn -> MeshPalette.PeachSunrise
        Archetype.Climber -> MeshPalette.RosewoodSummit
        Archetype.Consistent -> MeshPalette.EmeraldBreeze
        Archetype.Weekender -> MeshPalette.LimeFjord
        Archetype.Pioneer -> MeshPalette.PeriwinkleCrest
    }

internal val RECAP_COVER = MeshPalette.TwilightCitrus

internal const val INK = 0xFF0B1020.toInt()
internal const val INK_SOFT = 0xFF1E293B.toInt()
internal const val EDGE = 84f

/**
 * Poster 9:16 untuk story. Pratinjau di layar adalah bitmap yang sama dengan berkas yang dibagikan. Isi penting berada di
 * luar 200 px teratas dan terbawah yang tertutup antarmuka aplikasi story. [hideLocation] menghapus nama tempat dan bentuk rute.
 */
internal fun renderRecapPoster(context: Context, recap: AnnualRecap, variant: RecapPosterVariant, hideLocation: Boolean): Bitmap {
    val bold = font(context, R.font.plus_jakarta_sans_bold)
    val heavy = font(context, R.font.plus_jakarta_sans_extrabold)
    val bitmap = Bitmap.createBitmap(POSTER_WIDTH, POSTER_HEIGHT, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bitmap)
    val palette = when (variant) {
        RecapPosterVariant.Ridge -> RECAP_COVER
        RecapPosterVariant.Archetype -> recap.archetype.palette
        RecapPosterVariant.Hardest -> MeshPalette.AlpenglowRose
    }
    drawMesh(canvas, palette)

    val ridgeTop = if (variant == RecapPosterVariant.Hardest) 1400f else 1180f
    drawRidge(canvas, recap, ridgeTop, bold)
    drawDots(canvas, recap.year.toString(), EDGE, 220f, dot = 27f, gap = 8f, spacing = 26f)
    drawLine(canvas, "Rekap tahunan", EDGE, 540f, paint(heavy, 44f))
    canvas.drawText("HIQEO", POSTER_WIDTH - EDGE, 540f, paint(heavy, 36f).apply { textAlign = Paint.Align.RIGHT; letterSpacing = 0.2f })

    when (variant) {
        RecapPosterVariant.Ridge -> {
            drawLine(canvas, "${groupDigits(recap.sessionCount)} sesi", EDGE, 720f, paint(heavy, 96f))
            drawLine(canvas, formatKm(recap.distanceM), EDGE, 834f, paint(heavy, 96f))
            drawLine(canvas, "${groupDigits(recap.elevationGainM.roundToInt())} m naik", EDGE, 948f, paint(heavy, 96f))
            if (recap.elevationGainM >= 1) drawLine(canvas, recap.landmark.label, EDGE, 1026f, paint(bold, 42f, INK_SOFT))
        }
        RecapPosterVariant.Archetype -> {
            var y = drawBlock(canvas, recap.archetype.title, 610f, paint(heavy, 104f), maxLines = 3, spacing = 0.96f)
            y = drawBlock(canvas, recap.tagline, y + 24f, paint(bold, 44f, INK_SOFT), maxLines = 3)
            drawBlock(canvas, recap.evidences.take(2).joinToString("\n"), y + 32f, paint(bold, 38f), maxLines = 4, spacing = 1.15f)
        }
        RecapPosterVariant.Hardest -> recap.hardest?.let { day ->
            drawLine(canvas, "Hari terberat, ${formatDayMonth(day.date)}", EDGE, 676f, paint(heavy, 60f))
            val place = day.place.takeUnless { hideLocation }
            if (place != null) drawLine(canvas, place, EDGE, 738f, paint(bold, 42f, INK_SOFT))
            drawLine(canvas, "${formatKm(day.distanceM)}  ·  ${groupDigits(day.gainM.roundToInt())} m naik  ·  ${formatDurationShort(day.movingSeconds.toLong())}", EDGE, if (place != null) 804f else 744f, paint(heavy, 42f))
            val route = if (hideLocation) emptyList() else KartuData.fitRouteToRect(day.route, EDGE, 860f, POSTER_WIDTH - 2 * EDGE, 480f, 20f)
            if (route.size >= 2) {
                val path = Path().apply {
                    moveTo(route[0].x, route[0].y)
                    for (i in 1 until route.size) lineTo(route[i].x, route[i].y)
                }
                canvas.drawPath(path, stroke(12f))
                canvas.drawCircle(route.first().x, route.first().y, 16f, stroke(8f))
                canvas.drawCircle(route.last().x, route.last().y, 18f, fill(INK))
            } else {
                // Tanpa rute: angka tanjakan hari itu mengisi ruang, tanpa petunjuk lokasi.
                drawDots(canvas, day.gainM.roundToInt().toString(), EDGE, 960f, dot = 24f, gap = 7f, spacing = 22f)
                drawLine(canvas, "meter naik dalam satu hari", EDGE, 1240f, paint(bold, 42f, INK_SOFT))
            }
        }
    }
    return bitmap
}

internal fun drawMesh(canvas: Canvas, palette: MeshPalette) {
    val mesh = meshBitmap(liftMeshRoles(palette.spec().roles), POSTER_WIDTH.toFloat(), POSTER_HEIGHT.toFloat())
    canvas.drawBitmap(mesh, null, RectF(0f, 0f, POSTER_WIDTH.toFloat(), POSTER_HEIGHT.toFloat()), Paint(Paint.FILTER_BITMAP_FLAG or Paint.DITHER_FLAG))
    mesh.recycle()
}

internal fun font(context: Context, id: Int): Typeface = ResourcesCompat.getFont(context, id) ?: Typeface.DEFAULT_BOLD

internal fun paint(face: Typeface, size: Float, color: Int = INK) = TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
    typeface = face
    textSize = size
    this.color = color
    letterSpacing = if (size >= 60f) -0.025f else 0f
}

internal fun fill(color: Int) = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = color }

internal fun stroke(width: Float, color: Int = INK) = Paint(Paint.ANTI_ALIAS_FLAG).apply {
    this.color = color
    style = Paint.Style.STROKE
    strokeWidth = width
    strokeCap = Paint.Cap.ROUND
    strokeJoin = Paint.Join.ROUND
}

/** Satu baris yang mengecil sampai muat, bukan terpotong. */
internal fun drawLine(canvas: Canvas, text: String, x: Float, baseline: Float, paint: TextPaint, room: Float = POSTER_WIDTH - x - EDGE) {
    val width = paint.measureText(text)
    if (width > room) paint.textSize *= (room / width).coerceAtLeast(0.6f)
    canvas.drawText(TextUtils.ellipsize(text, paint, room, TextUtils.TruncateAt.END).toString(), x, baseline, paint)
}

private fun drawBlock(canvas: Canvas, text: String, top: Float, paint: TextPaint, maxLines: Int, spacing: Float = 1.08f): Float {
    val layout = StaticLayout.Builder.obtain(text, 0, text.length, paint, (POSTER_WIDTH - 2 * EDGE).toInt())
        .setAlignment(Layout.Alignment.ALIGN_NORMAL).setLineSpacing(0f, spacing).setMaxLines(maxLines).setEllipsize(TextUtils.TruncateAt.END).build()
    canvas.save()
    canvas.translate(EDGE, top)
    layout.draw(canvas)
    canvas.restore()
    return top + layout.height
}

private fun drawDots(canvas: Canvas, text: String, left: Float, top: Float, dot: Float, gap: Float, spacing: Float) {
    val step = dot + gap
    val advance = dot * 5 + gap * 4 + spacing
    val paint = fill(INK)
    for ((glyph, col, row) in dotMatrixCells(text)) {
        val x = left + glyph * advance + col * step
        val y = top + row * step
        canvas.drawRoundRect(x, y, x + dot, y + dot, dot * 0.28f, dot * 0.28f, paint)
    }
}

internal fun drawRidge(canvas: Canvas, recap: AnnualRecap, top: Float, face: Typeface) {
    val ground = 1720f
    val width = POSTER_WIDTH.toFloat()
    val heights = ridgeHeights(recap.weeks)
    fun silhouette(values: List<Float>, peak: Float) = Path().apply {
        moveTo(0f, ground)
        ridgePoints(values, width, ground - peak).forEach { lineTo(it.x, peak + it.y) }
        lineTo(width, ground)
        close()
    }
    canvas.drawPath(silhouette(farRidge(heights), top + (ground - top) * 0.06f), fill(Color.argb(56, 11, 16, 32)))
    canvas.drawPath(silhouette(nearRidge(heights), top + (ground - top) * 0.2f), fill(INK))
    canvas.drawRect(0f, ground - 1f, width, POSTER_HEIGHT.toFloat(), fill(INK))
    val label = paint(face, 32f, Color.argb(200, 255, 255, 255)).apply { textAlign = Paint.Align.CENTER }
    MONTH_INITIALS.forEachIndexed { i, month -> canvas.drawText(month, (i + 0.5f) / 12 * width, ground + 62f, label) }
}

internal val MONTH_INITIALS = listOf("J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D")
