package id.nama.hiqeo.feature.weather.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.weather.data.RouteWeatherResult
import id.nama.hiqeo.feature.weather.domain.WeatherAlertSeverity
import id.nama.hiqeo.feature.weather.domain.formatRelativeUpdatedAgo
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.HiqeoIconButton
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.tabular
import java.time.Instant
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.roundToInt

sealed interface WeatherCardState {
    data object Locked : WeatherCardState
    data object Loading : WeatherCardState
    data class Loaded(val result: RouteWeatherResult) : WeatherCardState
    data class Error(val message: String) : WeatherCardState
}

private val DAY_FORMAT = DateTimeFormatter.ofPattern("EEE, d MMM", Locale.forLanguageTag("id-ID"))

/** Kartu ringkasan cuaca Siap Naik (K7): tampil penuh untuk `hasPlus` (termasuk tenggang 3 hari), teaser untuk non-Plus. */
@Composable
fun WeatherGlanceCard(
    state: WeatherCardState,
    onRetry: () -> Unit,
    onRefresh: () -> Unit,
    onOpenPaywall: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = LocalHiqeoColors.current
    TelemetrySurface(modifier.fillMaxWidth(), framed = true, radius = 22.dp, padding = PaddingValues(start = 16.dp, end = 8.dp, top = 8.dp, bottom = 16.dp)) {
        Column(Modifier.padding(end = 8.dp), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
            Row(Modifier.fillMaxWidth().heightIn(min = 48.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(painterResource(R.drawable.ic_lucide_cloud_sun), contentDescription = null, Modifier.size(20.dp), tint = colors.textSecondary)
                Spacer(Modifier.width(10.dp))
                Text("Cuaca Jalur", Modifier.weight(1f).semantics { heading() }, style = MaterialTheme.typography.titleMedium)
                if (state is WeatherCardState.Loaded) {
                    HiqeoIconButton(R.drawable.ic_lucide_refresh_cw, "Segarkan cuaca", onRefresh)
                } else if (state == WeatherCardState.Locked) {
                    Icon(painterResource(R.drawable.ic_lucide_lock), contentDescription = "Khusus Plus", Modifier.padding(end = 4.dp).size(18.dp), tint = colors.textSecondary)
                }
            }
            when (state) {
                WeatherCardState.Locked -> {
                    Text(
                        "Prakiraan suhu puncak (lapse rate −0,65°C/100 m), peluang hujan jam pendakian, dan peringatan hipotermia/angin tersedia di Hiqeo Plus.",
                        style = MaterialTheme.typography.bodySmall,
                        color = colors.textSecondary,
                    )
                    HiqeoButton(
                        "Buka Hiqeo Plus",
                        onOpenPaywall,
                        leading = { Icon(painterResource(R.drawable.ic_lucide_crown), contentDescription = null, Modifier.size(18.dp)) },
                    )
                }
                WeatherCardState.Loading -> {
                    Text("Memuat prakiraan cuaca Open-Meteo…", style = MaterialTheme.typography.bodySmall, color = colors.textSecondary)
                    HiqeoSkeleton(rows = 2, rowHeight = 20.dp)
                }
                is WeatherCardState.Error -> {
                    Text(state.message, style = MaterialTheme.typography.bodySmall, color = colors.warningText)
                    HiqeoButton("Coba lagi", onRetry, variant = HiqeoButtonVariant.Secondary)
                }
                is WeatherCardState.Loaded -> {
                    val forecast = state.result.forecast
                    val nowLocal = remember(state.result) { LocalDateTime.now() }
                    val nowUtc = remember(state.result) { Instant.now() }
                    val current = remember(forecast, nowLocal) { forecast.currentSummaryAt(nowLocal) }
                    val warnings = remember(forecast, nowLocal) { forecast.warningsAt(nowLocal) }

                    val summitLabel = forecast.summitElevationM?.let { "Puncak ${it.roundToInt()} mdpl" } ?: "Puncak"
                    Row(verticalAlignment = Alignment.Bottom) {
                        Text("${current.summitTemperatureC.roundToInt()}°C", style = MaterialTheme.typography.displaySmall.tabular())
                        Spacer(Modifier.width(HiqeoSpacing.md))
                        Column(Modifier.padding(bottom = 6.dp)) {
                            Text(current.condition.label, style = MaterialTheme.typography.titleSmall)
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Icon(painterResource(R.drawable.ic_lucide_droplets), contentDescription = null, Modifier.size(14.dp), tint = colors.textSecondary)
                                Spacer(Modifier.width(4.dp))
                                Text("Hujan ${current.rainPercent}%", style = MaterialTheme.typography.labelMedium, color = colors.textSecondary)
                            }
                        }
                    }
                    val details = buildList {
                        add(summitLabel)
                        current.basecampTemperatureC?.let { add("Basecamp ${it.roundToInt()}°C") }
                        current.windSpeedKmh?.let { add("Angin ${it.roundToInt()} km/jam") }
                        current.uvIndex?.takeIf { it > 0 }?.let { add("UV ${String.format(Locale.ROOT, "%.1f", it).replace('.', ',')}") }
                    }
                    Text(details.joinToString(" · "), style = MaterialTheme.typography.bodySmall, color = colors.textSecondary)

                    if (forecast.days.size > 1) {
                        val upcomingCount = minOf(3, forecast.days.size)
                        for (i in 1 until upcomingCount) {
                            val daySummary = forecast.daySummaryAt(i, nowLocal)
                            val dateLabel = forecast.days[i].dateLocal.format(DAY_FORMAT)
                            OpenCanvasDivider()
                            Row(Modifier.fillMaxWidth().padding(vertical = 2.dp), verticalAlignment = Alignment.CenterVertically) {
                                Text(dateLabel, Modifier.weight(1f), style = MaterialTheme.typography.bodySmall, color = colors.textSecondary)
                                Text(daySummary.condition.label, style = MaterialTheme.typography.bodySmall)
                                Spacer(Modifier.width(HiqeoSpacing.md))
                                Text("${daySummary.summitTemperatureC.roundToInt()}°C · ${daySummary.rainPercent}%", style = MaterialTheme.typography.labelLarge.tabular())
                            }
                        }
                    }

                    warnings.forEach { alert ->
                        val tone = if (alert.severity == WeatherAlertSeverity.High) MaterialTheme.colorScheme.error else colors.warningText
                        Row(
                            Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(tone.copy(alpha = 0.10f)).padding(10.dp),
                            verticalAlignment = Alignment.Top,
                        ) {
                            Icon(painterResource(R.drawable.ic_lucide_triangle_alert), contentDescription = null, Modifier.size(16.dp), tint = tone)
                            Spacer(Modifier.width(8.dp))
                            Text("${alert.title}: ${alert.message}", style = MaterialTheme.typography.bodySmall, color = tone)
                        }
                    }

                    val ageLabel = formatRelativeUpdatedAgo(state.result.savedAtUtc, nowUtc)
                    val cacheNote = if (state.result.fromCache) " · dari cache" else ""
                    Text("${forecast.source} · $ageLabel$cacheNote", style = MaterialTheme.typography.labelSmall, color = colors.textSecondary)
                }
            }
        }
    }
}
