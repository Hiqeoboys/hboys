package id.nama.hiqeo.feature.history.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.R
import id.nama.hiqeo.core.format.formatDurationShort
import id.nama.hiqeo.core.format.groupDigits
import id.nama.hiqeo.feature.analytics.ui.formatPaceClock
import id.nama.hiqeo.feature.analytics.ui.reveal
import id.nama.hiqeo.feature.history.domain.KmSplit
import id.nama.hiqeo.feature.history.domain.RecoveryEstimate
import id.nama.hiqeo.feature.history.domain.SplitReport
import id.nama.hiqeo.feature.history.domain.TerrainSeconds
import id.nama.hiqeo.ui.components.HiqeoLogo
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.TwoColumnRow
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.analytics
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
        Petal("Menanjak", "Kemiringan di atas +3%", terrain.uphill, c.analytics.zoneClimb),
        Petal("Datar", "Kemiringan -3% sampai +3%", terrain.flat, c.analytics.zoneFlat),
        Petal("Menurun", "Kemiringan di bawah -3%", terrain.downhill, c.analytics.zoneDescent),
        Petal("Berhenti", "Jeda & istirahat di jalur", terrain.stopped, c.analytics.zoneStop),
    )
    var selected by rememberSaveable { mutableIntStateOf(petals.indices.maxBy { petals[it].seconds }) }
    val haptic = LocalHapticFeedback.current
    fun select(index: Int) {
        if (index != selected) haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
        selected = index
    }
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text("Distribusi waktu & medan", Modifier.weight(1f).semantics { heading() }, style = HISTORY_SECTION_TITLE, color = c.textPrimary)
        if (terrain.total > 0) Text(formatDurationShort(terrain.total.toLong()), style = type.labelMedium.copy(fontWeight = FontWeight.Bold).tabular(), color = c.textSecondary)
    }
    Text(
        when {
            terrain.total <= 0 -> "Durasi sesi belum cukup untuk memecah distribusi waktu medan."
            terrain.estimated -> "Diperkirakan dari ringkasan elevasi sesi. Ketuk kelopak untuk detail durasi."
            else -> "Ketuk salah satu sektor kelopak untuk membaca proporsi dan durasinya."
        },
        Modifier.padding(top = 4.dp),
        style = type.bodySmall,
        color = c.textSecondary,
    )
    if (terrain.total <= 0) return
    fun percent(p: Petal) = "${(p.seconds * 100.0 / terrain.total).roundToInt()}%"
    val grow = reveal(terrain)
    BoxWithConstraints(Modifier.fillMaxWidth().padding(top = 18.dp, bottom = 16.dp), contentAlignment = Alignment.Center) {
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
                            0.18f to c.analytics.highRisk.copy(alpha = (if (c.isDark) 0.62f else 0.54f) * strength),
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
                        .selectable(i == selected, interactionSource = null, indication = null, role = Role.Tab) { select(i) }
                        .semantics(mergeDescendants = true) {},
                    Arrangement.Center,
                    Alignment.CenterHorizontally,
                ) {
                    Text(percent(petal), style = hiqeoText(if (i == selected) 15.5 else 14.0, FontWeight.ExtraBold, height = 1.2, spacing = 0.0).tabular(), color = c.textPrimary)
                    Text(petal.label, style = hiqeoText(11.0, if (i == selected) FontWeight.Bold else FontWeight.Medium, height = 1.25, spacing = 0.1), color = if (i == selected) c.textPrimary else c.textSecondary, maxLines = 1)
                }
            }
            Box(
                Modifier.align(Alignment.Center).size(46.dp).dropShadow(CircleShape, Shadow(radius = 12.dp, color = if (c.isDark) Color(0x55000000) else Color(0x180F172A), offset = DpOffset(0.dp, 3.dp))).background(if (c.isDark) Color(0xFF141B29) else c.surface, CircleShape).border(1.dp, c.hairline, CircleShape),
                contentAlignment = Alignment.Center,
            ) { HiqeoLogo(size = 22.dp) }
        }
    }
    val active = petals[selected]
    OpenCanvasDivider(verticalSpacing = 0.dp)
    Row(Modifier.fillMaxWidth().padding(vertical = 12.dp).semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite }, Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
        Box(Modifier.size(10.dp).background(active.color, CircleShape))
        Column(Modifier.weight(1f)) {
            Text(active.label, style = type.titleSmall.copy(fontWeight = FontWeight.ExtraBold), color = active.color)
            Text(active.hint, style = hiqeoText(12.0, height = 1.35), color = c.textSecondary)
        }
        Column(horizontalAlignment = Alignment.End) {
            Text(percent(active), style = type.titleMedium.copy(fontWeight = FontWeight.ExtraBold).tabular(), color = c.textPrimary)
            Text(formatDurationShort(active.seconds.toLong()), style = hiqeoText(12.0, FontWeight.SemiBold, height = 1.35).tabular(), color = c.textSecondary)
        }
    }
    OpenCanvasDivider(verticalSpacing = 0.dp)
    // Pilihan yang sama dengan kelopaknya, dalam jangkauan ibu jari dan dengan lama tiap medan.
    Row(Modifier.fillMaxWidth().padding(top = 10.dp).selectableGroup()) {
        petals.forEachIndexed { i, petal ->
            val on = i == selected
            Column(
                Modifier
                    .weight(1f)
                    .clip(RoundedCornerShape(10.dp))
                    .selectable(on, role = Role.Tab) { select(i) }
                    .heightIn(min = 48.dp)
                    .clearAndSetSemantics { contentDescription = "${petal.label} ${percent(petal)}, ${formatDurationShort(petal.seconds.toLong())}" },
                Arrangement.spacedBy(2.dp, Alignment.CenterVertically),
                Alignment.CenterHorizontally,
            ) {
                Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(6.dp).background(petal.color, CircleShape))
                    Text(petal.label, style = hiqeoText(11.0, if (on) FontWeight.ExtraBold else FontWeight.Medium, height = 1.3, spacing = 0.1), color = if (on) petal.color else c.textSecondary, maxLines = 1, softWrap = false)
                }
                Text(formatDurationShort(petal.seconds.toLong()), style = hiqeoText(11.0, if (on) FontWeight.ExtraBold else FontWeight.SemiBold, height = 1.3, spacing = 0.1).tabular(), color = if (on) c.textPrimary else c.textSecondary, maxLines = 1)
            }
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

/** Batang pace per kilometer dengan garis putus GAP rata-rata; lebih dari [SPLITS_SHOWN] split diringkas sampai dibuka. */
@Composable
internal fun SplitSection(report: SplitReport) {
    val c = LocalHiqeoColors.current
    val gapColor = c.analytics.zoneDescent
    var expanded by rememberSaveable { mutableStateOf(false) }
    val collapsible = report.averageGap != null && report.splits.size > SPLITS_SHOWN
    val splits = if (collapsible && !expanded) report.splits.take(SPLITS_SHOWN) else report.splits
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text("Split pace & elevasi (GAP)", Modifier.weight(1f).semantics { heading() }, style = HISTORY_SECTION_TITLE, color = c.textPrimary)
        if (collapsible) {
            Row(
                Modifier.clip(RoundedCornerShape(10.dp)).clickable(onClickLabel = if (expanded) "Ringkas grafik split" else "Tampilkan semua split", role = Role.Button) { expanded = !expanded }.heightIn(min = 48.dp).padding(horizontal = 6.dp),
                Arrangement.spacedBy(4.dp),
                Alignment.CenterVertically,
            ) {
                Text(if (expanded) "Ringkas" else "Semua (${report.splits.size})", style = hiqeoText(11.5, FontWeight.Bold).tabular(), color = c.textSecondary)
                Icon(painterResource(if (expanded) R.drawable.ic_lucide_minimize_2 else R.drawable.ic_lucide_maximize_2), contentDescription = null, Modifier.size(14.dp), tint = c.textPrimary)
            }
        }
    }
    if (report.averageGap != null) {
        Row(Modifier.padding(top = 3.dp, bottom = 14.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
            Box(Modifier.size(12.dp, 2.dp).background(gapColor, RoundedCornerShape(2.dp)))
            Text("GAP rata-rata", style = hiqeoText(12.0, FontWeight.SemiBold), color = c.textSecondary)
            Text("${formatPaceClock(report.averageGap)} /km", style = hiqeoText(12.0, FontWeight.Bold).tabular(), color = gapColor)
        }
        SplitChart(splits, report.averageGap, gapColor)
        if (splits.size < report.splits.size) Text("Menampilkan ${splits.size} dari ${report.splits.size} split", Modifier.padding(top = 8.dp), style = hiqeoText(11.0).tabular(), color = c.textSecondary)
    }
    Text(report.note, Modifier.padding(top = if (report.averageGap != null) 10.dp else 14.dp), style = hiqeoText(12.5, height = 1.45), color = c.textSecondary)
}

private const val SPLITS_SHOWN = 6

/** Port `_KmSplitChartBox`: tanjakan dan pace di atas panggung, batang dan garis GAP di bawahnya; yang tidak muat digulir mendatar. */
@Composable
private fun SplitChart(splits: List<KmSplit>, averageGap: Double, gapColor: Color) {
    val c = LocalHiqeoColors.current
    val top = maxOf(splits.maxOf { it.pace }, averageGap) * 1.15
    val grow = reveal(splits)
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val slot = (maxWidth / splits.size).coerceIn(52.dp, 68.dp)
        val width = maxOf(maxWidth, slot * splits.size)
        val arrangement = if (splits.size <= 2) Arrangement.Start else Arrangement.SpaceBetween
        Column(
            Modifier.horizontalScroll(rememberScrollState()).clearAndSetSemantics {
                contentDescription = splits.joinToString("; ") { "${it.label} pace ${formatPaceClock(it.pace)} per kilometer, naik ${it.gainM.roundToInt()} meter" }
            },
        ) {
            Row(Modifier.width(width), arrangement) {
                splits.forEach {
                    Column(Modifier.width(slot), horizontalAlignment = Alignment.CenterHorizontally) {
                        Text("+${it.gainM.roundToInt()}m", style = hiqeoText(11.0, FontWeight.Bold, height = 1.3, spacing = 0.0).tabular(), color = c.analytics.zoneClimb, maxLines = 1)
                        Text(formatPaceClock(it.pace), style = hiqeoText(11.0, FontWeight.SemiBold, height = 1.3, spacing = 0.0).tabular(), color = c.textSecondary, maxLines = 1)
                    }
                }
            }
            Canvas(Modifier.padding(top = 4.dp).width(width).height(94.dp)) {
                val slotPx = slot.toPx()
                val pitch = if (splits.size <= 2) slotPx else (size.width - slotPx) / (splits.size - 1)
                val barWidth = 20.dp.toPx()
                val head = CornerRadius(6.dp.toPx())
                val foot = CornerRadius(2.dp.toPx())
                for (share in floatArrayOf(0.25f, 0.62f, 1f)) drawLine(c.hairline, Offset(0f, size.height * share), Offset(size.width, size.height * share), 0.75.dp.toPx())
                splits.forEachIndexed { i, split ->
                    val height = size.height * (split.pace / top).toFloat().coerceIn(0.14f, 0.94f) * grow.value
                    val left = pitch * i + (slotPx - barWidth) / 2
                    drawPath(Path().apply { addRoundRect(RoundRect(left, size.height - height, left + barWidth, size.height, head, head, foot, foot)) }, c.primary)
                }
                val gapY = size.height * (1 - (averageGap / top).toFloat().coerceIn(0.05f, 0.95f))
                val dash = 5.dp.toPx()
                drawLine(gapColor, Offset(0f, gapY), Offset(size.width, gapY), 1.6.dp.toPx(), StrokeCap.Round, PathEffect.dashPathEffect(floatArrayOf(dash, dash)))
            }
            Row(Modifier.width(width).padding(top = 6.dp), arrangement) {
                splits.forEach { Text(it.label.replace("KM ", "K"), Modifier.width(slot), style = hiqeoText(11.0, FontWeight.SemiBold, height = 1.35, spacing = 0.0).tabular(), color = c.textSecondary, textAlign = TextAlign.Center, maxLines = 1) }
            }
        }
    }
}

@Composable
internal fun RecoverySection(recovery: RecoveryEstimate) {
    val c = LocalHiqeoColors.current
    Text("Pemulihan energi & hidrasi", Modifier.semantics { heading() }, style = HISTORY_SECTION_TITLE, color = c.textPrimary)
    Spacer(Modifier.height(12.dp))
    TwoColumnRow(right = { SummaryCell("Pengganti cairan", "${groupDigits(recovery.fluidMl)} ml", 17.5) }) { SummaryCell("Perkiraan energi", "${groupDigits(recovery.kcal.roundToInt())} kkal", 17.5) }
    Text(recovery.note, Modifier.padding(top = 10.dp), style = hiqeoText(12.5, height = 1.45), color = c.textSecondary)
}
