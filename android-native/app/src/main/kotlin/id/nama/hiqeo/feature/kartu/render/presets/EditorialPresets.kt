package id.nama.hiqeo.feature.kartu.render.presets

import android.graphics.Paint
import android.graphics.RectF
import androidx.core.graphics.withRotation
import id.nama.hiqeo.feature.kartu.domain.KartuData
import id.nama.hiqeo.feature.kartu.render.CardCanvas
import id.nama.hiqeo.feature.kartu.render.CardFont
import id.nama.hiqeo.feature.kartu.render.alpha
import kotlin.math.min

/** Batang tegak dari tepi atas dengan judul di kakinya dan tanggal berdiri di sampingnya. */
internal fun CardCanvas.drawEditorialStem(data: KartuData) {
    if (!hasPhoto) backdrop()
    scrim(0.26f, 0.1f, 0.68f)
    val edge = u * 0.07f
    val stem = u * 0.02f
    val left = edge + u * 0.06f
    val foot = h * if (landscape) 0.5f else 0.42f
    fill(RectF(left, 0f, left + stem, foot), accent)
    canvas.withRotation(-90f, left - u * 0.024f, foot) {
        text(data.dateLabel(), left - u * 0.024f, foot, u * 0.034f, foot - edge, spacing = 0.08f)
    }
    val titleLeft = left + stem + u * 0.036f
    block(title.uppercase(), titleLeft, foot + u * 0.02f, u * 0.15f, w - edge - titleLeft, 3, font = CardFont.Heavy, spacing = -0.02f, lineHeight = 0.88f, bottom = true)
    block(subtitle, titleLeft, foot + u * 0.045f, u * 0.04f, u * 0.62f, 3, ink.alpha(0.92f), CardFont.Medium, lineHeight = 1.12f)

    val base = h - edge
    val km = text("km", w - edge, base, u * 0.056f, u * 0.12f, accent, align = Paint.Align.RIGHT, italic = true)
    val distance = text(data.distanceKmDigits, w - edge - km - u * 0.014f, base, u * 0.14f, u * 0.4f, font = CardFont.Heavy, align = Paint.Align.RIGHT, spacing = -0.03f)
    val room = min(u * 0.5f, w - 2 * edge - km - distance - u * 0.05f)
    text("Pace ${data.averagePaceLabel}", edge, base, u * 0.034f, room, ink.alpha(0.86f), CardFont.Medium)
    text("${data.gainLabel}  ·  ${data.timeLabel}", edge, base - u * 0.052f, u * 0.042f, room)
    brand(edge, base - u * 0.122f)
}

/** Satu angka besar di kiri bawah: langkah bila tercatat, selain itu jarak. */
internal fun CardCanvas.drawHeroNumeral(data: KartuData) {
    if (!hasPhoto) backdrop()
    scrim(0.1f, 0.14f, 0.7f)
    val edge = u * 0.072f
    val steps = data.stepsLabel
    val base = h - edge - u * 0.044f
    val cells = listOfNotNull(
        if (steps != null) data.distanceLabel to "Jarak" else data.timeLabel to "Durasi",
        data.gainLabel to "Tanjakan",
        data.caloriesLabel?.let { it to "Kalori" } ?: if (steps != null) data.timeLabel to "Durasi" else data.averagePaceLabel to "Pace rata",
    )
    stats(cells, edge, base, min(w - 2 * edge, u * 0.9f) / 3, u * 0.056f)
    val lineBase = base - u * 0.12f
    text(listOf(if (steps != null) "Langkah" else "", title, data.dateText()).filter { it.isNotEmpty() }.joinToString("  ·  "), edge, lineBase, u * 0.042f, w - 2 * edge, ink.alpha(0.94f))
    val size = min(h * 0.18f, w * 0.25f)
    val heroBase = lineBase - u * 0.078f
    val hero = text(steps ?: data.distanceKmDigits, edge - size * 0.04f, heroBase, size, w - 2 * edge - u * 0.14f, font = CardFont.Heavy, spacing = -0.045f)
    if (steps == null) text("km", edge + hero + u * 0.012f, heroBase, u * 0.06f, u * 0.14f, accent)
    brand(edge, heroBase - size * 0.9f)
}

/** Bentuk rute beraksen di atas daftar angka bergaya struk. */
internal fun CardCanvas.drawRouteReceipt(data: KartuData) {
    if (!hasPhoto) backdrop()
    scrim(0.3f, 0.36f, 0.42f)
    val edge = u * 0.08f
    val rows = listOfNotNull(
        "Jarak" to data.distanceLabel,
        "Durasi" to data.timeLabel,
        "Pace rata" to data.averagePaceLabel,
        "Tanjakan" to data.gainLabel,
        "Elev. maks" to data.maxElevationShortLabel,
        data.stepsLabel?.let { "Langkah" to it } ?: data.caloriesLabel?.let { "Kalori" to it },
    )
    val pitch = u * 0.066f
    val header = u * 0.15f
    val column = min(w * if (landscape) 0.42f else 0.72f, u * 0.78f)
    val receipt = header + pitch * rows.size
    val side = landscape && data.hasRoute
    val routeH = if (data.hasRoute && !landscape) min(h - 2 * edge - receipt - u * 0.05f, u * 0.5f) else 0f
    var y = (h - receipt - if (routeH > 0) routeH + u * 0.05f else 0f) / 2
    val x = if (side) w - edge - column else (w - column) / 2
    if (side) route(data.route, RectF(edge, h * 0.2f, x - edge, h * 0.8f), u * 0.014f, accent, ink)
    if (routeH > 0) {
        route(data.route, RectF(w * 0.2f, y, w * 0.8f, y + routeH), u * 0.014f, accent, ink)
        y += routeH + u * 0.05f
    }
    brand(x + column / 2, y + u * 0.034f, Paint.Align.CENTER)
    text(listOf(title.uppercase(), data.dateLabel()).filter { it.isNotEmpty() }.joinToString("  ·  "), x + column / 2, y + u * 0.1f, u * 0.036f, column, align = Paint.Align.CENTER, spacing = 0.03f)
    y += header
    rows.forEach { (label, value) ->
        val base = y + pitch * 0.66f
        val start = x + text(label, x, base, u * 0.038f, column * 0.5f, ink.alpha(0.86f), CardFont.Medium) + u * 0.018f
        val end = x + column - text(value, x + column, base, u * 0.04f, column * 0.5f, font = CardFont.Heavy, align = Paint.Align.RIGHT) - u * 0.018f
        var dotX = start
        while (dotX <= end) {
            dot(dotX, base - u * 0.006f, u * 0.0024f, ink.alpha(0.6f))
            dotX += u * 0.014f
        }
        y += pitch
    }
}

/** Pola garis putus berselang-seling dengan judul miring yang hanya berupa garis tepi. */
internal fun CardCanvas.drawKineticDash(data: KartuData) {
    // Foto diberi lapisan warna preset, jadi kartunya tetap satu nada.
    if (hasPhoto) fill(RectF(0f, 0f, w, h), style.preset.backdrop[0].alpha(0.72f)) else backdrop()
    val edge = u * 0.07f
    val name = title.uppercase()
    val outline = paint(u * 0.3f, accent, CardFont.Heavy, 0.02f, italic = true)
    outline.textSize *= min(1f, (w - 2 * edge) / (outline.measureText(name) * 1.04f).coerceAtLeast(1f)).coerceAtMost(0.2f / 0.3f)
    // Judul panjang menjadi kecil; di bawah ukuran ini garis tepinya menyatu, jadi hurufnya diisi.
    if (outline.textSize > u * 0.07f) {
        outline.style = Paint.Style.STROKE
        outline.strokeWidth = u * 0.005f
        outline.strokeJoin = Paint.Join.ROUND
    }
    var top = edge
    if (name.isNotEmpty()) {
        top += outline.textSize * 0.74f
        canvas.drawText(name, edge, top, outline)
        top += u * 0.05f
    }
    top += u * 0.034f
    text("${data.dateText()}  ·  Pace ${data.averagePaceLabel}", edge, top, u * 0.036f, w * 0.6f, ink.alpha(0.9f), CardFont.Medium)
    brand(w - edge, top, Paint.Align.RIGHT)

    val statBase = h - edge - u * 0.044f
    val fieldTop = top + u * 0.04f
    val fieldBottom = statBase - u * 0.13f
    val dash = u * 0.044f
    val thick = dash * 0.2f
    var row = 0
    var y = fieldTop
    while (y + thick <= fieldBottom) {
        var x = if (row % 2 == 0) 0f else -dash * 0.74f
        while (x < w) {
            fill(RectF(x, y, x + dash, y + thick), accent.alpha(0.34f))
            x += dash * 1.48f
        }
        y += thick * 3.6f
        row++
    }
    val area = RectF(w * 0.16f, fieldTop + u * 0.03f, w * 0.84f, fieldBottom - u * 0.03f)
    if (data.hasRoute) route(data.route, area, u * 0.02f, ink, accent)
    stats(listOf(data.distanceLabel to "Jarak", data.gainLabel to "Tanjakan", data.timeLabel to "Durasi"), edge, statBase, (w - 2 * edge) / 3, u * 0.068f, shadow = false)
}
