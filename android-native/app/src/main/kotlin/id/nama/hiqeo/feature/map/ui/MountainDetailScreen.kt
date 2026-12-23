package id.nama.hiqeo.feature.map.ui

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.material3.pulltorefresh.PullToRefreshDefaults
import androidx.compose.material3.pulltorefresh.rememberPullToRefreshState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.R
import id.nama.hiqeo.core.format.formatDecimal
import id.nama.hiqeo.core.format.formatDurationShort
import id.nama.hiqeo.core.format.formatKm
import id.nama.hiqeo.core.format.formatTemperature
import id.nama.hiqeo.core.format.groupDigits
import id.nama.hiqeo.feature.map.domain.MapTrail
import id.nama.hiqeo.feature.map.domain.MountainPack
import id.nama.hiqeo.feature.map.offline.OfflineDownloadState
import id.nama.hiqeo.feature.plus.ui.GATEWAY_PIKO_OFFSET
import id.nama.hiqeo.feature.plus.ui.PlusGatewaySheet
import id.nama.hiqeo.ui.components.DotMatrixText
import id.nama.hiqeo.ui.components.GlassSheetHost
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoChip
import id.nama.hiqeo.ui.components.HiqeoDialog
import id.nama.hiqeo.ui.components.HiqeoIconButton
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.LocalHiqeoSnackbar
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.TwoColumnRow
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.theme.HiqeoRadius
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
import java.time.LocalDateTime
import kotlin.math.roundToInt
import kotlinx.coroutines.launch

private enum class DetailSheet { Weather, Estimate, WeatherGateway, EstimateGateway }

/** Port `mountain_detail_page.dart`: hero, pratinjau, unduhan, cuaca dan estimasi, lalu informasi jalur. */
@Composable
fun MountainDetailScreen(
    onBack: () -> Unit,
    onOpenTrail: (mountainId: String, trailId: String) -> Unit,
    onOpenTrail3D: (mountainId: String, trailId: String) -> Unit,
    onOpenWeather: (mountainId: String, trailId: String) -> Unit,
    onOpenEstimate: (mountainId: String, trailId: String) -> Unit,
    onOpenPaywall: () -> Unit,
    onSignIn: () -> Unit,
    viewModel: MountainDetailViewModel = hiltViewModel(),
) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    var sheet by rememberSaveable { mutableStateOf<DetailSheet?>(null) }
    var deleting by rememberSaveable { mutableStateOf<String?>(null) }
    val snackbar = LocalHiqeoSnackbar.current
    val scope = rememberCoroutineScope()
    val pack = state.pack
    val trail = state.selected?.trail
    val insight = state.insight?.takeIf { it.trailId == trail?.id }
    val close = { sheet = null }
    val openPlans = {
        close()
        onOpenPaywall()
    }
    val signIn = {
        close()
        onSignIn()
    }
    val gateway = sheet == DetailSheet.WeatherGateway || sheet == DetailSheet.EstimateGateway

    GlassSheetHost(
        sheet = when {
            pack == null || trail == null || insight == null -> null
            sheet == DetailSheet.Weather -> {
                {
                    WeatherGlanceSheet("${pack.name} · ${trail.name}", insight.weather, insight.route) {
                        sheet = if (state.hasPlus) null else DetailSheet.WeatherGateway
                        if (state.hasPlus) onOpenWeather(pack.id, trail.id)
                    }
                }
            }
            sheet == DetailSheet.Estimate -> {
                {
                    EstimateGlanceSheet(insight.estimate) {
                        sheet = if (state.hasPlus) null else DetailSheet.EstimateGateway
                        if (state.hasPlus) onOpenEstimate(pack.id, trail.id)
                    }
                }
            }
            sheet == DetailSheet.WeatherGateway -> {
                {
                    PlusGatewaySheet(
                        "Cuaca rute", state.signedIn, signIn, openPlans, close,
                        summary = "Buka prakiraan suhu puncak, peringatan bahaya, dan cuaca tiap pos secara offline dengan Hiqeo Plus.",
                    )
                }
            }
            sheet == DetailSheet.EstimateGateway -> {
                {
                    PlusGatewaySheet(
                        "Estimasi & itinerary", state.signedIn, signIn, openPlans, close,
                        summary = "Hitung durasi tiap pos, margin sebelum gelap, serta kebutuhan air dan kalori jalurmu dengan Hiqeo Plus.",
                    )
                }
            }
            else -> null
        },
        title = when (sheet) {
            DetailSheet.Weather -> "Cuaca rute per pos"
            DetailSheet.Estimate -> "Estimasi waktu dan logistik"
            else -> "Hiqeo Plus"
        },
        onDismiss = close,
        maxHeightFraction = if (gateway) 0.86f else 0.76f,
        panelPadding = if (gateway) GATEWAY_PIKO_OFFSET else 0.dp,
    ) {
        DetailContent(
            state = state,
            insight = insight,
            onBack = onBack,
            onRefresh = viewModel::refresh,
            onSelectTrail = viewModel::selectTrail,
            onOpenTrail = { id -> pack?.let { p -> viewModel.open(id) { if (state.mapConfigured) onOpenTrail(p.id, id) else onOpenTrail3D(p.id, id) } } },
            onDownload = { viewModel.download(it) },
            onCancel = viewModel::cancel,
            onDelete = { deleting = it },
            onWeather = { sheet = DetailSheet.Weather },
            onEstimate = { sheet = DetailSheet.Estimate },
        )
    }

    val deletingRow = state.trails.firstOrNull { it.trail.id == deleting }
    if (deletingRow != null) {
        HiqeoDialog(
            title = "Hapus peta offline?",
            message = "Peta offline ${deletingRow.trail.name} akan dihapus dari penyimpanan lokal. Tanpa internet, ubin petanya tidak bisa dibuka lagi.",
            confirmLabel = "Hapus",
            onConfirm = {
                deleting = null
                viewModel.delete(deletingRow.trail.id)
                scope.launch { snackbar.showSnackbar("Peta offline ${deletingRow.trail.name} telah dihapus.") }
            },
            onDismiss = { deleting = null },
            icon = R.drawable.ic_lucide_trash_2,
        )
    }
    DownloadDialogs(viewModel, onOpenPaywall)
}

/** Dialog gerbang satu peta gratis (K4) dan konfirmasi unduh lewat data seluler. */
@Composable
private fun DownloadDialogs(viewModel: MountainDetailViewModel, onOpenPaywall: () -> Unit) {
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
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun DetailContent(
    state: MountainDetailUiState,
    insight: TrailInsight?,
    onBack: () -> Unit,
    onRefresh: () -> Unit,
    onSelectTrail: (String) -> Unit,
    onOpenTrail: (String) -> Unit,
    onDownload: (String) -> Unit,
    onCancel: (String) -> Unit,
    onDelete: (String) -> Unit,
    onWeather: () -> Unit,
    onEstimate: () -> Unit,
) {
    val c = LocalHiqeoColors.current
    val insets = WindowInsets.safeDrawing.asPaddingValues()
    val pull = rememberPullToRefreshState()
    PullToRefreshBox(
        state.refreshing,
        onRefresh,
        Modifier.fillMaxSize(),
        state = pull,
        indicator = {
            PullToRefreshDefaults.Indicator(
                pull, state.refreshing, Modifier.align(Alignment.TopCenter).padding(top = insets.calculateTopPadding()),
                containerColor = c.surface, color = c.primary,
            )
        },
    ) {
        Column(
            Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(insets)
                .hiqeoContentWidth()
                .padding(start = 20.dp, top = 8.dp, end = 20.dp, bottom = 28.dp),
        ) {
            val pack = state.pack
            // Area sentuh tombol 48 dp memusatkan lingkaran 44 dp, jadi digeser 2 dp agar sejajar tepi kartu.
            Row(verticalAlignment = Alignment.CenterVertically) {
                HiqeoIconButton(R.drawable.ic_lucide_chevron_left, stringResource(R.string.back), onBack, Modifier.offset(x = (-2).dp))
                Spacer(Modifier.width(10.dp))
                Text(
                    pack?.name.orEmpty(),
                    Modifier.weight(1f).semantics { heading() },
                    style = hiqeoText(22.0, FontWeight.ExtraBold, height = 1.25, spacing = -0.4),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            Spacer(Modifier.height(16.dp))
            if (pack == null) {
                HiqeoSkeleton(rows = 3, rowHeight = 128.dp)
                return@Column
            }
            val selected = state.selected
            MountainHero(pack, selected?.trail)
            Spacer(Modifier.height(22.dp))
            if (state.trails.size > 1 && selected != null) {
                Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    state.trails.forEach { row -> HiqeoChip(row.trail.name, row.trail.id == selected.trail.id, { onSelectTrail(row.trail.id) }) }
                }
                Spacer(Modifier.height(10.dp))
            }
            if (selected != null && state.mapConfigured && selected.trail.points.size >= 2) {
                PreviewHeader(selected.trail.name) { onOpenTrail(selected.trail.id) }
                TrailPreviewMap(selected.trail.points, selected.trail.name, saved = pack.isDownloaded || selected.downloaded, onOpen = { onOpenTrail(selected.trail.id) })
                OpenCanvasDivider(verticalSpacing = 24.dp)
            }
            if (!state.mapConfigured) {
                Row(Modifier.padding(bottom = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                    Icon(painterResource(R.drawable.ic_lucide_triangle_alert), contentDescription = null, Modifier.size(16.dp), tint = c.warningText)
                    Spacer(Modifier.width(10.dp))
                    Text(stringResource(R.string.map_not_configured), style = MaterialTheme.typography.bodySmall, color = c.warningText)
                }
            }
            Text("JALUR PENDAKIAN & UNDUH OFFLINE", Modifier.semantics { heading() }, style = SectionLabel, color = c.textSecondary)
            Spacer(Modifier.height(4.dp))
            state.trails.forEachIndexed { i, row ->
                if (i > 0) OpenCanvasDivider(verticalSpacing = 0.dp)
                val id = row.trail.id
                val download = row.download
                if (download is OfflineDownloadState.Downloading) {
                    DownloadingRow(row.trail, download, onCancel = { onCancel(id) })
                } else {
                    TrailActionRow(row, state.mapConfigured, onOpen = { onOpenTrail(id) }, onDownload = { onDownload(id) }, onDelete = { onDelete(id) })
                }
            }
            if (insight != null) {
                OpenCanvasDivider(verticalSpacing = 0.dp)
                GlanceRow(insight, onWeather, onEstimate)
                OpenCanvasDivider(verticalSpacing = 0.dp)
            }
            if (selected != null) {
                val gain = insight?.estimate?.elevationGainM ?: selected.trail.elevationGainM ?: 0.0
                TrailGuideSection(selected.guide, insight?.route, gain, Modifier.padding(top = 18.dp))
            }
        }
    }
}

/** Nama jalur rata kanan dengan panah: satu target yang sama dengan mengetuk peta (di Flutter mengambang di tengah). */
@Composable
private fun PreviewHeader(trailName: String, onOpen: () -> Unit) {
    val c = LocalHiqeoColors.current
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween) {
        Text("PRATINJAU JALUR", Modifier.semantics { heading() }, style = SectionLabel, color = c.textSecondary)
        Spacer(Modifier.width(12.dp))
        Row(
            Modifier.weight(1f, fill = false).clip(CircleShape).clickable(onClickLabel = "Buka peta", role = Role.Button, onClick = onOpen).heightIn(min = 44.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(trailName, Modifier.weight(1f, fill = false), style = hiqeoText(12.5, FontWeight.Bold, height = 1.35), maxLines = 1, overflow = TextOverflow.Ellipsis)
            Spacer(Modifier.width(4.dp))
            Icon(painterResource(R.drawable.ic_lucide_arrow_up_right), contentDescription = null, Modifier.size(15.dp), tint = c.textPrimary)
        }
    }
}

/** Hero `alpenglowRose` radius 28: elevasi DotMatrix di kiri, jarak dan tanjakan jalur terpilih di kanan bawah. */
@Composable
private fun MountainHero(pack: MountainPack, trail: MapTrail?) {
    val distance = trail?.effectiveDistanceM?.takeIf { it > 0 }?.let(::formatKm)
    val gain = trail?.elevationGainM?.takeIf { it > 0 }?.let { "+${groupDigits(it.roundToInt())} m" }
    val description = listOfNotNull(
        pack.province, "elevasi puncak ${pack.formattedElevation}", distance?.let { "jarak $it" }, gain?.let { "tanjakan $it" },
    ).joinToString(", ")
    GradientCard(MeshPalette.AlpenglowRose, Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = description }, radius = HiqeoRadius.hero) {
        Text(pack.province.uppercase(), style = hiqeoText(12.0, FontWeight.Bold, height = 1.3, spacing = 1.3), color = MeshInk.secondary)
        Spacer(Modifier.height(14.dp))
        Text("Elevasi Puncak", style = hiqeoText(13.5, FontWeight.Medium, height = 1.35), color = MeshInk.secondary)
        Spacer(Modifier.height(8.dp))
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Bottom) {
            DotMatrixText(pack.elevationM.toString(), dot = 3.4.dp, gap = 1.2.dp, letterSpacing = 3.4.dp, color = MeshInk.primary)
            Text("mdpl", Modifier.padding(start = 4.dp), style = hiqeoText(12.0, FontWeight.Bold, height = 1.0), color = MeshInk.secondary)
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f), horizontalAlignment = Alignment.End) {
                val style = hiqeoText(13.0, FontWeight.Bold, height = 1.35).tabular()
                if (distance != null) Text("Jarak · $distance", style = style, color = MeshInk.primary, textAlign = TextAlign.End)
                if (gain != null) {
                    Spacer(Modifier.height(4.dp))
                    Text("Tanjakan · $gain", style = style, color = MeshInk.secondary, textAlign = TextAlign.End)
                }
            }
        }
    }
}

/** Satu jalur: nama dan status di kiri, satu pil aksi di kanan. Hapus berada di samping peta yang dihapusnya. */
@Composable
private fun TrailActionRow(row: TrailRow, mapConfigured: Boolean, onOpen: () -> Unit, onDownload: () -> Unit, onDelete: () -> Unit) {
    val c = LocalHiqeoColors.current
    val failed = row.download as? OfflineDownloadState.Failed
    val subtitle = when {
        failed != null -> failed.message
        row.downloaded && row.locked -> "Tersimpan · Terkunci"
        row.downloaded -> "Peta offline & GPX siap"
        else -> listOfNotNull(formatKm(row.trail.effectiveDistanceM), row.estimateMb.takeIf { it > 0 }?.let { "$it MB" }).joinToString(" · ")
    }
    Row(Modifier.fillMaxWidth().padding(vertical = 14.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(row.trail.name, style = hiqeoText(16.0, FontWeight.Bold, height = 1.35, spacing = 0.0), maxLines = 2, overflow = TextOverflow.Ellipsis)
            Spacer(Modifier.height(3.dp))
            Text(subtitle, style = hiqeoText(13.0, height = 1.4).tabular(), color = if (failed != null) c.warningText else c.textSecondary)
        }
        Spacer(Modifier.width(8.dp))
        if (row.downloaded) {
            Box(
                Modifier.minimumInteractiveComponentSize().clip(CircleShape).clickable(role = Role.Button, onClick = onDelete).size(44.dp),
                contentAlignment = Alignment.Center,
            ) {
                Icon(painterResource(R.drawable.ic_lucide_trash_2), contentDescription = "Hapus peta offline ${row.trail.name}", Modifier.size(18.dp), tint = c.textSecondary)
            }
            Spacer(Modifier.width(4.dp))
        }
        val width = Modifier.widthIn(min = 98.dp)
        when {
            // Tanpa token Mapbox, tampilan 3D MapLibre tetap bisa dipakai.
            !mapConfigured -> CompactPill("Buka 3D", onOpen, width)
            row.locked -> CompactPill("Terkunci", if (row.downloaded) onOpen else onDownload, width, filled = false, leadingIcon = R.drawable.ic_lucide_lock)
            row.downloaded -> CompactPill("Buka Peta", onOpen, width)
            else -> CompactPill(if (failed != null) "Coba lagi" else "Unduh", onDownload, width)
        }
    }
}

@Composable
private fun DownloadingRow(trail: MapTrail, download: OfflineDownloadState.Downloading, onCancel: () -> Unit) {
    val c = LocalHiqeoColors.current
    val fraction = download.fraction.toFloat().coerceIn(0f, 1f)
    Column(Modifier.fillMaxWidth().padding(vertical = 14.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(trail.name, style = hiqeoText(16.0, FontWeight.Bold, height = 1.35, spacing = 0.0), maxLines = 2, overflow = TextOverflow.Ellipsis)
                Spacer(Modifier.height(2.dp))
                Text(
                    "${download.message} · ${download.bytes / MB} / ${download.totalBytes / MB} MB",
                    style = hiqeoText(12.5, height = 1.4).tabular(),
                    color = c.textSecondary,
                )
            }
            Spacer(Modifier.width(12.dp))
            Text("${(fraction * 100).toInt()}%", style = hiqeoText(15.0, FontWeight.ExtraBold, height = 1.3).tabular())
        }
        Spacer(Modifier.height(10.dp))
        Box(
            Modifier
                .fillMaxWidth()
                .height(6.dp)
                .clip(CircleShape)
                .background(c.textPrimary.copy(alpha = 0.12f))
                .drawBehind { drawRoundRect(c.primary, size = Size(size.width * fraction, size.height), cornerRadius = CornerRadius(size.height / 2)) }
                .semantics { progressBarRangeInfo = ProgressBarRangeInfo(fraction, 0f..1f) },
        )
        Spacer(Modifier.height(12.dp))
        CompactPill("Batal", onCancel, filled = false, leadingIcon = R.drawable.ic_lucide_x)
    }
}

/** Baris Cuaca | Estimasi: dua sel yang membuka sheet ringkasnya. */
@Composable
private fun GlanceRow(insight: TrailInsight, onWeather: () -> Unit, onEstimate: () -> Unit) {
    val plan = insight.estimate
    TwoColumnRow(
        Modifier.padding(vertical = 10.dp),
        right = {
            GlanceCell(
                R.drawable.ic_lucide_clock, "Estimasi", formatDurationShort(plan.totalRoundTrip.seconds),
                "Naik ${formatDurationShort(plan.ascentTotal.seconds)} · ${formatDecimal(plan.waterLiters)} L", onEstimate,
            )
        },
    ) {
        val (value, detail) = when (val weather = insight.weather) {
            WeatherGlance.Loading -> "Memuat..." to "Suhu puncak & per pos"
            WeatherGlance.Unavailable -> "Cek cuaca" to "Belum tersimpan offline"
            is WeatherGlance.Ready -> {
                val now = weather.forecast.currentSummaryAt(LocalDateTime.now())
                formatTemperature(now.summitTemperatureC) to rainSummary(now.condition.label, now.rainPercent)
            }
        }
        GlanceCell(R.drawable.ic_lucide_cloud_sun, "Cuaca Rute", value, detail, onWeather)
    }
}

@Composable
private fun GlanceCell(@DrawableRes icon: Int, label: String, value: String, detail: String, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    Column(
        Modifier.fillMaxSize().clip(RoundedCornerShape(14.dp)).clickable(onClickLabel = "Buka $label", role = Role.Button, onClick = onClick).padding(horizontal = 2.dp, vertical = 8.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(painterResource(icon), contentDescription = null, Modifier.size(15.dp), tint = c.textPrimary)
            Spacer(Modifier.width(6.dp))
            Text(label, Modifier.weight(1f), style = hiqeoText(12.0, FontWeight.Bold, height = 1.35), color = c.textSecondary, maxLines = 1)
            Icon(painterResource(R.drawable.ic_lucide_chevron_right), contentDescription = null, Modifier.size(14.dp), tint = c.textSecondary)
        }
        Spacer(Modifier.height(6.dp))
        Text(value, style = hiqeoText(20.0, FontWeight.ExtraBold, height = 1.25, spacing = -0.2).tabular(), maxLines = 1)
        Spacer(Modifier.height(3.dp))
        Text(detail, style = hiqeoText(12.0, height = 1.4).tabular(), color = c.textSecondary, maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
}

private const val MB = 1024 * 1024
