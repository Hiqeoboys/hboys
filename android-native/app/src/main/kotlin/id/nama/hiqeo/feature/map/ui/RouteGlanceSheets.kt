package id.nama.hiqeo.feature.map.ui

import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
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
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.R
import id.nama.hiqeo.core.format.formatClock
import id.nama.hiqeo.core.format.formatDecimal
import id.nama.hiqeo.core.format.formatDurationShort
import id.nama.hiqeo.core.format.formatTemperature
import id.nama.hiqeo.core.format.groupDigits
import id.nama.hiqeo.feature.preparation.domain.HikingPlanEstimate
import id.nama.hiqeo.feature.trails.domain.TrackRoute
import id.nama.hiqeo.feature.weather.domain.postsForDay
import id.nama.hiqeo.feature.weather.domain.weatherPosts
import id.nama.hiqeo.ui.components.GlassSheetPanel
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.SheetHandle
import id.nama.hiqeo.ui.components.SkeletonBlock
import id.nama.hiqeo.ui.components.SkeletonLines
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
import java.time.LocalDateTime
import kotlin.math.roundToInt

// Sheet ringkas "Cuaca Rute" dan "Estimasi" di Detail Gunung (mountain_detail_page.dart).

@Composable
private fun BoxScope.GlanceSheet(title: String, subtitle: String, actionLabel: String, onAction: () -> Unit, content: @Composable ColumnScope.() -> Unit) {
    val c = LocalHiqeoColors.current
    GlassSheetPanel(Modifier.padding(horizontal = 12.dp).navigationBarsPadding().padding(bottom = 12.dp)) {
        Column(Modifier.fillMaxWidth().padding(start = 20.dp, top = 12.dp, end = 20.dp, bottom = 20.dp)) {
            SheetHandle(Modifier.align(Alignment.CenterHorizontally))
            Spacer(Modifier.height(14.dp))
            Text(title, Modifier.semantics { heading() }, style = MaterialTheme.typography.headlineSmall)
            Spacer(Modifier.height(4.dp))
            Text(subtitle, style = MaterialTheme.typography.bodySmall, color = c.textSecondary)
            Spacer(Modifier.height(14.dp))
            // Hanya daftar yang bergulir, jadi tombol di bawah selalu terlihat.
            Column(Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()), content = content)
            Spacer(Modifier.height(14.dp))
            HiqeoButton(actionLabel, onAction)
        }
    }
}

@Composable
internal fun BoxScope.WeatherGlanceSheet(routeName: String, weather: WeatherGlance, route: TrackRoute?, onOpenFull: () -> Unit) {
    val c = LocalHiqeoColors.current
    GlanceSheet("Cuaca Rute per Pos", routeName, "Buka Prakiraan Lengkap", onOpenFull) {
        when (weather) {
            WeatherGlance.Loading -> HiqeoSkeleton {
                SkeletonBlock(Modifier.fillMaxWidth().height(44.dp), 14.dp)
                repeat(3) { SkeletonLines() }
            }
            WeatherGlance.Unavailable -> HiqeoStateView(
                R.drawable.ic_material_cloud_off,
                "Prakiraan belum tersimpan",
                "Buka prakiraan lengkap saat ada internet. Setelah itu cuaca per pos bisa dilihat tanpa sinyal.",
            )
            is WeatherGlance.Ready -> {
                val forecast = weather.forecast
                val now = LocalDateTime.now()
                val current = forecast.currentSummaryAt(now)
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text("Puncak · ${current.condition.label}", style = MaterialTheme.typography.bodySmall, color = c.textSecondary)
                        Text(formatTemperature(current.summitTemperatureC), style = MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.ExtraBold).tabular())
                    }
                    Spacer(Modifier.width(12.dp))
                    Column(horizontalAlignment = Alignment.End) {
                        Text("Peluang hujan ${current.rainPercent}%", style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.Bold).tabular())
                        current.windSpeedKmh?.let { Text("Angin ${it.roundToInt()} km/jam", style = MaterialTheme.typography.bodySmall.tabular(), color = c.textSecondary) }
                    }
                }
                val posts = forecast.postsForDay(0, now, weatherPosts(route, route?.startPoint?.ele ?: forecast.basecampElevationM ?: 0.0, forecast.summitElevationM ?: 0.0))
                Spacer(Modifier.height(10.dp))
                posts.forEach { post ->
                    OpenCanvasDivider(verticalSpacing = 0.dp)
                    GlanceRow(
                        post.name, bold = true,
                        note = "${groupDigits(post.altitudeM.roundToInt())} mdpl · ${post.condition.label}",
                        value = formatTemperature(post.temperatureC),
                        detail = "Hujan ${post.rainPercent}%",
                    )
                }
            }
        }
    }
}

@Composable
internal fun BoxScope.EstimateGlanceSheet(plan: HikingPlanEstimate, onOpenFull: () -> Unit) {
    val c = LocalHiqeoColors.current
    GlanceSheet(
        "Estimasi Waktu & Logistik",
        "Kecepatan ${plan.pace.label} · Beban ${plan.load.label} · Mulai ${formatClock(plan.startLocal)} ${plan.timeZoneLabel}",
        "Atur Kecepatan & Logistik",
        onOpenFull,
    ) {
        Row(Modifier.fillMaxWidth()) {
            listOf(
                "Total PP" to formatDurationShort(plan.totalRoundTrip.seconds),
                "Air minimal" to "${formatDecimal(plan.waterLiters)} L",
                "Energi" to "${groupDigits(plan.caloriesKcal)} kkal",
            ).forEach { (label, value) ->
                Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}) {
                    Text(label, style = hiqeoText(12.0, FontWeight.Medium, height = 1.35), color = c.textSecondary)
                    Text(value, style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.ExtraBold).tabular())
                }
            }
        }
        Spacer(Modifier.height(12.dp))
        plan.postEtas.forEach { post ->
            OpenCanvasDivider(verticalSpacing = 0.dp)
            GlanceRow(post.name, bold = post.isSummit, note = post.note, value = formatClock(post.etaLocal), detail = "${groupDigits(post.elevationM.roundToInt())} mdpl")
        }
    }
}

@Composable
private fun GlanceRow(name: String, bold: Boolean, note: String?, value: String, detail: String) {
    val c = LocalHiqeoColors.current
    val small = hiqeoText(12.0, height = 1.4).tabular()
    Row(Modifier.fillMaxWidth().padding(vertical = 10.dp).semantics(mergeDescendants = true) {}, verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(name, style = MaterialTheme.typography.titleSmall.copy(fontWeight = if (bold) FontWeight.ExtraBold else FontWeight.Bold))
            if (note != null) Text(note, style = small, color = c.textSecondary)
        }
        Spacer(Modifier.width(12.dp))
        Column(horizontalAlignment = Alignment.End) {
            Text(value, style = MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.ExtraBold).tabular())
            Text(detail, style = small, color = c.textSecondary)
        }
    }
}
