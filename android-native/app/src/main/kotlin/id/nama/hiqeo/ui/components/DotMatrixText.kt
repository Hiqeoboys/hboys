package id.nama.hiqeo.ui.components

import androidx.compose.animation.core.FiniteAnimationSpec
import androidx.compose.animation.core.Transition
import androidx.compose.animation.core.animateFloat
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.size
import androidx.compose.material3.LocalContentColor
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.layout.IntrinsicMeasurable
import androidx.compose.ui.layout.IntrinsicMeasureScope
import androidx.compose.ui.layout.Measurable
import androidx.compose.ui.layout.MeasureResult
import androidx.compose.ui.layout.MeasureScope
import androidx.compose.ui.layout.layout
import androidx.compose.ui.node.LayoutModifierNode
import androidx.compose.ui.node.ModifierNodeElement
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlin.math.floor
import kotlin.math.roundToInt

/** Glyph 5×7 `DotMatrixPainter.glyphs`: 7 baris 5-bit, bit 4 = kolom kiri. Karakter lain digambar sebagai spasi. */
internal val DOT_GLYPHS: Map<Char, IntArray> = mapOf(
    '0' to intArrayOf(0x0E, 0x11, 0x13, 0x15, 0x19, 0x11, 0x0E),
    '1' to intArrayOf(0x04, 0x0C, 0x04, 0x04, 0x04, 0x04, 0x0E),
    '2' to intArrayOf(0x0E, 0x11, 0x01, 0x06, 0x08, 0x10, 0x1F),
    '3' to intArrayOf(0x1F, 0x01, 0x02, 0x06, 0x01, 0x11, 0x0E),
    '4' to intArrayOf(0x02, 0x06, 0x0A, 0x12, 0x1F, 0x02, 0x02),
    '5' to intArrayOf(0x1F, 0x10, 0x1E, 0x01, 0x01, 0x11, 0x0E),
    '6' to intArrayOf(0x06, 0x08, 0x10, 0x1E, 0x11, 0x11, 0x0E),
    '7' to intArrayOf(0x1F, 0x01, 0x02, 0x04, 0x08, 0x08, 0x08),
    '8' to intArrayOf(0x0E, 0x11, 0x11, 0x0E, 0x11, 0x11, 0x0E),
    '9' to intArrayOf(0x0E, 0x11, 0x11, 0x0F, 0x01, 0x02, 0x0C),
    '.' to intArrayOf(0, 0, 0, 0, 0, 0x06, 0x06),
    ',' to intArrayOf(0, 0, 0, 0, 0x06, 0x02, 0x04),
    ':' to intArrayOf(0, 0x06, 0x06, 0, 0x06, 0x06, 0),
    '-' to intArrayOf(0, 0, 0, 0x1F, 0, 0, 0),
    ' ' to IntArray(7),
)

/** Titik aktif sebagai (indeks glyph, kolom, baris). Titik mati tidak digambar (tanpa ghost dot). */
internal fun dotMatrixCells(text: String): List<Triple<Int, Int, Int>> = buildList {
    text.forEachIndexed { index, ch ->
        val rows = DOT_GLYPHS[ch] ?: DOT_GLYPHS.getValue(' ')
        for (row in 0 until 7) for (col in 0 until 5) if (rows[row] and (1 shl (4 - col)) != 0) add(Triple(index, col, row))
    }
}

/**
 * Port `DotMatrixText`: angka gaya matriks titik 5×7. Ukuran titik, jarak, dan spasi huruf dikali skala font sistem
 * (dibatasi 1,6×) agar ikut membesar dengan teks. [contentDescription] sebaiknya berisi satuannya juga.
 */
@Composable
fun DotMatrixText(
    text: String,
    modifier: Modifier = Modifier,
    dot: Dp = 3.dp,
    gap: Dp = 1.1.dp,
    letterSpacing: Dp = 3.2.dp,
    color: Color = LocalContentColor.current,
    contentDescription: String = text,
) {
    val scale = LocalDensity.current.fontScale.coerceIn(1f, MAX_SCALE)
    val d = dot * scale
    val g = gap * scale
    val ls = letterSpacing * scale
    val glyphWidth = d * 5 + g * 4
    val count = text.length.coerceAtLeast(1)
    Spacer(
        modifier
            .size(glyphWidth * count + ls * (count - 1), d * 7 + g * 6)
            .semantics { this.contentDescription = contentDescription }
            .drawWithCache {
                val dotPx = d.toPx()
                val step = dotPx + g.toPx()
                val advance = glyphWidth.toPx() + ls.toPx()
                val origins = dotMatrixCells(text).map { (i, col, row) -> Offset(i * advance + col * step, row * step) }
                val corner = CornerRadius(dotPx * 0.28f)
                val dotSize = Size(dotPx, dotPx)
                onDrawBehind { origins.forEach { drawRoundRect(color, topLeft = it, size = dotSize, cornerRadius = corner) } }
            },
    )
}

private const val MAX_SCALE = 1.6f

/** Isi tiap roda odometer: angka naik = roda maju, angka turun = roda mundur. */
private const val WHEEL = "- 0123456789"

/** Posisi roda ke-[slot] dari kanan untuk [text]; tempat yang tidak terisi menunjuk spasi. */
internal fun wheelPosition(text: String, slot: Int): Int = WHEEL.indexOf(text.getOrElse(text.length - 1 - slot) { ' ' }.takeIf { it in WHEEL } ?: ' ')

private const val MIN_WHEELS = 2

/**
 * [DotMatrixText] yang angkanya bergulir vertikal seperti odometer. Hanya roda yang angkanya berubah yang berputar.
 * [text] berupa bilangan bulat atau kosong, rata kanan; [spec] diberi nomor roda dari kanan.
 */
@Composable
fun <S> Transition<S>.DotMatrixOdometer(
    text: (S) -> String,
    spec: (slot: Int) -> FiniteAnimationSpec<Float>,
    modifier: Modifier = Modifier,
    dot: Dp = 3.dp,
    gap: Dp = 1.1.dp,
    letterSpacing: Dp = 3.2.dp,
    color: Color = LocalContentColor.current,
) {
    val scale = LocalDensity.current.fontScale.coerceIn(1f, MAX_SCALE)
    val d = dot * scale
    val g = gap * scale
    val ls = letterSpacing * scale
    val glyphWidth = d * 5 + g * 4
    val count = maxOf(MIN_WHEELS, text(currentState).length, text(targetState).length)
    val wheels = List(count) { slot -> key(slot) { animateFloat({ spec(slot) }, "wheel$slot") { wheelPosition(text(it), slot).toFloat() } } }
    Spacer(
        modifier
            .size(glyphWidth * count + ls * (count - 1), d * 7 + g * 6)
            .clipToBounds()
            .drawWithCache {
                val dotPx = d.toPx()
                val step = dotPx + g.toPx()
                val advance = glyphWidth.toPx() + ls.toPx()
                val corner = CornerRadius(dotPx * 0.28f)
                val dotSize = Size(dotPx, dotPx)
                val glyphs = WHEEL.map { char -> dotMatrixCells("$char").map { (_, col, row) -> Offset(col * step, row * step) } }
                onDrawBehind {
                    wheels.forEachIndexed { slot, wheel ->
                        val first = floor(wheel.value).toInt()
                        for (glyph in first..first + 1) {
                            // Jarak antarangka di roda = tinggi angka (7 baris) ditambah satu baris kosong.
                            val shift = Offset((count - 1 - slot) * advance, (glyph - wheel.value) * 8 * step)
                            glyphs.getOrNull(glyph)?.forEach { drawRoundRect(color, topLeft = it + shift, size = dotSize, cornerRadius = corner) }
                        }
                    }
                }
            },
    )
}

/** `FittedBox(scaleDown)`: diukur tanpa batas lebar, lalu dikecilkan bila tidak muat (angka matriks titik tidak bisa membungkus). */
fun Modifier.scaleDownToWidth(): Modifier = this then ScaleDownElement

private data object ScaleDownElement : ModifierNodeElement<ScaleDownNode>() {
    override fun create() = ScaleDownNode()
    override fun update(node: ScaleDownNode) = Unit
}

private class ScaleDownNode : Modifier.Node(), LayoutModifierNode {
    override fun MeasureScope.measure(measurable: Measurable, constraints: Constraints): MeasureResult {
        val placeable = measurable.measure(Constraints(maxHeight = constraints.maxHeight))
        val scale = scaleFor(placeable.width, constraints.maxWidth)
        return layout((placeable.width * scale).roundToInt(), (placeable.height * scale).roundToInt()) {
            placeable.placeWithLayer(0, 0) {
                scaleX = scale
                scaleY = scale
                transformOrigin = TransformOrigin(0f, 0f)
            }
        }
    }

    // Tinggi intrinsik bawaan memakai lebar semu 32.767 px, jadi skalanya nyaris nol dan isi `IntrinsicSize.Min` terpotong.
    override fun IntrinsicMeasureScope.minIntrinsicHeight(measurable: IntrinsicMeasurable, width: Int) = intrinsicHeight(measurable, width)
    override fun IntrinsicMeasureScope.maxIntrinsicHeight(measurable: IntrinsicMeasurable, width: Int) = intrinsicHeight(measurable, width)

    private fun intrinsicHeight(measurable: IntrinsicMeasurable, width: Int): Int {
        val natural = measurable.maxIntrinsicWidth(Constraints.Infinity)
        return (measurable.minIntrinsicHeight(Constraints.Infinity) * scaleFor(natural, width)).roundToInt()
    }

    private fun scaleFor(natural: Int, available: Int) = if (natural > available) available / natural.toFloat() else 1f
}
