package id.nama.hiqeo.feature.kartu.render.presets

import android.graphics.Paint
import android.graphics.RectF
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.kartu.domain.KartuData
import id.nama.hiqeo.feature.kartu.domain.readableInkOn
import id.nama.hiqeo.feature.kartu.render.CardCanvas
import id.nama.hiqeo.feature.kartu.render.CardFont
import id.nama.hiqeo.feature.kartu.render.alpha
import kotlin.math.max

/** Kepala bertipografi campuran, tiga kapsul metrik, dan angka jarak raksasa yang tembus pandang. */
internal fun CardCanvas.drawGiantMetric(data: KartuData) {
    if (!hasPhoto) backdrop()
    scrim(0.36f, 0.14f, 0.34f)
    val edge = u * 0.07f
    val center = w / 2
    var y = edge
    y += block(title, center, y, u * 0.072f, w - 2 * edge, 2, align = Paint.Align.CENTER)
    y += u * 0.052f
    text(subtitle, center, y, u * 0.046f, w - 2 * edge, ink.alpha(0.92f), CardFont.Medium, Paint.Align.CENTER, italic = true)
    y += u * 0.058f
    text("${data.dateText()}  ·  ${data.averagePaceLabel}", center, y, u * 0.034f, w - 2 * edge, ink.alpha(0.88f), CardFont.Medium, Paint.Align.CENTER)

    val metrics = listOf(
        Triple(R.drawable.ic_lucide_footprints, "Jarak", data.distanceLabel),
        Triple(R.drawable.ic_lucide_timer, "Durasi", data.timeLabel),
        Triple(R.drawable.ic_lucide_trending_up, "Tanjakan", data.gainLabel),
    )
    val size = u * 0.037f
    val pad = u * 0.03f
    val measure = paint(size, ink, CardFont.Bold)
    val width = metrics.maxOf { measure.measureText("${it.second}  ${it.third}") } + size * 1.2f + pad * 2.6f
    val height = u * 0.082f
    val gap = u * 0.02f
    y += u * 0.05f
    val fill = accent.alpha(0.9f)
    val onFill = readableInkOn(accent)
    metrics.forEachIndexed { i, (glyph, label, value) ->
        val left = if (landscape) center - (width * 3 + gap * 2) / 2 + i * (width + gap) else center - width / 2
        val top = if (landscape) y else y + i * (height + gap)
        fill(RectF(left, top, left + width, top + height), fill)
        icon(glyph, left + pad, top + (height - size * 1.2f) / 2, size * 1.2f, onFill)
        val base = top + height / 2 + size * 0.36f
        text(label, left + pad * 1.6f + size * 1.2f, base, size, width, onFill.alpha(0.72f), CardFont.Medium, shadow = false)
        text(value, left + width - pad, base, size, width, onFill, align = Paint.Align.RIGHT, shadow = false)
    }
    y += if (landscape) height else height * 3 + gap * 2

    val bottom = h - edge
    brand(center, bottom, Paint.Align.CENTER)
    val floor = if (showBrand) bottom - u * 0.08f else bottom
    // Angka mengisi sisa ruang di bawah kapsul.
    val hero = "${data.distanceKmDigits} KM"
    val giant = paint(u * 0.4f, ink, CardFont.Heavy, -0.04f)
    val fit = minOf(1f, (w - 2 * edge) / giant.measureText(hero), max(0.1f, (floor - y - u * 0.04f) / (u * 0.4f * 0.74f)))
    text(hero, center, y + (floor - y + u * 0.4f * fit * 0.72f) / 2, u * 0.4f * fit, w, ink.alpha(0.46f), CardFont.Heavy, Paint.Align.CENTER, -0.04f, shadow = false)
}
