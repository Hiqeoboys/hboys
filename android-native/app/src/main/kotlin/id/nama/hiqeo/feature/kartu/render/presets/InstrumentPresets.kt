package id.nama.hiqeo.feature.kartu.render.presets

import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import androidx.core.graphics.withClip
import id.nama.hiqeo.feature.kartu.domain.KartuData
import id.nama.hiqeo.feature.kartu.domain.luminance
import id.nama.hiqeo.feature.kartu.render.CardCanvas
import id.nama.hiqeo.feature.kartu.render.CardFont
import id.nama.hiqeo.feature.kartu.render.alpha
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.sin

/** Lima panel instrumen; tiap alat ukur dihitung dari angka sesi, bukan hiasan. */
internal fun CardCanvas.drawModularDeck(data: KartuData) {
    if (!hasPhoto) backdrop()
    val panel = (if (luminance(ink) > 0.42) 0xFF191C22 else 0xFFE0E0DC).toInt().alpha(if (hasPhoto) 0.86f else 1f)
    val pad = u * 0.05f
    val gap = u * 0.024f
    val columns = if (landscape) 2 else 1
    val perColumn = if (landscape) 3 else 5
    val stripW = (w - 2 * pad - gap * (columns - 1)) / columns
    fun strip(index: Int, label: String, value: String, instrument: (RectF) -> Unit) {
        val column = index / perColumn
        val inColumn = if (column == 0) perColumn else 5 - perColumn
        val stripH = (h - 2 * pad - gap * (inColumn - 1)) / inColumn
        val left = pad + column * (stripW + gap)
        val top = pad + index % perColumn * (stripH + gap)
        val rect = RectF(left, top, left + stripW, top + stripH)
        rounded(rect, u * 0.022f, panel)
        val inset = u * 0.04f
        val size = min(stripH * 0.42f, u * 0.115f)
        val labelSize = min(stripH * 0.19f, u * 0.036f).coerceAtLeast(u * 0.03f)
        val content = (labelSize + size * 0.95f)
        val first = rect.centerY() - content / 2 + labelSize * 0.75f
        text(label, rect.left + inset, first, labelSize, stripW * 0.5f, ink.alpha(0.72f), CardFont.Bold, shadow = false, minScale = 0.84f)
        text(value, rect.left + inset, first + size * 0.98f, size, stripW * 0.5f, font = CardFont.Heavy, spacing = -0.02f, shadow = false)
        instrument(RectF(rect.left + stripW * 0.58f, rect.top + stripH * 0.2f, rect.right - inset, rect.bottom - stripH * 0.2f))
    }
    // Skala 20 km: bagian tinta adalah jarak yang ditempuh.
    strip(0, "Jarak", data.distanceLabel) { box ->
        val bar = min(box.height() * 0.5f, u * 0.05f)
        val split = box.left + box.width() * (data.distanceM / 20_000.0).coerceIn(0.05, 1.0).toFloat()
        rounded(RectF(box.left, box.centerY() - bar / 2, box.right, box.centerY() + bar / 2), bar * 0.28f, accent)
        rounded(RectF(box.left, box.centerY() - bar / 2, split, box.centerY() + bar / 2), bar * 0.28f, ink)
    }
    // Dial 1.500 m tanjakan: jarum menunjuk posisinya di antara lima belas garis.
    strip(1, "Tanjakan", data.gainLabel) { box ->
        val radius = min(box.height() * 0.95f, box.width() * 0.5f)
        val cx = box.right - radius
        val cy = box.bottom
        fun ray(fraction: Float, from: Float, to: Float, color: Int, width: Float) {
            val angle = PI * (1 + fraction)
            line(cx + (cos(angle) * radius * from).toFloat(), cy + (sin(angle) * radius * from).toFloat(), cx + (cos(angle) * radius * to).toFloat(), cy + (sin(angle) * radius * to).toFloat(), color, width)
        }
        repeat(15) { ray(it / 14f, if (it % 7 == 0) 0.7f else 0.82f, 1f, ink.alpha(if (it % 7 == 0) 0.9f else 0.5f), u * 0.004f) }
        ray((data.elevationGainM / 1500.0).coerceIn(0.0, 1.0).toFloat(), 0f, 0.86f, accent, u * 0.011f)
        dot(cx, cy, u * 0.014f, ink)
    }
    strip(2, "Durasi  ·  ${data.dateText()}", data.timeLabel) { box ->
        text("Pace rata", box.right, box.centerY() - u * 0.014f, u * 0.032f, box.width(), ink.alpha(0.72f), align = Paint.Align.RIGHT, shadow = false)
        text(data.averagePaceLabel, box.right, box.centerY() + u * 0.044f, u * 0.052f, box.width(), font = CardFont.Heavy, align = Paint.Align.RIGHT, shadow = false)
    }
    strip(3, "Intensitas", "${data.effortScore}/5") { box ->
        val cell = (box.width() - u * 0.012f * 4) / 5
        repeat(5) {
            val left = box.left + it * (cell + u * 0.012f)
            val top = box.bottom - box.height() * (0.36f + it * 0.16f)
            rounded(RectF(left, top, left + cell, box.bottom), u * 0.008f, if (it < data.effortScore) accent else ink.alpha(0.16f))
        }
    }
    strip(4, title.ifEmpty { "Elev. maks" }, data.maxElevationShortLabel) { box ->
        val bars = data.elevationBuckets(17)
        if (showBrand) brand(box.right, box.top + u * 0.02f, Paint.Align.RIGHT, size = u * 0.03f, shadow = false)
        val top = if (showBrand) box.top + u * 0.045f else box.top
        val step = box.width() / 17
        val peak = bars.indices.maxByOrNull { bars[it] }
        bars.forEachIndexed { i, value ->
            val left = box.left + i * step
            rounded(RectF(left, box.bottom - (box.bottom - top) * value, left + step * 0.56f, box.bottom), step * 0.28f, if (i == peak) accent else ink.alpha(0.8f))
        }
    }
}

/** Tabel data di atas, profil ketinggian selebar kartu di bawah; fotonya hitam-putih. */
internal fun CardCanvas.drawElevationTable(data: KartuData) {
    if (!hasPhoto) backdrop()
    scrim(0.6f, 0.34f, 0.3f)
    val edge = u * 0.085f
    val chartTop = h * if (landscape) 0.62f else 0.72f
    elevation(data.profile, RectF(0f, chartTop, w, h), accent)?.let { (x, y) ->
        val mark = u * 0.016f
        fill(Path().apply { moveTo(x, y - mark * 0.6f); lineTo(x - mark, y - mark * 2.4f); lineTo(x + mark, y - mark * 2.4f); close() }, ink)
        val align = if (x < w * 0.2f) Paint.Align.LEFT else if (x > w * 0.8f) Paint.Align.RIGHT else Paint.Align.CENTER
        text(data.maxElevationShortLabel, x, y - mark * 3.2f, u * 0.036f, u * 0.3f, font = CardFont.Heavy, align = align)
    }
    val column = if (landscape) w * 0.4f else w - 2 * edge
    text("DATA RUTE", edge, edge + u * 0.026f, u * 0.034f, column, ink.alpha(0.82f), CardFont.Heavy, spacing = 0.1f)
    var y = edge + u * 0.06f
    y += block(title.uppercase(), edge, y, u * 0.084f, column, 2, accent, CardFont.Heavy, lineHeight = 0.96f)
    y += u * 0.05f
    text(data.dateText(), edge, y, u * 0.036f, column * 0.6f, ink.alpha(0.88f), CardFont.Medium)
    if (landscape) brand(edge, y + u * 0.08f) else brand(w - edge, edge + u * 0.026f, Paint.Align.RIGHT)
    val left = if (landscape) w * 0.54f else edge
    val pitch = min(u * 0.078f, (chartTop - (if (landscape) edge else y + u * 0.03f) - u * 0.02f) / 4)
    var top = if (landscape) edge else y + u * 0.03f
    listOf("Total jarak" to data.distanceLabel, "Tanjakan" to data.gainLabel, "Elev. min" to data.minElevationLabel, "Elev. maks" to data.maxElevationShortLabel).forEach { (label, value) ->
        line(left, top, w - edge, top, ink.alpha(0.4f), u * 0.0022f)
        val base = top + pitch * 0.66f
        text(label, left, base, u * 0.036f, u * 0.4f, ink.alpha(0.86f), CardFont.Medium)
        text(value, w - edge, base, u * 0.042f, u * 0.4f, font = CardFont.Heavy, align = Paint.Align.RIGHT)
        top += pitch
    }
}

/** Kartu dibelah garis tipis menjadi kepala dan empat pita metrik. */
internal fun CardCanvas.drawSlicedBands(data: KartuData) {
    if (!hasPhoto) backdrop()
    scrim(0.34f, 0.3f, 0.42f)
    val edge = u * 0.075f
    val head = h * 0.18f
    val band = (h - head) / 4
    val brandWidth = u * 0.24f
    text(title, edge, head / 2 + u * 0.004f, min(u * 0.066f, head * 0.36f), w - 2 * edge - brandWidth, font = CardFont.Heavy, minScale = 0.46f)
    text(data.dateText(), edge, head / 2 + u * 0.054f, u * 0.034f, w - 2 * edge - brandWidth, ink.alpha(0.88f), CardFont.Medium)
    brand(w - edge, head / 2 + u * 0.022f, Paint.Align.RIGHT)
    val bands = listOf(
        Triple("Jarak", data.distanceLabel, data.stepsLabel?.let { "$it langkah" }),
        Triple("Tanjakan", data.gainLabel, data.maxElevationM?.let { "Maks ${data.maxElevationShortLabel}" }),
        Triple("Durasi", data.timeLabel, data.caloriesLabel),
        Triple("Pace rata", data.averagePaceLabel, null),
    )
    bands.forEachIndexed { i, (label, value, note) ->
        val top = head + band * i
        line(0f, top, w, top, accent, u * 0.003f)
        val middle = top + band / 2
        text(label, edge, middle + if (note == null) u * 0.013f else -u * 0.004f, u * 0.04f, w * 0.34f)
        if (note != null) text(note, edge, middle + u * 0.042f, u * 0.032f, w * 0.34f, ink.alpha(0.84f), CardFont.Medium)
        val size = min(band * 0.52f, w * 0.14f)
        text(value, w - edge, middle + size * 0.36f, size, w * 0.56f, font = CardFont.Heavy, align = Paint.Align.RIGHT, spacing = -0.03f)
    }
}

/** Kotak kaca gelap di tepi kartu, tengahnya dibiarkan untuk foto. */
internal fun CardCanvas.drawCockpitHud(data: KartuData) {
    if (!hasPhoto) backdrop()
    scrim(0.14f, 0.04f, 0.2f)
    val light = luminance(ink) > 0.42
    val glass = if (light) 0xAD090C11.toInt() else 0xC7F4F1EA.toInt()
    val pad = u * 0.05f
    val gap = u * 0.024f
    val inset = u * 0.034f
    fun box(rect: RectF): RectF = rect.also { fill(it, glass); outline(it, ink.alpha(0.3f), u * 0.0024f) }

    val info = box(RectF(pad, pad, pad + (w - 2 * pad - gap) * 0.56f, pad + u * 0.31f))
    val room = info.width() - 2 * inset
    val titleTop = info.top + inset + if (showBrand) u * 0.05f else 0f
    brand(info.left + inset, info.top + inset + u * 0.022f, size = u * 0.03f, shadow = false)
    block(title, info.left + inset, titleTop, u * 0.056f, room, 2, font = CardFont.Heavy, lineHeight = 0.98f, shadow = false)
    text(data.dateText(), info.left + inset, info.bottom - inset, u * 0.033f, room, ink.alpha(0.84f), CardFont.Medium, shadow = false)

    if (data.hasRoute) {
        val map = box(RectF(info.right + gap, pad, w - pad, pad + min(h * 0.44f, u * 0.4f)))
        for (i in 1..3) {
            line(map.left + map.width() * i / 4, map.top, map.left + map.width() * i / 4, map.bottom, ink.alpha(0.1f), u * 0.002f)
            line(map.left, map.top + map.height() * i / 4, map.right, map.top + map.height() * i / 4, ink.alpha(0.1f), u * 0.002f)
        }
        route(data.route, RectF(map.left + inset, map.top + inset, map.right - inset, map.bottom - inset), u * 0.01f)
    }

    var bottom = h - pad
    if (data.profile.size >= 2) {
        val strip = box(RectF(pad, bottom - u * 0.17f, w - pad, bottom))
        canvas.withClip(strip) { elevation(data.profile, RectF(strip.left, strip.top + u * 0.05f, strip.right, strip.bottom), accent) }
        text("Maks ${data.maxElevationShortLabel}", strip.left + inset, strip.top + u * 0.046f, u * 0.032f, strip.width() / 2, shadow = false)
        text("Min ${data.minElevationLabel}", strip.right - inset, strip.top + u * 0.046f, u * 0.032f, strip.width() / 2, ink.alpha(0.84f), CardFont.Medium, Paint.Align.RIGHT, shadow = false)
        bottom = strip.top - gap
    }
    val cell = (w - 2 * pad - 2 * gap) / 3
    listOf(data.distanceLabel to "Jarak", data.gainLabel to "Tanjakan", data.timeLabel to "Durasi").forEachIndexed { i, (value, label) ->
        val left = pad + i * (cell + gap)
        val card = box(RectF(left, bottom - u * 0.15f, left + cell, bottom))
        fill(RectF(card.left, card.top, card.left + u * 0.007f, card.bottom), accent)
        text(label, card.left + inset, card.top + u * 0.054f, u * 0.032f, cell - 2 * inset, ink.alpha(0.84f), CardFont.Medium, shadow = false)
        text(value, card.left + inset, card.top + u * 0.116f, u * 0.056f, cell - 1.6f * inset, font = CardFont.Heavy, shadow = false)
    }
}
