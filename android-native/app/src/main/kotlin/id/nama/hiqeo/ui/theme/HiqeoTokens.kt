package id.nama.hiqeo.ui.theme

import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp

// Port HiqeoSpacing, HiqeoRadius, HiqeoMetrics, HiqeoGlass, HiqeoMotion dari app/lib/design/tokens.dart.

object HiqeoSpacing {
    val xs = 4.dp
    val sm = 8.dp
    val md = 12.dp
    val lg = 16.dp
    val xl = 24.dp
    val xxl = 32.dp
}

object HiqeoRadius {
    val card = 18.dp
    val floating = 16.dp
    val hero = 28.dp
    val navbar = 32.dp
    val pill = 999.dp
}

object HiqeoMetrics {
    val navbarHeight = 64.dp
    val navbarBottomMargin = 12.dp
    val navbarInset = 16.dp
    val minTouchTarget = 44.dp
    const val ICON_STROKE = 1.8f
    val navbarPillWidth = 66.dp
    val navbarPillHeight = 52.dp
    val buttonPairGap = 12.dp
}

object HiqeoGlass {
    /** Flutter `blurSigma` 14. `RenderEffect` memakai radius, dengan sigma = 0,57735 × radius + 0,5. */
    val blurRadius = 24.25.dp
    val border = 1.dp
    val shadowBlur = 24.dp
    val shadowOffsetY = 8.dp
}

object HiqeoMotion {
    const val FAST_MS = 140
    const val PRESS_MS = 180
    const val SPRING_MS = 420
    const val SCREEN_FADE_MS = 260
    const val TAB_FADE_MS = 180
    const val NAV_HIDE_MS = 300
    const val NAVBAR_SLIDE_MS = 360 // Flutter 600: isi tab kini langsung tampil, jadi lensanya tidak boleh tertinggal.
    const val NAVBAR_SLIDE_REDUCED_MS = 150
    const val PALETTE_MS = 700
    const val BACKGROUND_DRIFT_HALF_PERIOD_MS = 15_000

    /** Flutter `Curves.easeOutCubic`. */
    val standard = CubicBezierEasing(0.215f, 0.61f, 0.355f, 1f)
    /** Flutter `Curves.easeInOutCubic`. */
    val easeInOutCubic = CubicBezierEasing(0.645f, 0.045f, 0.355f, 1f)
    /** Flutter `Curves.easeOutBack`. */
    val easeOutBack = CubicBezierEasing(0.175f, 0.885f, 0.32f, 1.275f)
    /** `Cubic(0.4, 0, 0.2, 1)` untuk sembunyi/tampil navbar. */
    val navHide = CubicBezierEasing(0.4f, 0f, 0.2f, 1f)
}

/** Bayangan Prism. Layar memakai token ini, bukan nilai lepas. */
object HiqeoShadow {
    /** `HiqeoTelemetrySurface` berbingkai: blur 18, spread −4, offset 6. */
    fun telemetry(dark: Boolean) = Shadow(radius = 18.dp, color = if (dark) Color(0x3D000000) else Color(0x140F172A), spread = (-4).dp, offset = DpOffset(0.dp, 6.dp))

    /** `_prismGradientGlowShadows`: glow utama 26/−3/10 dan sekunder 15/−5/4, alfa dikali [intensity]. */
    fun meshGlow(glow: Color, dark: Boolean, intensity: Float = 1f) =
        Shadow(radius = 26.dp, color = glow, spread = (-3).dp, offset = DpOffset(0.dp, 10.dp), alpha = ((if (dark) 0.26f else 0.18f) * intensity).coerceIn(0f, 0.42f))

    fun meshGlowSecondary(glow: Color, dark: Boolean, intensity: Float = 1f) =
        Shadow(radius = 15.dp, color = glow, spread = (-5).dp, offset = DpOffset(0.dp, 4.dp), alpha = ((if (dark) 0.14f else 0.10f) * intensity).coerceIn(0f, 0.28f))
}
