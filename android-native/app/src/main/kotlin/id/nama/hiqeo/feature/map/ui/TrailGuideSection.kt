package id.nama.hiqeo.feature.map.ui

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import androidx.annotation.DrawableRes
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.VerticalDivider
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import id.nama.hiqeo.R
import id.nama.hiqeo.core.format.groupDigits
import id.nama.hiqeo.core.network.dto.TrailGuideDto
import id.nama.hiqeo.feature.trails.domain.TrackRoute
import id.nama.hiqeo.feature.trails.domain.extractOrderedWaypointNames
import id.nama.hiqeo.ui.components.LocalHiqeoSnackbar
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.insetBorder
import id.nama.hiqeo.ui.components.pressFeedback
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.accentTeal
import id.nama.hiqeo.ui.theme.analytics
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
import kotlin.math.roundToInt
import kotlinx.coroutines.launch

/** Overline bagian Detail Gunung: 12 sp ExtraBold, letter-spacing 1,1. */
internal val SectionLabel: TextStyle = hiqeoText(12.0, FontWeight.ExtraBold, height = 1.3, spacing = 1.1)

/** Label kolom dan subbagian; Flutter memakai 10-10,5 sp, dinaikkan ke 11 sp agar terbaca. */
private val FieldLabel: TextStyle = hiqeoText(11.0, FontWeight.Bold, height = 1.3, spacing = 0.9)

/**
 * Port `mountain_trail_guide_card.dart`: INFORMASI JALUR sebagai bagian Open Canvas. [guide] null berarti server belum
 * punya data jalur ini, jadi status, pemandu, dan tiket ditulis "Belum ada data", bukan ditebak.
 */
@Composable
internal fun TrailGuideSection(guide: TrailGuideDto?, route: TrackRoute?, gainM: Double, modifier: Modifier = Modifier) {
    val c = LocalHiqeoColors.current
    Column(modifier.fillMaxWidth()) {
        Row(Modifier.fillMaxWidth().heightIn(min = 28.dp), verticalAlignment = Alignment.CenterVertically) {
            Text("INFORMASI JALUR", Modifier.weight(1f).semantics { heading() }, style = SectionLabel, color = c.textSecondary)
            if (guide != null) TrailStatusBadge(guide.trailStatus)
        }
        val note = guide?.trailStatusNote?.trim().orEmpty()
        if (note.isNotEmpty()) {
            Row(Modifier.padding(top = 14.dp)) {
                Box(Modifier.padding(top = 6.dp).size(7.dp).background(trailStatus(guide?.trailStatus).second, CircleShape))
                Spacer(Modifier.width(10.dp))
                Text(note, style = hiqeoText(13.0, FontWeight.Bold, height = 1.45))
            }
        }
        MetadataStrip(guide, gainM, Modifier.padding(vertical = 18.dp))
        guide?.htmEstimate?.let(::normalizeHtmEstimate)?.takeIf { it.isNotEmpty() }?.let { price ->
            Section("ESTIMASI HTM") {
                Text(price, Modifier.padding(top = 6.dp), style = hiqeoText(22.0, FontWeight.ExtraBold, height = 1.2, spacing = -0.4).tabular())
                Text("Estimasi, dapat berubah sewaktu-waktu", Modifier.padding(top = 3.dp), style = hiqeoText(12.0, height = 1.4), color = c.textSecondary)
                guide.htmNote?.trim()?.takeIf { it.isNotEmpty() }?.let { Text(it, Modifier.padding(top = 8.dp), style = hiqeoText(12.5, height = 1.45), color = c.textSecondary) }
                safeBookingUrl(guide.bookingUrl)?.let { BookingButton(bookingLabel(guide.bookingLabel), it) }
            }
        } ?: safeBookingUrl(guide?.bookingUrl)?.let { Section("TIKET RESMI") { BookingButton(bookingLabel(guide?.bookingLabel), it) } }
        val requirements = guide?.requirements.orEmpty().map(String::trim).filter(String::isNotEmpty)
        if (requirements.isNotEmpty()) {
            Section("SYARAT UTAMA") {
                FlowRow(Modifier.padding(top = 10.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    requirements.forEach {
                        Text(it, Modifier.insetBorder(0.9.dp, c.hairline, CircleShape).padding(horizontal = 11.dp, vertical = 6.dp), style = hiqeoText(12.5, FontWeight.Bold, height = 1.35))
                    }
                }
            }
        }
        val conditions = listOfNotNull(
            guide?.waterSourceInfo?.trim()?.takeIf { it.isNotEmpty() }?.let { Condition(R.drawable.ic_lucide_droplets, c.accentTeal, "Sumber Air", it) },
            guide?.facilitiesInfo?.trim()?.takeIf { it.isNotEmpty() }?.let { Condition(R.drawable.ic_lucide_tent, c.textPrimary, "Fasilitas & Basecamp", it) },
            guide?.safetyNotes?.trim()?.takeIf { it.isNotEmpty() }?.let { Condition(R.drawable.ic_lucide_triangle_alert, c.warningText, "Catatan Keselamatan", it) },
        )
        if (conditions.isNotEmpty()) {
            Section("KONDISI LAPANGAN") {
                Column(Modifier.padding(top = 12.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) { conditions.forEach { ConditionRow(it) } }
            }
        }
        OpenCanvasDivider(verticalSpacing = 0.dp)
        StopList(guide?.waypointNames?.filter { it.isNotBlank() }?.takeIf { it.isNotEmpty() } ?: route?.let(::extractOrderedWaypointNames).orEmpty(), guide?.waterSourceInfo, route)
        OpenCanvasDivider(verticalSpacing = 0.dp)
        VerificationFooter(guide?.verifiedAt)
    }
}

/** Garis rambut, label, lalu isi; ritme tegak 18 dp. */
@Composable
private fun Section(label: String, content: @Composable () -> Unit) {
    OpenCanvasDivider(verticalSpacing = 0.dp)
    Column(Modifier.fillMaxWidth().padding(vertical = 18.dp)) {
        Text(label, Modifier.semantics { heading() }, style = FieldLabel, color = LocalHiqeoColors.current.textSecondary)
        content()
    }
}

@Composable
private fun trailStatus(status: String?): Pair<String, Color> {
    val c = LocalHiqeoColors.current
    return when (status) {
        "closed" -> "Jalur Tutup" to c.warning
        "restricted" -> "Terbatas" to c.analytics.zoneClimb
        else -> "Jalur Buka" to c.success
    }
}

@Composable
private fun TrailStatusBadge(status: String) {
    val (label, color) = trailStatus(status)
    Row(
        Modifier
            .background(color.copy(alpha = if (LocalHiqeoColors.current.isDark) 0.14f else 0.10f), CircleShape)
            .insetBorder(1.dp, color.copy(alpha = 0.35f), CircleShape)
            .padding(horizontal = 10.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(7.dp).background(color, CircleShape))
        Spacer(Modifier.width(6.dp))
        Text(label, style = hiqeoText(12.0, FontWeight.Bold, height = 1.35))
    }
}

/** Tiga kolom dengan baris label dan nilai yang sejajar (di Flutter kolom TINGKAT turun sendiri). */
@Composable
private fun MetadataStrip(guide: TrailGuideDto?, gainM: Double, modifier: Modifier = Modifier) {
    val c = LocalHiqeoColors.current
    val bars = difficultyBars(guide, gainM)
    val value = hiqeoText(13.0, FontWeight.ExtraBold, height = 1.3)
    Row(modifier.fillMaxWidth().height(IntrinsicSize.Min)) {
        MetaColumn("TINGKAT", Modifier.weight(11f).semantics(mergeDescendants = true) {}) {
            SignalBars(bars)
            Spacer(Modifier.width(8.dp))
            Text(difficultyLabel(bars), style = value)
        }
        MetaDivider()
        MetaColumn("PEMANDU", Modifier.weight(10f).semantics(mergeDescendants = true) {}) {
            val label = guidePolicyLabel(guide?.guidePolicy)
            Text(label ?: "Belum ada data", style = value, color = if (label == null) c.textSecondary else c.textPrimary)
        }
        MetaDivider()
        MetaColumn("TIKET", Modifier.weight(9f).semantics(mergeDescendants = true) {}) {
            val label = ticketLabel(guide?.bookingType)
            Text(label ?: "Belum ada data", style = value, color = if (label == null) c.textSecondary else c.textPrimary)
        }
    }
}

@Composable
private fun MetaDivider() = VerticalDivider(Modifier.padding(horizontal = 9.dp).fillMaxHeight(), thickness = 0.75.dp, color = LocalHiqeoColors.current.hairline)

@Composable
private fun MetaColumn(label: String, modifier: Modifier, value: @Composable () -> Unit) {
    Column(modifier) {
        Text(label, style = FieldLabel, color = LocalHiqeoColors.current.textSecondary, maxLines = 1)
        Spacer(Modifier.height(6.dp))
        Row(Modifier.heightIn(min = 18.dp), verticalAlignment = Alignment.CenterVertically) { value() }
    }
}

/** Empat batang tinggi 6/9/12/15 dp, lebar 3,5 dp. */
@Composable
private fun SignalBars(active: Int) {
    val c = LocalHiqeoColors.current
    Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(2.5.dp)) {
        repeat(4) { i -> Box(Modifier.size(3.5.dp, (6 + 3 * i).dp).background(if (i < active) c.textPrimary else c.textPrimary.copy(alpha = 0.18f), RoundedCornerShape(2.dp))) }
    }
}

@Composable
private fun BookingButton(label: String, url: String) {
    val context = LocalContext.current
    val snackbar = LocalHiqeoSnackbar.current
    val scope = rememberCoroutineScope()
    CompactPill(
        label,
        onClick = { if (!context.openExternal(url)) scope.launch { snackbar.showSnackbar("Tautan resmi belum bisa dibuka di perangkat ini.") } },
        modifier = Modifier.padding(top = 10.dp),
        filled = false,
        trailingIcon = R.drawable.ic_lucide_arrow_up_right,
    )
}

private fun Context.openExternal(url: String): Boolean = try {
    startActivity(Intent(Intent.ACTION_VIEW, url.toUri()))
    true
} catch (_: ActivityNotFoundException) {
    false
}

private class Condition(@param:DrawableRes val icon: Int, val tint: Color, val title: String, val body: String)

@Composable
private fun ConditionRow(condition: Condition) {
    Row {
        Icon(painterResource(condition.icon), contentDescription = null, Modifier.padding(top = 2.dp).size(16.dp), tint = condition.tint)
        Spacer(Modifier.width(10.dp))
        Column {
            Text(condition.title, style = hiqeoText(13.0, FontWeight.Bold, height = 1.4))
            Spacer(Modifier.height(2.dp))
            Text(condition.body, style = hiqeoText(13.0, height = 1.45), color = LocalHiqeoColors.current.textSecondary)
        }
    }
}

/** Akordeon "Daftar Pos Jalur": rel tegak 1,5 dp, titik 9 dp per jenis, elevasi dari GPX, dan penanda air. */
@Composable
private fun StopList(names: List<String>, waterSourceInfo: String?, route: TrackRoute?) {
    val c = LocalHiqeoColors.current
    var expanded by rememberSaveable { mutableStateOf(false) }
    val turn by animateFloatAsState(if (expanded) 180f else 0f, label = "stopListChevron")
    val stops = trailStops(names)
    Row(
        Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .clickable(onClickLabel = if (expanded) "Tutup daftar pos" else "Buka daftar pos", role = Role.Button) { expanded = !expanded }
            .semantics { stateDescription = if (expanded) "Terbuka" else "Tertutup" }
            .heightIn(min = 52.dp)
            .padding(vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(painterResource(R.drawable.ic_lucide_map_pin), contentDescription = null, Modifier.size(16.dp), tint = c.textPrimary)
        Spacer(Modifier.width(10.dp))
        Text("Daftar Pos Jalur (${stops.size} titik)", Modifier.weight(1f), style = hiqeoText(14.0, FontWeight.Bold, height = 1.4))
        Icon(painterResource(R.drawable.ic_lucide_chevron_down), contentDescription = null, Modifier.size(18.dp).rotate(turn), tint = c.textSecondary)
    }
    AnimatedVisibility(expanded) {
        val elevations = route?.waypoints.orEmpty().associate { it.name.trim().lowercase() to it.elevationM }
        Column(Modifier.padding(start = 4.dp, bottom = 14.dp)) {
            stops.forEachIndexed { i, name ->
                val first = i == 0
                val last = i == stops.lastIndex
                val elevation = when {
                    first -> route?.startPoint?.ele
                    last -> elevations[name.trim().lowercase()] ?: route?.summitPoint?.ele
                    else -> elevations[name.trim().lowercase()]
                }
                StopRow(name, first, last, elevation, stopHasWater(name, waterSourceInfo))
            }
        }
    }
}

@Composable
private fun StopRow(name: String, first: Boolean, last: Boolean, elevationM: Double?, water: Boolean) {
    val c = LocalHiqeoColors.current
    val dot = when (stopKind(name, first, last)) {
        StopKind.Start -> TrailColors.start
        StopKind.Post -> TrailColors.post
        StopKind.Summit -> TrailColors.summit
    }
    Row(
        Modifier
            .fillMaxWidth()
            .semantics(mergeDescendants = true) {}
            .drawBehind {
                val x = 9.dp.toPx()
                val mid = size.height / 2
                drawLine(c.textPrimary.copy(alpha = 0.18f), Offset(x, if (first) mid else 0f), Offset(x, if (last) mid else size.height), 1.5.dp.toPx())
                drawCircle(dot, 4.5.dp.toPx(), Offset(x, mid))
            }
            .padding(start = 28.dp, top = 8.dp, bottom = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically) {
            Text(name, Modifier.weight(1f, fill = false), style = hiqeoText(13.5, if (first || last) FontWeight.Bold else FontWeight.Medium, height = 1.35))
            if (water) {
                Spacer(Modifier.width(8.dp))
                Icon(painterResource(R.drawable.ic_lucide_droplets), contentDescription = null, Modifier.size(13.dp), tint = c.accentTeal)
                Spacer(Modifier.width(3.dp))
                Text("Air", style = hiqeoText(12.0, FontWeight.Bold, height = 1.3), color = c.accentTeal)
            }
        }
        if (elevationM != null) {
            Spacer(Modifier.width(12.dp))
            Text("${groupDigits(elevationM.roundToInt())} mdpl", style = hiqeoText(12.0, FontWeight.Medium, height = 1.35).tabular(), color = c.textSecondary, maxLines = 1)
        }
    }
}

@Composable
private fun VerificationFooter(verifiedAt: String?) {
    val c = LocalHiqeoColors.current
    val month = verifiedMonthYear(verifiedAt)
    Row(Modifier.fillMaxWidth().padding(vertical = 14.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(
            painterResource(if (month != null) R.drawable.ic_lucide_badge_check else R.drawable.ic_lucide_info),
            contentDescription = null,
            Modifier.size(14.dp),
            tint = if (month != null) c.accentTeal else c.textSecondary,
        )
        Spacer(Modifier.width(8.dp))
        Text(
            if (month != null) "Diverifikasi Hiqeo · $month" else "Info tiket & syarat jalur ini sedang dalam proses verifikasi Hiqeo.",
            style = hiqeoText(12.0, FontWeight.Medium, height = 1.35),
            color = c.textSecondary,
        )
    }
}

/** Pil ringkas 44 dp selebar isinya (tombol aksi jalur Flutter): terisi `primary`, atau hanya garis tepi. */
@Composable
internal fun CompactPill(
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    filled: Boolean = true,
    enabled: Boolean = true,
    @DrawableRes leadingIcon: Int? = null,
    @DrawableRes trailingIcon: Int? = null,
) {
    val c = LocalHiqeoColors.current
    val fg = if (filled) c.onPrimary else c.textPrimary
    val interaction = remember { MutableInteractionSource() }
    Row(
        modifier
            .pressFeedback(interaction, enabled)
            .clip(CircleShape)
            .then(if (filled) Modifier.background(c.primary) else Modifier.border(1.dp, c.textPrimary.copy(alpha = 0.28f), CircleShape))
            .clickable(interaction, indication = null, enabled = enabled, role = Role.Button, onClick = onClick)
            .heightIn(min = 44.dp)
            .padding(horizontal = 18.dp, vertical = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (leadingIcon != null) Icon(painterResource(leadingIcon), contentDescription = null, Modifier.size(15.dp), tint = fg)
        Text(label, style = hiqeoText(13.5, FontWeight.Bold, height = 1.35), color = fg)
        if (trailingIcon != null) Icon(painterResource(trailingIcon), contentDescription = null, Modifier.size(16.dp), tint = fg)
    }
}
