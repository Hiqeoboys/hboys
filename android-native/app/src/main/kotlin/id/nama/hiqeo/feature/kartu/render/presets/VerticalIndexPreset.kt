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

/** Preset 1 (SignatureAlways): indeks editorial vertikal dengan garis datum & blok metrik bawah. */
internal fun drawVerticalIndexPreset(canvas: Canvas, data: KartuData, backdrop: Bitmap?, showBrand: Boolean) {
    val full = RectF(0f, 0f, KARTU_WIDTH.toFloat(), KARTU_HEIGHT.toFloat())
    canvas.drawColor(0xFF0E1520.toInt())
    if (backdrop != null) {
        drawBackdropCover(canvas, backdrop, full)
        drawVerticalScrim(canvas, full, argb(175, 0x0A101A), argb(115, 0x0A101A), argb(225, 0x070B12))
    } else {
        drawVerticalScrim(canvas, full, 0xFF152236.toInt(), 0xFF0E1520.toInt(), 0xFF080D15.toInt())
    }

    val hairline = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = argb(85, Color.WHITE)
        strokeWidth = 2f
    }
    canvas.drawLine(80f, 76f, 80f, KARTU_HEIGHT - 76f, hairline)
    canvas.drawLine(80f, 152f, KARTU_WIDTH - 76f, 152f, hairline)
    canvas.drawLine(80f, 1020f, KARTU_WIDTH - 76f, 1020f, hairline)

    val labelPaint = textPaint(argb(190, Color.WHITE), 24f, bold = false, letterSpacing = 0.16f, monospace = true)
    canvas.drawText("01 / CATATAN LINTASAN", 112f, 122f, labelPaint)
    if (showBrand) {
        drawBrandMark(canvas, KARTU_WIDTH - 76f, 122f, Color.WHITE, Paint.Align.RIGHT)
    }

    val datePaint = textPaint(argb(180, Color.WHITE), 26f, letterSpacing = 0.14f, monospace = true)
    canvas.drawText(data.dateLabel(), 112f, 224f, datePaint)

    val titlePaint = textPaint(Color.WHITE, 72f, bold = true)
    canvas.drawText(fitSingleLine(data.mountainTitle, titlePaint, KARTU_WIDTH - 192f), 112f, 314f, titlePaint)

    val routeBox = RectF(112f, 390f, KARTU_WIDTH - 80f, 960f)
    if (data.hasRoute) {
        drawRoutePolyline(
            canvas = canvas,
            data = data,
            box = routeBox,
            strokeColor = Color.WHITE,
            strokeWidth = 8f,
            glowColor = argb(65, 0x38BDF8),
            padding = 36f,
        )
    } else {
        canvas.drawLine(112f, 675f, KARTU_WIDTH - 80f, 675f, hairline)
    }

    val statLabel = textPaint(argb(165, Color.WHITE), 22f, letterSpacing = 0.15f, monospace = true)
    val statValue = textPaint(Color.WHITE, 54f, bold = true)
    val colWidth = (KARTU_WIDTH - 192f) / 3f
    val stats = listOf(
        "JARAK" to data.distanceLabel,
        "DURASI" to data.timeLabel,
        "TANJAKAN" to data.gainLabel,
    )
    stats.forEachIndexed { idx, (label, value) ->
        val x = 112f + idx * colWidth
        canvas.drawText(label, x, 1088f, statLabel)
        canvas.drawText(fitSingleLine(value, statValue, colWidth - 16f), x, 1158f, statValue)
    }

    val footerText = "PUNCAK ${data.maxElevationLabel}  ·  PACE ${data.averagePaceLabel}"
    canvas.drawText(fitSingleLine(footerText, labelPaint, KARTU_WIDTH - 192f), 112f, 1246f, labelPaint)
}
