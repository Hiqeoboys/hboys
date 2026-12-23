package id.nama.hiqeo.feature.preparation.ui

import android.content.Intent
import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TimePicker
import androidx.compose.material3.TimePickerDialog
import androidx.compose.material3.TimePickerDialogDefaults
import androidx.compose.material3.TimePickerDisplayMode
import androidx.compose.material3.rememberTimePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.ui.components.insetBorder
import id.nama.hiqeo.R
import id.nama.hiqeo.core.format.formatClock
import id.nama.hiqeo.core.format.formatDecimal
import id.nama.hiqeo.core.format.formatDurationShort
import id.nama.hiqeo.core.format.formatKm
import id.nama.hiqeo.core.format.groupDigits
import id.nama.hiqeo.feature.plus.ui.PlusNotice
import id.nama.hiqeo.feature.plus.ui.PlusPage
import id.nama.hiqeo.feature.preparation.domain.CarrierLoad
import id.nama.hiqeo.feature.preparation.domain.HikingPace
import id.nama.hiqeo.feature.preparation.domain.HikingPlanEstimate
import id.nama.hiqeo.feature.preparation.domain.PostEta
import id.nama.hiqeo.feature.preparation.domain.daylightSegments
import id.nama.hiqeo.ui.components.DotMatrixText
import id.nama.hiqeo.ui.components.GooeySelector
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.HiqeoTextButton
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.MetricCell
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.components.TwoColumnRow
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.HiqeoRadius
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
import java.time.Duration
import java.time.LocalDate
import java.time.LocalDateTime
import kotlin.math.roundToInt

/** Port `RouteEstimatePage`: kecepatan, beban, dan jam mulai mengubah durasi, logistik, dan waktu tiap pos. */
@Composable
fun EstimasiScreen(onBack: () -> Unit, viewModel: EstimateViewModel = hiltViewModel()) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    when (val s = state) {
        is EstimateState.Loaded -> EstimasiContent(s.route, onBack)
        EstimateState.Loading -> PlusPage(ESTIMATE_TITLE, onBack) { HiqeoSkeleton(rows = 5, rowHeight = 88.dp) }
        // Katalog ikut di dalam aplikasi, jadi "coba lagi" tidak akan mengubah hasilnya.
        EstimateState.NotFound -> PlusPage(ESTIMATE_TITLE, onBack) {
            HiqeoStateView(
                R.drawable.ic_lucide_map_pin_off,
                "Jalur tidak ditemukan",
                "Gunung atau jalur ini tidak ada di katalog. Pilih jalur lain dari tab Peta atau Siap Naik.",
                actionLabel = "Kembali",
                onAction = onBack,
            )
        }
    }
}

private const val ESTIMATE_TITLE = "Estimasi & itinerary"

@Composable
internal fun EstimasiContent(route: EstimateRoute, onBack: () -> Unit, today: LocalDate = remember { LocalDate.now() }) {
    var pace by rememberSaveable { mutableStateOf(HikingPace.Normal) }
    var load by rememberSaveable { mutableStateOf(CarrierLoad.Sedang) }
    var startMinutes by rememberSaveable { mutableStateOf(6 * 60) }
    var picking by rememberSaveable { mutableStateOf(false) }
    val context = LocalContext.current
    fun at(start: LocalDateTime) = HikingPlanEstimate.calculate(route.name, route.metrics, start, pace, load)
    val plan = remember(route, pace, load, startMinutes, today) { at(today.atStartOfDay().plusMinutes(startMinutes.toLong())) }
    val earlier = remember(plan) { HikingPlanEstimate.recommendedEarlierStart(plan, ::at) }

    PlusPage(
        title = ESTIMATE_TITLE,
        onBack = onBack,
        subtitle = route.name,
        bottomBar = {
            HiqeoButton(
                "Bagikan itinerary",
                {
                    val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_SUBJECT, "Estimasi ${route.name}").putExtra(Intent.EXTRA_TEXT, plan.summaryText)
                    context.startActivity(Intent.createChooser(send, "Bagikan itinerary"))
                },
                leading = { Icon(painterResource(R.drawable.ic_lucide_share_2), null, Modifier.size(18.dp)) },
            )
        },
    ) {
        PlanControls(plan, { pace = it }, { load = it }, { picking = true })
        Spacer(Modifier.height(20.dp))
        EstimateHero(plan)
        if (plan.fitsBeforeSunset == false && plan.sunsetLocal != null) {
            Spacer(Modifier.height(16.dp))
            DarknessStrip(plan.returnBasecampLocal, plan.sunsetLocal, earlier) { startMinutes = it.hour * 60 + it.minute }
        }
        OpenCanvasDivider(verticalSpacing = 26.dp)
        TimeAndLogistics(plan)
        OpenCanvasDivider(verticalSpacing = 26.dp)
        SectionTitle("Estimasi waktu per pos")
        Spacer(Modifier.height(14.dp))
        plan.postEtas.forEachIndexed { i, post -> PostEtaRow(post, last = i == plan.postEtas.lastIndex) }
        OpenCanvasDivider(verticalSpacing = 26.dp)
        SuggestedGear(plan)
        OpenCanvasDivider(verticalSpacing = 24.dp)
        PlusNotice("Perkiraan dihitung langsung di HP berdasarkan jarak dan tanjakan jalur. Cuaca serta kondisi fisik dapat memengaruhi waktu tempuh.", R.drawable.ic_lucide_clock)
    }
    if (picking) {
        StartTimeDialog(startMinutes, { picking = false }) {
            startMinutes = it
            picking = false
        }
    }
}

/** `showTimePicker` Flutter adalah dialog jam Material 3 bawaan, jadi di sini juga. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun StartTimeDialog(minutes: Int, onDismiss: () -> Unit, onPick: (Int) -> Unit) {
    val picker = rememberTimePickerState(minutes / 60, minutes % 60)
    TimePickerDialog(
        onDismissRequest = onDismiss,
        confirmButton = { HiqeoTextButton("Oke", { onPick(picker.hour * 60 + picker.minute) }) },
        title = { TimePickerDialogDefaults.Title(TimePickerDisplayMode.Picker) },
        dismissButton = { HiqeoTextButton("Batal", onDismiss) },
    ) { TimePicker(picker) }
}

@Composable
private fun SectionTitle(text: String, modifier: Modifier = Modifier) =
    Text(text, modifier.semantics { heading() }, style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.ExtraBold), color = LocalHiqeoColors.current.textPrimary)

@Composable
private fun ColumnScope.PlanControls(plan: HikingPlanEstimate, onPace: (HikingPace) -> Unit, onLoad: (CarrierLoad) -> Unit, onPickTime: () -> Unit) {
    val c = LocalHiqeoColors.current
    val type = MaterialTheme.typography
    val haptic = LocalHapticFeedback.current
    Text(
        "${formatKm(plan.distanceM)} naik · +${groupDigits(plan.elevationGainM.roundToInt())} m · Puncak ${groupDigits(plan.summitElevationM.roundToInt())} mdpl",
        style = type.bodySmall.copy(fontWeight = FontWeight.SemiBold).tabular(),
        color = c.textSecondary,
    )
    Spacer(Modifier.height(12.dp))
    Text("Kecepatan tim", style = type.labelMedium, color = c.textPrimary)
    Spacer(Modifier.height(6.dp))
    PillSelector(HikingPace.entries, plan.pace, onPace) { it.label }
    Spacer(Modifier.height(12.dp))
    Text("Beban carrier", style = type.labelMedium, color = c.textPrimary)
    Spacer(Modifier.height(6.dp))
    PillSelector(CarrierLoad.entries, plan.load, onLoad) { it.label }
    Spacer(Modifier.height(12.dp))
    Row(verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text("Rencana jam mulai", style = type.labelMedium, color = c.textPrimary)
            Spacer(Modifier.height(2.dp))
            Text("Ketuk tombol jam untuk menyesuaikan waktu", style = type.bodySmall.copy(fontSize = 11.5.sp), color = c.textSecondary)
        }
        Spacer(Modifier.width(12.dp))
        TouchPill(
            c.primary.copy(alpha = 0.12f),
            c.primary.copy(alpha = 0.65f),
            PaddingValues(horizontal = 14.dp, vertical = 8.dp),
            {
                haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                onPickTime()
            },
        ) {
            Icon(painterResource(R.drawable.ic_lucide_clock), null, Modifier.size(15.dp), tint = c.primary)
            Spacer(Modifier.width(6.dp))
            Text(formatClock(plan.startLocal), style = type.titleSmall.copy(fontWeight = FontWeight.ExtraBold).tabular(), color = c.primary)
        }
    }
}

@Composable
private fun <T> PillSelector(options: List<T>, selected: T, onSelect: (T) -> Unit, label: (T) -> String) {
    TelemetrySurface(Modifier.fillMaxWidth(), radius = HiqeoRadius.pill, padding = PaddingValues(4.dp)) {
        GooeySelector(
            options, selected, onSelect, label,
            itemHeight = 44.dp, gap = 4.dp,
            textStyle = MaterialTheme.typography.labelMedium.copy(fontWeight = FontWeight.Bold),
            itemPadding = PaddingValues(0.dp),
        )
    }
}

/** Pil berbingkai dengan area sentuh minimal 44 dp. */
@Composable
private fun TouchPill(fill: Color, border: Color, padding: PaddingValues, onClick: () -> Unit, content: @Composable () -> Unit) {
    Box(Modifier.clip(CircleShape).clickable(role = Role.Button, onClick = onClick).heightIn(min = 44.dp), contentAlignment = Alignment.Center) {
        Row(Modifier.background(fill, CircleShape).insetBorder(1.dp, border, CircleShape).padding(padding), verticalAlignment = Alignment.CenterVertically) { content() }
    }
}

@Composable
private fun EstimateHero(plan: HikingPlanEstimate) {
    val type = MaterialTheme.typography
    val small = type.bodySmall.copy(fontWeight = FontWeight.SemiBold).tabular()
    GradientCard(MeshPalette.TwilightCitrus, Modifier.fillMaxWidth()) {
        Text("Total pulang-pergi", style = type.labelMedium.copy(fontWeight = FontWeight.SemiBold), color = MeshInk.secondary)
        Spacer(Modifier.height(10.dp))
        Crossfade(plan.totalRoundTrip.toMinutes(), animationSpec = if (LocalVisualEffectPolicy.current.reduceMotion) snap() else tween(220), label = "total") { minutes ->
            Row(verticalAlignment = Alignment.Bottom) {
                DotMatrixText(
                    "${minutes / 60}:${(minutes % 60).toString().padStart(2, '0')}",
                    dot = 3.3.dp, gap = 1.1.dp, letterSpacing = 2.8.dp, color = MeshInk.primary,
                    contentDescription = formatDurationShort(minutes * 60),
                )
                Spacer(Modifier.width(6.dp))
                Text("jam", Modifier.padding(bottom = 2.dp), style = type.titleMedium.copy(fontWeight = FontWeight.Bold), color = MeshInk.secondary)
            }
        }
        Spacer(Modifier.height(14.dp))
        Row(verticalAlignment = Alignment.Bottom) {
            Column(Modifier.weight(1f)) {
                Text("Tiba puncak ${formatClock(plan.summitArrivalLocal)}", style = type.bodyMedium.copy(fontWeight = FontWeight.Bold).tabular(), color = MeshInk.primary)
                Spacer(Modifier.height(2.dp))
                Text("Kembali ${formatClock(plan.returnBasecampLocal)}", style = small, color = MeshInk.secondary)
            }
            if (plan.sunsetLocal != null) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(painterResource(R.drawable.ic_lucide_sunset), null, Modifier.size(15.dp), tint = MeshInk.secondary)
                    Spacer(Modifier.width(5.dp))
                    Text("Terbenam ${formatClock(plan.sunsetLocal)}", style = small, color = MeshInk.secondary)
                }
            }
        }
        DaylightBar(plan)
    }
}

private val DAY_INK = MeshInk.primary.copy(alpha = 0.88f)
private val DARK_INK = MeshInk.primary.copy(alpha = 0.24f)

@Composable
private fun DaylightBar(plan: HikingPlanEstimate) {
    val segments = remember(plan) { daylightSegments(plan) }
    if (segments.isEmpty()) return
    val day = segments.filter { it.isDaylight }.sumOf { it.minutes }
    val dark = segments.sumOf { it.minutes } - day
    val type = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.SemiBold).tabular()
    Spacer(Modifier.height(14.dp))
    Row(Modifier.fillMaxWidth().height(6.dp).clip(RoundedCornerShape(4.dp))) {
        segments.forEachIndexed { i, segment ->
            if (i > 0) Box(Modifier.width(1.5.dp).fillMaxHeight().background(MeshInk.primary.copy(alpha = 0.45f)))
            Box(Modifier.weight(segment.minutes.toFloat()).fillMaxHeight().background(if (segment.isDaylight) DAY_INK else DARK_INK))
        }
    }
    Spacer(Modifier.height(6.dp))
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(
            if (dark == 0L) "Seluruh jalur di waktu siang" else "Siang ${formatDurationShort(day * 60)} · Gelap ${formatDurationShort(dark * 60)}",
            Modifier.weight(1f),
            style = type.copy(fontSize = 11.sp),
            color = MeshInk.secondary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
        listOf("Siang" to DAY_INK, "Gelap" to DARK_INK).forEach { (label, color) ->
            Spacer(Modifier.width(8.dp))
            Box(Modifier.size(7.dp, 5.dp).background(color, RoundedCornerShape(2.dp)))
            Spacer(Modifier.width(4.dp))
            Text(label, style = hiqeoText(10.0, FontWeight.SemiBold), color = MeshInk.secondary)
        }
    }
}

@Composable
private fun DarknessStrip(returnAt: LocalDateTime, sunset: LocalDateTime, earlier: LocalDateTime?, onApply: (LocalDateTime) -> Unit) {
    val c = LocalHiqeoColors.current
    val type = MaterialTheme.typography
    val haptic = LocalHapticFeedback.current
    Row(verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(3.dp, 38.dp).background(c.warning, RoundedCornerShape(2.dp)))
        Spacer(Modifier.width(10.dp))
        Text(
            "Turun ${formatClock(returnAt)} lewat terbenam (${formatClock(sunset)}). Siapkan headlamp atau maju lebih pagi.",
            Modifier.weight(1f),
            style = type.bodySmall.copy(lineHeight = 1.35.em).tabular(),
            color = c.warningText,
        )
        if (earlier != null) {
            Spacer(Modifier.width(10.dp))
            TouchPill(
                c.warning.copy(alpha = if (c.isDark) 0.22f else 0.12f),
                c.warning.copy(alpha = 0.7f),
                PaddingValues(horizontal = 12.dp, vertical = 8.dp),
                {
                    haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                    onApply(earlier)
                },
            ) { Text("Mulai ${formatClock(earlier)}", style = type.labelMedium.copy(fontWeight = FontWeight.ExtraBold).tabular(), color = c.warningText) }
        }
    }
}

private val Duration.text: String get() = formatDurationShort(seconds)

@Composable
private fun ColumnScope.TimeAndLogistics(plan: HikingPlanEstimate) {
    val c = LocalHiqeoColors.current
    val tz = plan.timeZoneLabel
    val mode = when {
        plan.hasCamp -> "Mode Camp & Sunrise ($tz)"
        plan.isCampMountain -> "Lintas Gunung ($tz)"
        else -> "Mode Tektok ($tz)"
    } + if (plan.intermediatePostCount > 0) " · ${plan.intermediatePostCount} pos · 20 mnt jeda" else ""
    Row(verticalAlignment = Alignment.CenterVertically) {
        SectionTitle("Waktu & logistik", Modifier.weight(1f))
        Text(
            mode,
            Modifier.weight(1f, fill = false),
            style = MaterialTheme.typography.bodySmall.copy(fontSize = 11.sp).tabular(),
            color = c.textSecondary,
            textAlign = TextAlign.End,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
    Spacer(Modifier.height(14.dp))
    TwoColumnRow(right = {
        MetricCell("Estimasi turun", plan.descent.text, if (plan.descentBreaks > Duration.ZERO) "Termasuk jeda ${plan.descentBreaks.text}" else "Tanpa istirahat panjang")
    }) { MetricCell("Estimasi naik", plan.ascentTotal.text, "Jalan ${plan.ascentMoving.text} · Jeda ${plan.ascentBreaks.text}") }
    OpenCanvasDivider()
    TwoColumnRow(right = {
        MetricCell("Istirahat puncak", plan.summitRest.text, plan.sunsetLocal?.let { "Terbenam ${formatClock(it)}" } ?: "Foto & isi energi")
    }) { MetricCell("Total pulang-pergi", plan.totalRoundTrip.text, "Kembali ${formatClock(plan.returnBasecampLocal)} $tz") }
    OpenCanvasDivider()
    TwoColumnRow(right = {
        MetricCell("Kebutuhan kalori", "${groupDigits(plan.caloriesKcal)} kkal", "Sesuai beban & elevasi")
    }) { MetricCell("Kebutuhan air minum", "${formatDecimal(plan.waterLiters)} liter", "Rekomendasi per orang") }
    if (plan.summitAttackDepartLocal != null) {
        PlusNotice(
            "Istirahat camp ${plan.campRest.text} · Summit attack ${formatClock(plan.summitAttackDepartLocal)} $tz agar tiba puncak menjelang sunrise ${formatClock(plan.summitArrivalLocal)} $tz.",
            R.drawable.ic_lucide_clock,
            Modifier.padding(top = 14.dp),
        )
    }
}

/** Port `_PostEtaRow`: jam 54 dp, rel 22 dp dengan titik per jenis pos, lalu nama dan rinciannya. */
@Composable
private fun PostEtaRow(post: PostEta, last: Boolean) {
    val c = LocalHiqeoColors.current
    val type = MaterialTheme.typography
    val tint = if (post.isReturn) c.textSecondary else c.primary
    val details = listOfNotNull(
        "${groupDigits(post.elevationM.roundToInt())} mdpl",
        formatKm(post.distanceFromStartM).takeIf { !post.isReturn && post.distanceFromStartM > 0 },
        post.note,
    ).joinToString(" · ")
    Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min).semantics(mergeDescendants = true) {}) {
        Text(formatClock(post.etaLocal), Modifier.width(54.dp).padding(top = 1.dp), style = type.titleSmall.copy(fontWeight = FontWeight.ExtraBold).tabular(), color = tint)
        Column(Modifier.width(22.dp).fillMaxHeight().padding(top = 4.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Box(
                when {
                    post.isSummit -> Modifier.size(13.dp).background(tint.copy(alpha = 0.2f), CircleShape).border(2.2.dp, tint, CircleShape)
                    post.isReturn -> Modifier.size(9.dp).border(1.6.dp, tint, CircleShape)
                    else -> Modifier.size(9.dp).background(tint, CircleShape)
                },
            )
            if (!last) Box(Modifier.width(1.2.dp).weight(1f).background(c.hairline))
        }
        Column(Modifier.weight(1f).padding(bottom = if (last) 0.dp else 16.dp)) {
            Text(
                post.name,
                style = type.titleSmall.copy(fontWeight = if (post.isSummit) FontWeight.ExtraBold else FontWeight.Bold),
                color = if (post.isSummit) tint else c.textPrimary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Spacer(Modifier.height(2.dp))
            Text(details, style = type.bodySmall.copy(fontSize = 12.sp).tabular(), color = c.textSecondary)
        }
    }
}

private data class GearItem(val title: String, val value: String)

/** `_buildCompactGearItems`. */
private fun gearItems(plan: HikingPlanEstimate): List<GearItem> = buildList {
    add(GearItem("Air & Elektrolit", "${formatDecimal(plan.waterLiters)} L"))
    add(GearItem("Logistik", "±${groupDigits(plan.caloriesKcal)} kkal"))
    add(GearItem("Headlamp", "+ Baterai cadangan"))
    if (plan.hasCamp || plan.isCampMountain) {
        add(GearItem("Tenda & Tidur", "SB & matras"))
        add(GearItem("Kompor & Masak", "Camp & sarapan"))
        add(GearItem("Jaket Insulasi", "Suhu dini hari"))
    } else {
        add(GearItem("Jaket Insulasi", "& Jas hujan"))
    }
    add(GearItem("P3K & Peluit", "Darurat pribadi"))
    if (plan.distanceM >= 7000) add(GearItem("Trekking Pole", "Jaga lutut turun"))
    if (plan.fitsBeforeSunset == false) add(GearItem("Senter Cadangan", "Turun saat gelap"))
}

@Composable
private fun ColumnScope.SuggestedGear(plan: HikingPlanEstimate) {
    val c = LocalHiqeoColors.current
    val items = remember(plan) { gearItems(plan) }
    var checked by rememberSaveable { mutableStateOf(emptySet<String>()) }
    val ready = items.count { it.title in checked }
    val toggle = { title: String -> checked = if (title in checked) checked - title else checked + title }
    Row(verticalAlignment = Alignment.CenterVertically) {
        SectionTitle("Perlengkapan disarankan", Modifier.weight(1f))
        Text(
            "$ready/${items.size} siap",
            style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.Bold).tabular(),
            color = if (ready == items.size) c.textPrimary else c.textSecondary,
        )
    }
    Spacer(Modifier.height(12.dp))
    items.chunked(2).forEachIndexed { i, row ->
        if (i > 0) HorizontalDivider(thickness = 0.75.dp, color = c.hairline)
        TwoColumnRow(gap = 16.dp, right = { row.getOrNull(1)?.let { GearCell(it, it.title in checked, toggle) } }) {
            GearCell(row[0], row[0].title in checked, toggle)
        }
    }
}

@Composable
private fun GearCell(item: GearItem, checked: Boolean, onToggle: (String) -> Unit) {
    val c = LocalHiqeoColors.current
    val type = MaterialTheme.typography
    val haptic = LocalHapticFeedback.current
    Row(
        Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(10.dp))
            .toggleable(checked, role = Role.Checkbox) {
                haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                onToggle(item.title)
            }
            .heightIn(min = 54.dp)
            .padding(horizontal = 2.dp, vertical = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(9.dp),
    ) {
        Box(Modifier.padding(top = 2.dp)) { CheckCircle(checked, compact = true) }
        Column(Modifier.weight(1f)) {
            Text(
                item.title,
                style = type.titleSmall.copy(fontSize = 13.sp, fontWeight = FontWeight.Bold, textDecoration = if (checked) TextDecoration.LineThrough else null),
                color = if (checked) c.textSecondary else c.textPrimary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Spacer(Modifier.height(1.dp))
            Text(item.value, style = type.bodySmall.copy(fontSize = 11.5.sp).tabular(), color = c.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}
