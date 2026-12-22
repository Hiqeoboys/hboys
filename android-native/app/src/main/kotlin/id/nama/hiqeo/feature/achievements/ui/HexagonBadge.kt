package id.nama.hiqeo.feature.achievements.ui

import androidx.annotation.DrawableRes
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.draw.scale
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathMeasure
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.achievements.domain.BadgePillar
import id.nama.hiqeo.feature.achievements.domain.BadgeTier
import id.nama.hiqeo.feature.achievements.domain.EvaluatedBadge
import id.nama.hiqeo.feature.achievements.domain.WeeklyHexState
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

// Port app/lib/features/achievements/presentation/widgets/etched_hexagon_badge.dart.

internal fun badgeTierColor(tier: BadgeTier, dark: Boolean): Color = when (tier) {
    BadgeTier.Umum -> if (dark) Color(0xFF9BA6B8) else Color(0xFF475569)
    BadgeTier.Langka -> if (dark) Color(0xFF2DD4BF) else Color(0xFF0F766E)
    BadgeTier.Epik -> if (dark) Color(0xFF93C5FD) else Color(0xFF1D4ED8)
    BadgeTier.Legendaris -> if (dark) Color(0xFFFBBF24) else Color(0xFFB45309)
}

@DrawableRes
internal fun badgeGlyph(id: String, pillar: BadgePillar): Int = when (id) {
    "hobbit_adventure" -> R.drawable.ic_lucide_footprints
    "high_ground" -> R.drawable.ic_lucide_mountain_snow
    "limgrave_caelid" -> R.drawable.ic_lucide_map
    "no_waypoint" -> R.drawable.ic_lucide_route
    "climb_em_all" -> R.drawable.ic_lucide_compass
    "lima_cm" -> R.drawable.ic_lucide_trending_up
    "erdtree_height" -> R.drawable.ic_lucide_mountain
    "foolish_ambitions" -> R.drawable.ic_lucide_arrow_up_right
    "porter_bridges" -> R.drawable.ic_lucide_backpack
    "walk_mordor" -> R.drawable.ic_lucide_milestone
    "marauder_map" -> R.drawable.ic_lucide_map_pin_off
    "spawn_point" -> R.drawable.ic_lucide_undo_2
    "balanced_thanos" -> R.drawable.ic_lucide_scale
    "vibranium_knees" -> R.drawable.ic_lucide_shield_check
    "bonfire_lit" -> R.drawable.ic_lucide_flame
    "bravo_six" -> R.drawable.ic_lucide_moon_star
    "chihiro_lantern" -> R.drawable.ic_lucide_sunset
    "yuru_camp" -> R.drawable.ic_lucide_tent
    "miller_planet" -> R.drawable.ic_lucide_hourglass
    "carl_balloons" -> R.drawable.ic_lucide_calendar_check
    "run_forrest" -> R.drawable.ic_lucide_wind
    "saitama_steps" -> R.drawable.ic_lucide_activity
    "training_arc" -> R.drawable.ic_lucide_dumbbell
    "cj_stamina" -> R.drawable.ic_lucide_gauge
    "arrow_knee" -> R.drawable.ic_lucide_award
    else -> when (pillar) {
        BadgePillar.Eksplorasi -> R.drawable.ic_lucide_compass
        BadgePillar.Vertikal -> R.drawable.ic_lucide_mountain
        BadgePillar.Keselamatan -> R.drawable.ic_lucide_shield_check
        BadgePillar.Atmosfer -> R.drawable.ic_lucide_moon
        BadgePillar.Fisik -> R.drawable.ic_lucide_activity
    }
}

/** Lencana heksagon terukir; saat terkunci, sisi luarnya terisi mengikuti progres. */
@Composable
internal fun HexagonBadge(badge: EvaluatedBadge, size: Dp) {
    val dark = LocalHiqeoColors.current.isDark
    val definition = badge.definition
    val unlocked = badge.isUnlocked
    val accent = badgeTierColor(definition.tier, dark)
    val outer = if (unlocked) accent else if (dark) Color(0xFF9BA6B8).copy(alpha = 0.36f) else Color(0xFF182032).copy(alpha = 0.24f)
    Box(
        Modifier.size(size).hexagon(
            outer = outer,
            inner = if (unlocked) accent.copy(alpha = if (dark) 0.50f else 0.38f) else outer.copy(alpha = 0.45f),
            fill = if (unlocked) accent.copy(alpha = if (dark) 0.14f else 0.10f) else Color.Transparent,
            outerWidth = if (unlocked) 1.8.dp else 1.25.dp,
            etched = unlocked && definition.tier != BadgeTier.Umum,
            progress = if (unlocked) 0f else badge.progressRatio.toFloat(),
            progressColor = accent,
        ),
        contentAlignment = Alignment.Center,
    ) {
        val glyph = if (unlocked) accent else (if (dark) Color(0xFF9BA6B8) else Color(0xFF475569)).copy(alpha = 0.55f)
        Icon(painterResource(badgeGlyph(definition.id, definition.pillar)), null, Modifier.size(size * 0.39f), tint = glyph)
    }
}

@Composable
internal fun EmptyHexagonSlot(size: Dp) {
    val color = LocalHiqeoColors.current.textSecondary
    Box(Modifier.size(size).hexagon(color.copy(alpha = 0.28f), color.copy(alpha = 0.55f), Color.Transparent, 1.25.dp), contentAlignment = Alignment.Center) {
        Icon(painterResource(R.drawable.ic_lucide_plus), null, Modifier.size(size * 0.30f), tint = color.copy(alpha = 0.55f))
    }
}

private val AT_RISK = Color(0xFFB82934)

/** Satu minggu di strip ritme 8 minggu, di atas mesh. */
@Composable
internal fun WeeklyHexagon(state: WeeklyHexState, selected: Boolean, size: Dp) {
    val ink = MeshInk.primary
    val reduceMotion = LocalVisualEffectPolicy.current.reduceMotion
    val scale by animateFloatAsState(if (selected) 1.10f else 1f, if (reduceMotion) snap() else tween(160, easing = LinearEasing), label = "week")
    val filled = state == WeeklyHexState.Active || state == WeeklyHexState.Shielded
    val fill = when (state) {
        WeeklyHexState.Active -> ink.copy(alpha = 0.90f)
        WeeklyHexState.Shielded -> ink.copy(alpha = 0.22f)
        WeeklyHexState.AtRisk -> AT_RISK.copy(alpha = 0.20f)
        WeeklyHexState.Pending, WeeklyHexState.Missed -> Color.Transparent
    }
    val stroke = when (state) {
        WeeklyHexState.Active, WeeklyHexState.Shielded -> ink
        WeeklyHexState.AtRisk -> AT_RISK
        WeeklyHexState.Pending -> ink.copy(alpha = 0.55f)
        WeeklyHexState.Missed -> MeshInk.secondary.copy(alpha = 0.30f)
    }
    Box(
        Modifier.scale(scale).size(size).hexagon(stroke, if (selected) ink else stroke.copy(alpha = if (filled) 0.45f else 0.25f), fill, if (selected) 2.1.dp else 1.35.dp),
        contentAlignment = Alignment.Center,
    ) {
        val (icon, tint) = when (state) {
            WeeklyHexState.Active -> R.drawable.ic_lucide_check to Color(0xFFF8FAFC)
            WeeklyHexState.Shielded -> R.drawable.ic_lucide_shield to ink
            WeeklyHexState.AtRisk -> R.drawable.ic_lucide_clock to Color(0xFF991B1B)
            WeeklyHexState.Pending, WeeklyHexState.Missed -> return@Box
        }
        Icon(painterResource(icon), null, Modifier.size(size * 0.40f), tint = tint)
    }
}

/** `_EtchedHexagonPainter`: sudut atas runcing, jari-jari 46% sisi, garis dalam 84%, dan arsiran diagonal bila [etched]. */
private fun Modifier.hexagon(
    outer: Color,
    inner: Color,
    fill: Color,
    outerWidth: Dp,
    etched: Boolean = false,
    progress: Float = 0f,
    progressColor: Color = outer,
) = drawWithCache {
    val radius = size.minDimension * 0.46f
    val center = Offset(size.width / 2, size.height / 2)
    fun hex(r: Float) = Path().apply {
        repeat(6) { i ->
            val angle = -PI / 2 + PI / 3 * i
            val x = center.x + r * cos(angle).toFloat()
            val y = center.y + r * sin(angle).toFloat()
            if (i == 0) moveTo(x, y) else lineTo(x, y)
        }
        close()
    }
    val outerPath = hex(radius)
    val innerPath = hex(radius * 0.84f)
    val partial = if (progress > 0.02f) {
        Path().also { PathMeasure().run { setPath(outerPath, false); getSegment(0f, length * progress.coerceAtMost(1f), it) } }
    } else null
    onDrawBehind {
        drawPath(outerPath, fill)
        if (etched) {
            clipPath(innerPath) {
                var x = -radius * 1.4f
                while (x <= radius * 1.4f) {
                    drawLine(inner.copy(alpha = 0.28f), Offset(center.x + x - radius, center.y + radius), Offset(center.x + x + radius, center.y - radius), 0.75.dp.toPx())
                    x += 7.5.dp.toPx()
                }
            }
        }
        drawPath(outerPath, outer, style = Stroke(outerWidth.toPx(), join = StrokeJoin.Round))
        drawPath(innerPath, inner, style = Stroke(0.85.dp.toPx(), join = StrokeJoin.Round))
        if (partial != null) drawPath(partial, progressColor, style = Stroke(1.9.dp.toPx(), cap = StrokeCap.Round))
    }
}
