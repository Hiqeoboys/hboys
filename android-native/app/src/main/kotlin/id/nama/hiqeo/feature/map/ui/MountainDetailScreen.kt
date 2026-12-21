package id.nama.hiqeo.feature.map.ui

import androidx.annotation.DrawableRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.map.domain.MountainPack
import id.nama.hiqeo.feature.map.offline.OfflineDownloadState
import id.nama.hiqeo.feature.trails.domain.estimateTrailDurationsNaismith
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.DotMatrixText
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.HiqeoDialog
import id.nama.hiqeo.ui.components.HiqeoIconButton
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.theme.HiqeoMetrics
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.tabular
import java.util.Locale

@Composable
fun MountainDetailScreen(
    onBack: () -> Unit,
    onOpenTrail: (mountainId: String, trailId: String) -> Unit,
    onOpenTrail3D: (mountainId: String, trailId: String) -> Unit,
    onOpenPaywall: () -> Unit,
    viewModel: MountainDetailViewModel = hiltViewModel(),
) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val mobilePrompt by viewModel.mobileDataPrompt.collectAsStateWithLifecycle()
    val gatePrompt by viewModel.gatePrompt.collectAsStateWithLifecycle()
    gatePrompt?.let { gate ->
        HiqeoDialog(
            title = "Batas peta offline gratis",
            message = "Akun gratis memakai satu peta offline. Slot ini sedang dipakai peta ${gate.blockerName}. " +
                (if (gate.removable) "Hapus peta itu untuk ganti gunung, atau " else "") +
                "pakai Hiqeo Plus untuk peta tanpa batas.",
            confirmLabel = "Lihat Hiqeo Plus",
            onConfirm = {
                viewModel.gatePrompt.value = null
                onOpenPaywall()
            },
            onDismiss = { viewModel.gatePrompt.value = null },
            dismissLabel = if (gate.removable) "Hapus peta ${gate.blockerName}" else "Tutup",
            onSecondary = if (gate.removable) viewModel::deleteBlocker else null,
            icon = R.drawable.ic_lucide_lock,
        )
    }
    val pack = state.pack
    mobilePrompt?.let { trailId ->
        HiqeoDialog(
            title = "Unduh pakai data seluler?",
            message = "Setelan \"Unduh hanya lewat Wi-Fi\" aktif, dan HP sedang memakai data seluler. Peta offline bisa berukuran ratusan MB.",
            confirmLabel = "Tetap unduh",
            onConfirm = { viewModel.download(trailId, allowMobileData = true) },
            onDismiss = { viewModel.mobileDataPrompt.value = null },
            icon = R.drawable.ic_lucide_download,
        )
    }
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar(pack?.name.orEmpty(), onBack)
        if (pack == null) {
            HiqeoSkeleton(Modifier.padding(20.dp), rows = 3, rowHeight = 120.dp)
            return@Column
        }
        LazyColumn(
            Modifier.hiqeoContentWidth(),
            contentPadding = PaddingValues(start = 20.dp, end = 20.dp, bottom = HiqeoSpacing.xl),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
        ) {
            item(key = "hero") { MountainHero(pack) }
            if (!state.mapConfigured) {
                item(key = "config") {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
                        Icon(painterResource(R.drawable.ic_lucide_triangle_alert), contentDescription = null, Modifier.size(18.dp), tint = LocalHiqeoColors.current.warningText)
                        Text(stringResource(R.string.map_not_configured), style = MaterialTheme.typography.bodySmall, color = LocalHiqeoColors.current.warningText)
                    }
                }
            }
            item(key = "title") { Text(stringResource(R.string.map_trails), Modifier.padding(top = HiqeoSpacing.sm).semantics { heading() }, style = MaterialTheme.typography.titleLarge) }
            itemsIndexed(state.trails, key = { _, it -> it.trail.id }) { i, row ->
                if (i > 0) OpenCanvasDivider()
                TrailSection(
                    row,
                    mapConfigured = state.mapConfigured,
                    onOpen2D = { viewModel.open(row.trail.id) { onOpenTrail(pack.id, row.trail.id) } },
                    onOpen3D = { viewModel.open(row.trail.id) { onOpenTrail3D(pack.id, row.trail.id) } },
                    onDownload = { viewModel.download(row.trail.id) },
                    onCancel = { viewModel.cancel(row.trail.id) },
                    onDelete = { viewModel.delete(row.trail.id) },
                )
            }
        }
    }
}

/** Hero `alpenglowRose`: provinsi, elevasi puncak DotMatrix, jumlah jalur. */
@Composable
private fun MountainHero(pack: MountainPack) {
    val digits = MountainPack.formatGrouped(pack.elevationM)
    GradientCard(MeshPalette.AlpenglowRose, Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = "${pack.name}, ${pack.province}, puncak $digits mdpl, ${pack.trailCount} jalur" }, radius = 26.dp) {
        Text(pack.province.uppercase(), style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.ExtraBold, letterSpacing = 1.2.sp), color = MeshInk.secondary)
        Spacer(Modifier.height(14.dp))
        DotMatrixText(digits, dot = 4.dp, gap = 1.2.dp, letterSpacing = 3.dp, color = MeshInk.primary)
        Spacer(Modifier.height(10.dp))
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("MDPL", style = MaterialTheme.typography.labelMedium.copy(fontWeight = FontWeight.ExtraBold, letterSpacing = 1.2.sp), color = MeshInk.secondary)
            Spacer(Modifier.weight(1f))
            Icon(painterResource(R.drawable.ic_lucide_route), contentDescription = null, Modifier.size(16.dp), tint = MeshInk.primary)
            Spacer(Modifier.width(6.dp))
            Text("${pack.trailCount} jalur", style = MaterialTheme.typography.labelLarge, color = MeshInk.primary)
        }
    }
}

@Composable
private fun TrailSection(
    row: TrailRow,
    mapConfigured: Boolean,
    onOpen2D: () -> Unit,
    onOpen3D: () -> Unit,
    onDownload: () -> Unit,
    onCancel: () -> Unit,
    onDelete: () -> Unit,
) {
    val colors = LocalHiqeoColors.current
    val trail = row.trail
    val guide = row.guide
    val km = trail.effectiveDistanceM / 1000.0
    val gain = trail.elevationGainM ?: 0.0
    val ascent = guide?.estimatedAscentMinutes ?: estimateTrailDurationsNaismith(trail.effectiveDistanceM, gain).first
    Column(verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
        Text(trail.name, Modifier.semantics { heading() }, style = MaterialTheme.typography.titleMedium)
        Row(horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.lg)) {
            Metric(R.drawable.ic_lucide_ruler, String.format(Locale.ROOT, "%.1f km", km), "jarak")
            Metric(R.drawable.ic_lucide_trending_up, "+${gain.toInt()} m", "naik")
            Metric(R.drawable.ic_lucide_clock, String.format(Locale.ROOT, "±%d j %02d m", ascent / 60, ascent % 60), "waktu naik")
        }
        guide?.let { g ->
            listOfNotNull(
                stringResource(R.string.map_guide_status, g.trailStatus),
                g.difficultyLevel,
                g.htmEstimate?.let { "HTM $it" },
            ).joinToString(" · ").let { Text(it, style = MaterialTheme.typography.bodySmall, color = colors.textSecondary) }
            g.trailStatusNote?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = colors.warningText) }
        }
        Row(Modifier.padding(top = HiqeoSpacing.xs), horizontalArrangement = Arrangement.spacedBy(HiqeoMetrics.buttonPairGap)) {
            HiqeoButton(
                stringResource(R.string.map_open_2d),
                onOpen2D,
                Modifier.weight(1f),
                enabled = mapConfigured,
                leading = { Icon(painterResource(R.drawable.ic_lucide_map), contentDescription = null, Modifier.size(18.dp)) },
            )
            HiqeoButton(
                stringResource(R.string.map_open_3d),
                onOpen3D,
                Modifier.weight(1f),
                variant = HiqeoButtonVariant.Secondary,
                leading = { Icon(painterResource(R.drawable.ic_lucide_box), contentDescription = null, Modifier.size(18.dp)) },
            )
        }
        OfflineCard(row, mapConfigured, onDownload, onCancel, onDelete)
    }
}

@Composable
private fun Metric(@DrawableRes icon: Int, value: String, label: String) {
    val colors = LocalHiqeoColors.current
    Row(Modifier.semantics(mergeDescendants = true) { contentDescription = "$label $value" }, verticalAlignment = Alignment.CenterVertically) {
        Icon(painterResource(icon), contentDescription = null, Modifier.size(15.dp), tint = colors.textSecondary)
        Spacer(Modifier.width(5.dp))
        Text(value, style = MaterialTheme.typography.labelLarge.tabular())
    }
}

/** Kartu unduhan peta offline per jalur: tombol unduh, progres, atau status tersedia + hapus. */
@Composable
private fun OfflineCard(row: TrailRow, mapConfigured: Boolean, onDownload: () -> Unit, onCancel: () -> Unit, onDelete: () -> Unit) {
    val colors = LocalHiqeoColors.current
    TelemetrySurface(Modifier.fillMaxWidth(), framed = true, radius = 18.dp, padding = PaddingValues(14.dp)) {
        when (val d = row.download) {
            is OfflineDownloadState.Downloading -> {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(painterResource(R.drawable.ic_lucide_download), contentDescription = null, Modifier.size(18.dp), tint = colors.primary)
                    Spacer(Modifier.width(8.dp))
                    Text(d.message, Modifier.weight(1f), style = MaterialTheme.typography.labelLarge)
                    Text("${(d.fraction * 100).toInt().coerceIn(0, 100)}%", style = MaterialTheme.typography.labelLarge.tabular())
                }
                Spacer(Modifier.height(10.dp))
                LinearProgressIndicator(
                    progress = { d.fraction.toFloat() },
                    modifier = Modifier.fillMaxWidth().height(6.dp).clip(CircleShape),
                    color = colors.primary,
                    trackColor = colors.secondary,
                    drawStopIndicator = {},
                )
                Spacer(Modifier.height(6.dp))
                Text("${d.bytes / (1024 * 1024)}/${d.totalBytes / (1024 * 1024)} MB", style = MaterialTheme.typography.bodySmall.tabular(), color = colors.textSecondary)
                Spacer(Modifier.height(10.dp))
                HiqeoButton(stringResource(R.string.map_cancel_download), onCancel, variant = HiqeoButtonVariant.Secondary)
            }
            else -> {
                if (d is OfflineDownloadState.Failed) {
                    Text(d.message, style = MaterialTheme.typography.bodySmall, color = colors.warningText)
                    Spacer(Modifier.height(8.dp))
                }
                if (row.downloaded) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(painterResource(R.drawable.ic_lucide_circle_check), contentDescription = null, Modifier.size(20.dp), tint = colors.successText)
                        Spacer(Modifier.width(8.dp))
                        Text(stringResource(R.string.map_downloaded), Modifier.weight(1f), style = MaterialTheme.typography.labelLarge, color = colors.successText)
                        HiqeoIconButton(R.drawable.ic_lucide_trash_2, stringResource(R.string.map_delete_download), onDelete)
                    }
                } else {
                    HiqeoButton(
                        stringResource(R.string.map_download),
                        onDownload,
                        variant = HiqeoButtonVariant.Secondary,
                        enabled = mapConfigured,
                        leading = { Icon(painterResource(R.drawable.ic_lucide_download), contentDescription = null, Modifier.size(18.dp)) },
                    )
                    Spacer(Modifier.height(6.dp))
                    Text(stringResource(R.string.map_estimate, row.estimateMb), Modifier.fillMaxWidth(), style = MaterialTheme.typography.bodySmall, color = colors.textSecondary, textAlign = TextAlign.Center)
                }
            }
        }
    }
}
