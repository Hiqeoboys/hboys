package id.nama.hiqeo.feature.weather.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import id.nama.hiqeo.feature.weather.data.RouteWeatherResult
import id.nama.hiqeo.feature.weather.domain.WeatherAlertSeverity
import id.nama.hiqeo.feature.weather.domain.formatRelativeUpdatedAgo
import id.nama.hiqeo.ui.glass.GlassSurface
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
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
    GlassSurface(modifier.fillMaxWidth()) {
        Column(Modifier.padding(HiqeoSpacing.xl), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                Text("Cuaca Jalur", style = MaterialTheme.typography.titleMedium)
                if (state is WeatherCardState.Loaded) {
                    TextButton(onClick = onRefresh) { Text("Segarkan") }
                }
            }
            when (state) {
                WeatherCardState.Locked -> {
                    Text(
                        "Prakiraan suhu puncak (lapse rate −0,65°C/100 m), peluang hujan jam pendakian, dan peringatan hipotermia/angin tersedia di Hiqeo Plus.",
                        style = MaterialTheme.typography.bodySmall,
                        color = colors.textSecondary,
                    )
                    Button(onClick = onOpenPaywall, modifier = Modifier.fillMaxWidth()) { Text("Buka Hiqeo Plus") }
                }
                WeatherCardState.Loading -> {
                    Text("Memuat prakiraan cuaca Open-Meteo…", style = MaterialTheme.typography.bodySmall, color = colors.textSecondary)
                }
                is WeatherCardState.Error -> {
                    Text(state.message, style = MaterialTheme.typography.bodySmall, color = colors.warningText)
                    OutlinedButton(onClick = onRetry, modifier = Modifier.fillMaxWidth()) { Text("Coba lagi") }
                }
                is WeatherCardState.Loaded -> {
                    val forecast = state.result.forecast
                    val nowLocal = remember(state.result) { LocalDateTime.now() }
                    val nowUtc = remember(state.result) { Instant.now() }
                    val current = remember(forecast, nowLocal) { forecast.currentSummaryAt(nowLocal) }
                    val warnings = remember(forecast, nowLocal) { forecast.warningsAt(nowLocal) }

                    val summitLabel = forecast.summitElevationM?.let { "Puncak ${it.roundToInt()} mdpl" } ?: "Puncak"
                    Text(
                        "${current.summitTemperatureC.roundToInt()}°C · ${current.condition.label} · Hujan ${current.rainPercent}%",
                        style = MaterialTheme.typography.titleLarge,
                    )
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
                            Text(
                                "$dateLabel: ${daySummary.summitTemperatureC.roundToInt()}°C · ${daySummary.condition.label} · Hujan ${daySummary.rainPercent}%",
                                style = MaterialTheme.typography.bodySmall,
                            )
                        }
                    }

                    warnings.forEach { alert ->
                        Text(
                            "! ${alert.title}: ${alert.message}",
                            style = MaterialTheme.typography.bodySmall,
                            color = if (alert.severity == WeatherAlertSeverity.High) MaterialTheme.colorScheme.error else colors.warningText,
                        )
                    }

                    val ageLabel = formatRelativeUpdatedAgo(state.result.savedAtUtc, nowUtc)
                    val cacheNote = if (state.result.fromCache) " · dari cache" else ""
                    Text("${forecast.source} · $ageLabel$cacheNote", style = MaterialTheme.typography.labelSmall, color = colors.textSecondary)
                }
            }
        }
    }
}
