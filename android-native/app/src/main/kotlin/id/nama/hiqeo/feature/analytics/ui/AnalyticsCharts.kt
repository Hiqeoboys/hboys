package id.nama.hiqeo.feature.analytics.ui

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.layout
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.HiqeoMotion
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.chart
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.roundToInt

// Aturan bersama: teks memakai warna teks, warna data hanya di tanda grafik, dan tiap nilai tertulis langsung
// sehingga warna tidak pernah menjadi satu-satunya pembeda.

/** 0 ke 1 satu kali setiap [key] berubah; langsung 1 saat reduce motion. Dibaca di fase gambar. */
@Composable
internal fun reveal(key: Any?): State<Float> {
    val reduce = LocalVisualEffectPolicy.current.reduceMotion
    val progress = remember { Animatable(if (reduce) 1f else 0f) }
    LaunchedEffect(key) {
        if (reduce) return@LaunchedEffect
        progress.snapTo(0f)
        progress.animateTo(1f, tween(640, easing = HiqeoMotion.standard))
    }
    return progress.asState()
}

internal data class Bar(val label: String, val value: Double, val valueLabel: String, val color: Color)

/** Batang tegak dengan nilai di puncak dan label di alas; satu skala dari nol. */
@Composable
internal fun BarChart(bars: List<Bar>, description: String, modifier: Modifier = Modifier, height: Dp = 96.dp) {
    val c = LocalHiqeoColors.current
    val grow = reveal(bars)
    val top = bars.maxOfOrNull { it.value }?.takeIf { it > 0 } ?: 1.0
    Row(modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = description }, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        for (bar in bars) {
            Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                Text(bar.valueLabel, style = hiqeoText(12.0, FontWeight.Bold, 1.35, 0.0).tabular(), color = c.textPrimary, maxLines = 1)
                Canvas(Modifier.padding(top = 4.dp).fillMaxWidth().height(height)) {
                    val width = size.width.coerceAtMost(26.dp.toPx())
                    val left = (size.width - width) / 2
                    val barHeight = (size.height * (bar.value / top).toFloat() * grow.value).coerceAtLeast(if (bar.value > 0) 3.dp.toPx() else 0f)
                    drawBar(bar.color, left, width, barHeight)
                    drawLine(c.hairline, Offset(0f, size.height), Offset(size.width, size.height), 1.dp.toPx())
                }
                Text(bar.label, Modifier.padding(top = 6.dp), style = hiqeoText(11.5, FontWeight.Medium, 1.35, 0.0).tabular(), color = c.textSecondary, maxLines = 1)
            }
        }
    }
}

/** Ujung atas membulat 4 dp, alas rata di garis dasar. */
private fun DrawScope.drawBar(color: Color, left: Float, width: Float, height: Float) {
    if (height <= 0f) return
    val r = CornerRadius(4.dp.toPx().coerceAtMost(height))
    drawPath(Path().apply { addRoundRect(RoundRect(left, size.height - height, left + width, size.height, r, r)) }, color)
}

/**
 * Pita zona ACWR 0..2: batas 0,8, 1,3, dan 1,5 ditulis tepat di bawah sambungannya (di Flutter ketiga angka hanya disebar
 * rata sehingga tidak menunjuk batas sebenarnya).
 */
@Composable
internal fun AcwrSpectrum(ratio: Double?, modifier: Modifier = Modifier) {
    val c = LocalHiqeoColors.current
    val move = reveal(ratio)
    Column(modifier.fillMaxWidth()) {
        Canvas(Modifier.fillMaxWidth().height(22.dp)) {
            val stops = listOf(0f, 0.4f, 0.65f, 0.75f, 1f)
            val gap = 2.dp.toPx()
            val thickness = 8.dp.toPx()
            val y = size.height - thickness
            c.chart.forEachIndexed { i, color ->
                val from = stops[i] * size.width + if (i > 0) gap / 2 else 0f
                val to = stops[i + 1] * size.width - if (i < 3) gap / 2 else 0f
                val outer = CornerRadius(thickness / 2)
                val inner = CornerRadius(1.dp.toPx())
                val start = if (i == 0) outer else inner
                val end = if (i == 3) outer else inner
                drawPath(Path().apply { addRoundRect(RoundRect(from, y, to, size.height, start, end, end, start)) }, color)
            }
            if (ratio != null) {
                val half = 5.dp.toPx()
                val x = ((ratio / 2).toFloat().coerceIn(0f, 1f) * move.value * size.width).coerceIn(half, size.width - half)
                drawPath(
                    Path().apply {
                        moveTo(x - half, 0f)
                        lineTo(x + half, 0f)
                        lineTo(x, y - 2.dp.toPx())
                        close()
                    },
                    c.textPrimary,
                )
            }
        }
        Box(Modifier.fillMaxWidth().padding(top = 4.dp)) {
            for ((at, label) in listOf(0.4f to "0,8", 0.65f to "1,3", 0.75f to "1,5")) {
                Text(label, Modifier.centerAt(at), style = hiqeoText(11.0, FontWeight.Medium, 1.35, 0.0).tabular(), color = c.textSecondary)
            }
        }
    }
}

/** Memusatkan isi pada [fraction] lebar induk. */
internal fun Modifier.centerAt(fraction: Float): Modifier = layout { measurable, constraints ->
    val placeable = measurable.measure(constraints.copy(minWidth = 0))
    layout(constraints.maxWidth, placeable.height) {
        placeable.place((constraints.maxWidth * fraction - placeable.width / 2f).roundToInt().coerceIn(0, max(0, constraints.maxWidth - placeable.width)), 0)
    }
}

/** Dua batang mendatar pada skala yang sama; dipakai untuk paruh awal dan akhir. */
@Composable
internal fun ComparisonBar(label: String, value: String, fraction: Float, color: Color) {
    val c = LocalHiqeoColors.current
    val grow = reveal(fraction)
    Column(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}) {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Text(label, style = hiqeoText(12.5, FontWeight.Medium, 1.35, 0.1), color = c.textSecondary)
            Text(value, style = hiqeoText(13.0, FontWeight.Bold, 1.35, 0.0).tabular(), color = c.textPrimary)
        }
        Spacer(
            Modifier.padding(top = 6.dp).fillMaxWidth().height(8.dp).drawBehind {
                val r = CornerRadius(size.height / 2)
                drawRoundRect(c.hairline, cornerRadius = r)
                if (fraction > 0f) drawRoundRect(color, size = Size(max(size.height, size.width * fraction.coerceIn(0f, 1f) * grow.value), size.height), cornerRadius = r)
            },
        )
    }
}

internal data class Slice(val label: String, val hint: String, val value: Int, val color: Color)

/** Donat dengan isi di tengah dan legenda berlabel persen di kanan. */
@Composable
internal fun DonutWithLegend(slices: List<Slice>, modifier: Modifier = Modifier, center: @Composable ColumnScope.() -> Unit) {
    val c = LocalHiqeoColors.current
    val total = slices.sumOf { it.value }
    val sweep = reveal(slices)
    Row(modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(132.dp), contentAlignment = Alignment.Center) {
            Canvas(Modifier.fillMaxSize().padding(8.dp)) {
                val stroke = 12.dp.toPx()
                drawCircle(c.hairline, radius = size.minDimension / 2, style = Stroke(stroke))
                val shown = slices.filter { it.value > 0 }
                // Tutup bulat menonjol setengah tebal di tiap ujung, jadi celah harus melebihi satu tebal garis.
                val gap = if (shown.size > 1) Math.toDegrees((stroke + 3.dp.toPx()) / (size.minDimension / 2).toDouble()).toFloat() else 0f
                var start = -90f
                for (slice in shown) {
                    val share = 360f * slice.value / total
                    drawArc(slice.color, start + gap / 2, max(1f, (share - gap) * sweep.value), useCenter = false, style = Stroke(stroke, cap = if (shown.size > 1) StrokeCap.Round else StrokeCap.Butt))
                    start += share
                }
            }
            Column(horizontalAlignment = Alignment.CenterHorizontally, content = center)
        }
        Spacer(Modifier.width(20.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            for (slice in slices) LegendRow(slice.label, slice.hint, if (total > 0) "${(slice.value * 100.0 / total).roundToInt()}%" else "—", slice.color)
        }
    }
}

@Composable
internal fun LegendRow(label: String, hint: String, value: String, color: Color) {
    val c = LocalHiqeoColors.current
    Row(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(9.dp).background(color, CircleShape))
        Column(Modifier.weight(1f).padding(horizontal = 10.dp)) {
            Text(label, style = hiqeoText(13.0, FontWeight.SemiBold, 1.3, 0.1), color = c.textPrimary)
            Text(hint, style = hiqeoText(11.5, height = 1.3, spacing = 0.1).tabular(), color = c.textSecondary)
        }
        Text(value, style = hiqeoText(14.0, FontWeight.ExtraBold, 1.3, 0.0).tabular(), color = c.textPrimary, textAlign = TextAlign.End)
    }
}

/** Potongan lereng: garis medan dengan kemiringan [rise] (−1 turun, 0 datar, 1 naik) dan bayangan tanah di bawahnya. */
@Composable
internal fun SlopeGlyph(rise: Int, color: Color, modifier: Modifier = Modifier) = Canvas(modifier.fillMaxWidth().height(34.dp)) {
    val edge = 2.dp.toPx()
    val low = size.height * 0.72f
    val high = size.height * 0.16f
    val mid = size.height * 0.46f
    val from = Offset(edge, if (rise > 0) low else if (rise < 0) high else mid)
    val to = Offset(size.width - edge, if (rise > 0) high else if (rise < 0) low else mid)
    drawPath(
        Path().apply {
            moveTo(from.x, from.y)
            lineTo(to.x, to.y)
            lineTo(to.x, size.height)
            lineTo(from.x, size.height)
            close()
        },
        color.copy(alpha = 0.16f),
    )
    drawLine(color, from, to, 2.5.dp.toPx(), StrokeCap.Round)
}

/** Selisih waktu per segmen dari garis tengah: kiri lebih cepat, kanan lebih lambat. */
@Composable
internal fun DeltaBar(fraction: Float, color: Color, modifier: Modifier = Modifier) {
    val c = LocalHiqeoColors.current
    val grow = reveal(fraction)
    Canvas(modifier.fillMaxWidth().height(8.dp)) {
        val mid = size.width / 2
        val thickness = 6.dp.toPx()
        val y = size.height / 2
        drawLine(c.hairline, Offset(0f, y), Offset(size.width, y), 1.dp.toPx())
        val length = mid * fraction.coerceIn(-1f, 1f) * grow.value
        if (length != 0f) drawRoundRect(color, Offset(if (length < 0) mid + length else mid, y - thickness / 2), Size(abs(length), thickness), CornerRadius(3.dp.toPx()))
        drawLine(c.textSecondary, Offset(mid, 0f), Offset(mid, size.height), 1.5.dp.toPx(), StrokeCap.Round)
    }
}
