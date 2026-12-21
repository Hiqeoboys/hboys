package id.nama.hiqeo.feature.kartu.render.presets

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import id.nama.hiqeo.feature.kartu.domain.KartuData
import id.nama.hiqeo.feature.kartu.render.KARTU_HEIGHT
import id.nama.hiqeo.feature.kartu.render.KARTU_WIDTH
import id.nama.hiqeo.feature.kartu.render.argb
import id.nama.hiqeo.feature.kartu.render.drawBackdropCover
import id.nama.hiqeo.feature.kartu.render.drawBrandMark
import id.nama.hiqeo.feature.kartu.render.drawRoutePolyline
import id.nama.hiqeo.feature.kartu.render.drawVerticalScrim
import id.nama.hiqeo.feature.kartu.render.fitSingleLine
import id.nama.hiqeo.feature.kartu.render.textPaint

private const val TEAL_ACCENT = 0xFF2DD4BF.toInt()

/** Preset 2 (StarterAndFree): siluet rute besar beraksen teal dengan strip telemetri tajam di bawah. */
internal fun drawRouteSilhouettePreset(canvas: Canvas, data: KartuData, backdrop: Bitmap?, showBrand: Boolean) {
    val full = RectF(0f, 0f, KARTU_WIDTH.toFloat(), KARTU_HEIGHT.toFloat())
    canvas.drawColor(0xFF091218.toInt())
    if (backdrop != null) {
        drawBackdropCover(canvas, backdrop, full)
        drawVerticalScrim(canvas, full, argb(170, 0x071016), argb(120, 0x071016), argb(230, 0x050B0F))
    } else {
        drawVerticalScrim(canvas, full, 0xFF0E202B.toInt(), 0xFF091218.toInt(), 0xFF050A0E.toInt())
    }

    val tagPaint = textPaint(TEAL_ACCENT, 24f, bold = true, letterSpacing = 0.18f, monospace = true)
    canvas.drawText("CATATAN RUTE  ·  ${data.dateLabel()}", 76f, 114f, tagPaint)
    if (showBrand) {
        drawBrandMark(canvas, KARTU_WIDTH - 76f, 114f, Color.WHITE, Paint.Align.RIGHT)
    }

    val routeBox = RectF(84f, 180f, KARTU_WIDTH - 84f, 890f)
    if (data.hasRoute) {
        drawRoutePolyline(
            canvas = canvas,
            data = data,
            box = routeBox,
            strokeColor = TEAL_ACCENT,
            strokeWidth = 10f,
            glowColor = argb(80, TEAL_ACCENT),
            padding = 42f,
        )
    } else {
        val mutedLine = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = argb(85, TEAL_ACCENT)
            strokeWidth = 3f
        }
        canvas.drawLine(140f, 540f, KARTU_WIDTH - 140f, 540f, mutedLine)
    }

    val panel = RectF(76f, 940f, KARTU_WIDTH - 76f, KARTU_HEIGHT - 76f)
    canvas.drawRect(panel, Paint().apply { color = argb(165, 0x04090D) })
    canvas.drawRect(
        panel,
        Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            color = argb(120, TEAL_ACCENT)
            strokeWidth = 2f
        },
    )

    val titlePaint = textPaint(Color.WHITE, 58f, bold = true)
    canvas.drawText(fitSingleLine(data.mountainTitle, titlePaint, panel.width() - 64f), panel.left + 32f, panel.top + 86f, titlePaint)

    val labelPaint = textPaint(argb(175, Color.WHITE), 22f, letterSpacing = 0.14f, monospace = true)
    val valuePaint = textPaint(Color.WHITE, 46f, bold = true)
    val items = listOf(
        "JARAK" to data.distanceLabel,
        "WAKTU" to data.timeLabel,
        "NAIK" to data.gainLabel,
        "PUNCAK" to data.maxElevationLabel,
    )
    val colW = (panel.width() - 64f) / 2f
    items.forEachIndexed { i, (label, value) ->
        val x = panel.left + 32f + (i % 2) * colW
        val y = panel.top + 162f + (i / 2) * 102f
        canvas.drawText(label, x, y, labelPaint)
        canvas.drawText(fitSingleLine(value, valuePaint, colW - 16f), x, y + 50f, valuePaint)
    }
}
