package id.nama.hiqeo.feature.history.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.history.domain.TrailComparisonGroup
import id.nama.hiqeo.feature.history.domain.TrailSegmentMetric
import id.nama.hiqeo.feature.tracking.domain.formatDistanceValue
import id.nama.hiqeo.feature.tracking.domain.formatElevationValue
import id.nama.hiqeo.feature.tracking.domain.formatPaceValue
import id.nama.hiqeo.feature.tracking.domain.formatTimer
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular

/** Rincian segmen jalur untuk satu sesi riwayat (K9: tanpa perbandingan antar sesi). */
@Composable
fun SegmentSection(group: TrailComparisonGroup, modifier: Modifier = Modifier) {
    if (group.segments.isEmpty()) return
    val colors = LocalHiqeoColors.current
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
        Text("Segmen jalur", Modifier.semantics { heading() }, style = HISTORY_SECTION_TITLE, color = colors.textPrimary)
        if (group.segments.all { it.latest.isEstimatedFromSummary }) {
            Text(
                "Estimasi dari ringkasan sesi (titik GPS tidak lengkap).",
                style = MaterialTheme.typography.bodySmall,
                color = colors.textSecondary,
            )
        }
        group.segments.forEachIndexed { i, row ->
            if (i > 0) OpenCanvasDivider()
            val m = row.latest
            val hardest = row.index == group.hardestSegmentIndex
            val badge = when (row.index) {
                group.hardestSegmentIndex -> "Terberat"
                group.mostStableSegmentIndex -> "Paling stabil"
                else -> null
            }
            // Open Canvas: baris langsung di atas latar, dipisah divider.
            Column(Modifier.fillMaxWidth().padding(vertical = 6.dp).semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.xs)) {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Icon(painterResource(R.drawable.ic_lucide_milestone), contentDescription = null, Modifier.size(16.dp), tint = colors.textSecondary)
                    Spacer(Modifier.width(8.dp))
                    Text(row.label, style = MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.Bold), modifier = Modifier.weight(1f))
                    badge?.let {
                        val tone = if (hardest) colors.warningText else colors.successText
                        Text(
                            it,
                            Modifier.clip(CircleShape).background(tone.copy(alpha = 0.12f)).padding(horizontal = 10.dp, vertical = 4.dp),
                            style = MaterialTheme.typography.labelSmall,
                            color = tone,
                        )
                    }
                }
                // Kolom sama lebar, jadi angka tiap segmen sejajar dan mudah dibandingkan ke bawah.
                val columns = if (LocalDensity.current.fontScale > 1.3f) 2 else 3
                segmentMetrics(m).chunked(columns).forEach { cells ->
                    Row(Modifier.fillMaxWidth().padding(top = 6.dp), Arrangement.spacedBy(12.dp)) {
                        cells.forEach { (label, value) -> Box(Modifier.weight(1f)) { SegmentMetricCell(label, value) } }
                        repeat(columns - cells.size) { Spacer(Modifier.weight(1f)) }
                    }
                }
            }
        }
    }
}

@Composable
private fun SegmentMetricCell(label: String, value: String) {
    val c = LocalHiqeoColors.current
    Column {
        Text(label, style = hiqeoText(11.5, FontWeight.Medium, height = 1.35), color = c.textSecondary)
        Text(value, Modifier.padding(top = 2.dp), style = hiqeoText(14.0, FontWeight.Bold, height = 1.3).tabular(), color = c.textPrimary)
    }
}

/** Angka per segmen; pace dan VAM hanya bila datanya ada. */
internal fun segmentMetrics(m: TrailSegmentMetric): List<Pair<String, String>> = buildList {
    add("Jarak" to "${formatDistanceValue(m.distanceM)} km")
    add("Naik" to "${formatElevationValue(m.elevationGainM)} m")
    add("Turun" to "${formatElevationValue(m.elevationLossM)} m")
    add("Durasi" to formatTimer(m.durationSeconds))
    m.paceSecondsPerKm?.let { add("Pace" to "${formatPaceValue(it)} /km") }
    m.vamMPerHour?.let { add("VAM" to "${formatElevationValue(it)} m/jam") }
}
