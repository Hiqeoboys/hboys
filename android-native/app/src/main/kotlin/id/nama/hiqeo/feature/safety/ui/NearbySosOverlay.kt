package id.nama.hiqeo.feature.safety.ui

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.R
import id.nama.hiqeo.core.push.SosAlert
import id.nama.hiqeo.core.push.TYPE_SOS
import id.nama.hiqeo.feature.safety.domain.formatNearbySosDistance
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoButtonPair
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.theme.HiqeoSpacing

/** Overlay Compose dalam aplikasi untuk push SOS saat aplikasi di depan (tanpa SYSTEM_ALERT_WINDOW). */
@Composable
fun NearbySosOverlay(alert: SosAlert, onDismiss: () -> Unit, modifier: Modifier = Modifier) {
    val context = LocalContext.current
    Box(modifier.fillMaxWidth().safeDrawingPadding().padding(HiqeoSpacing.md).hiqeoContentWidth().semantics { paneTitle = alert.title }) {
        GradientCard(MeshPalette.CrimsonBeacon, Modifier.fillMaxWidth(), radius = 26.dp, padding = PaddingValues(18.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(painterResource(R.drawable.ic_lucide_siren), contentDescription = null, Modifier.size(24.dp), tint = MeshInk.primary)
                Spacer(Modifier.width(10.dp))
                Text(
                    alert.title,
                    Modifier.weight(1f).semantics { liveRegion = LiveRegionMode.Assertive },
                    style = MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.ExtraBold),
                    color = MeshInk.primary,
                )
            }
            Spacer(Modifier.height(6.dp))
            Text(alert.body, style = MaterialTheme.typography.bodyMedium, color = MeshInk.primary)
            val details = listOfNotNull(
                alert.senderName?.let { "Pengirim: $it" },
                alert.mountainName?.let { "Lokasi: $it" },
                alert.distanceM?.takeIf { alert.type != TYPE_SOS }?.let { "Jarak: ${formatNearbySosDistance(it)}" },
                alert.batteryPct?.let { "Baterai: $it%" },
                alert.timeHhmm?.let { "Pukul $it" },
            )
            if (details.isNotEmpty()) {
                Spacer(Modifier.height(6.dp))
                Text(details.joinToString(" · "), style = MaterialTheme.typography.bodySmall, color = MeshInk.secondary)
            }
            Spacer(Modifier.height(14.dp))
            val lat = alert.lat
            val lon = alert.lon
            if (lat != null && lon != null) {
                HiqeoButtonPair("Tutup", onDismiss, "Buka di Maps", { context.openMaps(lat, lon) }, leftVariant = HiqeoButtonVariant.Inverse)
            } else {
                HiqeoButton("Tutup", onDismiss, variant = HiqeoButtonVariant.Inverse)
            }
        }
    }
}
