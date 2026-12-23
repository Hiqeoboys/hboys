package id.nama.hiqeo.feature.kartu.render.presets

import android.graphics.Paint
import android.graphics.RectF
import id.nama.hiqeo.feature.kartu.domain.KartuData
import id.nama.hiqeo.feature.kartu.render.CardCanvas
import id.nama.hiqeo.feature.kartu.render.CardFont
import id.nama.hiqeo.feature.kartu.render.alpha

/** Bagian tengah dibiarkan kosong untuk foto; angka di kiri bawah, bentuk rute di kanan bawah. */
internal fun CardCanvas.drawRouteSilhouette(data: KartuData) {
    if (!hasPhoto) backdrop()
    scrim(0.24f, 0.06f, 0.66f)
    val edge = u * 0.072f
    val right = w - edge
    text(listOf(title.uppercase(), data.dateLabel()).filter { it.isNotEmpty() }.joinToString("  ·  "), edge, edge + u * 0.03f, u * 0.034f, w - 2 * edge, spacing = 0.05f)

    val floor = h - edge
    val statBase = floor - u * 0.044f
    stats(listOf(data.gainLabel to "Tanjakan", data.timeLabel to "Durasi"), edge, statBase, u * 0.27f, u * 0.06f)
    val heroBase = statBase - u * 0.115f
    val hero = text(data.distanceKmDigits, edge, heroBase, u * 0.165f, u * 0.42f, font = CardFont.Heavy, spacing = -0.03f)
    text("km", edge + hero + u * 0.016f, heroBase, u * 0.05f, u * 0.1f, accent)
    brand(edge, heroBase - u * 0.17f)

    stats(listOf(data.averagePaceLabel to "Pace rata"), right, statBase, u * 0.3f, u * 0.06f, Paint.Align.RIGHT)
    // Tanpa titik GPS ruang ini dibiarkan kosong, bukan diisi rute karangan.
    if (data.hasRoute) {
        val side = if (landscape) h * 0.5f else u * 0.36f
        val box = RectF(right - side, statBase - u * 0.1f - side, right, statBase - u * 0.1f)
        for (ring in 1..3) {
            val r = side * 0.52f * ring / 3
            canvas.drawOval(box.centerX() - r * 1.05f, box.centerY() - r * 0.78f, box.centerX() + r * 1.05f, box.centerY() + r * 0.78f, stroke(ink.alpha(0.26f - ring * 0.05f), u * 0.0026f))
        }
        route(data.route, box, u * 0.0125f)
    }
}
