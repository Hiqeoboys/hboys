package id.nama.hiqeo.feature.analytics.ui

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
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
import androidx.compose.ui.graphics.drawscope.clipPath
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
import id.nama.hiqeo.ui.theme.analytics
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
 * Port `HiqeoBarChart`: tiga garis kisi, nilai sejajar di atas panggung, dan batang membulat di bawahnya. Nilai nol tetap
 * punya tanda tipis supaya kolomnya tidak terbaca sebagai data yang hilang.
 */
@Composable
internal fun StageBarChart(bars: List<Bar>, description: String, height: Dp, maxBarWidth: Dp, modifier: Modifier = Modifier) {
    val c = LocalHiqeoColors.current
    val grow = reveal(bars)
    val top = bars.maxOfOrNull { it.value }?.coerceAtLeast(1.0) ?: 1.0
    Column(modifier.fillMaxWidth().height(height).clearAndSetSemantics { contentDescription = description }) {
        Row(
            Modifier.fillMaxWidth().weight(1f).drawBehind {
                for (fraction in GRID) drawLine(c.hairline, Offset(0f, size.height * fraction), Offset(size.width, size.height * fraction), 0.75.dp.toPx())
            },
        ) {
            for (bar in bars) {
                Column(Modifier.weight(1f).fillMaxHeight().padding(horizontal = 3.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(bar.valueLabel, style = hiqeoText(11.0, FontWeight.Bold, 1.3, 0.0).tabular(), color = c.textSecondary, maxLines = 1, softWrap = false)
                    Canvas(Modifier.padding(top = 4.dp).fillMaxWidth().weight(1f)) {
                        val width = size.width.coerceAtMost(maxBarWidth.toPx()) * 0.72f
                        val share = if (bar.value <= 0) 0.06f else (bar.value / top).toFloat().coerceIn(0.08f, 1f) * grow.value
                        val barHeight = size.height * share
                        val radius = CornerRadius(minOf(6.dp.toPx(), width / 2, barHeight / 2))
                        drawRoundRect(if (bar.value <= 0) c.hairline else bar.color, Offset((size.width - width) / 2, size.height - barHeight), Size(width, barHeight), radius)
                    }
                }
            }
        }
        Row(Modifier.fillMaxWidth().padding(top = 5.dp)) {
            for (bar in bars) Text(bar.label, Modifier.weight(1f), style = hiqeoText(11.0, height = 1.3, spacing = 0.0).tabular(), color = c.textSecondary, textAlign = TextAlign.Center, maxLines = 1, softWrap = false)
        }
    }
}

private val GRID = floatArrayOf(0.25f, 0.62f, 0.99f)

/**
 * Pita zona ACWR 0..2 dengan penanda rasio. Angka 0,8, 1,3, dan 1,5+ menempel pada batas zonanya; di Flutter ketiganya
 * disebar rata dan pitanya sendiri tidak pernah tergambar.
 */
@Composable
internal fun AcwrSpectrum(ratio: Double?, modifier: Modifier = Modifier) {
    val c = LocalHiqeoColors.current
    val zones = listOf(0.4f to c.analytics.zoneFlat, 0.65f to c.analytics.zoneDescent, 0.75f to c.analytics.zoneClimb, 1f to c.analytics.highRisk)
    Column(modifier.fillMaxWidth()) {
        Canvas(Modifier.fillMaxWidth().height(12.dp)) {
            val band = 6.dp.toPx()
            val y = (size.height - band) / 2
            clipPath(Path().apply { addRoundRect(RoundRect(0f, y, size.width, y + band, CornerRadius(4.dp.toPx()))) }) {
                var from = 0f
                for ((to, color) in zones) {
                    drawRect(color, Offset(from * size.width, y), Size((to - from) * size.width, band))
                    from = to
                }
            }
            if (ratio != null) {
                val x = ((ratio / 2).toFloat().coerceIn(0.03f, 0.97f) * size.width - band / 2).coerceIn(0f, size.width - band)
                drawRoundRect(c.textPrimary, Offset(x, 0f), Size(band, size.height), CornerRadius(band / 2))
            }
        }
        Box(Modifier.fillMaxWidth().padding(top = 4.dp)) {
            // Batas 1,3 dan 1,5 hanya terpisah sekitar 15 dp, jadi teksnya menjauh ke kiri dan ke kanan batas.
            for ((at, anchor, label) in listOf(Triple(0.4f, 0.5f, "0,8"), Triple(0.65f, 0.9f, "1,3"), Triple(0.75f, 0.1f, "1,5+"))) {
                Text(label, Modifier.anchorAt(at, anchor), style = hiqeoText(11.0, FontWeight.Medium, 1.3, 0.0).tabular(), color = c.textSecondary, maxLines = 1, softWrap = false)
            }
        }
    }
}

/** Menaruh titik [anchor] (0 = tepi kiri, 1 = tepi kanan) isi pada [fraction] lebar induk. */
private fun Modifier.anchorAt(fraction: Float, anchor: Float): Modifier = layout { measurable, constraints ->
    val placeable = measurable.measure(constraints.copy(minWidth = 0))
    layout(constraints.maxWidth, placeable.height) {
        placeable.place((constraints.maxWidth * fraction - placeable.width * anchor).roundToInt().coerceIn(0, max(0, constraints.maxWidth - placeable.width)), 0)
    }
}

/** Batang porsi 6 dp; porsi kecil tetap terlihat. */
@Composable
internal fun ShareBar(fraction: Float, color: Color, modifier: Modifier = Modifier) {
    val c = LocalHiqeoColors.current
    val grow = reveal(fraction)
    Canvas(modifier.fillMaxWidth().height(6.dp)) {
        val radius = CornerRadius(4.dp.toPx())
        drawRoundRect(c.hairline, cornerRadius = radius)
        if (fraction > 0f) drawRoundRect(color, size = Size(size.width * fraction.coerceIn(0.06f, 1f) * grow.value, size.height), cornerRadius = radius)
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

internal data class Slice(val label: String, val value: Int, val color: Color)

/** `HiqeoDonutChart` ringkas: donat 104 dp dengan [value] di tengah, lalu satu baris legenda per potongan yang ada isinya. */
@Composable
internal fun AltitudeDonut(slices: List<Slice>, value: String, label: String) {
    val c = LocalHiqeoColors.current
    val shown = slices.filter { it.value > 0 }
    val total = shown.sumOf { it.value }
    val sweep = reveal(slices)
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        Box(Modifier.size(104.dp), contentAlignment = Alignment.Center) {
            Canvas(Modifier.fillMaxSize().padding(6.dp)) {
                val stroke = 12.dp.toPx()
                drawCircle(c.hairline, radius = size.minDimension / 2, style = Stroke(stroke))
                // Tutup bulat menonjol setengah tebal di tiap ujung, jadi celah harus melebihi satu tebal garis.
                val gap = if (shown.size > 1) Math.toDegrees((stroke + 2.dp.toPx()) / (size.minDimension / 2).toDouble()).toFloat() else 0f
                var start = -90f
                for (slice in shown) {
                    val share = 360f * slice.value / total
                    drawArc(slice.color, start + gap / 2, max(1f, (share - gap) * sweep.value), useCenter = false, style = Stroke(stroke, cap = if (shown.size > 1) StrokeCap.Round else StrokeCap.Butt))
                    start += share
                }
            }
            // Angka yang sama sudah dibacakan di atas donat.
            Column(Modifier.clearAndSetSemantics {}, horizontalAlignment = Alignment.CenterHorizontally) {
                Text(value, style = hiqeoText(14.0, FontWeight.ExtraBold, 1.3, 0.0).tabular(), color = c.textPrimary, maxLines = 1)
                Text(label, style = hiqeoText(11.0, height = 1.3), color = c.textSecondary, maxLines = 1)
            }
        }
        Spacer(Modifier.height(10.dp))
        for (slice in shown) {
            Row(Modifier.fillMaxWidth().padding(bottom = 5.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(8.dp).background(slice.color, CircleShape))
                Text(slice.label, Modifier.weight(1f).padding(horizontal = 6.dp), style = hiqeoText(11.5, FontWeight.SemiBold, 1.35).tabular(), color = c.textPrimary, maxLines = 1)
                Text("${(slice.value * 100.0 / total).roundToInt()}%", style = hiqeoText(11.5, FontWeight.Bold, 1.35).tabular(), color = c.textSecondary)
            }
        }
    }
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
