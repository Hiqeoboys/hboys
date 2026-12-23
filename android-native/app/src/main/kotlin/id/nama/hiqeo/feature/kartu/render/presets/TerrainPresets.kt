package id.nama.hiqeo.feature.kartu.render.presets

import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import id.nama.hiqeo.feature.kartu.domain.KartuData
import id.nama.hiqeo.feature.kartu.domain.NormalizedPoint
import id.nama.hiqeo.feature.kartu.domain.readableInkOn
import id.nama.hiqeo.feature.kartu.render.CardCanvas
import id.nama.hiqeo.feature.kartu.render.CardFont
import id.nama.hiqeo.feature.kartu.render.alpha
import kotlin.math.hypot
import kotlin.math.min

/** Bidang matte dengan lubang berbentuk gunung; fotonya terlihat lewat lubang itu dan di sekeliling bidang. */
internal fun CardCanvas.drawPeakWindow(data: KartuData) {
    if (!hasPhoto) backdrop()
    scrim(0.1f, 0.05f, 0.14f)
    val width = w * if (landscape) 0.6f else 0.8f
    val height = min(h * 0.84f, u * 0.98f)
    val card = RectF((w - width) / 2, (h - height) / 2, (w + width) / 2, (h + height) / 2)
    val inset = u * 0.05f
    fun name(draw: Boolean) = block(title, card.left + inset, card.top + inset, u * 0.074f, width - 2 * inset, 2, font = CardFont.Heavy, spacing = -0.02f, lineHeight = 0.96f, shadow = false, draw = draw)
    val hole = RectF(card.left + inset, card.top + inset + name(false) + u * 0.045f, card.right - inset, card.bottom - u * 0.25f)
    // Tanpa data ketinggian dipakai siluet tiga puncak: hiasan, bukan profil.
    val heights = data.elevationBuckets(24).ifEmpty { listOf(0.2f, 0.55f, 0.38f, 1f, 0.5f, 0.72f, 0.24f) }
    val shape = Path().apply {
        fillType = Path.FillType.EVEN_ODD
        addRect(card, Path.Direction.CW)
        moveTo(hole.left, hole.bottom)
        heights.forEachIndexed { i, value -> lineTo(hole.left + hole.width() * i / heights.lastIndex, hole.bottom - hole.height() * value) }
        lineTo(hole.right, hole.bottom)
        close()
    }
    fill(shape, accent)
    name(true)
    text(subtitle, card.left + inset, hole.bottom + u * 0.066f, u * 0.034f, width - 2 * inset, ink.alpha(0.8f), spacing = 0.04f, shadow = false)
    val cells = listOf(data.distanceLabel to "Jarak", data.gainLabel to "Tanjakan", data.timeLabel to "Durasi")
    stats(cells, card.left + inset, card.bottom - inset - u * 0.04f, (width - 2 * inset) / 3, u * 0.05f, shadow = false)
    brand(card.right - inset, card.top - u * 0.028f, Paint.Align.RIGHT, color = readableInkOn(solid ?: style.preset.backdrop[1]))
}

/** Titik di [points] pada pecahan panjang [fraction], supaya puncak jatuh di tempat sebenarnya di rute. */
internal fun pointAlong(points: List<NormalizedPoint>, fraction: Float): NormalizedPoint {
    val lengths = points.zipWithNext { a, b -> hypot(b.x - a.x, b.y - a.y) }
    var left = lengths.sum() * fraction.coerceIn(0f, 1f)
    lengths.forEachIndexed { i, length ->
        if (left <= length && length > 0f) {
            val t = left / length
            return NormalizedPoint(points[i].x + (points[i + 1].x - points[i].x) * t, points[i].y + (points[i + 1].y - points[i].y) * t)
        }
        left -= length
    }
    return points.last()
}

/** Rute dengan titik kontrol berlabel di antara garis datum dan bilah angka. */
internal fun CardCanvas.drawWaypointLine(data: KartuData) {
    if (!hasPhoto) backdrop()
    scrim(0.4f, 0.16f, 0.4f)
    val edge = u * 0.07f
    val datum = edge + u * 0.15f
    text(title, edge, datum - u * 0.072f, u * 0.07f, w - 2 * edge - if (showBrand) u * 0.24f else 0f, font = CardFont.Heavy, spacing = -0.02f, minScale = 0.45f)
    brand(w - edge, datum - u * 0.076f, Paint.Align.RIGHT)
    text(data.dateText(), edge, datum - u * 0.02f, u * 0.035f, w * 0.4f, ink.alpha(0.9f), CardFont.Medium)
    text("Maks ${data.maxElevationShortLabel}  ·  Min ${data.minElevationLabel}", w - edge, datum - u * 0.02f, u * 0.035f, w * 0.5f, ink.alpha(0.9f), CardFont.Medium, Paint.Align.RIGHT)
    line(edge, datum, w - edge, datum, accent, u * 0.0035f)

    val strip = RectF(0f, h - u * 0.17f, w, h)
    val middle = RectF(edge + u * 0.06f, datum + u * 0.1f, w - edge - u * 0.06f, strip.top - u * 0.16f)
    text(subtitle, edge, strip.top - u * 0.045f, u * 0.038f, w - 2 * edge, ink.alpha(0.94f), CardFont.Medium)
    if (data.hasRoute) {
        val points = route(data.route, middle, u * 0.01f, ink, accent)
        val taken = ArrayList<RectF>()
        val size = u * 0.034f
        val nodes = listOfNotNull(
            data.profile.takeIf { it.size >= 2 }?.maxBy { it.altitudeM }?.let { "PUNCAK" to pointAlong(points, it.fraction.toFloat()) },
            "MULAI" to points.first(),
            "SELESAI" to points.last(),
        )
        nodes.forEach { (label, at) ->
            val half = u * 0.013f
            fill(RectF(at.x - half, at.y - half, at.x + half, at.y + half), accent)
            outline(RectF(at.x - half, at.y - half, at.x + half, at.y + half), 0xFF0E131B.toInt(), u * 0.004f)
            val width = paint(size, ink, CardFont.Heavy, 0.06f).measureText(label)
            val left: Float
            val base: Float
            if (label == "PUNCAK") {
                left = if (at.x + half * 2 + width > w - edge) at.x - half * 2 - width else at.x + half * 2
                base = at.y + size * 0.36f
            } else {
                // Ujung rute: label di sisi yang tidak dilewati garisnya.
                val near = pointAlong(points, if (label == "MULAI") 0.06f else 0.94f)
                left = (if (near.x > at.x) at.x + half - width else at.x - half).coerceIn(edge, w - edge - width)
                base = if (near.y < at.y) at.y + half + size * 1.1f else at.y - half - size * 0.5f
            }
            val rect = RectF(left, base - size, left + width, base + size * 0.2f)
            // Pada jalur pulang-pergi mulai dan selesai bertumpuk; label kedua dilewati, bukan ditindih.
            if (taken.none { RectF.intersects(it, rect) }) {
                taken += rect
                text(label, left, base, size, width + 1f, font = CardFont.Heavy, spacing = 0.06f)
            }
        }
    }
    if (solid == null) fill(strip, 0x7A07090D)
    stats(listOf(data.distanceLabel to "Jarak", data.gainLabel to "Tanjakan", data.timeLabel to "Durasi"), edge, strip.top + u * 0.086f, (w - 2 * edge) / 3, u * 0.06f)
}
