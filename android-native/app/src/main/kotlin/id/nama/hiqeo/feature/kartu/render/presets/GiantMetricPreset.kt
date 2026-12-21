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

/** Preset 3 (FreeOnly): angka jarak raksasa dengan bilah metrik tajam di bagian bawah. */
internal fun drawGiantMetricPreset(canvas: Canvas, data: KartuData, backdrop: Bitmap?, showBrand: Boolean) {
    val full = RectF(0f, 0f, KARTU_WIDTH.toFloat(), KARTU_HEIGHT.toFloat())
    canvas.drawColor(0xFF101318.toInt())
    if (backdrop != null) {
        drawBackdropCover(canvas, backdrop, full)
        drawVerticalScrim(canvas, full, argb(165, 0x0B0E14), argb(120, 0x0B0E14), argb(235, 0x080A0F))
    } else {
        drawVerticalScrim(canvas, full, 0xFF1B202A.toInt(), 0xFF101318.toInt(), 0xFF0A0C10.toInt())
    }

    val topMeta = textPaint(argb(200, 0xECECE6), 24f, letterSpacing = 0.16f, monospace = true)
    canvas.drawText(data.dateLabel(), 76f, 114f, topMeta)
    if (showBrand) {
        drawBrandMark(canvas, KARTU_WIDTH - 76f, 114f, Color.WHITE, Paint.Align.RIGHT)
    }

    val titlePaint = textPaint(Color.WHITE, 52f, bold = true)
    canvas.drawText(fitSingleLine(data.mountainTitle, titlePaint, KARTU_WIDTH - 152f), 76f, 192f, titlePaint)

    if (data.hasRoute) {
        drawRoutePolyline(
            canvas = canvas,
            data = data,
            box = RectF(KARTU_WIDTH - 360f, 240f, KARTU_WIDTH - 76f, 520f),
            strokeColor = 0xFFECECE6.toInt(),
            strokeWidth = 6f,
            padding = 18f,
        )
    }

    val heroPaint = textPaint(Color.WHITE, 236f, bold = true)
    val digits = fitSingleLine(data.distanceKmDigits, heroPaint, KARTU_WIDTH - 152f)
    canvas.drawText(digits, 72f, 845f, heroPaint)

    val unitPaint = textPaint(0xFFECECE6.toInt(), 42f, bold = true, letterSpacing = 0.2f, monospace = true)
    canvas.drawText("KILOMETER", 78f, 916f, unitPaint)

    val divider = Paint().apply {
        color = argb(110, Color.WHITE)
        strokeWidth = 2f
    }
    canvas.drawLine(76f, 1020f, KARTU_WIDTH - 76f, 1020f, divider)

    val labelPaint = textPaint(argb(170, Color.WHITE), 22f, letterSpacing = 0.14f, monospace = true)
    val valuePaint = textPaint(Color.WHITE, 48f, bold = true)
    val cols = listOf(
        "DURASI" to data.timeLabel,
        "TANJAKAN" to data.gainLabel,
        (if (data.isJogging) "PACE" else "PUNCAK") to (if (data.isJogging) data.averagePaceLabel else data.maxElevationLabel),
    )
    val colW = (KARTU_WIDTH - 152f) / 3f
    cols.forEachIndexed { idx, (label, value) ->
        val x = 76f + idx * colW
        canvas.drawText(label, x, 1096f, labelPaint)
        canvas.drawText(fitSingleLine(value, valuePaint, colW - 16f), x, 1166f, valuePaint)
    }
}
