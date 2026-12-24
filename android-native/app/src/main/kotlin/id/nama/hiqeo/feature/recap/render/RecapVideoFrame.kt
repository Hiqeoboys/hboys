package id.nama.hiqeo.feature.recap.render

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PointF
import android.graphics.RectF
import android.graphics.Shader
import androidx.compose.animation.core.CubicBezierEasing
import id.nama.hiqeo.R
import id.nama.hiqeo.core.format.formatDayMonth
import id.nama.hiqeo.core.format.formatKm
import id.nama.hiqeo.core.format.groupDigits
import id.nama.hiqeo.feature.history.domain.RouteReplay
import id.nama.hiqeo.feature.recap.domain.AnnualRecap
import id.nama.hiqeo.feature.recap.domain.HardestSession
import id.nama.hiqeo.ui.components.MeshPalette
import kotlin.math.roundToInt

private val MAP_RECT = RectF(EDGE, 480f, POSTER_WIDTH - EDGE, 1280f)
private const val MAP_RADIUS = 48f
private const val ROUTE_POINTS = 600
private const val ROUTE_ORANGE = 0xFFF97316.toInt()

/** Oranye tenggelam di hutan dan tanah pada citra satelit. */
private const val ROUTE_SKY = 0xFF38BDF8.toInt()
private const val START_GREEN = 0xFF22C55E.toInt()
private const val PILL_HEIGHT = 84f
private const val PILL_INSET = 24f

private val EASE_IN_OUT_CUBIC = CubicBezierEasing(0.645f, 0.045f, 0.355f, 1f)

/** Posisi di rute untuk bagian video [t] (0..1): diam sebentar, bergerak halus, lalu menahan hasil akhir. Kurva Flutter. */
internal fun replayProgress(t: Float): Float = EASE_IN_OUT_CUBIC.transform(((t - 0.08f) / (0.78f - 0.08f)).coerceIn(0f, 1f))

/** Kamera yang menyisakan ruang untuk pil angka di atas dan atribusi Mapbox di bawah. */
internal fun recapRouteCamera(replay: RouteReplay) =
    RouteCamera.fit(replay.path, MAP_RECT.width().toInt(), MAP_RECT.height().toInt(), side = 84f, top = PILL_INSET + PILL_HEIGHT + 56f, bottom = 116f)

/**
 * Video 9:16 putar ulang hari terberat. Latar digambar sekali di sini, lalu [draw] menambahkan bagian yang bergerak. Setiap
 * frame pekat: Media3 mengalikan alfa lapisan dua kali, sehingga tepi garis tembus pandang akan menggelap.
 *
 * [map] null berarti bentuk rute saja. [hideLocation] menghapus nama tempat dan ketinggian; petanya tidak diminta sejak awal.
 */
internal class RecapVideoScene(
    context: Context,
    recap: AnnualRecap,
    private val day: HardestSession,
    private val replay: RouteReplay,
    camera: RouteCamera,
    map: Bitmap?,
    satellite: Boolean,
    private val hideLocation: Boolean,
) {
    private val bold = font(context, R.font.plus_jakarta_sans_bold)
    private val heavy = font(context, R.font.plus_jakarta_sans_extrabold)
    private val routeColor = if (map != null && satellite) ROUTE_SKY else ROUTE_ORANGE

    // Berjarak sama menurut jarak tempuh, jadi indeks titik sebanding dengan kemajuan.
    private val route: List<PointF> = List(ROUTE_POINTS) { i ->
        camera.project(replay.positionAt(i / (ROUTE_POINTS - 1f))!!).apply { offset(MAP_RECT.left, MAP_RECT.top) }
    }
    private val backdrop: Bitmap = Bitmap.createBitmap(POSTER_WIDTH, POSTER_HEIGHT, Bitmap.Config.ARGB_8888).also { drawBackdrop(Canvas(it), recap, map) }

    private fun drawBackdrop(canvas: Canvas, recap: AnnualRecap, map: Bitmap?) {
        drawMesh(canvas, MeshPalette.AlpenglowRose)
        drawRidge(canvas, recap, 1560f, bold)

        drawLine(canvas, "Rekap ${recap.year}", EDGE, 262f, paint(heavy, 44f))
        canvas.drawText("HIQEO", POSTER_WIDTH - EDGE, 262f, paint(heavy, 36f).apply { textAlign = Paint.Align.RIGHT; letterSpacing = 0.2f })
        val place = day.place.takeUnless { hideLocation }
        drawLine(canvas, place ?: "Hari terberat", EDGE, 372f, paint(heavy, 88f))
        drawLine(canvas, if (place != null) "Hari terberat, ${formatDayMonth(day.date)}" else formatDayMonth(day.date), EDGE, 436f, paint(bold, 42f, INK_SOFT))

        canvas.drawRoundRect(MAP_RECT, MAP_RADIUS, MAP_RADIUS, fill(INK))
        if (map != null) {
            val shader = BitmapShader(map, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
            shader.setLocalMatrix(Matrix().apply { setRectToRect(RectF(0f, 0f, map.width.toFloat(), map.height.toFloat()), MAP_RECT, Matrix.ScaleToFit.FILL) })
            canvas.drawRoundRect(MAP_RECT, MAP_RADIUS, MAP_RADIUS, Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply { this.shader = shader })
        }
        val whole = routePath(1f)
        canvas.drawPath(whole, stroke(15f, 0x8806101C.toInt()))
        canvas.drawPath(whole, stroke(7f, routeColor.withAlpha(0.4f)))

        drawLine(canvas, "Sepanjang ${recap.year}", EDGE, 1406f, paint(bold, 36f, INK_SOFT))
        val columns = listOf(groupDigits(recap.sessionCount) to "sesi", formatKm(recap.distanceM) to "jarak", "${groupDigits(recap.elevationGainM.roundToInt())} m" to "naik")
        val column = (POSTER_WIDTH - 2 * EDGE) / columns.size
        columns.forEachIndexed { i, (value, label) ->
            drawLine(canvas, value, EDGE + i * column, 1478f, paint(heavy, 60f), room = column - 24f)
            drawLine(canvas, label, EDGE + i * column, 1524f, paint(bold, 34f, INK_SOFT), room = column - 24f)
        }
    }

    /** Seluruh frame untuk posisi rute [t] (0..1). */
    fun draw(canvas: Canvas, t: Float) {
        canvas.drawBitmap(backdrop, 0f, 0f, null)
        val head = headAt(t)
        if (t > 0f) {
            val done = routePath(t)
            canvas.drawPath(done, stroke(22f, routeColor.withAlpha(0.3f)))
            canvas.drawPath(done, stroke(10f, routeColor))
        }
        if (!hideLocation) {
            canvas.drawCircle(route.first().x, route.first().y, 16f, fill(Color.WHITE))
            canvas.drawCircle(route.first().x, route.first().y, 11f, fill(START_GREEN))
        }
        canvas.drawCircle(head.x, head.y, 33f, fill(routeColor.withAlpha(0.28f)))
        canvas.drawCircle(head.x, head.y, 18f, fill(Color.WHITE))
        canvas.drawCircle(head.x, head.y, 12f, fill(routeColor))
        drawPill(canvas, t)

        val bar = RectF(EDGE, 1316f, POSTER_WIDTH - EDGE, 1330f)
        canvas.drawRoundRect(bar, 7f, 7f, fill(INK.withAlpha(0.18f)))
        bar.right = bar.left + (bar.width() * t).coerceAtLeast(14f)
        canvas.drawRoundRect(bar, 7f, 7f, fill(INK))
    }

    /** Angka di titik yang sedang dilewati. Data yang tidak direkam dikosongkan, dan ketinggian termasuk petunjuk lokasi. */
    internal fun pillTexts(t: Float): List<String> = listOfNotNull(
        formatKm(day.distanceM * t),
        replay.climbFraction(t)?.takeIf { day.gainM >= 1 }?.let { "${groupDigits((day.gainM * it).roundToInt())} m naik" },
        replay.altitudeM(t)?.takeUnless { hideLocation }?.let { "${groupDigits(it.roundToInt())} mdpl" },
    )

    private fun drawPill(canvas: Canvas, t: Float) {
        val pill = RectF(MAP_RECT.left + PILL_INSET, MAP_RECT.top + PILL_INSET, MAP_RECT.right - PILL_INSET, MAP_RECT.top + PILL_INSET + PILL_HEIGHT)
        canvas.drawRoundRect(pill, PILL_HEIGHT / 2, PILL_HEIGHT / 2, fill(INK))
        canvas.drawRoundRect(pill, PILL_HEIGHT / 2, PILL_HEIGHT / 2, stroke(2f, Color.WHITE.withAlpha(0.22f)))
        val texts = pillTexts(t)
        val paint = paint(heavy, 38f, Color.WHITE).apply { textAlign = Paint.Align.CENTER; fontFeatureSettings = "tnum" }
        texts.forEachIndexed { i, text -> canvas.drawText(text, pill.left + pill.width() * (i + 0.5f) / texts.size, pill.centerY() + 14f, paint) }
    }

    private fun headAt(t: Float): PointF {
        val at = t * route.lastIndex
        val i = at.toInt().coerceIn(0, route.lastIndex - 1)
        val a = route[i]
        val b = route[i + 1]
        return PointF(a.x + (b.x - a.x) * (at - i), a.y + (b.y - a.y) * (at - i))
    }

    private fun routePath(t: Float) = Path().apply {
        moveTo(route[0].x, route[0].y)
        for (i in 1..(t * route.lastIndex).toInt()) lineTo(route[i].x, route[i].y)
        headAt(t).let { lineTo(it.x, it.y) }
    }

    fun release() = backdrop.recycle()
}

private fun Int.withAlpha(alpha: Float) = Color.argb((alpha * 255).roundToInt(), Color.red(this), Color.green(this), Color.blue(this))
