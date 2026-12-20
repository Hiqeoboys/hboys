package id.nama.hiqeo.feature.map.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.map.domain.MountainDownloadStatus
import id.nama.hiqeo.feature.map.domain.MountainPack
import id.nama.hiqeo.ui.glass.GlassSurface
import id.nama.hiqeo.ui.nav.NavBarReservedHeight
import id.nama.hiqeo.ui.theme.HiqeoRadius
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors

@Composable
fun MountainListScreen(onOpen: (String) -> Unit, viewModel: MountainListViewModel = hiltViewModel()) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val insets = WindowInsets.safeDrawing.asPaddingValues()
    val dir = LocalLayoutDirection.current
    LazyColumn(
        Modifier.fillMaxSize(),
        contentPadding = PaddingValues(
            start = insets.calculateStartPadding(dir) + HiqeoSpacing.lg,
            end = insets.calculateEndPadding(dir) + HiqeoSpacing.lg,
            top = insets.calculateTopPadding() + HiqeoSpacing.lg,
            bottom = insets.calculateBottomPadding() + NavBarReservedHeight,
        ),
        verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
    ) {
        item { Text(stringResource(R.string.map_title), style = MaterialTheme.typography.displaySmall) }
        item {
            OutlinedTextField(
                value = state.query,
                onValueChange = viewModel::setQuery,
                modifier = Modifier.fillMaxWidth(),
                singleLine = true,
                leadingIcon = { Icon(painterResource(R.drawable.ic_lucide_search), contentDescription = null) },
                placeholder = { Text(stringResource(R.string.map_search)) },
                shape = RoundedCornerShape(HiqeoRadius.pill),
            )
        }
        item {
            LazyRow(horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
                item { FilterChip(state.province == null, { viewModel.setProvince(null) }, { Text(stringResource(R.string.map_all_provinces)) }) }
                items(state.provinces) { p -> FilterChip(state.province == p, { viewModel.setProvince(p) }, { Text(p) }) }
            }
        }
        when {
            state.loading -> item { CircularProgressIndicator(Modifier.padding(HiqeoSpacing.xl)) }
            state.visible.isEmpty() -> item { Text(stringResource(R.string.map_empty), color = LocalHiqeoColors.current.textSecondary) }
            else -> items(state.visible, key = { it.id }) { pack -> MountainCard(pack, onClick = { onOpen(pack.id) }) }
        }
    }
}

@Composable
private fun MountainCard(pack: MountainPack, onClick: () -> Unit) {
    val colors = LocalHiqeoColors.current
    GlassSurface(Modifier.fillMaxWidth().clickable(onClick = onClick)) {
        Row(Modifier.padding(HiqeoSpacing.lg), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md)) {
            Icon(painterResource(R.drawable.ic_lucide_mountain), contentDescription = null, tint = colors.textPrimary)
            Column(Modifier.weight(1f)) {
                Text(pack.name, style = MaterialTheme.typography.titleMedium)
                Text(pack.subtitle, style = MaterialTheme.typography.bodySmall, color = colors.textSecondary)
            }
            Text(
                pack.statusText,
                style = MaterialTheme.typography.labelMedium,
                color = if (pack.status == MountainDownloadStatus.Downloaded) colors.successText else colors.textSecondary,
            )
        }
    }
}
