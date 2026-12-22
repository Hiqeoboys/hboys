package id.nama.hiqeo.feature.history.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.core.format.formatDurationShort
import id.nama.hiqeo.core.format.groupDigits
import id.nama.hiqeo.feature.analytics.ui.formatPaceClock
import id.nama.hiqeo.feature.analytics.ui.reveal
import id.nama.hiqeo.feature.history.domain.RecoveryEstimate
import id.nama.hiqeo.feature.history.domain.SplitReport
import id.nama.hiqeo.feature.history.domain.TerrainSeconds
import id.nama.hiqeo.ui.components.HiqeoLogo
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.TwoColumnRow
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.chart
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin

// Port `TerrainDistributionCard`, `KmPaceSplitCard`, dan `RecoveryHydrationCard` (sport_science_charts.dart).

private class Petal(val label: String, val hint: String, val seconds: Int, val color: Color)

/** Port `_RadialPetalChartPainter`: empat kelopak 90° dengan pendar sebanding lamanya; ketuk kelopak untuk rinciannya. */
@Composable
internal fun TerrainSection(terrain: TerrainSeconds) {
    val c = LocalHiqeoColors.current
    val type = MaterialTheme.typography
    val petals = listOf(
        Petal("Menanjak", "Kemiringan di atas +3%", terrain.uphill, c.chart[2]),
        Petal("Datar", "Kemiringan −3% sampai +3%", terrain.flat, c.chart[0]),
        Petal("Menurun", "Kemiringan di bawah −3%", terrain.downhill, c.chart[1]),
        Petal("Berhenti", "Jeda & istirahat di jalur", terrain.stopped, c.textSecondary),
    )
    var selected by rememberSaveable { mutableIntStateOf(petals.indices.maxBy { petals[it].seconds }) }
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text("Distribusi waktu & medan", Modifier.weight(1f).semantics { heading() }, style = HISTORY_SECTION_TITLE, color = c.textPrimary)
        if (terrain.total > 0) Text(formatDurationShort(terrain.total.toLong()), style = type.labelMedium.copy(fontWeight = FontWeight.Bold).tabular(), color = c.textSecondary)
    }
    Text(
        when {
            terrain.total <= 0 -> "Durasi sesi belum cukup untuk memecah distribusi waktu medan."
            terrain.estimated -> "Diperkirakan dari ringkasan elevasi sesi. Ketuk kelopak untuk detail durasi."
            else -> "Ketuk salah satu kelopak untuk membaca proporsi dan durasinya."
        },
        Modifier.padding(top = 4.dp),
        style = type.bodySmall,
        color = c.textSecondary,
    )
    if (terrain.total <= 0) return
    fun percent(p: Petal) = "${(p.seconds * 100.0 / terrain.total).roundToInt()}%"
    val grow = reveal(terrain)
    BoxWithConstraints(Modifier.fillMaxWidth().padding(vertical = 16.dp), contentAlignment = Alignment.Center) {
        val dial = minOf(maxWidth, 268.dp)
        Box(Modifier.size(dial).selectableGroup()) {
            Canvas(Modifier.fillMaxSize()) {
                val outer = size.minDimension * 0.485f
                val inner = 26.dp.toPx()
                val most = petals.maxOf { it.seconds }.toFloat()
                petals.forEachIndexed { i, petal ->
                    val active = i == selected
                    val path = petalPath(center, inner, outer, Math.toRadians(-135.0 + i * 90).toFloat() + PETAL_GAP / 2, (PI / 2).toFloat() - PETAL_GAP, 14.dp.toPx())
                    drawPath(path, Color.White.copy(alpha = if (c.isDark) (if (active) 0.095f else 0.055f) else if (active) 0.96f else 0.84f))
                    val share = petal.seconds / most * grow.value
                    if (share > 0.01f) {
                        val strength = if (active) 1f else 0.72f
                        val glow = Brush.radialGradient(
                            0.18f to c.chart[3].copy(alpha = (if (c.isDark) 0.62f else 0.54f) * strength),
                            0.64f to petal.color.copy(alpha = (if (c.isDark) 0.50f else 0.46f) * strength),
                            1f to petal.color.copy(alpha = 0f),
                            center = center,
                            radius = inner + (outer - inner) * (0.28f + 0.56f * share),
                        )
                        clipPath(path) { drawRect(glow) }
                    }
                    drawPath(path, if (active) petal.color.copy(alpha = if (c.isDark) 0.85f else 0.75f) else c.hairline, style = Stroke((if (active) 1.5 else 0.75).dp.toPx()))
                }
            }
            petals.forEachIndexed { i, petal ->
                val angle = Math.toRadians(-90.0 + i * 90)
                Column(
                    Modifier
                        .align(Alignment.Center)
                        .offset(dial * 0.345f * cos(angle).toFloat(), dial * 0.345f * sin(angle).toFloat())
                        .size(76.dp, 60.dp)
                        .selectable(i == selected, interactionSource = null, indication = null, role = Role.Tab) { selected = i }
                        .semantics(mergeDescendants = true) {},
                    Arrangement.Center,
                    Alignment.CenterHorizontally,
                ) {
                    Text(percent(petal), style = hiqeoText(if (i == selected) 15.5 else 14.0, FontWeight.ExtraBold, height = 1.2, spacing = 0.0).tabular(), color = c.textPrimary)
                    Text(petal.label, style = hiqeoText(11.0, if (i == selected) FontWeight.Bold else FontWeight.Medium, height = 1.25, spacing = 0.1), color = if (i == selected) c.textPrimary else c.textSecondary, maxLines = 1)
                }
            }
            Box(
                Modifier.align(Alignment.Center).size(46.dp).background(if (c.isDark) Color(0xFF141B29) else c.surface, CircleShape).border(1.dp, c.hairline, CircleShape),
                contentAlignment = Alignment.Center,
            ) { HiqeoLogo(size = 22.dp) }
        }
    }
    val active = petals[selected]
    OpenCanvasDivider(verticalSpacing = 0.dp)
    Row(Modifier.fillMaxWidth().padding(top = 12.dp).semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite }, Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
        Box(Modifier.size(10.dp).background(active.color, CircleShape))
        Column(Modifier.weight(1f)) {
            Text(active.label, style = type.titleSmall.copy(fontWeight = FontWeight.ExtraBold), color = c.textPrimary)
            Text(active.hint, style = hiqeoText(12.0, height = 1.35), color = c.textSecondary)
        }
        Column(horizontalAlignment = Alignment.End) {
            Text(percent(active), style = type.titleMedium.copy(fontWeight = FontWeight.ExtraBold).tabular(), color = c.textPrimary)
            Text(formatDurationShort(active.seconds.toLong()), style = hiqeoText(12.0, FontWeight.Bold, height = 1.35).tabular(), color = c.textSecondary)
        }
    }
}

private const val PETAL_GAP = 0.055f

/** Kelopak cincin dengan sudut membulat [corner]; sudut dalam memakai 0,55x-nya. */
private fun petalPath(center: Offset, inner: Float, outer: Float, start: Float, sweep: Float, corner: Float): Path {
    val end = start + sweep
    val outerPad = (corner / outer).coerceIn(0.02f, sweep * 0.25f)
    val innerPad = (corner * 0.55f / inner).coerceIn(0.02f, sweep * 0.25f)
    fun at(radius: Float, angle: Float) = Offset(center.x + radius * cos(angle), center.y + radius * sin(angle))
    fun Path.corner(control: Offset, to: Offset) = quadraticTo(control.x, control.y, to.x, to.y)
    fun Path.line(to: Offset) = lineTo(to.x, to.y)
    return Path().apply {
        at(inner + corner * 0.4f, start).let { moveTo(it.x, it.y) }
        line(at(outer - corner, start))
        corner(at(outer, start), at(outer, start + outerPad))
        arcToRad(Rect(center, outer), start + outerPad, sweep - outerPad * 2, false)
        corner(at(outer, end), at(outer - corner, end))
        line(at(inner + corner * 0.4f, end))
        corner(at(inner, end), at(inner, end - innerPad))
        arcToRad(Rect(center, inner), end - innerPad, -(sweep - innerPad * 2), false)
        corner(at(inner, start), at(inner + corner * 0.4f, start))
        close()
    }
}

/** Batang pace per kilometer dengan garis putus GAP rata-rata; lebih dari yang muat digulir mendatar. */
@Composable
internal fun SplitSection(report: SplitReport) {
    val c = LocalHiqeoColors.current
    val splits = report.splits
    Text("Split pace & elevasi (GAP)", Modifier.semantics { heading() }, style = HISTORY_SECTION_TITLE, color = c.textPrimary)
    if (report.averageGap != null) {
        Row(Modifier.padding(top = 4.dp, bottom = 14.dp), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
            Canvas(Modifier.size(14.dp, 2.dp)) { drawLine(c.chart[2], Offset(0f, center.y), Offset(size.width, center.y), 2.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 3.dp.toPx()))) }
            Text("GAP rata-rata ${formatPaceClock(report.averageGap)} /km, setara jalan datar", style = hiqeoText(12.0, FontWeight.Medium).tabular(), color = c.textSecondary)
        }
        val top = maxOf(splits.maxOf { it.pace }, report.averageGap) * 1.08
        val grow = reveal(splits)
        BoxWithConstraints(Modifier.fillMaxWidth()) {
            val slot = (maxWidth / splits.size).coerceIn(52.dp, 68.dp)
            Column(
                Modifier.horizontalScroll(rememberScrollState()).clearAndSetSemantics {
                    contentDescription = splits.joinToString("; ") { "${it.label} pace ${formatPaceClock(it.pace)} per kilometer, naik ${it.gainM.roundToInt()} meter" }
                },
            ) {
                Row {
                    splits.forEach {
                        Column(Modifier.width(slot), horizontalAlignment = Alignment.CenterHorizontally) {
                            Text("+${it.gainM.roundToInt()} m", style = hiqeoText(10.5, FontWeight.Bold, height = 1.3, spacing = 0.0).tabular(), color = c.textSecondary, maxLines = 1)
                            Text(formatPaceClock(it.pace), style = hiqeoText(12.0, FontWeight.Bold, height = 1.35, spacing = 0.0).tabular(), color = c.textPrimary, maxLines = 1)
                        }
                    }
                }
                Canvas(Modifier.padding(top = 6.dp).width(slot * splits.size).height(92.dp)) {
                    val slotPx = size.width / splits.size
                    val width = 22.dp.toPx()
                    val round = CornerRadius(6.dp.toPx())
                    splits.forEachIndexed { i, split ->
                        val height = size.height * (split.pace / top).toFloat().coerceIn(0.14f, 1f) * grow.value
                        val left = slotPx * i + (slotPx - width) / 2
                        drawPath(Path().apply { addRoundRect(RoundRect(left, size.height - height, left + width, size.height, round, round)) }, c.chart[0])
                    }
                    drawLine(c.hairline, Offset(0f, size.height), Offset(size.width, size.height), 1.dp.toPx())
                    val gapY = size.height * (1 - (report.averageGap / top).toFloat())
                    drawLine(c.chart[2], Offset(0f, gapY), Offset(size.width, gapY), 1.5.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 4.dp.toPx())))
                }
                Row(Modifier.padding(top = 6.dp)) {
                    splits.forEach { Text(it.label, Modifier.width(slot), style = hiqeoText(11.0, FontWeight.Medium, height = 1.35, spacing = 0.0).tabular(), color = c.textSecondary, textAlign = TextAlign.Center, maxLines = 1) }
                }
            }
        }
    }
    Text(report.note, Modifier.padding(top = 12.dp), style = hiqeoText(12.5, height = 1.45), color = c.textSecondary)
}

@Composable
internal fun RecoverySection(recovery: RecoveryEstimate) {
    val c = LocalHiqeoColors.current
    Text("Pemulihan energi & hidrasi", Modifier.semantics { heading() }, style = HISTORY_SECTION_TITLE, color = c.textPrimary)
    Spacer(Modifier.height(14.dp))
    TwoColumnRow(right = { SummaryCell("Pengganti cairan", "${groupDigits(recovery.fluidMl)} ml") }) { SummaryCell("Perkiraan energi", "${groupDigits(recovery.kcal.roundToInt())} kkal") }
    Text(recovery.note, Modifier.padding(top = 14.dp), style = hiqeoText(12.5, height = 1.45), color = c.textSecondary)
}
