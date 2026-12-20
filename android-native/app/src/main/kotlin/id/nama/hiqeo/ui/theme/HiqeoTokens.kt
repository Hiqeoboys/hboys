package id.nama.hiqeo.ui.theme

import androidx.compose.animation.core.CubicBezierEasing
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
    val blurRadius = 14.dp
    const val SATURATION = 1.5f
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
    const val NAVBAR_SLIDE_MS = 600
    const val NAVBAR_SLIDE_REDUCED_MS = 150
    const val BACKGROUND_DRIFT_HALF_PERIOD_MS = 15_000

    /** Flutter `Curves.easeOutCubic`. */
    val standard = CubicBezierEasing(0.215f, 0.61f, 0.355f, 1f)
    /** `Cubic(0.4, 0, 0.2, 1)` untuk sembunyi/tampil navbar. */
    val navHide = CubicBezierEasing(0.4f, 0f, 0.2f, 1f)
}
