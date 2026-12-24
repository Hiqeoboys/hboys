package id.nama.hiqeo.feature.analytics.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.VerticalDivider
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.R
import id.nama.hiqeo.core.format.formatDecimal
import id.nama.hiqeo.core.format.formatDurationShort
import id.nama.hiqeo.core.format.groupDigits
import id.nama.hiqeo.feature.analytics.domain.AcwrReport
import id.nama.hiqeo.feature.analytics.domain.AcwrZone
import id.nama.hiqeo.feature.analytics.domain.AltitudeVamReport
import id.nama.hiqeo.feature.analytics.domain.AnalyticsActivity
import id.nama.hiqeo.feature.analytics.domain.AnalyticsRange
import id.nama.hiqeo.feature.analytics.domain.EccentricReport
import id.nama.hiqeo.feature.analytics.domain.FatigueDrift
import id.nama.hiqeo.feature.analytics.domain.JoggingSummary
import id.nama.hiqeo.feature.analytics.domain.PersonalRecord
import id.nama.hiqeo.feature.analytics.domain.SlopePace
import id.nama.hiqeo.feature.history.domain.SegmentDeltaRow
import id.nama.hiqeo.feature.plus.ui.PlusEmptyState
import id.nama.hiqeo.feature.plus.ui.PlusLockedPage
import id.nama.hiqeo.feature.plus.ui.PlusPage
import id.nama.hiqeo.feature.plus.ui.formatPlusDate
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.ui.components.DotMatrixText
import id.nama.hiqeo.ui.components.GlassSheetHost
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.HiqeoChip
import id.nama.hiqeo.ui.components.HiqeoSheet
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.SkeletonBlock
import id.nama.hiqeo.ui.components.TwoColumnRow
import id.nama.hiqeo.ui.components.scaleDownToWidth
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.HiqeoMotion
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.analytics
import id.nama.hiqeo.ui.theme.chart
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
import kotlin.math.abs
import kotlin.math.roundToInt

private const val TITLE = "Analitik lanjutan"
private const val COMPARE_TITLE = "Bandingkan segmen jalur"

/**
 * Analitik lanjutan (port `advanced_analytics_page.dart`): modul Open Canvas dalam baris dua kolom. Mengetuk modul membuka
 * catatannya; modul terakhir yang diketuk bergaris di atas dan catatannya ikut tertulis di blok "Catatan modul".
 */
@Composable
fun AnalyticsScreen(onBack: () -> Unit, onStartActivity: () -> Unit, onOpenPlans: () -> Unit, viewModel: AnalyticsViewModel = hiltViewModel()) {
    val ui by viewModel.ui.collectAsStateWithLifecycle()
    val filter by viewModel.filter.collectAsStateWithLifecycle()
    val compare by viewModel.compare.collectAsStateWithLifecycle()
    if (ui == AnalyticsUi.Locked) {
        PlusLockedPage(TITLE, "Pantau beban latihan 28 hari, VAM, zona ketinggian, dan daya tahan dari sesi yang tersimpan di HP ini.", onBack, onOpenPlans)
        return
    }
    AnalyticsContent(ui, filter, compare, onBack, onStartActivity, viewModel::setRange, viewModel::setActivity, viewModel::retry, viewModel::openCompare, viewModel::closeCompare, viewModel::chooseRoute, viewModel::chooseSessions)
}

@Composable
internal fun AnalyticsContent(
    ui: AnalyticsUi,
    filter: AnalyticsFilter,
    compare: CompareUi?,
    onBack: () -> Unit,
    onStartActivity: () -> Unit,
    onRange: (AnalyticsRange) -> Unit,
    onActivity: (AnalyticsActivity) -> Unit,
    onRetry: () -> Unit,
    onCompare: () -> Unit,
    onCloseCompare: () -> Unit,
    onRoute: (String) -> Unit,
    onSessions: (String, String?) -> Unit,
) {
    var chosen by rememberSaveable { mutableStateOf(AnalyticsModule.Load) }
    var noteOpen by rememberSaveable { mutableStateOf(false) }
    val ready = ui as? AnalyticsUi.Ready
    val note = ready?.let { moduleNote(chosen.shownIn(it.filter.activity), it) }
    GlassSheetHost(
        sheet = when {
            compare != null -> {
                { CompareSheet(compare, onRoute, onSessions) }
            }
            noteOpen && note != null -> {
                { NoteSheet(note) { noteOpen = false } }
            }
            else -> null
        },
        title = if (compare != null) COMPARE_TITLE else note?.title.orEmpty(),
        onDismiss = { if (compare != null) onCloseCompare() else noteOpen = false },
    ) {
        PlusPage(TITLE, onBack, subtitle = "Dari sesi selesai di HP ini") {
            RangeTabs(filter.range, onRange)
            Spacer(Modifier.height(12.dp))
            ActivityFilter(filter.activity, onActivity)
            Spacer(Modifier.height(8.dp))
            Text("${filter.range.description} · ${filter.activity.label}", style = MaterialTheme.typography.bodySmall, color = LocalHiqeoColors.current.textSecondary)
            Spacer(Modifier.height(16.dp))
            when (ui) {
                AnalyticsUi.Loading, AnalyticsUi.Locked -> HiqeoSkeleton {
                    SkeletonBlock(Modifier.fillMaxWidth().height(124.dp), radius = 26.dp)
                    repeat(3) {
                        Spacer(Modifier.height(24.dp))
                        SkeletonBlock(Modifier.fillMaxWidth().height(150.dp))
                    }
                }
                AnalyticsUi.Failed -> PlusEmptyState("Analitik belum bisa dibuka", "Riwayat aktivitas belum dapat dibaca.", R.drawable.ic_lucide_circle_alert, "Coba lagi", onRetry)
                is AnalyticsUi.Ready -> ReadyContent(ui, chosen.shownIn(ui.filter.activity), note, onStartActivity, onCompare) {
                    chosen = it
                    noteOpen = true
                }
            }
        }
    }
}

/** `_AnalyticsNoteModule`: modul yang catatannya bisa dibuka. */
internal enum class AnalyticsModule { Load, Fatigue, Descent, Cadence, Slope, PaceZones, Vam }

/** Jogging tidak punya Beban turun dan VAM, dan hanya jogging yang punya Kadens dan Zona pace. */
internal fun AnalyticsModule.shownIn(activity: AnalyticsActivity): AnalyticsModule = when (this) {
    AnalyticsModule.Descent, AnalyticsModule.Vam -> if (activity == AnalyticsActivity.Jogging) AnalyticsModule.Cadence else this
    AnalyticsModule.Cadence, AnalyticsModule.PaceZones -> if (activity == AnalyticsActivity.Jogging) this else AnalyticsModule.Load
    else -> this
}

internal data class ModuleNote(val title: String, val body: String)

internal fun moduleNote(module: AnalyticsModule, state: AnalyticsUi.Ready): ModuleNote = when (module) {
    AnalyticsModule.Load -> ModuleNote("ACWR (7 hr vs 28 hr)", state.science.acwr.zone.explanation)
    AnalyticsModule.Fatigue -> ModuleNote("Indeks Penurunan Ritme (Fatigue Drift GAP)", state.science.fatigue?.guidance ?: FatigueDrift.EMPTY_GUIDANCE)
    AnalyticsModule.Descent -> ModuleNote("Beban Turun Jalur (Eksentrik)", state.science.eccentric.guidance)
    AnalyticsModule.Slope -> ModuleNote(
        "Pace per Kemiringan",
        "Dihitung dari segmen GPS yang punya data ketinggian. Jeda berhenti di atas 60 detik dikeluarkan agar pace tidak terlihat lambat.",
    )
    AnalyticsModule.Vam -> ModuleNote("Kecepatan Vertikal (VAM) & Zona Ketinggian", state.science.altitudeVam.note)
    AnalyticsModule.Cadence -> ModuleNote(
        "Langkah & Kadens Jogging (spm)",
        if (state.analytics.jogging.usedStepEstimate) {
            "Sebagian sesi tidak memiliki data pedometer sehingga langkah diperkirakan dari jarak, kemiringan, dan tinggi badan. Kadens (langkah/menit) membantu menjaga efisiensi ritme lari."
        } else {
            "Dihitung langsung dari sensor langkah perangkat dan waktu bergerak. Kadens stabil mengurangi hentakan berlebih pada lutut."
        },
    )
    AnalyticsModule.PaceZones -> ModuleNote(
        "Zona Pace Jogging",
        "Memecah durasi lari menjadi tiga rentang ritme (Santai >7:00/km, Sedang 5:30-7:00/km, Cepat <5:30/km) untuk menyeimbangkan porsi latihan aerobik dan tempo.",
    )
}

/** `_RangeTabs`: tiga tab sama lebar di atas garis tipis, dengan garis penanda 2 dp yang bergeser ke tab terpilih. */
@Composable
private fun RangeTabs(selected: AnalyticsRange, onSelect: (AnalyticsRange) -> Unit) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    val reduce = LocalVisualEffectPolicy.current.reduceMotion
    val position = animateFloatAsState(selected.ordinal.toFloat(), if (reduce) snap() else tween(180, easing = HiqeoMotion.standard), label = "rangeTab")
    Row(
        Modifier.fillMaxWidth().selectableGroup().drawBehind {
            val tab = size.width / AnalyticsRange.entries.size
            val hairline = 0.75.dp.toPx()
            val line = 2.dp.toPx()
            drawRect(c.hairline, Offset(0f, size.height - hairline), Size(size.width, hairline))
            drawRect(c.primary, Offset(tab * position.value, size.height - line), Size(tab, line))
        },
    ) {
        AnalyticsRange.entries.forEach { range ->
            val active = range == selected
            Box(
                Modifier.weight(1f).heightIn(min = 48.dp).selectable(active, role = Role.Tab) {
                    if (!active) haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                    onSelect(range)
                },
                contentAlignment = Alignment.Center,
            ) {
                Text(range.label, style = hiqeoText(14.0, if (active) FontWeight.ExtraBold else FontWeight.Medium, 1.3), color = if (active) c.textPrimary else c.textSecondary, maxLines = 1)
            }
        }
    }
}

/** `_ActivityFilterStrip`: jalur kaca tipis; tiap pilihan 48 dp walau kotaknya 42 dp. */
@Composable
private fun ActivityFilter(selected: AnalyticsActivity, onSelect: (AnalyticsActivity) -> Unit) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    val shape = RoundedCornerShape(10.dp)
    val thumb = RoundedCornerShape(7.5.dp)
    Row(
        Modifier
            .fillMaxWidth()
            .background((if (c.isDark) Color.White else c.textPrimary).copy(alpha = 0.05f), shape)
            .border(0.75.dp, c.hairline, shape)
            .selectableGroup(),
    ) {
        AnalyticsActivity.entries.forEach { activity ->
            val active = activity == selected
            Box(
                Modifier
                    .weight(1f)
                    .heightIn(min = 48.dp)
                    .clip(shape)
                    .selectable(active, role = Role.RadioButton) {
                        if (!active) haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                        onSelect(activity)
                    }
                    .padding(3.dp)
                    .then(if (active) Modifier.background(c.surface, thumb).border(0.75.dp, c.hairline, thumb) else Modifier)
                    .heightIn(min = 42.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(activity.label, style = hiqeoText(12.0, if (active) FontWeight.ExtraBold else FontWeight.Medium, 1.3), color = if (active) c.textPrimary else c.textSecondary, maxLines = 1)
            }
        }
    }
}

@Composable
private fun ReadyContent(
    state: AnalyticsUi.Ready,
    selected: AnalyticsModule,
    note: ModuleNote?,
    onStartActivity: () -> Unit,
    onCompare: () -> Unit,
    onModule: (AnalyticsModule) -> Unit,
) {
    val a = state.analytics
    val jogging = state.filter.activity == AnalyticsActivity.Jogging
    if (a.sampleCount == 0) {
        if (jogging) {
            PlusEmptyState("Belum ada sesi jogging", "Selesaikan minimal satu sesi jogging agar metrik langkah, kadens, dan zona pace terisi.", R.drawable.ic_lucide_footprints, "Mulai jogging", onStartActivity)
        } else {
            PlusEmptyState("Belum ada aktivitas tercatat", "Analitik terisi setelah ada sesi selesai yang tersimpan di HP ini.", R.drawable.ic_lucide_chart_column, "Mulai aktivitas", onStartActivity)
        }
        return
    }
    Hero(state, jogging)
    Spacer(Modifier.height(24.dp))
    LoadModule(state.science.acwr, selected == AnalyticsModule.Load) { onModule(AnalyticsModule.Load) }
    OpenCanvasDivider(verticalSpacing = 26.dp)
    TwoColumnRow(
        gap = 22.dp,
        right = {
            if (jogging) {
                CadenceModule(a.jogging, selected == AnalyticsModule.Cadence) { onModule(AnalyticsModule.Cadence) }
            } else {
                DescentModule(state.science.eccentric, selected == AnalyticsModule.Descent) { onModule(AnalyticsModule.Descent) }
            }
        },
    ) { FatigueModule(state.science.fatigue, selected == AnalyticsModule.Fatigue) { onModule(AnalyticsModule.Fatigue) } }
    OpenCanvasDivider(verticalSpacing = 26.dp)
    val slope = @Composable { SlopeModule(a.slopePaces, selected == AnalyticsModule.Slope) { onModule(AnalyticsModule.Slope) } }
    if (jogging) {
        TwoColumnRow(gap = 22.dp, right = slope) { PaceZoneModule(a.jogging, selected == AnalyticsModule.PaceZones) { onModule(AnalyticsModule.PaceZones) } }
    } else {
        TwoColumnRow(gap = 22.dp, right = { VamModule(state.science.altitudeVam, a.verticalSpeedMPerHour, selected == AnalyticsModule.Vam) { onModule(AnalyticsModule.Vam) } }, left = slope)
    }
    OpenCanvasDivider(verticalSpacing = 26.dp)
    if (note != null) NoteBlock(note)
    OpenCanvasDivider(verticalSpacing = 26.dp)
    Records(a.records)
    if (!jogging && state.canCompare) {
        OpenCanvasDivider(verticalSpacing = 24.dp)
        CompareRow(onCompare)
    }
    OpenCanvasDivider(verticalSpacing = 22.dp)
    val c = LocalHiqeoColors.current
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Icon(painterResource(R.drawable.ic_lucide_shield_check), contentDescription = null, Modifier.padding(top = 1.dp).size(15.dp), tint = c.textSecondary)
        Text("Perkiraan fisiologis berbasis sensor GPS ini disusun sebagai panduan latihan, bukan diagnosis medis.", style = hiqeoText(11.5, height = 1.4), color = c.textSecondary)
    }
}

@Composable
private fun Hero(state: AnalyticsUi.Ready, jogging: Boolean) {
    val a = state.analytics
    val sessions = when (state.filter.activity) {
        AnalyticsActivity.All -> "${a.sampleCount} sesi aktivitas"
        AnalyticsActivity.Hiking -> "${a.sampleCount} pendakian"
        AnalyticsActivity.Jogging -> "${a.sampleCount} sesi jogging"
    }
    GradientCard(MeshPalette.VeridianLagoon, Modifier.fillMaxWidth().semantics { liveRegion = LiveRegionMode.Polite }) {
        Text(sessions, style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Bold), color = MeshInk.primary)
        Spacer(Modifier.height(12.dp))
        // Rata bawah: angka panjang mengecil sendiri, tetapi labelnya tetap sebaris.
        Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            HeroMetric(formatDecimal(a.distanceM / 1000), "km", "Jarak")
            if (jogging) {
                HeroMetric(a.jogging.cadenceSpm?.roundToInt()?.toString() ?: "--", "spm", "Kadens")
            } else {
                HeroMetric(groupDigits(a.elevationGainM.roundToInt()), "m", "Elevasi naik")
            }
            HeroMetric("%02d:%02d".format(a.movingSeconds / 3600, a.movingSeconds % 3600 / 60), "jam", "Waktu gerak")
        }
    }
}

@Composable
private fun RowScope.HeroMetric(value: String, unit: String, label: String) {
    Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}) {
        Row(Modifier.scaleDownToWidth(), verticalAlignment = Alignment.Bottom) {
            DotMatrixText(value, dot = 2.15.dp, gap = 0.8.dp, letterSpacing = 1.8.dp, color = MeshInk.primary, contentDescription = "$label $value")
            Text(unit, Modifier.padding(start = 3.dp), style = hiqeoText(11.0, FontWeight.Bold, 1.2, 0.2), color = MeshInk.primary, maxLines = 1, softWrap = false)
        }
        Text(label, Modifier.padding(top = 4.dp).clearAndSetSemantics {}, style = hiqeoText(11.5, FontWeight.SemiBold, 1.3, 0.2), color = MeshInk.primary, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** Kerangka tiap modul: garis 2 dp di atas modul terpilih, judul, lalu isinya; seluruh permukaannya bisa diketuk. */
@Composable
private fun Module(title: String, selected: Boolean, onClick: () -> Unit, titleSize: Double = 13.0, content: @Composable ColumnScope.() -> Unit) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    Column(
        Modifier
            .fillMaxSize()
            .clip(RoundedCornerShape(2.dp)) // Lebih besar dari ini memotong ujung garis modul terpilih.
            .clickable(onClickLabel = "Buka catatan modul", role = Role.Button) {
                haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                onClick()
            }
            .padding(vertical = 2.dp),
    ) {
        if (selected) Box(Modifier.padding(bottom = 10.dp).fillMaxWidth().height(2.dp).background(c.primary, RoundedCornerShape(2.dp)))
        Text(title, style = hiqeoText(titleSize, FontWeight.ExtraBold, 1.3, 0.0), color = c.textPrimary, maxLines = 2, overflow = TextOverflow.Ellipsis)
        content()
    }
}

/** `_OpenMetricPair` ringkas. */
@Composable
private fun MetricPair(label: String, value: String, modifier: Modifier = Modifier, muted: Boolean = false, size: Double = 14.5) {
    val c = LocalHiqeoColors.current
    Column(modifier) {
        Text(label, style = hiqeoText(11.0, height = 1.35), color = c.textSecondary, maxLines = 2, overflow = TextOverflow.Ellipsis)
        Text(value, Modifier.padding(top = 2.dp), style = hiqeoText(size, FontWeight.ExtraBold, 1.3, 0.0).tabular(), color = if (muted) c.textSecondary else c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** Angka matriks titik dengan satuan di kanannya; dipakai VAM dan kadens. */
@Composable
private fun DotFigure(value: Int?, unit: String, dot: Dp) {
    val c = LocalHiqeoColors.current
    if (value == null) {
        Text("- $unit", Modifier.padding(top = 8.dp), style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.ExtraBold), color = c.textSecondary)
        return
    }
    Row(Modifier.padding(top = 8.dp), verticalAlignment = Alignment.Bottom) {
        DotMatrixText("$value", dot = dot, gap = 0.7.dp, letterSpacing = 1.6.dp, color = c.primary, contentDescription = "$value $unit")
        Text(unit, Modifier.padding(start = 4.dp).clearAndSetSemantics {}, style = hiqeoText(11.0, FontWeight.Bold, 1.2, 0.3), color = c.textSecondary)
    }
}

@Composable
private fun LoadModule(acwr: AcwrReport, selected: Boolean, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    val status = when (acwr.zone) {
        AcwrZone.InsufficientData -> c.textSecondary
        AcwrZone.Recovery -> c.analytics.zoneFlat
        AcwrZone.Optimal -> c.analytics.zoneDescent
        AcwrZone.Elevated -> c.analytics.zoneClimb
        AcwrZone.HighRisk -> c.analytics.highRisk
    }
    Module("Beban latihan 7 hr vs 28 hr (ACWR)", selected, onClick, titleSize = 15.0) {
        Row(Modifier.padding(top = 12.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            Column(Modifier.weight(5f)) {
                Text(acwr.ratio?.let { formatDecimal(it, 2) } ?: "-", style = hiqeoText(30.0, FontWeight.ExtraBold, 1.05, -0.5).tabular(), color = status, maxLines = 1)
                Text(acwr.zone.label, Modifier.padding(top = 4.dp), style = hiqeoText(12.0, FontWeight.Bold, 1.25, 0.3), color = c.textPrimary, maxLines = 2, overflow = TextOverflow.Ellipsis)
                Spacer(Modifier.height(10.dp))
                AcwrSpectrum(acwr.ratio)
            }
            StageBarChart(
                acwr.weeks.mapIndexed { i, w -> Bar(w.label, w.load, w.load.roundToInt().toString(), if (i == acwr.weeks.lastIndex) status else c.primary.copy(alpha = 0.45f)) },
                description = "Beban per minggu: " + acwr.weeks.joinToString { "${it.label} ${it.load.roundToInt()}" },
                modifier = Modifier.weight(6f),
                height = 104.dp,
                maxBarWidth = 20.dp,
            )
        }
    }
}

@Composable
private fun FatigueModule(fatigue: FatigueDrift?, selected: Boolean, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    Module("Penurunan ritme (Fatigue Drift)", selected, onClick) {
        val drift = fatigue?.driftPercent
        Text(
            drift?.let { "${if (it >= 0) "+" else "-"}${formatDecimal(abs(it))}%" } ?: "Belum cukup",
            Modifier.padding(top = 6.dp),
            style = hiqeoText(22.0, FontWeight.ExtraBold, 1.25, -0.3).tabular(),
            color = if (drift == null) c.textSecondary else if (drift >= 12) c.analytics.highRisk else c.analytics.zoneDescent,
        )
        if (fatigue == null) {
            Text("Butuh sesi ≥ 500 m dengan GPS lengkap.", Modifier.padding(top = 8.dp), style = hiqeoText(11.0, height = 1.4), color = c.textSecondary)
        } else {
            MetricPair("GAP paruh awal", formatPacePerKm(fatigue.firstHalfGap), Modifier.padding(top = 10.dp))
            MetricPair("GAP paruh akhir", formatPacePerKm(fatigue.secondHalfGap), Modifier.padding(top = 8.dp))
        }
    }
}

@Composable
private fun DescentModule(report: EccentricReport, selected: Boolean, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    Module("Beban turun (eksentrik)", selected, onClick) {
        Text(report.kneeLoadLabel, Modifier.padding(top = 4.dp), style = hiqeoText(11.0, FontWeight.SemiBold, 1.35, 0.2), color = c.textSecondary, maxLines = 2, overflow = TextOverflow.Ellipsis)
        MetricPair("Elevasi turun", "-${groupDigits(report.totalLossM.roundToInt())} m", Modifier.padding(top = 10.dp))
        MetricPair("Laju turun", report.avgDescentSpeedMPerHour?.let { "${groupDigits(it.roundToInt())} m/jam" } ?: "-", Modifier.padding(top = 8.dp))
        if (report.bars.isNotEmpty()) {
            val bars = report.bars.takeLast(4)
            StageBarChart(
                bars.map { Bar(it.label, it.lossM, "-${groupDigits(it.lossM.roundToInt())}", c.analytics.zoneDescent) },
                description = "Meter turun per sesi: " + bars.joinToString { "${it.label} ${it.lossM.roundToInt()} m" },
                modifier = Modifier.padding(top = 10.dp),
                height = 78.dp,
                maxBarWidth = 14.dp,
            )
        }
    }
}

@Composable
private fun CadenceModule(summary: JoggingSummary, selected: Boolean, onClick: () -> Unit) = Module("Langkah & Kadens", selected, onClick) {
    DotFigure(summary.cadenceSpm?.roundToInt(), "spm", 1.9.dp)
    MetricPair("Total langkah", groupDigits(summary.totalSteps), Modifier.padding(top = 10.dp), size = 16.0)
    MetricPair("Rata-rata / sesi", "${groupDigits(summary.averageStepsPerSession)} langkah", Modifier.padding(top = 8.dp), size = 12.5)
}

@Composable
private fun SlopeModule(slopes: List<SlopePace>, selected: Boolean, onClick: () -> Unit) = Module("Pace per kemiringan", selected, onClick) {
    Spacer(Modifier.height(12.dp))
    slopes.forEachIndexed { i, slope ->
        if (i > 0) OpenCanvasDivider(verticalSpacing = 16.dp)
        MetricPair(slope.kind.label, slope.secondsPerKm?.let(::formatPacePerKm) ?: "Belum cukup", muted = slope.secondsPerKm == null, size = 14.0)
    }
}

@Composable
private fun VamModule(report: AltitudeVamReport, fallback: Double?, selected: Boolean, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    val vam = (report.steepVamMPerHour ?: fallback)?.roundToInt()
    Module("VAM & Zona Ketinggian", selected, onClick) {
        DotFigure(vam, "m/jam", 1.85.dp)
        Spacer(Modifier.height(10.dp))
        if (report.totalSeconds == 0) {
            Text("Ketinggian GPS belum tersedia pada sesi terpilih.", style = hiqeoText(11.0, height = 1.4), color = c.textSecondary)
        } else {
            AltitudeDonut(
                listOf(
                    Slice("<2.000 m", report.below2000Seconds, c.analytics.zoneDescent),
                    Slice("2-2,5k m", report.mid2000To2500Seconds, c.analytics.zoneClimb),
                    Slice(">2.500 m", report.above2500Seconds, c.analytics.highRisk),
                ),
                value = vam?.let(::groupDigits) ?: formatDurationShort(report.totalSeconds.toLong()),
                label = if (vam == null) "GPS" else "VAM",
            )
        }
    }
}

@Composable
private fun PaceZoneModule(summary: JoggingSummary, selected: Boolean, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    val colors = listOf(c.analytics.zoneFlat, c.analytics.zoneDescent, c.analytics.zoneClimb)
    Module("Zona pace", selected, onClick) {
        summary.averagePaceSecPerKm?.let {
            Text("Rata-rata ${formatPacePerKm(it)}", Modifier.padding(top = 3.dp), style = hiqeoText(11.0, FontWeight.Bold, 1.35).tabular(), color = c.textSecondary, maxLines = 1)
        }
        Spacer(Modifier.height(2.dp))
        summary.paceZones.forEachIndexed { i, zone ->
            val share = if (summary.totalZoneSeconds > 0) zone.seconds.toFloat() / summary.totalZoneSeconds else 0f
            Column(Modifier.padding(top = 10.dp).semantics(mergeDescendants = true) {}) {
                Row {
                    Text("${zone.label} (${zone.rangeHint})", Modifier.weight(1f), style = hiqeoText(11.0, FontWeight.SemiBold, 1.35, 0.0).tabular(), color = c.textPrimary, maxLines = 2)
                    Text("${(share * 100).roundToInt()}%", Modifier.padding(start = 4.dp), style = hiqeoText(11.0, FontWeight.Medium, 1.35, 0.0).tabular(), color = c.textSecondary)
                }
                ShareBar(share, colors[i], Modifier.padding(top = 4.dp))
            }
        }
    }
}

/** `_InteractiveModuleNoteBlock`: catatan modul terpilih, berganti dengan pudar singkat. */
@Composable
private fun NoteBlock(note: ModuleNote) {
    val c = LocalHiqeoColors.current
    val reduce = LocalVisualEffectPolicy.current.reduceMotion
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Icon(painterResource(R.drawable.ic_lucide_book_open), contentDescription = null, Modifier.size(14.dp), tint = c.textSecondary)
        Text("CATATAN MODUL", Modifier.weight(1f).padding(start = 8.dp).semantics { heading() }, style = hiqeoText(11.0, FontWeight.ExtraBold, 1.3, 1.0), color = c.textSecondary)
        Text("Ketuk modul di atas", style = hiqeoText(11.0, height = 1.3), color = c.textSecondary)
    }
    Spacer(Modifier.height(8.dp))
    AnimatedContent(note, transitionSpec = { fadeIn(if (reduce) snap() else tween(160)) togetherWith fadeOut(if (reduce) snap() else tween(160)) }, label = "moduleNote") { shown ->
        Column(Modifier.fillMaxWidth()) {
            Text(shown.title, style = hiqeoText(15.0, FontWeight.ExtraBold, 1.3, 0.0), color = c.textPrimary)
            Text(shown.body, Modifier.padding(top = 4.dp), style = MaterialTheme.typography.bodySmall.copy(lineHeight = 1.45.em), color = c.textSecondary)
        }
    }
}

@Composable
private fun NoteSheet(note: ModuleNote, onClose: () -> Unit) = HiqeoSheet(note.title, "Catatan modul") {
    Text(note.body, style = MaterialTheme.typography.bodyMedium, color = LocalHiqeoColors.current.textSecondary)
    Spacer(Modifier.height(20.dp))
    HiqeoButton("Mengerti", onClose, Modifier.fillMaxWidth(), variant = HiqeoButtonVariant.Secondary)
}

@Composable
private fun Records(records: List<PersonalRecord>) {
    val c = LocalHiqeoColors.current
    Text("Rekor pribadi", Modifier.semantics { heading() }, style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.ExtraBold), color = c.textPrimary)
    Text("Tanpa rekor kecepatan; keselamatan di atas persaingan.", Modifier.padding(top = 2.dp), style = MaterialTheme.typography.bodySmall, color = c.textSecondary)
    Row(Modifier.fillMaxWidth().padding(top = 14.dp).height(IntrinsicSize.Min)) {
        records.forEachIndexed { i, record ->
            if (i > 0) VerticalDivider(Modifier.padding(horizontal = 8.6.dp), thickness = 0.75.dp, color = c.hairline)
            Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}) {
                MetricPair(record.label, "${record.value} ${record.unit}", size = 16.0)
                Text(formatPlusDate(record.occurredAt), Modifier.padding(top = 2.dp), style = hiqeoText(11.0, height = 1.35).tabular(), color = c.textSecondary)
            }
        }
    }
}

@Composable
private fun CompareRow(onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).clickable(role = Role.Button, onClick = onClick).heightIn(min = 52.dp).padding(vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(painterResource(R.drawable.ic_lucide_map), contentDescription = null, Modifier.size(18.dp), tint = c.primary)
        Column(Modifier.weight(1f).padding(start = 12.dp, end = 8.dp)) {
            Text(COMPARE_TITLE, style = hiqeoText(15.0, FontWeight.ExtraBold, 1.3, 0.0), color = c.textPrimary)
            Text("Waktu, pace, dan elevasi tiap pos di dua pendakian", Modifier.padding(top = 2.dp), style = hiqeoText(12.0, height = 1.35), color = c.textSecondary)
        }
        Icon(painterResource(R.drawable.ic_lucide_chevron_right), contentDescription = null, Modifier.size(18.dp), tint = c.textSecondary)
    }
}

/** Lembar "Bandingkan segmen jalur": pilih jalur, lalu dua sesinya lewat chip tanggal; selisih per pos dari garis tengah. */
@Composable
private fun CompareSheet(state: CompareUi, onRoute: (String) -> Unit, onSessions: (String, String?) -> Unit) {
    val c = LocalHiqeoColors.current
    HiqeoSheet(COMPARE_TITLE, state.route.routeTitle) {
        if (state.routes.size > 1) ChipRow("Jalur") { state.routes.forEach { r -> HiqeoChip(r.routeTitle, r.routeKey == state.route.routeKey, { onRoute(r.routeKey) }) } }
        ChipRow("Sesi utama") {
            state.route.sessions.forEach { s -> HiqeoChip(sessionDay(s), s.id == state.primary.id, { onSessions(s.id, if (s.id == state.baseline?.id) state.primary.id else state.baseline?.id) }) }
        }
        val baseline = state.baseline
        if (baseline == null) {
            Text("Baru ada satu pendakian di jalur ini. Selesaikan satu lagi untuk melihat selisih waktu per pos.", Modifier.padding(top = 12.dp), style = hiqeoText(13.5, height = 1.5), color = c.textSecondary)
        } else {
            ChipRow("Dibandingkan dengan") {
                state.route.sessions.filter { it.id != state.primary.id }.forEach { s -> HiqeoChip(sessionDay(s), s.id == baseline.id, { onSessions(state.primary.id, s.id) }) }
            }
            state.result.totalDeltaSeconds?.let { total ->
                Text(
                    if (total == 0) "Total waktu sama" else "${formatSpan(abs(total))} lebih ${if (total < 0) "cepat" else "lambat"}",
                    Modifier.padding(top = 18.dp).semantics { liveRegion = LiveRegionMode.Polite },
                    style = hiqeoText(22.0, FontWeight.ExtraBold, 1.25, -0.4).tabular(),
                    color = c.textPrimary,
                )
                Text("dibanding ${sessionDay(baseline)}, dijumlah dari semua segmen", style = hiqeoText(13.0, height = 1.4), color = c.textSecondary)
            }
        }
        Spacer(Modifier.height(18.dp))
        val scale = state.result.segments.maxOfOrNull { abs(it.deltaSeconds ?: 0) }?.takeIf { it > 0 } ?: 1
        state.result.segments.forEachIndexed { i, row ->
            if (i > 0) OpenCanvasDivider()
            SegmentRow(row, scale)
        }
        if (state.result.segments.any { it.latest.isEstimatedFromSummary || it.previous?.isEstimatedFromSummary == true }) {
            Text("Sebagian segmen diperkirakan dari ringkasan sesi karena titik GPS tidak lengkap.", Modifier.padding(top = 16.dp), style = hiqeoText(12.0, height = 1.45), color = c.textSecondary)
        }
    }
}

@Composable
private fun ChipRow(label: String, chips: @Composable () -> Unit) {
    Text(label, Modifier.padding(top = 10.dp), style = hiqeoText(12.5, FontWeight.SemiBold, 1.3, 0.1), color = LocalHiqeoColors.current.textSecondary)
    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) { chips() }
}

@Composable
private fun SegmentRow(row: SegmentDeltaRow, scale: Int) {
    val c = LocalHiqeoColors.current
    val delta = row.deltaSeconds
    Column(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}) {
        Row(Modifier.fillMaxWidth()) {
            Text(row.label, Modifier.weight(1f).alignByBaseline(), style = MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.Bold), color = c.textPrimary)
            Spacer(Modifier.width(10.dp))
            Text(
                when {
                    delta == null -> formatSpan(row.latest.durationSeconds)
                    delta == 0 -> "Sama"
                    else -> "${formatSpan(abs(delta))} lebih ${if (delta < 0) "cepat" else "lambat"}"
                },
                Modifier.alignByBaseline(),
                style = hiqeoText(13.5, FontWeight.ExtraBold, 1.3, 0.0).tabular(),
                color = c.textPrimary,
            )
        }
        if (delta != null) {
            DeltaBar(delta.toFloat() / scale, if (delta < 0) c.chart[1] else c.chart[2], Modifier.padding(vertical = 8.dp))
            Text("${formatSpan(row.latest.durationSeconds)} · sebelumnya ${formatSpan(row.previous!!.durationSeconds)}", style = hiqeoText(12.5, height = 1.35, spacing = 0.1).tabular(), color = c.textSecondary)
        }
        val detail = buildList {
            row.latest.paceSecondsPerKm?.let { add("Pace ${formatPacePerKm(it)}") }
            row.latest.vamMPerHour?.let { add("VAM ${groupDigits(it.roundToInt())} m/jam") }
            add("Naik ${groupDigits(row.latest.elevationGainM.roundToInt())} m")
        }
        Text(detail.joinToString(" · "), Modifier.padding(top = 2.dp), style = hiqeoText(12.5, height = 1.35, spacing = 0.1).tabular(), color = c.textSecondary)
    }
}

private fun sessionDay(session: TrackingSession): String = formatPlusDate(session.startedAtUtc)

/** "1j 05m" di atas satu jam, "12m 30d" di bawahnya. */
internal fun formatSpan(seconds: Int): String =
    if (seconds >= 3600) "${seconds / 3600}j ${(seconds % 3600 / 60).toString().padStart(2, '0')}m" else "${seconds / 60}m ${(seconds % 60).toString().padStart(2, '0')}d"

/** "13:20"; tanpa batas 3:00–60:00 milik layar live karena pace mendaki di tanjakan curam wajar melewati satu jam. */
internal fun formatPaceClock(secondsPerKm: Double): String = secondsPerKm.roundToInt().let { "${it / 60}:${(it % 60).toString().padStart(2, '0')}" }

private fun formatPacePerKm(secondsPerKm: Double) = "${formatPaceClock(secondsPerKm)} /km"
