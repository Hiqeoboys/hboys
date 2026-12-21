package id.nama.hiqeo.feature.map.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.map.offline.OfflineDownloadState
import id.nama.hiqeo.feature.trails.domain.estimateTrailDurationsNaismith
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.glass.GlassSurface
import id.nama.hiqeo.ui.theme.HiqeoMetrics
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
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
        AlertDialog(
            onDismissRequest = { viewModel.gatePrompt.value = null },
            title = { Text("Batas peta offline gratis") },
            text = {
                Text(
                    "Akun gratis memakai satu peta offline. Slot ini sedang dipakai peta ${gate.blockerName}. " +
                        (if (gate.removable) "Hapus peta itu untuk ganti gunung, atau " else "") +
                        "pakai Hiqeo Plus untuk peta tanpa batas.",
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    viewModel.gatePrompt.value = null
                    onOpenPaywall()
                }) { Text("Lihat Hiqeo Plus") }
            },
            dismissButton = {
                if (gate.removable) {
                    TextButton(onClick = viewModel::deleteBlocker) { Text("Hapus peta ${gate.blockerName}") }
                } else {
                    TextButton(onClick = { viewModel.gatePrompt.value = null }) { Text("Tutup") }
                }
            },
        )
    }
    val pack = state.pack
    val colors = LocalHiqeoColors.current
    mobilePrompt?.let { trailId ->
        AlertDialog(
            onDismissRequest = { viewModel.mobileDataPrompt.value = null },
            title = { Text("Unduh pakai data seluler?") },
            text = { Text("Setelan \"Unduh hanya lewat Wi-Fi\" aktif, dan HP sedang memakai data seluler. Peta offline bisa berukuran ratusan MB.") },
            confirmButton = { TextButton(onClick = { viewModel.download(trailId, allowMobileData = true) }) { Text("Tetap unduh") } },
            dismissButton = { TextButton(onClick = { viewModel.mobileDataPrompt.value = null }) { Text("Batal") } },
        )
    }
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar(pack?.name.orEmpty(), onBack)
        if (pack == null) {
            CircularProgressIndicator(Modifier.padding(HiqeoSpacing.xl))
            return@Column
        }
        LazyColumn(
            contentPadding = androidx.compose.foundation.layout.PaddingValues(HiqeoSpacing.lg),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
        ) {
            item { Text(pack.subtitle, style = MaterialTheme.typography.bodyMedium, color = colors.textSecondary) }
            if (!state.mapConfigured) {
                item { Text(stringResource(R.string.map_not_configured), style = MaterialTheme.typography.bodySmall, color = colors.warningText) }
            }
            item { Text(stringResource(R.string.map_trails), style = MaterialTheme.typography.titleLarge) }
            items(state.trails, key = { it.trail.id }) { row ->
                TrailCard(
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

@Composable
private fun TrailCard(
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
    GlassSurface(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(HiqeoSpacing.lg), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
            Text(trail.name, style = MaterialTheme.typography.titleMedium)
            Text(
                String.format(Locale.ROOT, "%.1f km · +%d m · ±%d j %02d m", km, gain.toInt(), ascent / 60, ascent % 60),
                style = MaterialTheme.typography.bodySmall,
                color = colors.textSecondary,
            )
            guide?.let { g ->
                listOfNotNull(
                    stringResource(R.string.map_guide_status, g.trailStatus),
                    g.difficultyLevel,
                    g.htmEstimate?.let { "HTM $it" },
                ).joinToString(" · ").let { Text(it, style = MaterialTheme.typography.bodySmall, color = colors.textSecondary) }
                g.trailStatusNote?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = colors.warningText) }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(HiqeoMetrics.buttonPairGap)) {
                Button(onClick = onOpen2D, enabled = mapConfigured, modifier = Modifier.weight(1f)) { Text(stringResource(R.string.map_open_2d)) }
                OutlinedButton(onClick = onOpen3D, modifier = Modifier.weight(1f)) {
                    Icon(painterResource(R.drawable.ic_lucide_box), contentDescription = null)
                    Text(stringResource(R.string.map_open_3d), modifier = Modifier.padding(start = HiqeoSpacing.xs))
                }
            }
            when (val d = row.download) {
                is OfflineDownloadState.Downloading -> {
                    LinearProgressIndicator(progress = { d.fraction.toFloat() }, modifier = Modifier.fillMaxWidth())
                    Text(
                        "${d.message} ${d.bytes / (1024 * 1024)}/${d.totalBytes / (1024 * 1024)} MB",
                        style = MaterialTheme.typography.bodySmall,
                        color = colors.textSecondary,
                    )
                    TextButton(onClick = onCancel) { Text(stringResource(R.string.map_cancel_download)) }
                }
                else -> {
                    if (d is OfflineDownloadState.Failed) Text(d.message, style = MaterialTheme.typography.bodySmall, color = colors.warningText)
                    if (row.downloaded) {
                        Text(stringResource(R.string.map_downloaded), style = MaterialTheme.typography.labelMedium, color = colors.successText)
                        TextButton(onClick = onDelete) {
                            Icon(painterResource(R.drawable.ic_lucide_trash_2), contentDescription = null)
                            Text(stringResource(R.string.map_delete_download), modifier = Modifier.padding(start = HiqeoSpacing.xs))
                        }
                    } else {
                        TextButton(onClick = onDownload, enabled = mapConfigured) {
                            Icon(painterResource(R.drawable.ic_lucide_download), contentDescription = null)
                            Text(
                                stringResource(R.string.map_download) + " · " + stringResource(R.string.map_estimate, row.estimateMb),
                                modifier = Modifier.padding(start = HiqeoSpacing.xs),
                            )
                        }
                    }
                }
            }
        }
    }
}
