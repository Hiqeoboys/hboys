package id.nama.hiqeo.feature.map.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.map.domain.MountainDownloadStatus
import id.nama.hiqeo.feature.map.domain.MountainPack
import id.nama.hiqeo.ui.components.HiqeoChip
import id.nama.hiqeo.ui.components.HiqeoSearchField
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.HiqeoTabColumn
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.tabular

@Composable
fun MountainListScreen(onOpen: (String) -> Unit, viewModel: MountainListViewModel = hiltViewModel()) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    HiqeoTabColumn(stringResource(R.string.map_title)) {
        item(key = "search") { HiqeoSearchField(state.query, viewModel::setQuery, stringResource(R.string.map_search)) }
        item(key = "provinces") {
            LazyRow(horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
                item { HiqeoChip(stringResource(R.string.map_all_provinces), state.province == null, { viewModel.setProvince(null) }) }
                items(state.provinces) { p -> HiqeoChip(p, state.province == p, { viewModel.setProvince(p) }) }
            }
        }
        when {
            state.loading -> item(key = "loading") { HiqeoSkeleton(rows = 5, rowHeight = 72.dp) }
            state.visible.isEmpty() -> item(key = "empty") {
                HiqeoStateView(R.drawable.ic_lucide_search, "Gunung tidak ditemukan", stringResource(R.string.map_empty))
            }
            else -> itemsIndexed(state.visible, key = { _, it -> it.id }) { i, pack ->
                if (i > 0) OpenCanvasDivider(verticalSpacing = 0.dp)
                MountainRow(pack, onClick = { onOpen(pack.id) })
            }
        }
    }
}

/** Baris Open Canvas: ubin ikon gunung, nama + provinsi/elevasi, lalu pil status unduhan. */
@Composable
private fun MountainRow(pack: MountainPack, onClick: () -> Unit) {
    val colors = LocalHiqeoColors.current
    TelemetrySurface(Modifier.fillMaxWidth(), onClick = onClick, onClickLabel = "Buka ${pack.name}", padding = PaddingValues(horizontal = 4.dp, vertical = 12.dp), radius = 18.dp) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md)) {
            Box(Modifier.size(44.dp).background(colors.secondary, RoundedCornerShape(14.dp)), contentAlignment = Alignment.Center) {
                Icon(painterResource(R.drawable.ic_lucide_mountain_snow), contentDescription = null, Modifier.size(22.dp), tint = colors.textPrimary)
            }
            Column(Modifier.weight(1f)) {
                Text(pack.name, style = MaterialTheme.typography.titleMedium, maxLines = 2, overflow = TextOverflow.Ellipsis)
                Text(pack.subtitle, style = MaterialTheme.typography.bodySmall.tabular(), color = colors.textSecondary)
            }
            StatusPill(pack)
        }
    }
}

@Composable
private fun StatusPill(pack: MountainPack) {
    val colors = LocalHiqeoColors.current
    val (icon, fg, bg) = when (pack.status) {
        MountainDownloadStatus.Downloaded -> Triple(R.drawable.ic_lucide_circle_check, colors.successText, colors.successText.copy(alpha = 0.12f))
        MountainDownloadStatus.Downloading -> Triple(R.drawable.ic_lucide_download, colors.primary, colors.primary.copy(alpha = 0.10f))
        MountainDownloadStatus.Failed -> Triple(R.drawable.ic_lucide_circle_alert, colors.warningText, colors.warning.copy(alpha = 0.14f))
        else -> Triple(null, colors.textSecondary, colors.secondary)
    }
    Row(Modifier.background(bg, CircleShape).padding(horizontal = 10.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        if (icon != null) {
            Icon(painterResource(icon), contentDescription = null, Modifier.size(14.dp), tint = fg)
            Spacer(Modifier.width(4.dp))
        }
        Text(pack.statusText, style = MaterialTheme.typography.labelSmall.tabular(), color = fg, maxLines = 1)
    }
}
