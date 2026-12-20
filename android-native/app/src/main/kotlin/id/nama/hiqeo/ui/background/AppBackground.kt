package id.nama.hiqeo.ui.background

import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.core.animateFloat
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.scale
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.HiqeoMotion
import id.nama.hiqeo.ui.theme.LocalHiqeoColors

/**
 * Port AppBackground: warna dasar + tiga elips radial. Dua elips berayun pelan (setengah periode 15 detik);
 * diam bila reduce motion aktif.
 */
@Composable
fun AppBackground(modifier: Modifier = Modifier, content: @Composable BoxScope.() -> Unit) {
    val colors = LocalHiqeoColors.current
    val drift: State<Float> = if (LocalVisualEffectPolicy.current.reduceMotion) {
        remember { mutableFloatStateOf(0f) }
    } else {
        rememberInfiniteTransition(label = "drift").animateFloat(
            initialValue = 0f,
            targetValue = 1f,
            animationSpec = infiniteRepeatable(tween(HiqeoMotion.BACKGROUND_DRIFT_HALF_PERIOD_MS, easing = EaseInOut), RepeatMode.Reverse),
            label = "drift",
        )
    }
    Box(modifier.fillMaxSize()) {
        Canvas(Modifier.fillMaxSize()) {
            drawRect(colors.background)
            val t = drift.value
            val dx = 0.084f * size.width
            val dy = 0.056f * size.height
            ellipse(Offset(-0.028f * size.width + t * dx, -0.112f * size.height + t * dy), 0.756f, 0.567f, colors.blobTopLeft, 0.88f)
            ellipse(Offset(1.082f * size.width + (1 - t) * dx, 1.128f * size.height + (1 - t) * dy), 0.756f, 0.567f, colors.blobBottomRight, 0.90f)
            ellipse(Offset(0.668f * size.width, 0.36f * size.height), 0.70f, 0.42f, colors.surface, 0.77f)
        }
        content()
    }
}

private fun DrawScope.ellipse(center: Offset, rxFraction: Float, ryFraction: Float, color: Color, opacity: Float) {
    val rx = rxFraction * size.width
    val ry = ryFraction * size.height
    val c = color.copy(alpha = color.alpha * opacity)
    // Lingkaran radius rx diskalakan vertikal menjadi elips rx × ry.
    scale(1f, ry / rx, pivot = center) {
        drawCircle(Brush.radialGradient(listOf(c, c.copy(alpha = 0f)), center = center, radius = rx), radius = rx, center = center)
    }
}

/** Flutter `Curves.easeInOut`. */
private val EaseInOut = CubicBezierEasing(0.42f, 0f, 0.58f, 1f)
