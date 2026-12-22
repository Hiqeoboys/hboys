package id.nama.hiqeo.feature.analytics.ui

import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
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
import id.nama.hiqeo.feature.analytics.domain.HikeAnalytics
import id.nama.hiqeo.feature.analytics.domain.JoggingSummary
import id.nama.hiqeo.feature.analytics.domain.PersonalRecord
import id.nama.hiqeo.feature.analytics.domain.SlopeKind
import id.nama.hiqeo.feature.analytics.domain.SlopePace
import id.nama.hiqeo.feature.history.domain.SegmentDeltaRow
import id.nama.hiqeo.feature.plus.ui.PlusEmptyState
import id.nama.hiqeo.feature.plus.ui.PlusLockedPage
import id.nama.hiqeo.feature.plus.ui.PlusPage
import id.nama.hiqeo.feature.plus.ui.formatPlusDate
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.ui.components.DotMatrixText
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoChip
import id.nama.hiqeo.ui.components.HiqeoSheet
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.MenuRow
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.SegmentedSelector
import id.nama.hiqeo.ui.components.scaleDownToWidth
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.chart
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Analitik lanjutan (port `advanced_analytics_page.dart`). Tiap modul selebar layar dengan urutan yang sama: judul, angka
 * utama, grafik, lalu satu kalimat arti. Flutter menaruh penjelasan di lembar terpisah dan memotong grafik jadi dua kolom.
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
    PlusPage(TITLE, onBack, subtitle = "Dari sesi selesai di HP ini") {
        SegmentedSelector(AnalyticsRange.entries, filter.range, viewModel::setRange, { it.label })
        Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(top = 6.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            AnalyticsActivity.entries.forEach { HiqeoChip(it.label, filter.activity == it, { viewModel.setActivity(it) }) }
        }
        Spacer(Modifier.height(10.dp))
        when (val state = ui) {
            AnalyticsUi.Loading, AnalyticsUi.Locked -> HiqeoSkeleton(rows = 5, rowHeight = 120.dp)
            AnalyticsUi.Failed -> PlusEmptyState("Analitik belum bisa dibuka", "Riwayat aktivitas belum dapat dibaca.", R.drawable.ic_lucide_circle_alert, "Coba lagi", viewModel::retry)
            is AnalyticsUi.Ready -> ReadyContent(state, onStartActivity, viewModel::openCompare)
        }
    }
    compare?.let { CompareSheet(it, viewModel::chooseRoute, viewModel::chooseSessions, viewModel::closeCompare) }
}

private const val TITLE = "Analitik lanjutan"

@Composable
private fun ReadyContent(state: AnalyticsUi.Ready, onStartActivity: () -> Unit, onCompare: () -> Unit) {
    val c = LocalHiqeoColors.current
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
    Spacer(Modifier.height(28.dp))
    LoadModule(state.science.acwr)
    ModuleDivider()
    FatigueModule(state.science.fatigue)
    ModuleDivider()
    if (jogging) {
        CadenceModule(a.jogging)
        ModuleDivider()
        PaceZoneModule(a.jogging)
    } else {
        DescentModule(state.science.eccentric)
        ModuleDivider()
        VamModule(state.science.altitudeVam, a.verticalSpeedMPerHour)
    }
    ModuleDivider()
    SlopeModule(a.slopePaces)
    ModuleDivider()
    RecordsModule(a.records)
    if (!jogging && state.canCompare) {
        ModuleDivider()
        MenuRow(R.drawable.ic_lucide_arrow_left_right, "Bandingkan segmen jalur", onCompare, subtitle = "Waktu per pos antara dua pendakian")
    }
    ModuleDivider()
    Text(
        "Perkiraan fisiologis berbasis sensor GPS ini disusun sebagai panduan latihan, bukan diagnosis medis.",
        style = hiqeoText(12.0, height = 1.45, spacing = 0.2),
        color = c.textSecondary,
    )
}

@Composable
private fun ModuleDivider() = OpenCanvasDivider(verticalSpacing = 44.dp)

@Composable
private fun Hero(state: AnalyticsUi.Ready, jogging: Boolean) {
    val a = state.analytics
    val sessions = when (state.filter.activity) {
        AnalyticsActivity.All -> "${a.sampleCount} sesi aktivitas"
        AnalyticsActivity.Hiking -> "${a.sampleCount} pendakian"
        AnalyticsActivity.Jogging -> "${a.sampleCount} sesi jogging"
    }
    GradientCard(MeshPalette.VeridianLagoon, Modifier.fillMaxWidth().semantics { liveRegion = LiveRegionMode.Polite }) {
        Text(sessions, style = hiqeoText(17.0, FontWeight.ExtraBold, 1.3, -0.1), color = MeshInk.primary)
        Text(state.filter.range.description, style = hiqeoText(12.5, FontWeight.Medium, 1.35, 0.1), color = MeshInk.secondary)
        Spacer(Modifier.height(20.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            HeroMetric(formatDecimal(a.distanceM / 1000), "km")
            if (jogging) {
                HeroMetric(a.jogging.cadenceSpm?.roundToInt()?.toString() ?: "--", "spm")
            } else {
                HeroMetric(groupDigits(a.elevationGainM.roundToInt()), "m naik")
            }
            HeroMetric("${a.movingSeconds / 3600}:${(a.movingSeconds % 3600 / 60).toString().padStart(2, '0')}", "jam gerak")
        }
    }
}

@Composable
private fun RowScope.HeroMetric(value: String, unit: String) {
    Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}) {
        DotMatrixText(value, Modifier.scaleDownToWidth(), dot = 2.6.dp, gap = 0.9.dp, letterSpacing = 2.2.dp, color = MeshInk.primary, contentDescription = value)
        Text(unit, Modifier.padding(top = 10.dp), style = hiqeoText(12.0, FontWeight.SemiBold, 1.3, 0.1), color = MeshInk.secondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** [question] = apa yang dijawab modul ini, dalam bahasa sehari-hari; [note] = arti angkanya. */
@Composable
private fun Module(title: String, question: String, note: String, content: @Composable ColumnScope.() -> Unit) {
    val c = LocalHiqeoColors.current
    Column(Modifier.fillMaxWidth()) {
        Text(title, Modifier.semantics { heading() }, style = hiqeoText(18.0, FontWeight.ExtraBold, 1.25, -0.25), color = c.textPrimary)
        Text(question, Modifier.padding(top = 2.dp), style = hiqeoText(13.0, height = 1.4, spacing = 0.1), color = c.textSecondary)
        Spacer(Modifier.height(18.dp))
        content()
        Text(note, Modifier.padding(top = 16.dp), style = hiqeoText(13.0, height = 1.5, spacing = 0.15), color = c.textSecondary)
    }
}

/** Angka utama modul: matriks titik dengan satuan, dan status di bawahnya. */
@Composable
private fun Figure(value: String, unit: String, status: String?, description: String = "$value $unit") {
    val c = LocalHiqeoColors.current
    Column(Modifier.semantics(mergeDescendants = true) {}) {
        Row(verticalAlignment = Alignment.Bottom) {
            DotMatrixText(value, dot = 4.dp, gap = 1.3.dp, letterSpacing = 3.6.dp, color = c.textPrimary, contentDescription = description)
            if (unit.isNotEmpty()) Text(unit, Modifier.padding(start = 8.dp), style = hiqeoText(14.0, FontWeight.SemiBold, 1.0, 0.1), color = c.textSecondary)
        }
        if (status != null) Text(status, Modifier.padding(top = 10.dp), style = hiqeoText(15.0, FontWeight.Bold, 1.3, 0.0), color = c.textPrimary)
    }
}

@Composable
private fun LoadModule(acwr: AcwrReport) {
    val c = LocalHiqeoColors.current
    val current = when (acwr.zone) {
        AcwrZone.InsufficientData -> c.textSecondary
        AcwrZone.Recovery -> c.chart[0]
        AcwrZone.Optimal -> c.chart[1]
        AcwrZone.Elevated -> c.chart[2]
        AcwrZone.HighRisk -> c.chart[3]
    }
    Module("Beban latihan (ACWR)", "Apakah minggu ini terlalu berat dibanding sebulan terakhir?", acwr.zone.explanation) {
        Figure(acwr.ratio?.let { formatDecimal(it, 2) } ?: "--", "", acwr.zone.label, description = acwr.ratio?.let { "Rasio ${formatDecimal(it, 2)}" } ?: "Rasio belum tersedia")
        Spacer(Modifier.height(14.dp))
        AcwrSpectrum(acwr.ratio)
        Spacer(Modifier.height(22.dp))
        BarChart(
            acwr.weeks.mapIndexed { i, w -> Bar(WEEK_LABELS[i], w.load, w.load.roundToInt().toString(), if (i == 3) current else c.textSecondary.copy(alpha = 0.38f)) },
            description = "Beban per minggu: " + acwr.weeks.withIndex().joinToString { (i, w) -> "${WEEK_LABELS[i]} ${w.load.roundToInt()}" },
        )
    }
}

private val WEEK_LABELS = listOf("4 mgg lalu", "3 mgg lalu", "2 mgg lalu", "7 hari ini")

@Composable
private fun FatigueModule(fatigue: FatigueDrift?) {
    val c = LocalHiqeoColors.current
    Module("Daya tahan (drift GAP)", "Seberapa jauh kamu melambat di paruh kedua?", fatigue?.guidance ?: FatigueDrift.EMPTY_GUIDANCE) {
        if (fatigue == null) {
            Figure("--", "%", null, description = "Belum ada data")
            return@Module
        }
        val drift = fatigue.driftPercent
        Figure(
            formatDecimal(abs(drift)), "%",
            if (abs(drift) < 0.05) "Paruh awal dan akhir sama" else if (drift > 0) "Lebih lambat di paruh kedua" else "Lebih cepat di paruh kedua",
        )
        Spacer(Modifier.height(18.dp))
        val slowest = max(fatigue.firstHalfGap, fatigue.secondHalfGap)
        ComparisonBar("Paruh awal", formatPacePerKm(fatigue.firstHalfGap), (fatigue.firstHalfGap / slowest).toFloat(), c.textSecondary.copy(alpha = 0.45f))
        Spacer(Modifier.height(14.dp))
        ComparisonBar("Paruh akhir", formatPacePerKm(fatigue.secondHalfGap), (fatigue.secondHalfGap / slowest).toFloat(), if (drift > 4) c.chart[2] else c.chart[1])
    }
}

@Composable
private fun DescentModule(report: EccentricReport) {
    val c = LocalHiqeoColors.current
    Module("Beban turun", "Berapa banyak turunan yang ditahan lututmu?", report.guidance) {
        Figure(groupDigits(report.totalLossM.roundToInt()), "m turun", "Beban lutut: ${report.kneeLoadLabel.replaceFirstChar(Char::lowercase)}")
        report.avgDescentSpeedMPerHour?.let {
            Text("Kecepatan turun rata-rata ${groupDigits(it.roundToInt())} m/jam", Modifier.padding(top = 2.dp), style = hiqeoText(13.0, FontWeight.Medium, 1.35, 0.1).tabular(), color = c.textSecondary)
        }
        if (report.bars.any { it.lossM > 0 }) {
            Spacer(Modifier.height(20.dp))
            BarChart(
                report.bars.map { Bar(it.label, it.lossM, groupDigits(it.lossM.roundToInt()), c.chart[0]) },
                description = "Meter turun per sesi: " + report.bars.joinToString { "${it.label} ${it.lossM.roundToInt()} m" },
            )
        }
    }
}

@Composable
private fun VamModule(report: AltitudeVamReport, fallback: Double?) {
    val c = LocalHiqeoColors.current
    val vam = report.steepVamMPerHour ?: fallback
    Module("VAM & zona ketinggian", "Secepat apa kamu menanjak, dan di ketinggian mana?", report.note) {
        DonutWithLegend(
            listOf(
                Slice("< 2.000 mdpl", formatDurationShort(report.below2000Seconds.toLong()), report.below2000Seconds, c.chart[0]),
                Slice("2.000–2.500 mdpl", formatDurationShort(report.mid2000To2500Seconds.toLong()), report.mid2000To2500Seconds, c.chart[1]),
                Slice("> 2.500 mdpl", formatDurationShort(report.above2500Seconds.toLong()), report.above2500Seconds, c.chart[2]),
            ),
        ) {
            Text(vam?.let { groupDigits(it.roundToInt()) } ?: "—", Modifier.semantics { contentDescription = vam?.let { "VAM ${it.roundToInt()} meter per jam" } ?: "VAM belum tersedia" }, style = hiqeoText(24.0, FontWeight.ExtraBold, 1.1, -0.5).tabular(), color = c.textPrimary)
            Text("m/jam", style = hiqeoText(12.0, FontWeight.Medium, 1.3, 0.1), color = c.textSecondary)
        }
    }
}

@Composable
private fun CadenceModule(summary: JoggingSummary) {
    val c = LocalHiqeoColors.current
    val note = if (summary.usedStepEstimate) {
        "Sebagian sesi tidak memiliki data pedometer sehingga langkah diperkirakan dari jarak, kemiringan, dan tinggi badan. Kadens (langkah/menit) membantu menjaga efisiensi ritme lari."
    } else {
        "Dihitung langsung dari sensor langkah perangkat dan waktu bergerak. Kadens stabil mengurangi hentakan berlebih pada lutut."
    }
    Module("Langkah & kadens", "Seberapa rapat langkahmu saat berlari?", note) {
        Figure(summary.cadenceSpm?.roundToInt()?.toString() ?: "--", "spm", null, description = summary.cadenceSpm?.let { "${it.roundToInt()} langkah per menit" } ?: "Belum ada data")
        Text(
            "Rata-rata ${groupDigits(summary.averageStepsPerSession)} langkah per sesi",
            Modifier.padding(top = 10.dp),
            style = hiqeoText(15.0, FontWeight.Bold, 1.3, 0.0).tabular(),
            color = c.textPrimary,
        )
    }
}

@Composable
private fun PaceZoneModule(summary: JoggingSummary) {
    val c = LocalHiqeoColors.current
    Module(
        "Zona pace", "Berapa lama kamu berlari santai, sedang, dan cepat?",
        "Porsi terbesar di zona Santai membangun dasar aerobik; zona Cepat cukup sebagian kecil dari total waktu.",
    ) {
        DonutWithLegend(summary.paceZones.mapIndexed { i, zone -> Slice(zone.label, zone.rangeHint, zone.seconds, c.chart[i]) }) {
            Text(summary.averagePaceSecPerKm?.let(::formatPaceClock) ?: "—", style = hiqeoText(24.0, FontWeight.ExtraBold, 1.1, -0.5).tabular(), color = c.textPrimary)
            Text("rata-rata /km", style = hiqeoText(12.0, FontWeight.Medium, 1.3, 0.1), color = c.textSecondary)
        }
    }
}

@Composable
private fun SlopeModule(slopes: List<SlopePace>) {
    val c = LocalHiqeoColors.current
    Module(
        "Pace per kemiringan", "Bagaimana pace-mu berubah mengikuti medan?",
        "Dihitung dari segmen GPS yang punya data ketinggian. Jeda berhenti di atas 60 detik dikeluarkan agar pace tidak terlihat lambat.",
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            for (slope in slopes) {
                val (rise, color) = when (slope.kind) {
                    SlopeKind.Uphill -> 1 to c.chart[2]
                    SlopeKind.Flat -> 0 to c.chart[0]
                    SlopeKind.Downhill -> -1 to c.chart[1]
                }
                Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}) {
                    SlopeGlyph(rise, if (slope.secondsPerKm == null) c.textSecondary.copy(alpha = 0.5f) else color)
                    Text(slope.kind.label, Modifier.padding(top = 10.dp), style = hiqeoText(13.0, FontWeight.SemiBold, 1.3, 0.1), color = c.textPrimary)
                    Text(slope.secondsPerKm?.let(::formatPaceClock) ?: "—", style = hiqeoText(21.0, FontWeight.ExtraBold, 1.25, -0.4).tabular(), color = c.textPrimary, maxLines = 1)
                    Text(if (slope.secondsPerKm == null) "Belum cukup" else "/km", style = hiqeoText(12.0, height = 1.3, spacing = 0.1), color = c.textSecondary)
                }
            }
        }
    }
}

@Composable
private fun RecordsModule(records: List<PersonalRecord>) {
    val c = LocalHiqeoColors.current
    Column {
        Text("Rekor pribadi", Modifier.semantics { heading() }, style = hiqeoText(18.0, FontWeight.ExtraBold, 1.25, -0.25), color = c.textPrimary)
        Text("Tanpa rekor kecepatan; keselamatan di atas persaingan.", Modifier.padding(top = 2.dp), style = hiqeoText(13.0, height = 1.4, spacing = 0.1), color = c.textSecondary)
        Spacer(Modifier.height(18.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            for (record in records) {
                Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}) {
                    Text(record.label, style = hiqeoText(12.5, FontWeight.Medium, 1.3, 0.1), color = c.textSecondary)
                    Row(Modifier.padding(top = 4.dp)) {
                        Text(record.value, Modifier.alignByBaseline(), style = hiqeoText(21.0, FontWeight.ExtraBold, 1.25, -0.4).tabular(), color = c.textPrimary, maxLines = 1)
                        Text(" ${record.unit}", Modifier.alignByBaseline(), style = hiqeoText(13.0, FontWeight.SemiBold, 1.3, 0.0), color = c.textSecondary)
                    }
                    Text(formatPlusDate(record.occurredAt), style = hiqeoText(12.0, height = 1.3, spacing = 0.1).tabular(), color = c.textSecondary)
                }
            }
        }
    }
}

/** Lembar "Bandingkan segmen jalur": pilih jalur, lalu dua sesinya lewat chip tanggal; selisih per pos dari garis tengah. */
@Composable
private fun CompareSheet(state: CompareUi, onRoute: (String) -> Unit, onSessions: (String, String?) -> Unit, onDismiss: () -> Unit) {
    val c = LocalHiqeoColors.current
    HiqeoSheet("Bandingkan segmen jalur", onDismiss, subtitle = state.route.routeTitle) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).navigationBarsPadding().padding(start = 20.dp, end = 20.dp, bottom = 24.dp)) {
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
