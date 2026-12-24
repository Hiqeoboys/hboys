package id.nama.hiqeo.feature.map.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.layout
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.R
import id.nama.hiqeo.core.format.formatKm
import id.nama.hiqeo.feature.map.domain.MountainDownloadStatus
import id.nama.hiqeo.feature.map.domain.MountainPack
import id.nama.hiqeo.ui.components.HiqeoChip
import id.nama.hiqeo.ui.components.HiqeoSearchField
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.HiqeoTabColumn
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.emerald
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular

/** Port `mountain_list_page.dart`: daftar Open Canvas tanpa kartu, chip provinsi menerus ke tepi layar. */
@Composable
fun MountainListScreen(onOpen: (String) -> Unit, viewModel: MountainListViewModel = hiltViewModel()) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    HiqeoTabColumn(stringResource(R.string.map_title), refreshing = state.refreshing, onRefresh = viewModel::refresh, itemSpacing = 0.dp) {
        item(key = "search") { HiqeoSearchField(viewModel.query, viewModel::search, stringResource(R.string.map_search)) }
        // Area sentuh chip 48 dp: jarak visual 14 dp ke bilah cari sudah termasuk 2 dp di atas chip.
        item(key = "provinces") { ProvinceChips(state.provinces, state.province, viewModel::setProvince, Modifier.padding(top = 12.dp)) }
        if (!state.online) item(key = "offline") { OfflineBanner(Modifier.padding(top = 12.dp)) }
        when {
            state.loading -> item(key = "loading") { HiqeoSkeleton(Modifier.padding(top = 18.dp), rows = 5, rowHeight = 88.dp) }
            state.visible.isEmpty() -> item(key = "empty") {
                val searching = state.query.isNotBlank()
                val empty = emptyCatalog(searching, state.province)
                HiqeoStateView(
                    if (searching) R.drawable.ic_lucide_search else R.drawable.ic_lucide_mountain,
                    empty.title,
                    empty.message,
                    Modifier.padding(top = 28.dp),
                    actionLabel = empty.action,
                    onAction = {
                        when {
                            searching -> viewModel.search("")
                            state.province != null -> viewModel.setProvince(null)
                            else -> viewModel.refresh()
                        }
                    },
                )
            }
            else -> itemsIndexed(state.visible, key = { _, it -> it.id }) { i, pack ->
                if (i == 0) Spacer(Modifier.height(6.dp)) else OpenCanvasDivider(verticalSpacing = 0.dp)
                MountainRow(pack, locked = state.isLocked(pack), onClick = { onOpen(pack.id) })
            }
        }
    }
}

/** Chip provinsi menerus ke tepi; induknya harus berjarak [TAB_EDGE] dari tepi. */
@Composable
internal fun ProvinceChips(provinces: List<String>, selected: String?, onSelect: (String?) -> Unit, modifier: Modifier = Modifier) {
    LazyRow(
        modifier.bleedHorizontally(TAB_EDGE).fillMaxWidth(),
        contentPadding = PaddingValues(horizontal = TAB_EDGE),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        item { HiqeoChip(stringResource(R.string.map_all_provinces), selected == null, { onSelect(null) }, large = true) }
        items(provinces) { p -> HiqeoChip(p, selected == p, { onSelect(p) }, large = true) }
    }
}

internal class EmptyCatalog(val title: String, val message: String, val action: String)

/** Teks daftar kosong menurut saringan yang aktif; tanpa saringan berarti katalognya sendiri yang kosong. */
internal fun emptyCatalog(searching: Boolean, province: String?): EmptyCatalog = when {
    searching -> EmptyCatalog("Tidak ada gunung yang cocok", "Coba nama gunung, jalur, atau provinsi lain.", "Hapus pencarian")
    province != null -> EmptyCatalog("Belum ada gunung di $province", "Pilih provinsi lain untuk melihat daftar gunungnya.", "Tampilkan semua")
    else -> EmptyCatalog("Daftar gunung belum termuat", "Muat ulang daftarnya, atau tutup lalu buka lagi aplikasinya.", "Muat ulang")
}

/** Tepi isi [HiqeoTabColumn]. */
private val TAB_EDGE = 20.dp

/** Memperlebar isi sebesar [edge] di kedua sisi, sehingga baris geser tidak terpotong di padding daftar. */
private fun Modifier.bleedHorizontally(edge: Dp): Modifier = layout { measurable, constraints ->
    val px = edge.roundToPx()
    val placeable = measurable.measure(constraints.copy(maxWidth = constraints.maxWidth + 2 * px))
    layout(constraints.maxWidth, placeable.height) { placeable.place(-px, 0) }
}

@Composable
private fun OfflineBanner(modifier: Modifier = Modifier) {
    val c = LocalHiqeoColors.current
    Row(
        modifier
            .fillMaxWidth()
            .background(c.warning.copy(alpha = if (c.isDark) 0.14f else 0.08f), RoundedCornerShape(16.dp))
            .padding(horizontal = 14.dp, vertical = 10.dp)
            .semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(painterResource(R.drawable.ic_lucide_wifi_off), contentDescription = null, Modifier.size(16.dp), tint = c.warningText)
        Spacer(Modifier.width(10.dp))
        Text("Mode offline. Hanya peta yang sudah diunduh yang tampil lengkap.", style = hiqeoText(12.5, FontWeight.Medium, height = 1.4))
    }
}

/** Baris gunung: nama + status, provinsi, lalu elevasi dan jarak jalur pertama. Tanpa ubin ikon (sama untuk semua baris). */
@Composable
private fun MountainRow(pack: MountainPack, locked: Boolean, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    Row(
        Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .clickable(onClickLabel = "Buka ${pack.name}", role = Role.Button, onClick = onClick)
            .padding(vertical = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    pack.name,
                    Modifier.weight(1f, fill = false),
                    style = hiqeoText(17.0, FontWeight.ExtraBold, height = 1.3, spacing = -0.25),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                MountainStatus(pack, locked)
            }
            Spacer(Modifier.height(4.dp))
            Text("${pack.province} · ${pack.trailCount} jalur", style = hiqeoText(13.5, FontWeight.Medium, height = 1.35).tabular(), color = c.textSecondary)
            Spacer(Modifier.height(3.dp))
            val distance = pack.pack.trails.firstOrNull()?.effectiveDistanceM?.takeIf { it > 0 }
            Text(listOfNotNull(pack.formattedElevation, distance?.let(::formatKm)).joinToString(" · "), style = hiqeoText(12.5, FontWeight.Bold, height = 1.35).tabular())
        }
        Spacer(Modifier.width(12.dp))
        Icon(painterResource(R.drawable.ic_lucide_chevron_right), contentDescription = null, Modifier.size(18.dp), tint = c.textSecondary)
    }
}

/** Status di samping nama; belum diunduh sengaja tanpa label agar yang sudah tersimpan menonjol. */
@Composable
private fun MountainStatus(pack: MountainPack, locked: Boolean) {
    val c = LocalHiqeoColors.current
    val (icon, label, tint) = when {
        pack.isDownloading -> Triple(R.drawable.ic_lucide_download, "${(pack.progress * 100).coerceIn(0.0, 100.0).toInt()}%", c.textPrimary)
        locked -> Triple(R.drawable.ic_lucide_lock, "Terkunci", c.textSecondary)
        pack.isDownloaded -> Triple(R.drawable.ic_lucide_circle_check, offlineLabel(pack), c.emerald)
        pack.status == MountainDownloadStatus.Failed -> Triple(R.drawable.ic_lucide_triangle_alert, "Gagal", c.warningText)
        else -> return
    }
    StatusLabel(icon, label, tint, if (tint == c.emerald) c.textSecondary else tint)
}

/** Peta diunduh per jalur: gunung dengan sebagian jalur tersimpan tidak ditulis "Offline" begitu saja. */
internal fun offlineLabel(pack: MountainPack): String =
    if (pack.downloadedTrails in 1 until pack.trailCount) "${pack.downloadedTrails} dari ${pack.trailCount} jalur" else "Offline"

@Composable
private fun StatusLabel(icon: Int, label: String, tint: Color, textColor: Color) {
    Spacer(Modifier.width(8.dp))
    Icon(painterResource(icon), contentDescription = null, Modifier.size(13.dp), tint = tint)
    Spacer(Modifier.width(4.dp))
    Text(label, style = hiqeoText(12.0, FontWeight.Bold, height = 1.3).tabular(), color = textColor, maxLines = 1)
}
