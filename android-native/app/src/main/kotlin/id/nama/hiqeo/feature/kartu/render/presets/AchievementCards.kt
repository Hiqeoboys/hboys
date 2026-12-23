package id.nama.hiqeo.feature.kartu.render.presets

import android.graphics.Paint
import android.graphics.Path
import androidx.compose.ui.graphics.toArgb
import androidx.core.graphics.withClip
import id.nama.hiqeo.feature.achievements.domain.BadgeDefinition
import id.nama.hiqeo.feature.achievements.domain.BadgeTier
import id.nama.hiqeo.feature.achievements.domain.DualLayerStreakSummary
import id.nama.hiqeo.feature.achievements.domain.WeeklyHexState
import id.nama.hiqeo.feature.achievements.ui.badgeGlyph
import id.nama.hiqeo.feature.achievements.ui.badgeTierColor
import id.nama.hiqeo.feature.kartu.domain.luminance
import id.nama.hiqeo.feature.kartu.render.CardCanvas
import id.nama.hiqeo.feature.kartu.render.CardFont
import id.nama.hiqeo.feature.kartu.render.alpha
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.sin

private fun hexagon(cx: Float, cy: Float, radius: Float) = Path().apply {
    repeat(6) { i ->
        val angle = -PI / 2 + PI / 3 * i
        val x = cx + radius * cos(angle).toFloat()
        val y = cy + radius * sin(angle).toFloat()
        if (i == 0) moveTo(x, y) else lineTo(x, y)
    }
    close()
}

/** Lencana terukir yang sama dengan `HexagonBadge` di layar Pencapaian, dengan garis sebanding ukuran kartu. */
private fun CardCanvas.etchedBadge(badge: BadgeDefinition, cx: Float, cy: Float, side: Float, color: Int) {
    val radius = side * 0.46f
    val outer = hexagon(cx, cy, radius)
    val inner = hexagon(cx, cy, radius * 0.84f)
    if (hasPhoto) fill(outer, 0x8C080B12.toInt())
    fill(outer, color.alpha(0.14f))
    if (badge.tier != BadgeTier.Umum) {
        canvas.withClip(inner) {
            var x = -radius * 1.4f
            while (x <= radius * 1.4f) {
                line(cx + x - radius, cy + radius, cx + x + radius, cy - radius, color.alpha(0.16f), side * 0.007f)
                x += side * 0.06f
            }
        }
    }
    canvas.drawPath(outer, stroke(color, side * 0.017f))
    canvas.drawPath(inner, stroke(color.alpha(0.5f), side * 0.008f))
    icon(badgeGlyph(badge.id, badge.pillar), cx - side * 0.195f, cy - side * 0.195f, side * 0.39f, color)
}

/** Kartu lencana: emblem, kelangkaan, nama, dan keterangan yang bisa diganti pengguna. */
internal fun CardCanvas.drawBadgeCard(badge: BadgeDefinition) {
    if (!hasPhoto) backdrop()
    if (hasPhoto) scrim(0.36f, 0.3f, 0.6f)
    val color = style.accent ?: badgeTierColor(badge.tier, dark = solid.let { it == null || luminance(it) < 0.42 }).toArgb()
    val edge = u * 0.08f
    val wideSide = h * 0.5f
    val column = if (landscape) w - 3 * edge - wideSide else w - 2 * edge
    val align = if (landscape) Paint.Align.LEFT else Paint.Align.CENTER
    val x = if (landscape) 2 * edge + wideSide else w / 2
    val nameSize = u * 0.088f
    val captionSize = u * 0.046f
    fun name(top: Float, draw: Boolean) = block(title, x, top, nameSize, column, 3, font = CardFont.Heavy, align = align, spacing = -0.01f, draw = draw)
    fun caption(top: Float, draw: Boolean) = block(subtitle, x, top, captionSize, min(column, u * 0.78f), 4, ink.alpha(0.9f), CardFont.Medium, align, lineHeight = 1.14f, draw = draw)
    val words = u * 0.075f + name(0f, false) + u * 0.028f + caption(0f, false)
    val floor = h - edge - if (showBrand) u * 0.07f else 0f
    // Di kartu pendek emblemnya yang mengecil, bukan teksnya yang menimpa logo.
    val side = if (landscape) wideSide else min(min(u * 0.52f, h * 0.32f), floor - edge - words - u * 0.05f).coerceAtLeast(u * 0.18f)
    var y: Float
    if (landscape) {
        etchedBadge(badge, edge + side / 2, floor / 2 + edge / 2, side, color)
        y = (floor + edge - words) / 2
    } else {
        y = (floor + edge - side - u * 0.05f - words) / 2
        etchedBadge(badge, w / 2, y + side / 2, side, color)
        y += side + u * 0.05f
    }
    text(badge.tier.label.uppercase(), x, y + u * 0.03f, u * 0.036f, column, color, CardFont.Heavy, align, spacing = 0.14f)
    y += u * 0.075f
    y += name(y, true) + u * 0.028f
    caption(y, true)
    brand(w / 2, h - edge, Paint.Align.CENTER)
}

/** Kartu streak: minggu beruntun, bulan puncak, lalu ritme delapan minggu yang di Flutter hanya ada di layar. */
internal fun CardCanvas.drawStreakCard(summary: DualLayerStreakSummary) {
    if (!hasPhoto) backdrop()
    if (hasPhoto) scrim(0.42f, 0.42f, 0.56f)
    val edge = u * 0.08f
    val floor = h - edge - if (showBrand) u * 0.07f else 0f
    val weeks = summary.recentWeeks
    val rhythm = if (weeks.isEmpty()) 0f else u * 0.17f
    val gap = u * 0.09f
    // Tinggi angka matriks = 8,92 × titik; label menambah 0,08 u.
    val counters = if (landscape) 1 else 2
    val dot = min(u * 0.034f, ((floor - edge - rhythm - gap * counters) / counters - u * 0.08f) / 8.92f)
    fun counter(value: Int, label: String, cx: Float, top: Float, color: Int): Float {
        val height = dots(value.toString(), cx, top, dot, color)
        text(label, cx, top + height + u * 0.066f, u * 0.046f, w * 0.44f, ink.alpha(0.92f), align = Paint.Align.CENTER)
        return height + u * 0.08f
    }
    val total = (dot * 8.92f + u * 0.08f) * counters + gap * (counters - 1) + if (rhythm > 0) gap * 0.8f + rhythm else 0f
    var y = edge + (floor - edge - total) / 2
    if (landscape) {
        counter(summary.weeklyCurrent, "Minggu beruntun", w * 0.3f, y, ink)
        y += counter(summary.monthlyCurrent, "Bulan puncak", w * 0.7f, y, accent)
    } else {
        y += counter(summary.weeklyCurrent, "Minggu beruntun", w / 2, y, ink)
        line(w / 2 - u * 0.06f, y + gap / 2, w / 2 + u * 0.06f, y + gap / 2, ink.alpha(0.4f), u * 0.004f)
        y += gap + counter(summary.monthlyCurrent, "Bulan puncak", w / 2, y + gap, accent)
    }
    if (rhythm > 0) {
        y += gap * 0.8f
        val radius = u * 0.038f
        val pitch = u * 0.094f
        val left = w / 2 - pitch * (weeks.size - 1) / 2
        weeks.forEachIndexed { i, week ->
            val shape = hexagon(left + i * pitch, y + radius, radius)
            when (week.state) {
                WeeklyHexState.Active -> fill(shape, accent)
                WeeklyHexState.Shielded -> { fill(shape, accent.alpha(0.24f)); canvas.drawPath(shape, stroke(accent, u * 0.005f)) }
                WeeklyHexState.AtRisk, WeeklyHexState.Pending, WeeklyHexState.Missed -> canvas.drawPath(shape, stroke(ink.alpha(0.4f), u * 0.004f))
            }
        }
        val active = weeks.count { it.state == WeeklyHexState.Active }
        text("$active dari ${weeks.size} minggu terakhir aktif", w / 2, y + radius * 2 + u * 0.062f, u * 0.036f, w - 2 * edge, ink.alpha(0.84f), CardFont.Medium, Paint.Align.CENTER)
    }
    brand(w / 2, h - edge, Paint.Align.CENTER)
}
