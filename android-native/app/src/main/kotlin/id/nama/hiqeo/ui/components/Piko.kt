package id.nama.hiqeo.ui.components

import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import kotlin.math.PI
import kotlin.math.min
import kotlin.math.sin

/**
 * Port `PikoCompanion` dengan ekspresi `curious`, satu-satunya yang dipakai gerbang Hiqeo Plus. Mengambang ±1,4 unit
 * setiap 3,4 detik; diam saat reduce motion. Ekspresi lain (pengaturan akun) menyusul bersama layarnya.
 */
@Composable
fun Piko(modifier: Modifier = Modifier, width: Dp = 126.dp, height: Dp = 94.dp) {
    val dark = LocalHiqeoColors.current.isDark
    val phase = if (LocalVisualEffectPolicy.current.reduceMotion) {
        0f
    } else {
        val t by rememberInfiniteTransition(label = "piko").animateFloat(0f, 1f, infiniteRepeatable(tween(3_400, easing = LinearEasing)), label = "pikoIdle")
        t
    }
    Canvas(modifier.size(width, height).semantics { contentDescription = "Karakter pendamping Piko" }) {
        val scale = min(size.width / 170f, size.height / 126f)
        withTransform({
            translate(size.width / 2, sin(phase * 2 * PI).toFloat() * 1.4f * scale)
            scale(scale, scale, Offset.Zero)
        }) { drawPiko(dark) }
    }
}

private fun DrawScope.drawPiko(dark: Boolean) {
    val status = Color(0xFFF59E0B)

    // 1. Antena dan kristal.
    drawLine(if (dark) Color(0xFF64748B) else Color(0xFF475569), Offset(0f, 14f), Offset(0f, 26f), 3f, StrokeCap.Round)
    val diamond = Path().apply {
        moveTo(0f, 2f)
        lineTo(7f, 9f)
        lineTo(0f, 16f)
        lineTo(-7f, 9f)
        close()
    }
    drawCircle(status.copy(alpha = 0.25f), 11f, Offset(0f, 9f))
    drawPath(diamond, status)
    drawPath(diamond, Color.White.copy(alpha = 0.65f), style = Stroke(1f))

    // 2. Ear-pod kiri dan kanan.
    val ear = if (dark) Color(0xFF283244) else Color(0xFF334155)
    for (left in listOf(-57f, 46f)) {
        drawRoundRect(ear, Offset(left, 48f), Size(11f, 32f), CornerRadius(6f))
        drawCircle(status, 2.6f, Offset(left + 5.5f, 64f))
    }

    // 3. Kepala dan headband.
    val headTopLeft = Offset(-49f, 25f)
    val headSize = Size(98f, 83f)
    val headRadius = CornerRadius(26f)
    drawRoundRect(if (dark) Color(0xFF1F2737) else Color(0xFFF8FAFC), headTopLeft, headSize, headRadius)
    drawRoundRect(if (dark) Color(0xFF3B475E) else Color(0xFFCBD5E1), headTopLeft, headSize, headRadius, Stroke(1.6f))
    clipPath(Path().apply { addRoundRect(RoundRect(Rect(headTopLeft, headSize), headRadius)) }) {
        drawRect(Color(0xFF1E6B60), Offset(-52f, 24f), Size(104f, 15f))
        drawLine(Color(0xFF5EEAD4).copy(alpha = 0.72f), Offset(-50f, 38f), Offset(50f, 38f), 1.6f)
    }

    // 4. Layar LED 19×14.
    drawRoundRect(Color(0xFF0A0F18), Offset(-39f, 44f), Size(78f, 54f), CornerRadius(14f))
    drawRoundRect(Color(0xFF1E293B), Offset(-39f, 44f), Size(78f, 54f), CornerRadius(14f), Stroke(1.2f))
    val stepX = 68f / (LED_COLS - 1)
    val stepY = 44f / (LED_ROWS - 1)
    val radius = min(stepX, stepY) * 0.34f
    fun led(row: Int, col: Int) = Offset(-34f + col * stepX, 49f + row * stepY)
    for (row in 0 until LED_ROWS) for (col in 0 until LED_COLS) drawCircle(Color(0x16FFFFFF), radius, led(row, col))
    val cyan = Color(0xFF5EEAD4)
    for (row in 4..7) for (col in listOf(4, 5, 6, 12, 13, 14)) drawCircle(cyan, radius * 1.06f, led(row, col))
    for ((row, col) in listOf(2 to 12, 2 to 13, 3 to 14)) drawCircle(Color(0xFFFCD34D), radius * 1.06f, led(row, col))
    for ((row, col) in listOf(10 to 9, 11 to 8, 11 to 10)) drawCircle(cyan, radius * 1.06f, led(row, col))

    // 5. Dua tangan di tepi sheet.
    for (x in listOf(-38f, 38f)) {
        val topLeft = Offset(x - 14f, 98f)
        drawRoundRect(if (dark) Color(0xFF2B3548) else Color.White, topLeft, Size(28f, 20f), CornerRadius(11f, 10f))
        drawRoundRect(if (dark) Color(0xFF475569) else Color(0xFFCBD5E1), topLeft, Size(28f, 20f), CornerRadius(11f, 10f), Stroke(1.4f))
        drawCircle(Color(0xFF1E6B60), 3.6f, Offset(x, 108f))
    }
}

private const val LED_COLS = 19
private const val LED_ROWS = 14
