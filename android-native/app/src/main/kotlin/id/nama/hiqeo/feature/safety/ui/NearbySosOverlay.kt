package id.nama.hiqeo.feature.safety.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.semantics
import id.nama.hiqeo.core.push.SosAlert
import id.nama.hiqeo.core.push.TYPE_SOS
import id.nama.hiqeo.feature.safety.domain.formatNearbySosDistance
import id.nama.hiqeo.ui.glass.GlassSurface
import id.nama.hiqeo.ui.theme.HiqeoSpacing

/** Overlay Compose dalam aplikasi untuk push SOS saat aplikasi di depan (tanpa SYSTEM_ALERT_WINDOW). */
@Composable
fun NearbySosOverlay(alert: SosAlert, onDismiss: () -> Unit, modifier: Modifier = Modifier) {
    val context = LocalContext.current
    GlassSurface(modifier.fillMaxWidth().safeDrawingPadding().padding(HiqeoSpacing.lg).semantics { paneTitle = alert.title }) {
        Column(Modifier.padding(HiqeoSpacing.lg), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
            Text(
                alert.title,
                style = MaterialTheme.typography.titleLarge,
                color = MaterialTheme.colorScheme.error,
                modifier = Modifier.semantics { liveRegion = LiveRegionMode.Assertive },
            )
            Text(alert.body, style = MaterialTheme.typography.bodyMedium)
            val details = listOfNotNull(
                alert.senderName?.let { "Pengirim: $it" },
                alert.mountainName?.let { "Lokasi: $it" },
                alert.distanceM?.takeIf { alert.type != TYPE_SOS }?.let { "Jarak: ${formatNearbySosDistance(it)}" },
                alert.batteryPct?.let { "Baterai: $it%" },
                alert.timeHhmm?.let { "Pukul $it" },
            )
            if (details.isNotEmpty()) Text(details.joinToString(" · "), style = MaterialTheme.typography.bodySmall)
            Row(horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
                val lat = alert.lat
                val lon = alert.lon
                if (lat != null && lon != null) {
                    Button(
                        onClick = { context.openMaps(lat, lon) },
                        colors = ButtonDefaults.buttonColors(containerColor = MaterialTheme.colorScheme.error),
                    ) { Text("Buka di Maps") }
                }
                OutlinedButton(onClick = onDismiss) { Text("Tutup") }
            }
        }
    }
}
