package id.nama.hiqeo.feature.tracking.ui

import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.sin

private const val TWO_PI = (2 * PI).toFloat()
internal const val GAUGE_TICKS = 25

/** Fase 0..2π yang berputar tiap [durationMs]; membeku di tempat saat [running] false atau reduce motion. */
@Composable
internal fun loopPhase(durationMs: Int, running: Boolean): State<Float> {
    val phase = remember { mutableFloatStateOf(0f) }
    val animate = running && !LocalVisualEffectPolicy.current.reduceMotion
    LaunchedEffect(animate, durationMs) {
        if (!animate) return@LaunchedEffect
        var last = withFrameNanos { it }
        while (true) withFrameNanos { now ->
            phase.floatValue = (phase.floatValue + (now - last) / 1e6f / durationMs * TWO_PI) % TWO_PI
            last = now
        }
    }
    return phase
}

/** Port `LivePaceTickGauge`: 25 garis yang meninggi di sekitar nilai saat ini. [normalized] dan fase dibaca saat menggambar. */
@Composable
internal fun TickGauge(normalized: State<Float>, running: Boolean, active: Color, inactive: Color, modifier: Modifier = Modifier, height: Dp = 36.dp) {
    val phase = loopPhase(1_800, running)
    Spacer(
        modifier.fillMaxWidth().height(height).drawBehind {
            val value = normalized.value.coerceIn(0f, 1f)
            val focus = value * (GAUGE_TICKS - 1)
            val edge = 1.dp.toPx()
            val step = (size.width - 2 * edge) / (GAUGE_TICKS - 1)
            val base = size.height - edge
            repeat(GAUGE_TICKS) { i ->
                val distance = abs(i - focus)
                val ripple = 0.5f + 0.5f * sin(phase.value - i * 0.45f + value * TWO_PI)
                val energy = (0.18f + exp(-distance * distance / 7.5f) * (0.55f + 0.27f * ripple) * (0.25f + 0.75f * value)).coerceIn(0f, 1f)
                val bar = size.height * (0.24f + 0.68f * energy)
                val on = i <= focus + 0.5f
                val x = edge + i * step
                drawLine(if (on) active else inactive, Offset(x, base), Offset(x, base - bar), (if (on) 2.6.dp else 1.8.dp).toPx(), StrokeCap.Round)
            }
        },
    )
}

/** Port `DoubleHelixWave`: dua untai sinus di atas garis dasar; hanya bergerak saat merekam. */
@Composable
internal fun DoubleHelixWave(running: Boolean, color: Color, secondary: Color, modifier: Modifier = Modifier, height: Dp = 28.dp) {
    val phase = loopPhase(2_800, running)
    Spacer(
        modifier.fillMaxWidth().height(height).drawWithCache {
            val strandA = Path()
            val strandB = Path()
            val stroke = 2.dp.toPx()
            val mid = size.height / 2
            val amplitude = max(4.dp.toPx(), (size.height - stroke * 2.5f) * 0.42f)
            onDrawBehind {
                strandA.rewind()
                strandB.rewind()
                for (i in 0..HELIX_SAMPLES) {
                    val t = i / HELIX_SAMPLES.toFloat()
                    val y = sin(t * 2.2f * TWO_PI - phase.value) * amplitude * (0.35f + 0.65f * sin(t * PI.toFloat()))
                    val x = t * size.width
                    if (i == 0) {
                        strandA.moveTo(x, mid + y)
                        strandB.moveTo(x, mid - y)
                    } else {
                        strandA.lineTo(x, mid + y)
                        strandB.lineTo(x, mid - y)
                    }
                }
                drawLine(color.copy(alpha = 0.28f), Offset(0f, mid), Offset(size.width, mid), 1.2.dp.toPx(), StrokeCap.Round)
                drawPath(strandB, secondary.copy(alpha = 0.78f), style = Stroke(stroke * 0.9f, cap = StrokeCap.Round, join = StrokeJoin.Round))
                drawPath(strandA, color, style = Stroke(stroke, cap = StrokeCap.Round, join = StrokeJoin.Round))
            }
        },
    )
}

private const val HELIX_SAMPLES = 44
