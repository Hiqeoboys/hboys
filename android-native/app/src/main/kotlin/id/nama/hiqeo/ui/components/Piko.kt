package id.nama.hiqeo.ui.components

import androidx.compose.animation.core.withInfiniteAnimationFrameMillis
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.snapshots.Snapshot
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
import kotlin.math.abs
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

/** Ekspresi layar LED Piko (`PikoExpression` Flutter). */
enum class PikoExpression(internal val status: Color) {
    Idle(TEAL),
    /** Mata mengikuti `gaze`. */
    Read(TEAL),
    /** Menutup mata dengan tangan dan sesekali mengintip. */
    Shy(TEAL),
    /** Mata silang, menggeleng sekali. */
    Cross(Color(0xFFEF4444)),
    Load(TEAL),
    /** Mata hati, melompat sekali. */
    Heart(Color(0xFF22C55E)),
    Curious(Color(0xFFF59E0B)),
}

/** Gerak Piko pada satu frame. Semuanya turunan waktu, jadi satu jam cukup untuk semua ekspresi. */
internal class PikoMotion(val offset: Offset, val blink: Boolean, val loadStep: Int, val peek: Float)

/** [nowMs] = jam animasi, [sinceMs] = lama ekspresi ini tampil. Keduanya 0 saat reduce motion: Piko diam. */
internal fun pikoMotion(expression: PikoExpression, nowMs: Long, sinceMs: Long): PikoMotion {
    val idle = nowMs % IDLE_MS / IDLE_MS.toFloat()
    val shake = (sinceMs / SHAKE_MS).coerceAtMost(1f)
    val hop = (sinceMs / HOP_MS).coerceAtMost(1f)
    // Mengintip pertama kali setelah satu periode, naik lalu turun.
    val peekAt = if (sinceMs < PEEK_EVERY_MS) 0f else sinceMs % PEEK_EVERY_MS / PEEK_MS
    return PikoMotion(
        offset = Offset(
            if (expression == PikoExpression.Cross) wave(shake * 3) * 7.5f * (1 - shake) else 0f,
            wave(idle) * 1.4f - if (expression == PikoExpression.Heart) abs(wave(hop)) * 9f else 0f,
        ),
        blink = expression == PikoExpression.Idle && idle > 0.94f,
        loadStep = (nowMs % LOAD_MS * LOAD_RING.size / LOAD_MS).toInt(),
        peek = (1 - abs(peekAt - 1)).coerceAtLeast(0f),
    )
}

private fun wave(turns: Float) = sin(turns * 2 * PI).toFloat()

/** Menyalakan LED wajah lewat [led] (baris, kolom, warna) pada matriks [LED_ROWS] × [LED_COLS]. */
internal fun pikoFace(expression: PikoExpression, motion: PikoMotion, gaze: Offset, led: (row: Int, col: Int, color: Color) -> Unit) {
    when (expression) {
        PikoExpression.Cross -> for (eye in FAR_EYES) for (d in -2..2) {
            led(6 + d, eye + d, RED)
            led(6 + d, eye - d, RED)
        }
        PikoExpression.Load -> LOAD_RING.forEachIndexed { i, (row, col) ->
            led(row, col, CYAN.copy(alpha = LOAD_FADE[(motion.loadStep - i).mod(LOAD_RING.size).coerceAtMost(LOAD_FADE.lastIndex)]))
        }
        PikoExpression.Heart -> {
            for (eye in FAR_EYES) for ((row, cols) in HEART) for (col in cols) led(row, eye + col, PINK)
            for (row in 10..11) for (col in BLUSH_COLS) led(row, col, BLUSH)
        }
        PikoExpression.Curious -> {
            for (eye in EYES) for (row in 4..7) for (d in -1..1) led(row, eye + d, CYAN)
            led(2, 12, AMBER)
            led(2, 13, AMBER)
            led(3, 14, AMBER)
            led(10, 9, CYAN)
            led(11, 8, CYAN)
            led(11, 10, CYAN)
        }
        PikoExpression.Shy -> if (motion.peek > 0.35f) for (row in 5..7) for (col in 13..15) led(row, col, CYAN)
        PikoExpression.Idle, PikoExpression.Read -> {
            val row = 6 + (gaze.y * 1.4f).roundToInt().coerceIn(-1, 1)
            val shift = (gaze.x * 2.1f).roundToInt().coerceIn(-2, 2)
            for (eye in EYES) for (r in if (motion.blink) row..row else row - 2..row + 1) for (d in -1..1) led(r, eye + shift + d, CYAN)
        }
    }
}

/**
 * Port `PikoCompanion`: digambar di Canvas seperti di Flutter, tanpa aset. Mengambang ±1,4 unit setiap 3,4 detik dan diam
 * saat reduce motion. [gaze] (−1..1) mengarahkan mata pada [PikoExpression.Read]; naikkan [beat] untuk mengulang gelengan
 * atau lompatan saat ekspresinya sama.
 */
@Composable
fun Piko(
    modifier: Modifier = Modifier,
    width: Dp = 126.dp,
    height: Dp = 94.dp,
    expression: PikoExpression = PikoExpression.Curious,
    gaze: Offset = Offset.Zero,
    beat: Int = 0,
) {
    val dark = LocalHiqeoColors.current.isDark
    val moving = !LocalVisualEffectPolicy.current.reduceMotion
    val clock = remember { mutableLongStateOf(0L) }
    LaunchedEffect(moving) {
        while (moving) withInfiniteAnimationFrameMillis { clock.longValue = it }
    }
    // Jam hanya dibaca saat menggambar, jadi tiap frame tidak memicu komposisi ulang.
    val start = remember(expression, beat) { Snapshot.withoutReadObservation { clock.longValue } }
    Canvas(modifier.size(width, height).semantics { contentDescription = "Karakter pendamping Piko" }) {
        val motion = pikoMotion(expression, clock.longValue, clock.longValue - start)
        val scale = min(size.width / 170f, size.height / 126f)
        withTransform({
            translate(size.width / 2 + motion.offset.x * scale, motion.offset.y * scale)
            scale(scale, scale, Offset.Zero)
        }) { drawPiko(dark, expression, motion, gaze) }
    }
}

private fun DrawScope.drawPiko(dark: Boolean, expression: PikoExpression, motion: PikoMotion, gaze: Offset) {
    val status = expression.status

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
        drawLine(CYAN.copy(alpha = 0.72f), Offset(-50f, 38f), Offset(50f, 38f), 1.6f)
    }

    // 4. Layar LED 19×14.
    drawRoundRect(Color(0xFF0A0F18), Offset(-39f, 44f), Size(78f, 54f), CornerRadius(14f))
    drawRoundRect(Color(0xFF1E293B), Offset(-39f, 44f), Size(78f, 54f), CornerRadius(14f), Stroke(1.2f))
    val stepX = 68f / (LED_COLS - 1)
    val stepY = 44f / (LED_ROWS - 1)
    val radius = min(stepX, stepY) * 0.34f
    fun led(row: Int, col: Int) = Offset(-34f + col * stepX, 49f + row * stepY)
    for (row in 0 until LED_ROWS) for (col in 0 until LED_COLS) drawCircle(Color(0x16FFFFFF), radius, led(row, col))
    pikoFace(expression, motion, gaze) { row, col, color -> drawCircle(color, radius * 1.06f, led(row, col)) }

    // 5. Dua tangan di tepi sheet, atau menutup mata saat malu.
    if (expression == PikoExpression.Shy) {
        drawHand(dark, Offset(-19f, 66f), Size(32f, 28f))
        drawHand(dark, Offset(19f, 66f + motion.peek * 22f), Size(32f, 28f))
    } else {
        for (x in listOf(-38f, 38f)) drawHand(dark, Offset(x, 108f), Size(28f, 20f))
    }
}

private fun DrawScope.drawHand(dark: Boolean, center: Offset, size: Size) {
    val topLeft = Offset(center.x - size.width / 2, center.y - size.height / 2)
    val corner = CornerRadius(11f, min(11f, size.height / 2))
    drawRoundRect(if (dark) Color(0xFF2B3548) else Color.White, topLeft, size, corner)
    drawRoundRect(if (dark) Color(0xFF475569) else Color(0xFFCBD5E1), topLeft, size, corner, Stroke(1.4f))
    drawCircle(Color(0xFF1E6B60), 3.6f, center)
}

internal const val LED_COLS = 19
internal const val LED_ROWS = 14
private const val IDLE_MS = 3_400L
private const val LOAD_MS = 900L
private const val SHAKE_MS = 420f
private const val HOP_MS = 560f
private const val PEEK_EVERY_MS = 2_200L
private const val PEEK_MS = 700f

private val TEAL = Color(0xFF2DD4BF)
private val CYAN = Color(0xFF5EEAD4)
private val RED = Color(0xFFF87171)
private val AMBER = Color(0xFFFCD34D)
private val PINK = Color(0xFFFB7185)
private val BLUSH = Color(0xFFF472B6).copy(alpha = 0.85f)

private val EYES = intArrayOf(5, 13)
private val FAR_EYES = intArrayOf(4, 14)
private val BLUSH_COLS = intArrayOf(1, 2, 16, 17)

/** Delapan LED melingkar; yang sedang menyala diikuti ekor yang memudar. */
private val LOAD_RING = listOf(4 to 9, 5 to 11, 7 to 12, 9 to 11, 10 to 9, 9 to 7, 7 to 6, 5 to 7)
private val LOAD_FADE = floatArrayOf(1f, 0.6f, 0.3f, 0.12f)

/** Baris LED ke kolom relatif terhadap pusat mata. */
private val HEART = listOf(4 to listOf(-1, 1), 5 to (-2..2).toList(), 6 to (-2..2).toList(), 7 to (-1..1).toList(), 8 to listOf(0))
