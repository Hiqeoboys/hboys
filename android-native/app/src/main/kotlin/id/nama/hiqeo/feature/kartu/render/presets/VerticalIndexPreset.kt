package id.nama.hiqeo.feature.kartu.render.presets

import android.graphics.Paint
import android.graphics.RectF
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.kartu.domain.KartuData
import id.nama.hiqeo.feature.kartu.domain.readableInkOn
import id.nama.hiqeo.feature.kartu.render.CardCanvas
import id.nama.hiqeo.feature.kartu.render.CardFont
import id.nama.hiqeo.feature.kartu.render.alpha

/** Judul serif di tengah, lalu indeks dua kolom di sepanjang garis tegak. */
internal fun CardCanvas.drawVerticalIndex(data: KartuData) {
    if (!hasPhoto) backdrop()
    scrim(0.42f, 0.34f, 0.56f)
    val edge = u * 0.09f
    val center = w / 2
    var y = edge * 0.9f
    y += block(title, center, y, u * 0.098f, w - 2 * edge, 2, font = CardFont.Serif, align = Paint.Align.CENTER, lineHeight = 0.96f)
    y += u * 0.018f
    y += block(subtitle, center, y, u * 0.034f, w - 2 * edge, 2, ink.alpha(0.88f), CardFont.Medium, Paint.Align.CENTER)

    val bottom = h - edge * 0.9f
    brand(center, bottom, Paint.Align.CENTER)
    val top = y + u * 0.05f
    val floor = bottom - u * 0.09f
    val column = if (landscape) w * 0.28f else edge + (w - 2 * edge) * 0.22f
    line(column, top, column, floor, ink.alpha(0.72f), u * 0.0028f)

    val rows = listOf(
        Triple(R.drawable.ic_lucide_route, "JARAK & WAKTU", "${data.distanceLabel}  ·  ${data.timeLabel}"),
        Triple(R.drawable.ic_lucide_mountain, "ELEVASI", "Tanjakan ${data.gainLabel}  ·  Maks ${data.maxElevationShortLabel}"),
        Triple(R.drawable.ic_lucide_gauge, "RITME", "Pace rata ${data.averagePaceLabel}  ·  ${data.dateText()}"),
        Triple(R.drawable.ic_lucide_activity, "INTENSITAS", ""),
    ).take(((floor - top) / (u * 0.128f)).toInt().coerceIn(2, 4)) // Kartu pendek kehilangan baris terakhir, bukan menumpuk.
    val pitch = (floor - top) / rows.size
    val icon = u * 0.06f
    val left = column + u * 0.038f
    rows.forEachIndexed { i, (glyph, tag, value) ->
        val rowTop = top + pitch * i + (pitch - u * 0.115f) / 2
        icon(glyph, column - u * 0.055f - icon, rowTop + u * 0.002f, icon, ink)
        val size = u * 0.03f
        val tagWidth = paint(size, ink, CardFont.Heavy, 0.06f).measureText(tag) + u * 0.036f
        fill(RectF(left, rowTop, left + tagWidth, rowTop + size * 1.6f), accent)
        text(tag, left + u * 0.018f, rowTop + size * 1.16f, size, tagWidth, readableInkOn(accent), CardFont.Heavy, spacing = 0.06f, shadow = false)
        if (value.isNotEmpty()) {
            text(value, left, rowTop + u * 0.1f, u * 0.039f, w - edge * 0.6f - left)
        } else {
            val square = u * 0.036f
            repeat(5) { n ->
                val x = left + n * square * 1.4f
                val box = RectF(x, rowTop + u * 0.066f, x + square, rowTop + u * 0.066f + square)
                if (n < data.effortScore) fill(box, accent) else outline(box, ink.alpha(0.8f), u * 0.0035f)
            }
        }
    }
}
