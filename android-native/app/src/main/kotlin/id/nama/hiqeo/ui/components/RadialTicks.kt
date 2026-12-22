package id.nama.hiqeo.ui.components

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.sin

private const val TICKS = 42

/** Port `ClockwiseRadialTicks`: 42 garis mulai dari arah jam 12; garis aktif memanjang ke dalam mengikuti [progress]. */
@Composable
fun RadialTicks(progress: Float, size: Dp, active: Color, inactive: Color, tickLength: Dp, extraLength: Dp, modifier: Modifier = Modifier, center: @Composable BoxScope.() -> Unit) {
    Box(modifier.size(size), contentAlignment = Alignment.Center) {
        Canvas(Modifier.fillMaxSize()) {
            val p = progress.coerceIn(0f, 1f)
            val outer = this.size.minDimension / 2 - 1.5.dp.toPx()
            val inner = max(8.dp.toPx(), outer - tickLength.toPx())
            repeat(TICKS) { i ->
                val angle = -PI / 2 + i * 2 * PI / TICKS
                val direction = Offset(cos(angle).toFloat(), sin(angle).toFloat())
                val covered = (p * TICKS - i).coerceIn(0f, 1f)
                val extension = if (covered > 0f) extraLength.toPx() * (0.25f + 0.75f * p) * covered else 0f
                drawLine(
                    lerpSrgb(inactive, active, covered),
                    this.center + direction * max(4.dp.toPx(), inner - extension),
                    this.center + direction * outer,
                    strokeWidth = 2.dp.toPx(),
                    cap = StrokeCap.Round,
                )
            }
        }
        center()
    }
}
