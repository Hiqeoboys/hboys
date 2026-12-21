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
import id.nama.hiqeo.feature.kartu.render.drawRoutePolyline
import id.nama.hiqeo.feature.kartu.render.drawVerticalScrim
import id.nama.hiqeo.feature.kartu.render.fitSingleLine
import id.nama.hiqeo.feature.kartu.render.textPaint

private const val MATTE_PAPER = 0xFFF1EFE8.toInt()
private const val MATTE_INK = 0xFF0C1B33.toInt()

/** Preset 4 (None): bingkai matte tajam 0 derajat tanpa logo Hiqeo di semua tier. */
internal fun drawMattePrintPreset(canvas: Canvas, data: KartuData, backdrop: Bitmap?) {
    canvas.drawColor(MATTE_PAPER)

    val viewport = RectF(64f, 64f, KARTU_WIDTH - 64f, 1020f)
    canvas.drawRect(viewport, Paint().apply { color = 0xFF101926.toInt() })
    if (backdrop != null) {
        canvas.save()
        canvas.clipRect(viewport)
        drawBackdropCover(canvas, backdrop, viewport)
        drawVerticalScrim(canvas, viewport, argb(70, 0x0B121D), argb(40, 0x0B121D), argb(150, 0x0B121D))
        canvas.restore()
    } else {
        drawVerticalScrim(canvas, viewport, 0xFF1A283B.toInt(), 0xFF101926.toInt(), 0xFF0B111B.toInt())
    }

    if (data.hasRoute) {
        drawRoutePolyline(
            canvas = canvas,
            data = data,
            box = RectF(viewport.left + 72f, viewport.top + 84f, viewport.right - 72f, viewport.bottom - 84f),
            strokeColor = Color.WHITE,
            strokeWidth = 9f,
            glowColor = argb(65, Color.WHITE),
            padding = 28f,
        )
    }

    val titlePaint = textPaint(MATTE_INK, 54f, bold = true)
    val datePaint = textPaint(argb(175, MATTE_INK), 26f, align = Paint.Align.RIGHT, letterSpacing = 0.14f, monospace = true)
    canvas.drawText(data.dateLabel(), KARTU_WIDTH - 64f, 1120f, datePaint)
    val maxTitleW = (KARTU_WIDTH - 128f) - datePaint.measureText(data.dateLabel()) - 28f
    canvas.drawText(fitSingleLine(data.mountainTitle.uppercase(), titlePaint, maxTitleW), 64f, 1126f, titlePaint)

    val rulePaint = Paint().apply {
        color = argb(55, MATTE_INK)
        strokeWidth = 2f
    }
    canvas.drawLine(64f, 1164f, KARTU_WIDTH - 64f, 1164f, rulePaint)

    val metricsPaint = textPaint(argb(215, MATTE_INK), 30f, bold = true, letterSpacing = 0.08f, monospace = true)
    val summary = "${data.distanceLabel}  ·  ${data.timeLabel}  ·  ${data.gainLabel}  ·  ${data.maxElevationLabel}"
    canvas.drawText(fitSingleLine(summary, metricsPaint, KARTU_WIDTH - 128f), 64f, 1236f, metricsPaint)
}
