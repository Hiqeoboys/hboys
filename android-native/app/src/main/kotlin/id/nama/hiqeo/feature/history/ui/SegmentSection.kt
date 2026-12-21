package id.nama.hiqeo.feature.history.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import id.nama.hiqeo.feature.history.domain.TrailComparisonGroup
import id.nama.hiqeo.feature.tracking.domain.formatDistanceValue
import id.nama.hiqeo.feature.tracking.domain.formatElevationValue
import id.nama.hiqeo.feature.tracking.domain.formatPaceValue
import id.nama.hiqeo.feature.tracking.domain.formatTimer
import id.nama.hiqeo.ui.glass.GlassSurface
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import kotlin.math.roundToInt

/** Rincian segmen jalur untuk satu sesi riwayat (K9: tanpa perbandingan antar sesi). */
@Composable
fun SegmentSection(group: TrailComparisonGroup, modifier: Modifier = Modifier) {
    if (group.segments.isEmpty()) return
    val colors = LocalHiqeoColors.current
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
        Text("Segmen jalur", style = MaterialTheme.typography.titleMedium)
        if (group.segments.all { it.latest.isEstimatedFromSummary }) {
            Text(
                "Estimasi dari ringkasan sesi (titik GPS tidak lengkap).",
                style = MaterialTheme.typography.bodySmall,
                color = colors.textSecondary,
            )
        }
        group.segments.forEach { row ->
            val m = row.latest
            val badge = when (row.index) {
                group.hardestSegmentIndex -> "Terberat"
                group.mostStableSegmentIndex -> "Paling stabil"
                else -> null
            }
            GlassSurface(Modifier.fillMaxWidth()) {
                Column(Modifier.padding(HiqeoSpacing.lg), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.xs)) {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                        Text(row.label, style = MaterialTheme.typography.titleSmall, modifier = Modifier.weight(1f))
                        badge?.let {
                            Text(
                                it,
                                style = MaterialTheme.typography.labelSmall,
                                color = if (row.index == group.hardestSegmentIndex) colors.warningText else colors.successText,
                            )
                        }
                    }
                    Text(
                        "${formatDistanceValue(m.distanceM)} km · ↑${formatElevationValue(m.elevationGainM)} m · ↓${formatElevationValue(m.elevationLossM)} m · ${formatTimer(m.durationSeconds)}",
                        style = MaterialTheme.typography.bodySmall,
                    )
                    val speedParts = buildList {
                        add("Pace ${formatPaceValue(m.paceSecondsPerKm)} /km")
                        m.vamMPerHour?.let { add("VAM ${it.roundToInt()} m/jam") }
                    }
                    Text(speedParts.joinToString(" · "), style = MaterialTheme.typography.bodySmall, color = colors.textSecondary)
                }
            }
        }
    }
}
