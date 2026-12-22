package id.nama.hiqeo.ui.nav

import androidx.compose.animation.core.CubicBezierEasing

/** Slot satu tab dalam dp, relatif terhadap sisi kiri pil navbar. */
internal data class NavSlot(val left: Float, val width: Float, val iconX: Float, val labelX: Float) {
    val center get() = left + width / 2
}

/**
 * Port `computeNavBarLayout`: tab aktif selebar ikon + label + padding 16 dp, sisanya dibagi rata. Padding turun ke 12 dp
 * bila tab lain jadi lebih sempit dari 44 dp.
 */
internal fun computeNavBarLayout(pillWidth: Float, active: Int, count: Int, labelWidth: Float): List<NavSlot> {
    val inner = pillWidth - 2 * PILL_PADDING
    var padding = 16f
    var activeWidth = 2 * padding + ICON + ICON_LABEL_GAP + labelWidth
    if ((inner - activeWidth) / (count - 1) < 44f) {
        padding = 12f
        activeWidth = 2 * padding + ICON + ICON_LABEL_GAP + labelWidth
    }
    val inactiveWidth = (inner - activeWidth) / (count - 1)
    var left = PILL_PADDING
    return List(count) { i ->
        val slot = if (i == active) NavSlot(left, activeWidth, padding, padding + ICON + ICON_LABEL_GAP) else NavSlot(left, inactiveWidth, (inactiveWidth - ICON) / 2, 0f)
        left += slot.width
        slot
    }
}

/**
 * Satu perpindahan lensa dari [start] ke [target]. Progres `t` linear 0..1 selama 600 ms: menyusut jadi bulatan 52 dp
 * (0–28%), meluncur (28–62%), lalu melebar ke tab tujuan (62–100%).
 */
internal class NavBarMorph(
    val start: List<NavSlot>,
    val target: List<NavSlot>,
    val startCenter: Float,
    val startWidth: Float,
    val previous: Int,
    val active: Int,
) {
    fun lensWidth(t: Float): Float = when {
        t <= 0f -> startWidth
        t >= 1f -> target[active].width
        t < SHRINK_END -> lerp(startWidth, LENS_HEIGHT, SHRINK.transform(t / SHRINK_END))
        t < TRAVEL_END -> LENS_HEIGHT
        else -> lerp(LENS_HEIGHT, target[active].width, ARRIVE.transform((t - TRAVEL_END) / (1 - TRAVEL_END)))
    }

    fun lensCenter(t: Float): Float {
        val progress = when {
            t <= 0f -> 0f
            t >= 1f -> 1f
            t < SHRINK_END -> 0.30f * SHRINK.transform(t / SHRINK_END)
            t < TRAVEL_END -> 0.30f + 0.64f * TRAVEL.transform((t - SHRINK_END) / (TRAVEL_END - SHRINK_END))
            else -> 0.94f + 0.06f * ARRIVE.transform((t - TRAVEL_END) / (1 - TRAVEL_END))
        }
        return lerp(startCenter, target[active].center, progress)
    }

    fun slots(t: Float): List<NavSlot> {
        if (t <= 0f) return start
        if (t >= 1f) return target
        val k = SLOTS.transform(t)
        return start.zip(target) { a, b -> NavSlot(lerp(a.left, b.left, k), lerp(a.width, b.width, k), lerp(a.iconX, b.iconX, k), lerp(a.labelX, b.labelX, k)) }
    }

    companion object {
        /** Diam di tab [active]. */
        fun settled(layout: List<NavSlot>, active: Int) = NavBarMorph(layout, layout, layout[active].center, layout[active].width, active, active)

        private const val SHRINK_END = 0.28f
        private const val TRAVEL_END = 0.62f
        private val SHRINK = CubicBezierEasing(0.4f, 0f, 0.2f, 1f)
        private val TRAVEL = CubicBezierEasing(0.3f, 0.7f, 0.3f, 1f)
        private val ARRIVE = CubicBezierEasing(0.3f, 1.3f, 0.5f, 1f)
        private val SLOTS = CubicBezierEasing(0.3f, 1.15f, 0.4f, 1f)
    }
}

internal fun lerp(a: Float, b: Float, t: Float) = a + (b - a) * t

internal const val LENS_HEIGHT = 52f
internal const val ICON = 24f
private const val ICON_LABEL_GAP = 6f
private const val PILL_PADDING = 5f
