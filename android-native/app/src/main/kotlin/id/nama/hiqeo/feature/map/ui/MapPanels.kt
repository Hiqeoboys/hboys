package id.nama.hiqeo.feature.map.ui

import androidx.annotation.DrawableRes
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import id.nama.hiqeo.R
import id.nama.hiqeo.core.format.formatDecimal
import id.nama.hiqeo.core.format.groupDigits
import id.nama.hiqeo.feature.trails.domain.TrackRoute
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.HiqeoMotion
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
import kotlin.math.roundToInt

// Panel bawah Peta Jalur (trail_map_bottom_panel.dart) dan kartu info titik (map_page.dart).

/** Tombol ikon 20 dp tanpa wadah, area sentuh 44 dp, untuk sudut panel. */
@Composable
internal fun PanelIconButton(@DrawableRes icon: Int, description: String, onClick: () -> Unit, modifier: Modifier = Modifier) {
    Box(modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button, onClick = onClick), contentAlignment = Alignment.Center) {
        Icon(painterResource(icon), contentDescription = description, Modifier.size(20.dp), tint = Color.White.copy(alpha = 0.85f))
    }
}

/** Panel sebelum mendaki: gunung, pemilih jalur, tiga metrik sama lebar, lalu "Naik" dan "Turun". */
@Composable
internal fun TrailPreviewPanel(
    info: TrailMapInfo?,
    state: TrailLoadState,
    onSelectTrail: (String) -> Unit,
    onAscend: () -> Unit,
    onDescend: () -> Unit,
    onRetry: () -> Unit,
) {
    val route = (state as? TrailLoadState.Loaded)?.route
    MapGlass(Modifier.fillMaxWidth()) {
        Column(Modifier.fillMaxWidth().padding(20.dp)) {
            Text(
                info?.pack?.name ?: "Memuat jalur...",
                Modifier.semantics { heading() },
                style = hiqeoText(26.0, FontWeight.Bold, height = 1.15, spacing = -0.5),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (info != null) TrailPicker(info, onSelectTrail)
            Spacer(Modifier.height(14.dp))
            Metrics(info, route)
            if (state is TrailLoadState.Failed) {
                Row(Modifier.padding(top = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        "Detail pos belum bisa dimuat. Periksa koneksi internet.",
                        Modifier.weight(1f),
                        style = hiqeoText(12.5, FontWeight.Medium, height = 1.4),
                        color = LocalHiqeoColors.current.warningText,
                    )
                    Spacer(Modifier.width(12.dp))
                    MapPill("Coba lagi", onRetry)
                }
            }
            Spacer(Modifier.height(16.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                MapPill("Naik", onAscend, Modifier.weight(1f), primary = true, enabled = info != null)
                MapPill("Turun", onDescend, Modifier.weight(1f), enabled = route?.startPoint != null)
            }
        }
    }
}

/** Nama jalur; dengan lebih dari satu jalur, ketukan membuka baris pilihan jalur di gunung yang sama. */
@Composable
private fun TrailPicker(info: TrailMapInfo, onSelect: (String) -> Unit) {
    val trails = info.pack.pack.trails
    val style = hiqeoText(13.5, FontWeight.Medium, height = 1.4)
    val color = Color.White.copy(alpha = 0.85f)
    if (trails.size < 2) {
        Text(info.trail.name, Modifier.padding(top = 4.dp), style = style, color = color, maxLines = 1, overflow = TextOverflow.Ellipsis)
        return
    }
    var open by rememberSaveable { mutableStateOf(false) }
    val turn by animateFloatAsState(if (open) 180f else 0f, label = "trailPickerChevron")
    Row(
        Modifier
            .clip(CircleShape)
            .clickable(onClickLabel = if (open) "Tutup pilihan jalur" else "Ganti jalur", role = Role.Button) { open = !open }
            .semantics { stateDescription = if (open) "Terbuka" else "Tertutup" }
            .heightIn(min = 44.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(info.trail.name, Modifier.weight(1f, fill = false), style = style, color = color, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Spacer(Modifier.width(4.dp))
        Icon(painterResource(R.drawable.ic_lucide_chevron_down), contentDescription = null, Modifier.size(15.dp).rotate(turn), tint = color)
    }
    AnimatedVisibility(open) {
        Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).selectableGroup(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            trails.forEach { trail ->
                val selected = trail.id == info.trail.id
                Box(
                    Modifier
                        .clip(CircleShape)
                        .background(Color.White.copy(alpha = if (selected) 0.28f else 0.12f))
                        .border(1.dp, Color.White.copy(alpha = if (selected) 0.65f else 0.24f), CircleShape)
                        .selectable(selected, role = Role.RadioButton) { if (!selected) onSelect(trail.id) }
                        .heightIn(min = 44.dp)
                        .padding(horizontal = 14.dp),
                    contentAlignment = Alignment.Center,
                ) { Text(trail.name, style = hiqeoText(12.5, FontWeight.Bold, height = 1.3), color = Color.White) }
            }
        }
    }
}

@Composable
private fun Metrics(info: TrailMapInfo?, route: TrackRoute?) {
    val distanceM = route?.totalDistanceM?.takeIf { it > 0 } ?: info?.trail?.effectiveDistanceM?.takeIf { it > 0 }
    val gainM = info?.trail?.elevationGainM ?: route?.totalElevationGainM
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Metric("ELEVASI", info?.let { groupDigits(it.pack.elevationM) }, "mdpl", Modifier.weight(1f))
        Metric("JARAK", distanceM?.let { formatDecimal(it / 1000) }, "km", Modifier.weight(1f))
        Metric("TANJAKAN", gainM?.takeIf { it > 0 }?.let { "+${groupDigits(it.roundToInt())}" }, "m", Modifier.weight(1f))
    }
}

@Composable
private fun Metric(label: String, value: String?, unit: String, modifier: Modifier) {
    Column(modifier.semantics(mergeDescendants = true) {}) {
        Text(label, style = hiqeoText(11.0, FontWeight.Bold, height = 1.3, spacing = 1.0), color = Color.White.copy(alpha = 0.78f), maxLines = 1)
        Spacer(Modifier.height(4.dp))
        Text(
            buildAnnotatedString {
                append(value ?: "--")
                if (value != null) withStyle(SpanStyle(fontSize = 0.6.em, color = Color.White.copy(alpha = 0.86f))) { append(" $unit") }
            },
            style = hiqeoText(21.0, FontWeight.Medium, height = 1.25, spacing = -0.2).tabular(),
            maxLines = 1,
            // Tiga kolom sama lebar: angka mengecil saat skala teks sistem besar, bukan terpotong.
            autoSize = TextAutoSize.StepBased(minFontSize = 14.sp, maxFontSize = 21.sp),
        )
    }
}

/** HUD saat mendaki atau turun: titik berikutnya, persen besar, dan bilah progres. */
@Composable
internal fun HikeHud(title: String, nextPost: String, percent: Int, fraction: Double, trailing: @Composable () -> Unit) {
    val shown by animateFloatAsState(
        fraction.toFloat().coerceIn(0f, 1f),
        tween(if (LocalVisualEffectPolicy.current.reduceMotion) 0 else HiqeoMotion.PALETTE_MS, easing = HiqeoMotion.standard),
        label = "hikeProgress",
    )
    MapGlass(Modifier.fillMaxWidth()) {
        Column(Modifier.fillMaxWidth().padding(20.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(title, Modifier.semantics { heading() }, style = hiqeoText(24.0, FontWeight.Bold, height = 1.15, spacing = -0.4), maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Spacer(Modifier.height(4.dp))
                    Text("Berikutnya: $nextPost", style = hiqeoText(14.0, FontWeight.Medium, height = 1.35), color = Color.White.copy(alpha = 0.88f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                Spacer(Modifier.width(8.dp))
                trailing()
            }
            Spacer(Modifier.height(12.dp))
            Row(Modifier.semantics(mergeDescendants = true) {}) {
                Text("$percent", Modifier.alignByBaseline(), style = hiqeoText(50.0, FontWeight.Normal, height = 1.0, spacing = -1.5).tabular())
                Spacer(Modifier.width(2.dp))
                Text("%", Modifier.alignByBaseline(), style = hiqeoText(22.0, FontWeight.Normal, height = 1.0), color = Color.White.copy(alpha = 0.9f))
            }
            Spacer(Modifier.height(12.dp))
            Box(
                Modifier
                    .fillMaxWidth()
                    .height(4.dp)
                    .clip(CircleShape)
                    .background(Color.White.copy(alpha = 0.24f))
                    .drawBehind { drawRoundRect(Color.White, size = Size(size.width * shown, size.height), cornerRadius = CornerRadius(size.height / 2)) }
                    .semantics { progressBarRangeInfo = ProgressBarRangeInfo(fraction.toFloat().coerceIn(0f, 1f), 0f..1f) },
            )
        }
    }
}

/** Logo punggungan dua puncak dari HUD Flutter; membuka layar rekaman. */
@Composable
internal fun PeakLogoButton(onClick: () -> Unit) {
    Box(
        Modifier
            .size(44.dp)
            .clip(CircleShape)
            .clickable(role = Role.Button, onClick = onClick)
            .semantics { contentDescription = "Buka layar rekaman" },
        contentAlignment = Alignment.Center,
    ) {
        Box(
            Modifier.size(28.dp, 20.dp).drawBehind {
                val path = Path()
                PEAKS.forEachIndexed { i, (x, y) -> if (i == 0) path.moveTo(x * size.width, y * size.height) else path.lineTo(x * size.width, y * size.height) }
                path.close()
                drawPath(path, Color.White, style = Stroke(2.4.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
            },
        )
    }
}

private val PEAKS = listOf(0.06f to 0.90f, 0.34f to 0.16f, 0.56f to 0.56f, 0.72f to 0.24f, 0.94f to 0.90f)

internal val WaypointKind.color: Color
    get() = when (this) {
        WaypointKind.Basecamp -> TrailColors.start
        WaypointKind.Post -> TrailColors.post
        WaypointKind.Summit, WaypointKind.TrailEnd -> TrailColors.summit
    }

/** Penjelasan saat peta dasar tidak tampil. Garis jalur, SOS, dan panel lain tetap bisa dipakai. */
@Composable
internal fun MapIssueCard(issue: MapIssue, onRetry: () -> Unit, onClose: () -> Unit, modifier: Modifier = Modifier, message: String = issue.message) {
    MapGlass(modifier.fillMaxWidth().semantics { liveRegion = LiveRegionMode.Polite }, RoundedCornerShape(18.dp)) {
        Row(Modifier.padding(start = 14.dp, top = 12.dp, end = 4.dp, bottom = 12.dp)) {
            Icon(painterResource(R.drawable.ic_lucide_wifi_off), contentDescription = null, Modifier.padding(top = 1.dp).size(17.dp), tint = Color.White)
            Spacer(Modifier.width(10.dp))
            Column(Modifier.weight(1f)) {
                Text(issue.title, style = hiqeoText(14.5, FontWeight.Bold, height = 1.35))
                Spacer(Modifier.height(3.dp))
                Text(message, style = hiqeoText(12.5, FontWeight.Medium, height = 1.4), color = Color.White.copy(alpha = 0.78f))
                Spacer(Modifier.height(10.dp))
                MapPill("Coba lagi", onRetry, icon = R.drawable.ic_lucide_refresh_cw)
            }
            PanelIconButton(R.drawable.ic_lucide_x, "Tutup pesan peta", onClose, Modifier.align(Alignment.Top))
        }
    }
}

@Composable
internal fun WaypointCard(item: WaypointItem, onClose: () -> Unit, modifier: Modifier = Modifier) {
    MapGlass(modifier.fillMaxWidth().semantics { liveRegion = LiveRegionMode.Polite }, RoundedCornerShape(18.dp)) {
        Row(Modifier.padding(start = 14.dp, top = 12.dp, end = 4.dp, bottom = 12.dp)) {
            Box(Modifier.padding(top = 5.dp).size(11.dp).background(item.kind.color, CircleShape).border(2.dp, Color.White, CircleShape))
            Spacer(Modifier.width(10.dp))
            Column(Modifier.weight(1f)) {
                // Nama GPX sering sama dengan kategorinya ("Basecamp"); label kategori hanya muncul bila menambah informasi.
                if (!item.name.equals(item.categoryLabel, ignoreCase = true)) {
                    Text(
                        item.categoryLabel,
                        Modifier
                            .background(item.kind.color.copy(alpha = 0.16f), CircleShape)
                            .border(0.75.dp, item.kind.color.copy(alpha = 0.40f), CircleShape)
                            .padding(horizontal = 8.dp, vertical = 2.dp),
                        style = hiqeoText(11.0, FontWeight.Bold, height = 1.35),
                    )
                    Spacer(Modifier.height(5.dp))
                }
                Text(item.name, style = hiqeoText(14.5, FontWeight.Bold, height = 1.35), maxLines = 2, overflow = TextOverflow.Ellipsis)
                if (item.detail.isNotEmpty()) {
                    Spacer(Modifier.height(3.dp))
                    Text(item.detail, style = hiqeoText(12.5, FontWeight.Medium, height = 1.4).tabular(), color = Color.White.copy(alpha = 0.78f))
                }
                item.description?.trim()?.takeIf { it.isNotEmpty() }?.let {
                    Spacer(Modifier.height(3.dp))
                    Text(it, style = hiqeoText(12.5, height = 1.4), color = Color.White.copy(alpha = 0.78f), maxLines = 2, overflow = TextOverflow.Ellipsis)
                }
            }
            PanelIconButton(R.drawable.ic_lucide_x, "Tutup info titik", onClose, Modifier.align(Alignment.Top))
        }
    }
}
