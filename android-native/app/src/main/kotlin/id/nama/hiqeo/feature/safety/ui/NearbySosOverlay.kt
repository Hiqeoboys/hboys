package id.nama.hiqeo.feature.safety.ui

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import id.nama.hiqeo.R
import id.nama.hiqeo.core.push.SosAlert
import id.nama.hiqeo.core.push.TYPE_SOS
import id.nama.hiqeo.feature.safety.domain.SosFix
import id.nama.hiqeo.feature.safety.domain.formatNearbySosDistance
import id.nama.hiqeo.feature.safety.domain.formatSosCoordinatesForCopy
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoButtonPair
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular

/**
 * Peringatan push SOS saat aplikasi di depan (tanpa SYSTEM_ALERT_WINDOW). Berupa jendela dialog, jadi tampil di atas dialog
 * lain dan fokus pembaca layar tidak bocor ke belakang. Ketuk luar tidak menutupnya: peringatan muncul mendadak dan mudah
 * tersapu sentuhan yang sedang berjalan.
 */
@Composable
fun NearbySosOverlay(alert: SosAlert, onDismiss: () -> Unit) {
    val context = LocalContext.current
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    val copier = rememberCoordinateCopier()
    val personal = alert.type == TYPE_SOS
    LaunchedEffect(alert.sosId) { haptic.performHapticFeedback(HapticFeedbackType.LongPress) }
    Dialog(onDismiss, DialogProperties(dismissOnClickOutside = false, usePlatformDefaultWidth = false)) {
        val shape = RoundedCornerShape(28.dp)
        Column(
            Modifier.padding(16.dp).widthIn(max = 420.dp).fillMaxWidth().clip(shape).background(c.surface).verticalScroll(rememberScrollState()).padding(12.dp),
        ) {
            GradientCard(MeshPalette.CrimsonBeacon, Modifier.fillMaxWidth(), radius = 20.dp, padding = PaddingValues(16.dp), glowIntensity = 0f) {
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(44.dp).background(SOS_MAROON, CircleShape), contentAlignment = Alignment.Center) {
                        Icon(painterResource(R.drawable.ic_lucide_siren), contentDescription = null, Modifier.size(22.dp), tint = Color.White)
                    }
                    Column(Modifier.weight(1f).semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Assertive }) {
                        Text(
                            if (personal) "SOS kontak darurat" else "SOS pendaki sekitar",
                            Modifier.semantics { heading() },
                            style = MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.ExtraBold),
                            color = MeshInk.primary,
                        )
                        Text(
                            if (personal) alert.senderName ?: "Kontak darurat terdaftar" else "Peringatan radius 5 km",
                            style = MaterialTheme.typography.bodyMedium,
                            color = MeshInk.secondary,
                        )
                    }
                }
                Spacer(Modifier.height(10.dp))
                Text(alert.body, style = MaterialTheme.typography.bodyMedium, color = MeshInk.primary)
            }
            Column(Modifier.padding(horizontal = 6.dp, vertical = 10.dp)) {
                alert.distanceM?.let { DetailRow(R.drawable.ic_lucide_navigation, "Jarak darimu", formatNearbySosDistance(it)) }
                alert.timeHhmm?.let { DetailRow(R.drawable.ic_lucide_clock, "Waktu SOS", it) }
                alert.senderName?.takeUnless { personal }?.let { DetailRow(R.drawable.ic_lucide_user, "Pengirim", it) }
                alert.mountainName?.let { DetailRow(R.drawable.ic_lucide_mountain, "Area", it) }
                alert.batteryPct?.let { DetailRow(R.drawable.ic_lucide_battery, "Sisa baterai", "$it%", warning = it <= LOW_BATTERY_PCT) }
            }
            val lat = alert.lat
            val lon = alert.lon
            if (lat != null && lon != null) {
                CoordinateBox(lat, lon, c.secondary, c.textPrimary)
                Spacer(Modifier.height(12.dp))
                HiqeoButtonPair(
                    if (copier.copied) "Tersalin" else "Salin lokasi",
                    { copier.copy(formatSosCoordinatesForCopy(SosFix(lat, lon), alert.mountainName)) },
                    "Buka di Maps",
                    { context.openMaps(lat, lon) },
                )
            } else {
                DetailRow(R.drawable.ic_lucide_map_pin_off, "Koordinat", "Belum tersedia", Modifier.padding(horizontal = 6.dp))
            }
            Spacer(Modifier.height(10.dp))
            HiqeoButton("Tutup", onDismiss, variant = HiqeoButtonVariant.Secondary)
        }
    }
}

@Composable
private fun DetailRow(@DrawableRes icon: Int, label: String, value: String, modifier: Modifier = Modifier, warning: Boolean = false) {
    val c = LocalHiqeoColors.current
    Row(
        modifier.fillMaxWidth().heightIn(min = 40.dp).semantics(mergeDescendants = true) {},
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(painterResource(icon), contentDescription = null, Modifier.size(18.dp), tint = c.textSecondary)
        Text(label, style = hiqeoText(13.5), color = c.textSecondary)
        Text(value, Modifier.weight(1f), style = hiqeoText(15.0, FontWeight.Bold).tabular(), color = if (warning) c.warningText else c.textPrimary, textAlign = TextAlign.End)
    }
}

private const val LOW_BATTERY_PCT = 20
