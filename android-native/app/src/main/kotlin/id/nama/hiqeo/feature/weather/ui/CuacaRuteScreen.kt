package id.nama.hiqeo.feature.weather.ui

import androidx.annotation.DrawableRes
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.Crossfade
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FiniteAnimationSpec
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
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
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.PointerInputScope
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.R
import id.nama.hiqeo.core.format.formatClock
import id.nama.hiqeo.core.format.formatDay
import id.nama.hiqeo.core.format.formatDurationShort
import id.nama.hiqeo.core.format.formatTemperature
import id.nama.hiqeo.core.format.formatUvIndex
import id.nama.hiqeo.core.format.groupDigits
import id.nama.hiqeo.feature.plus.ui.PlusEmptyState
import id.nama.hiqeo.feature.plus.ui.PlusNotice
import id.nama.hiqeo.feature.plus.ui.PlusPage
import id.nama.hiqeo.feature.plus.ui.formatPlusDate
import id.nama.hiqeo.feature.weather.data.RouteWeatherResult
import id.nama.hiqeo.feature.weather.domain.RouteWeatherAlert
import id.nama.hiqeo.feature.weather.domain.RouteWeatherCurrentSummary
import id.nama.hiqeo.feature.weather.domain.RouteWeatherForecast
import id.nama.hiqeo.feature.weather.domain.RouteWeatherHour
import id.nama.hiqeo.feature.weather.domain.RouteWeatherPost
import id.nama.hiqeo.feature.weather.domain.WeatherAlertSeverity
import id.nama.hiqeo.feature.weather.domain.WeatherCondition
import id.nama.hiqeo.feature.weather.domain.WeatherPost
import id.nama.hiqeo.feature.weather.domain.evaluateWeatherSafetyWarnings
import id.nama.hiqeo.feature.weather.domain.feelsLikeC
import id.nama.hiqeo.feature.weather.domain.formatRelativeUpdatedAgo
import id.nama.hiqeo.feature.weather.domain.postWindKmh
import id.nama.hiqeo.feature.weather.domain.postsForDay
import id.nama.hiqeo.ui.components.DotMatrixText
import id.nama.hiqeo.ui.components.GooeySelector
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoTextButton
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.MetricCell
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.RadialTicks
import id.nama.hiqeo.ui.components.TwoColumnRow
import id.nama.hiqeo.ui.components.insetBorder
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.HiqeoMotion
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.analytics
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.roundToInt
import kotlin.math.sin

/** Port `RouteWeatherPage`: prakiraan 7 hari, sinyal bahaya, kurva 24 jam, busur matahari, dan cuaca per pos. */
@Composable
fun CuacaRuteScreen(onBack: () -> Unit, viewModel: CuacaRuteViewModel = hiltViewModel()) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    CuacaRuteContent(state, onBack, { viewModel.load(forceRefresh = true) })
}

@Composable
internal fun CuacaRuteContent(state: CuacaRuteState, onBack: () -> Unit, onRefresh: () -> Unit, now: LocalDateTime = remember { LocalDateTime.now() }) {
    PlusPage("Cuaca rute", onBack, subtitle = state.routeName.ifEmpty { "Rute pendakian" }) {
        val result = state.result
        when {
            result != null -> Forecast(state, result, now, onRefresh)
            state.loading -> ForecastSkeleton()
            else -> PlusEmptyState(
                "Cuaca belum tersedia",
                state.error ?: "Prakiraan cuaca rute belum bisa dimuat. Periksa koneksi internet lalu coba lagi agar tersimpan untuk dipakai offline.",
                R.drawable.ic_lucide_cloud,
                "Coba lagi",
                onRefresh,
            )
        }
    }
}

@Composable
private fun <T> motionSpec(millis: Int): FiniteAnimationSpec<T> = if (LocalVisualEffectPolicy.current.reduceMotion) snap() else tween(millis, easing = HiqeoMotion.standard)

@Composable
private fun ColumnScope.Forecast(state: CuacaRuteState, result: RouteWeatherResult, now: LocalDateTime, onRefresh: () -> Unit) {
    val forecast = result.forecast
    val today = now.toLocalDate()
    val options = remember(forecast, today) { dayOptions(forecast.days.map { it.dateLocal }, today) }
    var dayIndex by rememberSaveable { mutableIntStateOf(options.first()) }
    val selected = dayIndex.takeIf { it in options } ?: options.first()
    GooeySelector(
        options, selected, { dayIndex = it }, { dayLabel(forecast.days[it].dateLocal, today) },
        itemHeight = 48.dp, gap = 6.dp, itemPadding = PaddingValues(horizontal = 16.dp, vertical = 10.dp), scrollable = true,
    )
    Spacer(Modifier.height(16.dp))
    Crossfade(selected, animationSpec = motionSpec(200), label = "day") { DayContent(forecast, it, state.posts, now) }
    OpenCanvasDivider(verticalSpacing = 26.dp)
    Attribution(state, result, onRefresh)
}

@Composable
private fun ColumnScope.Attribution(state: CuacaRuteState, result: RouteWeatherResult, onRefresh: () -> Unit) {
    val c = LocalHiqeoColors.current
    val style = MaterialTheme.typography.bodySmall
    val fetched = result.forecast.fetchedAtUtc
    PlusNotice("Sumber: Open-Meteo · suhu puncak disesuaikan dengan ketinggian. Cuaca gunung dapat berubah cepat.", R.drawable.ic_lucide_cloud)
    Spacer(Modifier.height(8.dp))
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(
            "${formatRelativeUpdatedAgo(fetched, Instant.now())} · ${formatPlusDate(fetched)} ${formatClock(fetched.atZone(ZoneId.systemDefault()))}${if (result.fromCache) " · tersimpan offline" else ""}",
            Modifier.weight(1f),
            style = style.tabular(),
            color = c.textSecondary,
        )
        Spacer(Modifier.width(8.dp))
        HiqeoTextButton("Perbarui", onRefresh, enabled = !state.loading, contentPadding = PaddingValues(horizontal = 10.dp, vertical = 8.dp))
    }
    if (state.loading) LoadingRow("Memperbarui prakiraan...", 14.dp, Modifier.padding(top = 12.dp))
    if (state.error != null) PlusNotice("${state.error} Data tersimpan tetap dipakai.", R.drawable.ic_lucide_triangle_alert, Modifier.padding(top = 12.dp))
}

@Composable
private fun LoadingRow(text: String, size: Dp, modifier: Modifier = Modifier) {
    Row(modifier.fillMaxWidth(), horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
        CircularProgressIndicator(Modifier.size(size), color = LocalHiqeoColors.current.primary, strokeWidth = 2.dp)
        Spacer(Modifier.width(10.dp))
        Text(text, style = MaterialTheme.typography.bodySmall, color = LocalHiqeoColors.current.textSecondary)
    }
}

@Composable
private fun ColumnScope.ForecastSkeleton() {
    val c = LocalHiqeoColors.current
    val bar = c.hairline.copy(alpha = 0.75f)
    @Composable
    fun Bar(width: Dp, height: Dp, radius: Dp = 4.dp) = Box(Modifier.size(width, height).background(bar, RoundedCornerShape(radius)))
    Column(
        Modifier.padding(top = 8.dp).fillMaxWidth().height(136.dp).background(c.secondary.copy(alpha = 0.35f), RoundedCornerShape(26.dp)).padding(20.dp),
        verticalArrangement = Arrangement.Center,
    ) {
        Bar(120.dp, 11.dp)
        Spacer(Modifier.height(14.dp))
        Bar(100.dp, 36.dp, 8.dp)
        Spacer(Modifier.height(12.dp))
        Bar(170.dp, 11.dp)
    }
    OpenCanvasDivider(verticalSpacing = 26.dp)
    repeat(3) {
        if (it > 0) OpenCanvasDivider()
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Bar(116.dp, 14.dp)
            Bar(68.dp, 14.dp)
        }
    }
    LoadingRow("Memuat prakiraan cuaca rute...", 16.dp, Modifier.padding(top = 24.dp))
}

/** Indeks hari yang bisa dipilih. Hari yang sudah lewat di prakiraan tersimpan dilewati, kecuali tidak ada hari lain. */
internal fun dayOptions(dates: List<LocalDate>, today: LocalDate): List<Int> = dates.indices.filter { dates[it] >= today }.ifEmpty { dates.indices.toList() }

/** "Hari ini", "Besok", nama hari untuk sepekan, lalu nama hari dengan tanggal supaya tidak ada dua hari berlabel sama. */
internal fun dayLabel(date: LocalDate, today: LocalDate): String = when (ChronoUnit.DAYS.between(today, date)) {
    0L -> "Hari ini"
    1L -> "Besok"
    in 2L..6L -> formatDay(date)
    else -> formatDay(date, withDate = true)
}

@Composable
private fun DayContent(forecast: RouteWeatherForecast, dayIndex: Int, posts: List<WeatherPost>, now: LocalDateTime) {
    val day = forecast.days[dayIndex]
    val today = day.dateLocal == now.toLocalDate()
    val summary = remember(forecast, dayIndex, now) { forecast.daySummaryAt(dayIndex, now) }
    val hours = remember(forecast, dayIndex, now) { if (today && dayIndex == 0) forecast.upcoming24HoursAt(now).takeIf { it.size >= 2 } ?: day.dayHours else day.dayHours }
    val alerts = remember(forecast, dayIndex, now) {
        evaluateWeatherSafetyWarnings(day, summary.summitTemperatureC, summary.windSpeedKmh, summary.rainPercent, summary.condition, summary.weatherCode)
    }
    val rows = remember(forecast, dayIndex, now, posts) { forecast.postsForDay(dayIndex, now, posts) }
    val wind = summary.windSpeedKmh ?: day.windSpeedKmh
    val humidity = summary.humidityPercent ?: day.humidityPercent
    val uv = summary.uvIndex ?: day.uvIndexMax
    val uvMax = day.uvIndexMax?.takeIf { today && (uv == null || abs(it - uv) >= 0.5) }

    Column(Modifier.fillMaxWidth()) {
        WeatherHero(summary)
        (summary.basecampTemperatureC ?: day.basecampTemperatureC)?.let {
            Spacer(Modifier.height(18.dp))
            ElevationRail(forecast.basecampElevationM, forecast.summitElevationM, it, summary.summitTemperatureC)
        }
        if (alerts.isNotEmpty()) {
            Spacer(Modifier.height(16.dp))
            SafetySignals(alerts, summary, wind, day.uvIndexMax)
        }
        if (hours.isNotEmpty()) {
            OpenCanvasDivider(verticalSpacing = 26.dp)
            ForecastChart(if (today) "Prakiraan 24 jam" else "Prakiraan ${formatDay(day.dateLocal)}", hours)
        }
        val metrics = listOfNotNull(
            wind?.let { "Angin" to "${it.roundToInt()} km/jam" },
            humidity?.let { "Kelembapan" to "$it%" },
            uv?.let { "Indeks UV" to formatUvIndex(it) },
            uvMax?.let { "UV maks" to formatUvIndex(it) },
        )
        val sunrise = day.sunriseLocal
        val sunset = day.sunsetLocal
        val hasSolar = sunrise != null && sunset != null
        if (metrics.isNotEmpty() || hasSolar) OpenCanvasDivider(verticalSpacing = 26.dp)
        metrics.chunked(2).forEachIndexed { i, row ->
            if (i > 0) OpenCanvasDivider(verticalSpacing = 22.dp)
            TwoColumnRow(right = row.getOrNull(1)?.let { (label, value) -> { MetricCell(label, value) } }) { MetricCell(row[0].first, row[0].second) }
        }
        if (metrics.isNotEmpty() && hasSolar) Spacer(Modifier.height(20.dp))
        if (sunrise != null && sunset != null) SolarArc(sunrise, sunset, now.takeIf { today })
        if (rows.isNotEmpty()) {
            OpenCanvasDivider(verticalSpacing = 26.dp)
            PostLadder(rows, forecast, summary.weatherCode ?: day.weatherCode, wind, humidity)
        }
    }
}

@Composable
private fun WeatherHero(summary: RouteWeatherCurrentSummary) {
    val type = MaterialTheme.typography
    GradientCard(MeshPalette.CobaltMist, Modifier.fillMaxWidth()) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text("Suhu puncak · perkiraan", style = type.labelMedium.copy(fontWeight = FontWeight.SemiBold), color = MeshInk.secondary)
                Spacer(Modifier.height(10.dp))
                Row(verticalAlignment = Alignment.Bottom) {
                    DotMatrixText(
                        "${summary.summitTemperatureC.roundToInt()}", dot = 3.4.dp, gap = 1.15.dp, letterSpacing = 3.dp, color = MeshInk.primary,
                        contentDescription = formatTemperature(summary.summitTemperatureC),
                    )
                    Spacer(Modifier.width(6.dp))
                    Text("°C", Modifier.padding(bottom = 2.dp).clearAndSetSemantics {}, style = type.titleMedium.copy(fontWeight = FontWeight.ExtraBold), color = MeshInk.secondary)
                }
                Spacer(Modifier.height(8.dp))
                Text(summary.condition.label, style = type.bodyMedium.copy(fontWeight = FontWeight.SemiBold), color = MeshInk.primary)
            }
            Spacer(Modifier.width(12.dp))
            RadialTicks(
                summary.rainPercent / 100f, 104.dp, MeshInk.primary, MeshInk.primary.copy(alpha = 0.22f), tickLength = 6.dp, extraLength = 6.dp,
                modifier = Modifier.clearAndSetSemantics { contentDescription = "Peluang hujan ${summary.rainPercent}%" },
            ) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Icon(painterResource(R.drawable.ic_lucide_cloud), null, Modifier.size(16.dp), tint = MeshInk.primary)
                    Spacer(Modifier.height(2.dp))
                    Text("${summary.rainPercent}%", style = type.titleSmall.copy(fontWeight = FontWeight.ExtraBold).tabular(), color = MeshInk.primary)
                    Text("hujan", style = type.labelSmall.copy(fontSize = 11.sp), color = MeshInk.secondary)
                }
            }
        }
    }
}

@Composable
private fun ElevationRail(basecampM: Double?, summitM: Double?, basecampC: Double, summitC: Double) {
    val c = LocalHiqeoColors.current
    val delta = (summitC - basecampC).roundToInt()
    @Composable
    fun Stop(label: String, elevation: Double?, temperature: Double, align: Alignment.Horizontal, modifier: Modifier) = Column(modifier, horizontalAlignment = align) {
        Text(
            listOfNotNull(label, elevation?.let { "${groupDigits(it.roundToInt())} mdpl" }).joinToString(" · "),
            style = MaterialTheme.typography.bodySmall.copy(fontSize = 11.5.sp).tabular(), color = c.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis,
        )
        Spacer(Modifier.height(2.dp))
        Text(formatTemperature(temperature), style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.ExtraBold).tabular(), color = c.textPrimary)
    }
    Row(verticalAlignment = Alignment.CenterVertically) {
        Stop("Basecamp", basecampM, basecampC, Alignment.Start, Modifier.weight(1f))
        Column(Modifier.padding(horizontal = 8.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Text(
                if (delta < 0) "\u2212${-delta}°C" else if (delta > 0) "+$delta°C" else "0°C",
                style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.ExtraBold).tabular(),
                color = if (delta <= -8) c.warningText else c.textSecondary,
            )
            Spacer(Modifier.height(4.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(4.dp).background(c.textSecondary.copy(alpha = 0.6f), CircleShape))
                Box(Modifier.size(34.dp, 1.2.dp).background(c.hairline.copy(alpha = 0.9f)))
                Icon(painterResource(R.drawable.ic_lucide_chevron_right), null, Modifier.size(13.dp), tint = c.textSecondary)
            }
        }
        Stop("Puncak", summitM, summitC, Alignment.End, Modifier.weight(1f))
    }
}

private class Signal(val label: String, @param:DrawableRes val icon: Int, val action: String)

private fun signalFor(alert: RouteWeatherAlert, summary: RouteWeatherCurrentSummary, wind: Double?, uvMax: Double?): Signal = when (alert.id) {
    "hypothermia" -> Signal(
        "Hipotermia", R.drawable.ic_lucide_thermometer_snowflake,
        "Puncak ${summary.summitTemperatureC.roundToInt()}°C: siapkan jaket insulasi, sarung tangan, kupluk, dan selimut darurat.",
    )
    "storm" -> Signal("Hujan", R.drawable.ic_lucide_cloud_rain_wind, "Hujan ${summary.rainPercent}%: pakai jas hujan kedap air dan hindari punggungan terbuka saat awan gelap.")
    "wind" -> Signal(
        "Angin", R.drawable.ic_lucide_wind,
        "Angin ${(wind ?: 35.0).roundToInt()} km/jam: waspadai wind chill di punggungan, pertimbangkan tunda summit.",
    )
    "uv" -> Signal("UV", R.drawable.ic_lucide_sun, "UV maks ${formatUvIndex(uvMax ?: 8.0)}: pakai tabir surya, topi, dan kacamata di jalur terbuka.")
    else -> Signal(alert.title, R.drawable.ic_lucide_triangle_alert, alert.message)
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun SafetySignals(alerts: List<RouteWeatherAlert>, summary: RouteWeatherCurrentSummary, wind: Double?, uvMax: Double?) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    var active by rememberSaveable { mutableStateOf<String?>(null) }
    val signals = remember(alerts, summary) { alerts.associate { it.id to signalFor(it, summary, wind, uvMax) } }
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        alerts.forEach { alert ->
            val signal = signals.getValue(alert.id)
            val high = alert.severity == WeatherAlertSeverity.High
            val selected = active == alert.id
            val tint = if (high) c.warningText else c.textPrimary
            val fill by animateColorAsState(c.warning.copy(alpha = if (!selected) 0f else if (c.isDark) 0.24f else 0.14f), motionSpec(160), label = "signal")
            Box(
                Modifier
                    .clip(CircleShape)
                    .selectable(selected, role = Role.Button) {
                        haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                        active = alert.id.takeIf { !selected }
                    }
                    .semantics { contentDescription = "Sinyal ${signal.label}, ketuk untuk aksi pencegahan" }
                    .heightIn(min = 44.dp),
                contentAlignment = Alignment.Center,
            ) {
                Row(
                    Modifier
                        .background(fill, CircleShape)
                        .insetBorder(if (selected) 1.2.dp else 0.8.dp, if (selected) c.warning else c.hairline, CircleShape)
                        .padding(horizontal = 12.dp, vertical = 7.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Box(Modifier.size(6.dp).background(if (high) c.warning else c.textSecondary, CircleShape))
                    Spacer(Modifier.width(7.dp))
                    Icon(painterResource(signal.icon), null, Modifier.size(14.dp), tint = tint)
                    Spacer(Modifier.width(5.dp))
                    Text(signal.label, style = hiqeoText(12.0, FontWeight.Bold), color = tint)
                }
            }
        }
    }
    val shown = signals[active]
    AnimatedVisibility(shown != null, enter = expandVertically(motionSpec(180)), exit = shrinkVertically(motionSpec(180))) {
        // Isi terakhir dipertahankan selama animasi menutup.
        var text by remember { mutableStateOf("") }
        if (shown != null) text = shown.action
        Row(Modifier.padding(top = 10.dp)) {
            Box(Modifier.padding(top = 2.dp).size(2.5.dp, 32.dp).background(c.warning, RoundedCornerShape(2.dp)))
            Spacer(Modifier.width(10.dp))
            Text(text, Modifier.weight(1f), style = MaterialTheme.typography.bodySmall.copy(lineHeight = 1.38.em).tabular(), color = c.warningText)
        }
    }
}

@Composable
private fun ForecastChart(title: String, hours: List<RouteWeatherHour>) {
    val c = LocalHiqeoColors.current
    val rain = c.analytics.weatherRain
    val type = MaterialTheme.typography
    val haptic = LocalHapticFeedback.current
    val reduceMotion = LocalVisualEffectPolicy.current.reduceMotion
    var selected by rememberSaveable(hours.first().timeLocal.toString()) { mutableIntStateOf(0) }
    val index = selected.coerceIn(hours.indices)
    val reveal = remember(hours) { Animatable(if (reduceMotion) 1f else 0f) }
    LaunchedEffect(hours) { reveal.animateTo(1f, tween(280, easing = HiqeoMotion.standard)) }
    val select by rememberUpdatedState { i: Int ->
        if (i != selected) {
            haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
            selected = i
        }
    }
    val active = hours[index]
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(title, Modifier.weight(1f).semantics { heading() }, style = type.titleMedium.copy(fontWeight = FontWeight.ExtraBold), color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Legend(c.primary, "Suhu", 12.dp, 2.2.dp)
        Spacer(Modifier.width(10.dp))
        Legend(rain, "Hujan", 7.dp, 8.dp)
    }
    Spacer(Modifier.height(10.dp))
    Row {
        Text(formatClock(active.timeLocal), Modifier.alignByBaseline(), style = type.titleSmall.copy(fontWeight = FontWeight.ExtraBold).tabular(), color = c.textSecondary)
        Spacer(Modifier.width(10.dp))
        Text(formatTemperature(active.temperatureC), Modifier.alignByBaseline(), style = type.headlineSmall.copy(fontSize = 22.sp, fontWeight = FontWeight.ExtraBold).tabular(), color = c.textPrimary)
        Spacer(Modifier.width(10.dp))
        Text(
            "${active.rainPercent}% hujan · ${active.condition.label}",
            Modifier.weight(1f).alignByBaseline(),
            style = type.bodySmall.copy(fontWeight = FontWeight.SemiBold).tabular(),
            color = if (active.rainPercent >= 50) rain else c.textSecondary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
    Spacer(Modifier.height(10.dp))
    val measurer = rememberTextMeasurer()
    val points = remember(hours) { chartPoints(hours.map { it.temperatureC }) }
    val ticks = remember(hours) { axisTicks(hours.size) }
    Canvas(
        Modifier
            .fillMaxWidth()
            .height(144.dp)
            .pointerInput(hours) { detectTapGestures(onPress = { select(hourAt(it.x, hours.size)) }) }
            .pointerInput(hours) {
                detectHorizontalDragGestures { change, _ ->
                    change.consume()
                    select(hourAt(change.position.x, hours.size))
                }
            }
            .semantics {
                contentDescription = "Grafik prakiraan"
                stateDescription = "Pukul ${formatClock(active.timeLocal)}, ${formatTemperature(active.temperatureC)}, peluang hujan ${active.rainPercent}%"
                progressBarRangeInfo = ProgressBarRangeInfo(index.toFloat(), 0f..hours.lastIndex.toFloat().coerceAtLeast(1f), (hours.size - 2).coerceAtLeast(0))
                setProgress { target ->
                    select(target.roundToInt().coerceIn(hours.indices))
                    true
                }
            },
    ) {
        val pad = 12.dp.toPx()
        val top = 18.dp.toPx()
        val bottom = size.height - 22.dp.toPx()
        val plot = bottom - top
        val usable = size.width - pad * 2
        val r = reveal.value
        fun x(i: Int) = if (hours.size == 1) pad + usable / 2 else pad + usable * i / (hours.size - 1)
        fun y(i: Int) = bottom - plot * (0.18f + points[i] * 0.72f)
        listOf(bottom to 0.7f, top + plot * 0.5f to 0.45f).forEach { (lineY, alpha) ->
            drawLine(c.hairline.copy(alpha = alpha), Offset(pad, lineY), Offset(size.width - pad, lineY), 0.75.dp.toPx())
        }
        // Batang peluang hujan di lapisan bawah.
        val barWidth = (usable / (hours.size - 1).coerceAtLeast(1) * 0.46f).coerceIn(3.dp.toPx(), 12.dp.toPx())
        hours.forEachIndexed { i, hour ->
            val percent = hour.rainPercent.coerceIn(0, 100) / 100f
            if (percent <= 0f) return@forEachIndexed
            val height = max(3.dp.toPx(), percent * plot * 0.54f * r)
            val corner = CornerRadius(3.dp.toPx())
            val bar = Path().apply { addRoundRect(RoundRect(Rect(x(i) - barWidth / 2, bottom - height, x(i) + barWidth / 2, bottom), topLeft = corner, topRight = corner)) }
            drawPath(bar, rain.copy(alpha = if (i == index) 0.62f else 0.24f))
        }
        // Kurva suhu halus dan gradasi tipis di bawahnya.
        if (hours.size >= 2) {
            fun Path.curve() {
                moveTo(x(0), y(0))
                for (i in 0 until hours.lastIndex) {
                    val middle = (x(i) + x(i + 1)) / 2
                    cubicTo(middle, y(i), middle, y(i + 1), x(i + 1), y(i + 1))
                }
            }
            val area = Path().apply {
                curve()
                lineTo(x(hours.lastIndex), bottom)
                lineTo(x(0), bottom)
                close()
            }
            drawPath(area, Brush.verticalGradient(listOf(c.primary.copy(alpha = 0.14f * r), c.primary.copy(alpha = 0f)), top, bottom))
            drawPath(Path().apply { curve() }, c.primary, style = Stroke(2.3.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
        }
        val point = Offset(x(index), y(index))
        drawLine(c.primary.copy(alpha = 0.32f), Offset(point.x, top - 4.dp.toPx()), Offset(point.x, bottom), 1.dp.toPx())
        drawCircle(c.background, 5.5.dp.toPx(), point)
        drawCircle(c.primary, 4.dp.toPx(), point)
        ticks.forEach { i ->
            val label = measurer.measure(
                hours[i].timeLocal.hour.toString().padStart(2, '0'),
                hiqeoText(11.0, if (i == index) FontWeight.ExtraBold else FontWeight.Medium, height = 1.2).tabular().copy(color = if (i == index) c.primary else c.textSecondary),
            )
            drawText(label, topLeft = Offset((x(i) - label.size.width / 2f).coerceIn(0f, max(0f, size.width - label.size.width)), bottom + 6.dp.toPx()))
        }
    }
}

private fun PointerInputScope.hourAt(x: Float, count: Int): Int {
    val pad = 12.dp.toPx()
    return ((x - pad) / (size.width - pad * 2).coerceAtLeast(1f) * (count - 1)).roundToInt().coerceIn(0, count - 1)
}

/** Suhu ternormalisasi 0..1; rentang minimal 2 °C supaya hari yang rata tidak tampak bergejolak. */
internal fun chartPoints(temperatures: List<Double>): List<Float> {
    val low = temperatures.min()
    val span = max(2.0, temperatures.max() - low)
    return temperatures.map { ((it - low) / span).toFloat().coerceIn(0f, 1f) }
}

/** Paling banyak 6 label jam, merata, selalu memuat jam pertama dan terakhir. */
internal fun axisTicks(count: Int): List<Int> {
    val target = minOf(count, 6)
    return if (target <= 1) listOf(0) else (0 until target).map { ((count - 1) * it / (target - 1.0)).roundToInt() }.distinct()
}

@Composable
private fun Legend(color: Color, label: String, width: Dp, height: Dp) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(width, height).background(color, RoundedCornerShape(2.dp)))
        Spacer(Modifier.width(5.dp))
        Text(label, style = MaterialTheme.typography.bodySmall.copy(fontSize = 11.sp), color = LocalHiqeoColors.current.textSecondary)
    }
}

/** [now] null untuk hari selain hari ini: busur penuh tanpa penanda matahari. */
@Composable
private fun SolarArc(sunrise: LocalDateTime, sunset: LocalDateTime, now: LocalDateTime?) {
    val c = LocalHiqeoColors.current
    val solar = c.analytics.weatherSolar
    val type = MaterialTheme.typography
    val total = max(1L, Duration.between(sunrise, sunset).toMinutes())
    val elapsed = now?.let { Duration.between(sunrise, it).toMinutes() }
    val progress = elapsed?.takeIf { it >= 0 }?.let { (it / total.toFloat()).coerceAtMost(1f) }
    val note = when {
        elapsed == null -> "Durasi siang ${formatDurationShort(total * 60)}"
        elapsed < 0 -> "Belum terbit"
        elapsed > total -> "Sudah terbenam"
        else -> "Sisa siang ${formatDurationShort((total - elapsed) * 60)}"
    }
    Canvas(Modifier.fillMaxWidth().height(54.dp)) {
        val pad = 14.dp.toPx()
        val horizon = size.height - 6.dp.toPx()
        val peak = 8.dp.toPx()
        fun point(t: Float) = Offset(pad + (size.width - pad * 2) * t, horizon - sin(t * PI).toFloat() * (horizon - peak))
        fun arc(end: Float, steps: Int) = Path().apply {
            for (i in 0..steps) point(end * i / steps).let { if (i == 0) moveTo(it.x, it.y) else lineTo(it.x, it.y) }
        }
        drawLine(c.hairline, Offset(0f, horizon), Offset(size.width, horizon), 0.8.dp.toPx())
        drawPath(arc(1f, 36), if (now != null) c.hairline.copy(alpha = 0.9f) else solar.copy(alpha = 0.45f), style = Stroke(1.6.dp.toPx(), cap = StrokeCap.Round))
        if (progress != null && progress > 0f) {
            drawPath(arc(progress, max(2, (36 * progress).roundToInt())), solar, style = Stroke(2.2.dp.toPx(), cap = StrokeCap.Round))
            if (progress < 1f) {
                drawCircle(c.background, 6.5.dp.toPx(), point(progress))
                drawCircle(solar, 4.6.dp.toPx(), point(progress))
            }
        }
        drawCircle(solar.copy(alpha = 0.8f), 2.8.dp.toPx(), Offset(pad, horizon))
        drawCircle(c.hairline.copy(alpha = 1f), 2.8.dp.toPx(), Offset(size.width - pad, horizon))
    }
    Spacer(Modifier.height(6.dp))
    Row(verticalAlignment = Alignment.CenterVertically) {
        val time = type.titleSmall.copy(fontWeight = FontWeight.ExtraBold).tabular()
        Icon(painterResource(R.drawable.ic_lucide_sunrise), "Terbit", Modifier.size(14.dp), tint = solar)
        Spacer(Modifier.width(5.dp))
        Text(formatClock(sunrise), style = time, color = c.textPrimary)
        Text(note, Modifier.weight(1f), style = type.bodySmall.copy(fontSize = 11.sp).tabular(), color = c.textSecondary, textAlign = TextAlign.Center, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text(formatClock(sunset), style = time, color = c.textPrimary)
        Spacer(Modifier.width(5.dp))
        Icon(painterResource(R.drawable.ic_lucide_sunset), "Terbenam", Modifier.size(14.dp), tint = c.textSecondary)
    }
}

/** `_weatherIconForPost`: kode WMO, atau kondisi bila kode tidak tersedia. */
@DrawableRes
internal fun weatherIcon(code: Int?, condition: WeatherCondition, rainPercent: Int): Int = when (code) {
    null -> when (condition) {
        WeatherCondition.Clear -> R.drawable.ic_lucide_sun
        WeatherCondition.PartlyCloudy -> if (rainPercent >= 45) R.drawable.ic_lucide_cloud else R.drawable.ic_lucide_cloud_sun
        WeatherCondition.LightRain -> R.drawable.ic_lucide_cloud_drizzle
        WeatherCondition.Rain -> R.drawable.ic_lucide_cloud_rain
        WeatherCondition.HeavyRain -> if (rainPercent >= 80) R.drawable.ic_lucide_cloud_lightning else R.drawable.ic_lucide_cloud_rain
    }
    0, 1 -> R.drawable.ic_lucide_sun
    2 -> R.drawable.ic_lucide_cloud_sun
    3 -> R.drawable.ic_lucide_cloud
    45, 48 -> R.drawable.ic_lucide_cloud_fog
    51, 53, 55, 56, 57, 61, 80 -> R.drawable.ic_lucide_cloud_drizzle
    else -> if (code >= 95) R.drawable.ic_lucide_cloud_lightning else R.drawable.ic_lucide_cloud_rain
}

@Composable
private fun PostLadder(posts: List<RouteWeatherPost>, forecast: RouteWeatherForecast, dayCode: Int?, wind: Double?, humidity: Int?) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    var expanded by rememberSaveable { mutableStateOf<Int?>(null) }
    val low = posts.minOf { it.temperatureC }
    val span = max(1.0, posts.maxOf { it.temperatureC } - low)
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text("Per pos", Modifier.weight(1f).semantics { heading() }, style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.ExtraBold), color = c.textPrimary)
        Text("Ketuk pos untuk detail", style = MaterialTheme.typography.bodySmall.copy(fontSize = 11.5.sp), color = c.textSecondary)
    }
    Spacer(Modifier.height(10.dp))
    posts.forEachIndexed { i, post ->
        if (i > 0) HorizontalDivider(thickness = 0.75.dp, color = c.hairline)
        val postWind = postWindKmh(wind, post.altitudeM, forecast.basecampElevationM, forecast.summitElevationM)
        val detail = listOfNotNull(
            "Terasa ${feelsLikeC(post.temperatureC, postWind).roundToInt()}°C",
            postWind?.let { "Angin ~${it.roundToInt()} km/jam" },
            humidity?.let { "Lembap $it%" },
        ).joinToString(" · ")
        PostRow(post, dayCode, ((post.temperatureC - low) / span).toFloat().coerceIn(0.15f, 1f), detail, expanded == i) {
            haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
            expanded = i.takeIf { expanded != i }
        }
    }
}

@Composable
private fun PostRow(post: RouteWeatherPost, dayCode: Int?, warmth: Float, detail: String, expanded: Boolean, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    val type = MaterialTheme.typography
    val icon = weatherIcon(post.weatherCode ?: dayCode, post.condition, post.rainPercent)
    val tint = when (icon) {
        R.drawable.ic_lucide_sun, R.drawable.ic_lucide_cloud_sun -> c.analytics.weatherSolar
        R.drawable.ic_lucide_cloud_drizzle, R.drawable.ic_lucide_cloud_rain -> c.analytics.weatherRain
        R.drawable.ic_lucide_cloud_lightning -> c.analytics.weatherStorm
        else -> c.textSecondary
    }
    val small = type.bodySmall.tabular()
    Column(
        Modifier
            .fillMaxWidth()
            .clickable(onClickLabel = if (expanded) "Tutup detail" else "Buka detail", role = Role.Button, onClick = onClick)
            .semantics { stateDescription = if (expanded) "Terbuka" else "Tertutup" }
            .padding(vertical = 12.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.width(24.dp), contentAlignment = Alignment.Center) { Icon(painterResource(icon), null, Modifier.size(18.dp), tint = tint) }
            Spacer(Modifier.width(10.dp))
            Column(Modifier.weight(1f)) {
                Text(post.name, style = type.titleSmall.copy(fontWeight = FontWeight.Bold), color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Spacer(Modifier.height(4.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("${groupDigits(post.altitudeM.roundToInt())} mdpl", style = small.copy(fontSize = 11.sp), color = c.textSecondary)
                    Spacer(Modifier.width(8.dp))
                    Box(Modifier.weight(1f).height(3.5.dp).clip(RoundedCornerShape(2.dp)).background(c.hairline.copy(alpha = 0.7f))) {
                        Box(Modifier.fillMaxWidth(warmth).fillMaxHeight().background(if (post.temperatureC < 8) c.warning else c.primary.copy(alpha = 0.65f)))
                    }
                }
            }
            Spacer(Modifier.width(10.dp))
            Column(Modifier.widthIn(max = 136.dp), horizontalAlignment = Alignment.End) {
                Text(formatTemperature(post.temperatureC), style = type.titleMedium.copy(fontWeight = FontWeight.ExtraBold).tabular(), color = c.textPrimary, maxLines = 1)
                Text("${post.condition.label} · ${post.rainPercent}%", style = small.copy(fontSize = 11.5.sp), color = c.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
        AnimatedVisibility(expanded, enter = expandVertically(motionSpec(160)), exit = shrinkVertically(motionSpec(160))) {
            Text(detail, Modifier.padding(start = 34.dp, top = 8.dp), style = small.copy(fontSize = 11.5.sp), color = c.textSecondary)
        }
    }
}
