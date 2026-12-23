package id.nama.hiqeo.feature.preparation.ui

import androidx.annotation.DrawableRes
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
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
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.R
import id.nama.hiqeo.core.format.groupDigits
import id.nama.hiqeo.feature.map.domain.MapTrail
import id.nama.hiqeo.feature.map.domain.MountainPack
import id.nama.hiqeo.feature.map.ui.ProvinceChips
import id.nama.hiqeo.feature.map.ui.emptyCatalog
import id.nama.hiqeo.feature.map.ui.matching
import id.nama.hiqeo.feature.map.ui.provinces
import id.nama.hiqeo.feature.plus.ui.GATEWAY_PIKO_OFFSET
import id.nama.hiqeo.feature.plus.ui.PlusGatewaySheet
import id.nama.hiqeo.feature.preparation.domain.CAMP_PRESET
import id.nama.hiqeo.feature.preparation.domain.PackingItem
import id.nama.hiqeo.feature.preparation.domain.PackingList
import id.nama.hiqeo.feature.preparation.domain.TEKTOK_PRESET
import id.nama.hiqeo.feature.preparation.domain.routeRecommendedPreset
import id.nama.hiqeo.feature.tracking.ui.rememberTrackingPermissionRequest
import id.nama.hiqeo.ui.components.DotMatrixText
import id.nama.hiqeo.ui.components.GlassSheetHost
import id.nama.hiqeo.ui.components.GlassSheetPanel
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoDialog
import id.nama.hiqeo.ui.components.HiqeoIconButton
import id.nama.hiqeo.ui.components.HiqeoSearchField
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.HiqeoTextButton
import id.nama.hiqeo.ui.components.LocalHiqeoSnackbar
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.SheetHandle
import id.nama.hiqeo.ui.components.SwipeToStartSlider
import id.nama.hiqeo.ui.components.TwoColumnRow
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.components.insetBorder
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
import kotlinx.coroutines.launch

private enum class SiapNaikSheet { Mountain, WeatherGateway, EstimateGateway }

private enum class SiapNaikDialog { Download, Packing }

private const val PICK_FIRST = "Pilih gunung dan jalur terlebih dahulu untuk memulai pendakian."

/** Port `SiapNaikPage`: kartu gunung dan jalur, pintasan Plus, daftar perlengkapan dua tahap, dan slider mulai. */
@Composable
fun SiapNaikScreen(
    onBack: () -> Unit,
    onStarted: () -> Unit,
    onOpenPaywall: () -> Unit,
    onSignIn: () -> Unit,
    onOpenWeather: (mountainId: String, trailId: String) -> Unit,
    onOpenEstimate: (mountainId: String, trailId: String) -> Unit,
    onOpenMountain: (mountainId: String) -> Unit,
    viewModel: PreparationViewModel = hiltViewModel(),
) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val starting by viewModel.starting.collectAsStateWithLifecycle()
    val recording by viewModel.recording.collectAsStateWithLifecycle()
    val gate by viewModel.gate.collectAsStateWithLifecycle()
    var sheet by rememberSaveable { mutableStateOf<SiapNaikSheet?>(null) }
    var dialog by rememberSaveable { mutableStateOf<SiapNaikDialog?>(null) }
    var highlight by rememberSaveable { mutableStateOf(false) }
    val haptic = LocalHapticFeedback.current
    val snackbar = LocalHiqeoSnackbar.current
    val scope = rememberCoroutineScope()
    var scrollToTop by remember { mutableStateOf(0) }

    LaunchedEffect(recording) { if (recording) onStarted() }
    val requestStart = rememberTrackingPermissionRequest(viewModel::startHiking)

    fun start() {
        val pack = state.pack
        val trail = state.trail
        if (pack == null || trail == null) {
            haptic.performHapticFeedback(HapticFeedbackType.Reject)
            highlight = true
            scrollToTop++
            scope.launch { snackbar.showSnackbar(PICK_FIRST) }
        } else if (!state.isDownloaded(pack, trail)) {
            dialog = SiapNaikDialog.Download
        } else {
            viewModel.checkOfflineAccess {
                val packing = state.packing
                if (packing.stage1Done && packing.allPacked) requestStart() else dialog = SiapNaikDialog.Packing
            }
        }
    }

    val close = {
        sheet = null
        viewModel.gate.value = null
    }
    val gatewayOpen = gate != null || sheet == SiapNaikSheet.WeatherGateway || sheet == SiapNaikSheet.EstimateGateway
    val signIn = {
        close()
        onSignIn()
    }
    val openPlans = {
        close()
        onOpenPaywall()
    }
    val offlineGate = gate
    GlassSheetHost(
        sheet = when {
            offlineGate != null -> {
                { OfflineGateSheet(offlineGate, state.signedIn, signIn, openPlans, close) }
            }
            sheet == SiapNaikSheet.Mountain -> {
                {
                    MountainPicker(
                        state,
                        onSelect = { pack, trail ->
                            close()
                            highlight = false
                            viewModel.select(pack, trail)
                            if (!state.isDownloaded(pack)) dialog = SiapNaikDialog.Download
                        },
                        onClear = {
                            close()
                            viewModel.clearSelection()
                        },
                    )
                }
            }
            sheet == SiapNaikSheet.WeatherGateway -> {
                {
                    PlusGatewaySheet(
                        "Cuaca rute", state.signedIn, signIn, openPlans, close,
                        summary = "Buka prakiraan suhu puncak, sinyal bahaya, dan cuaca tiap pos secara offline dengan Hiqeo Plus.",
                    )
                }
            }
            sheet == SiapNaikSheet.EstimateGateway -> {
                {
                    PlusGatewaySheet(
                        "Estimasi & itinerary", state.signedIn, signIn, openPlans, close,
                        summary = "Hitung durasi tiap pos, margin sebelum gelap, serta kebutuhan air dan kalori jalurmu dengan Hiqeo Plus.",
                    )
                }
            }
            else -> null
        },
        title = if (gatewayOpen) "Hiqeo Plus" else "Pilih gunung dan jalur",
        onDismiss = close,
        panelPadding = if (gatewayOpen) GATEWAY_PIKO_OFFSET else 0.dp,
    ) {
        SiapNaikContent(
            state = state,
            starting = starting,
            highlight = highlight,
            scrollToTop = scrollToTop,
            onBack = onBack,
            onPick = { sheet = SiapNaikSheet.Mountain },
            onWeather = { pack, trail -> if (state.hasPlus) onOpenWeather(pack.id, trail.id) else sheet = SiapNaikSheet.WeatherGateway },
            onEstimate = { pack, trail -> if (state.hasPlus) onOpenEstimate(pack.id, trail.id) else sheet = SiapNaikSheet.EstimateGateway },
            onPacking = viewModel::updatePacking,
            onAddCustom = viewModel::addCustomItem,
            onStart = ::start,
        )
    }

    val pack = state.pack
    when (dialog) {
        SiapNaikDialog.Download -> if (pack != null) {
            HiqeoDialog(
                title = "Unduh peta gunung dulu",
                message = "Peta offline ${pack.name} belum tersimpan di perangkat ini. Unduh petanya terlebih dahulu supaya jalur tetap aman dipakai meski sinyal hilang di gunung.",
                confirmLabel = "Unduh peta",
                onConfirm = {
                    dialog = null
                    onOpenMountain(pack.id)
                },
                onDismiss = { dialog = null },
                dismissLabel = "Nanti",
                icon = R.drawable.ic_lucide_download,
            )
        }
        SiapNaikDialog.Packing -> {
            val (title, message) = packingPrompt(state.packing)
            HiqeoDialog(
                title = title,
                message = message,
                confirmLabel = "Cek dulu",
                onConfirm = { dialog = null },
                onDismiss = { dialog = null },
                dismissLabel = "Tetap lanjut",
                onSecondary = {
                    dialog = null
                    requestStart()
                },
            )
        }
        null -> Unit
    }
}

/** 72% tinggi layar, dihitung dari batas sheet 86%. */
private const val PICKER_HEIGHT = 0.72f / 0.86f

/** Judul dan isi dialog konfirmasi saat perlengkapan belum lengkap. */
internal fun packingPrompt(packing: PackingList): Pair<String, String> = when {
    !packing.hasPackingList -> "Daftar perlengkapan masih kosong" to
        "Kamu bisa memakai Paket Cepat 1-ketuk dulu supaya tidak ada barang penting yang tertinggal, atau langsung lanjut mulai pendakian."
    !packing.stage1Done -> "Lanjut ceklis barang masuk tas?" to
        "${packing.selected.size} barang sudah dipilih di Tahap 1, tetapi belum diceklis masuk tas. Mau cek cepat sebentar atau langsung berangkat?"
    else -> "${packing.missingItems.size} barang belum diceklis" to
        "Masih ada ${packing.missingItems.size} barang yang belum ditandai masuk tas. Periksa sebentar biar tenang di jalur, atau langsung lanjut?"
}

/** Port `showOfflineMapAccessGateway`: tamu diarahkan masuk dulu, akun gratis ke Hiqeo Plus. */
@Composable
private fun BoxScope.OfflineGateSheet(gate: OfflineGate, signedIn: Boolean, onSignIn: () -> Unit, onOpenPlans: () -> Unit, onDismiss: () -> Unit) {
    val active = gate.activeName
    if (signedIn) {
        PlusGatewaySheet(
            "Peta offline", true, onSignIn, onOpenPlans, onDismiss,
            title = "Batas 1 Peta Offline Aktif",
            subtitle = if (active != null) "Slot aktif: $active" else "Hiqeo Plus membuka semua peta offline",
            summary = (if (active != null) "Batas 1 peta offline aktif sudah digunakan pada jalur $active. " else "Paket Free hanya dapat membuka 1 peta offline aktif. ") +
                "Buka Hiqeo Plus untuk mengakses ${gate.targetName} dan seluruh peta tersimpan tanpa batas.",
        )
    } else {
        PlusGatewaySheet(
            "Peta offline", false, onSignIn, onOpenPlans, onDismiss,
            title = "Masuk untuk Buka Lebih dari 1 Peta",
            subtitle = null,
            summary = if (active != null) {
                "Untuk membuka lebih dari 1 peta offline, masuk ke akun Hiqeo terlebih dahulu. Saat ini akses gratis di perangkat ini dipakai pada jalur $active."
            } else {
                "Untuk membuka lebih dari 1 peta offline di perangkat ini, masuk ke akun Hiqeo terlebih dahulu."
            },
            signInLabel = "Masuk / Daftar",
            showPlans = false,
        )
    }
}

@Composable
internal fun SiapNaikContent(
    state: PreparationState,
    starting: Boolean,
    highlight: Boolean,
    scrollToTop: Int,
    onBack: () -> Unit,
    onPick: () -> Unit,
    onWeather: (MountainPack, MapTrail) -> Unit,
    onEstimate: (MountainPack, MapTrail) -> Unit,
    onPacking: ((PackingList) -> PackingList) -> Unit,
    onAddCustom: (String) -> Unit,
    onStart: () -> Unit,
) {
    val c = LocalHiqeoColors.current
    val list = rememberLazyListState()
    val reduceMotion = LocalVisualEffectPolicy.current.reduceMotion
    var category by rememberSaveable { mutableStateOf(ALL_CATEGORIES) }
    LaunchedEffect(scrollToTop) { if (scrollToTop > 0) if (reduceMotion) list.scrollToItem(0) else list.animateScrollToItem(0) }
    val packing = state.packing
    val pack = state.pack
    val trail = state.trail
    val visible = when {
        packing.stage1Done -> packing.selectedItems
        category == ALL_CATEGORIES -> packing.catalog
        else -> packing.catalog.filter { it.category == category }
    }
    Column(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Horizontal)).imePadding()) {
        // Di luar daftar, supaya isi yang digulir tidak lewat di balik jam dan ikon status bar.
        // Area sentuh tombol 48 dp memusatkan lingkaran 44 dp; jarak di sekelilingnya dikurangi 2 dp.
        Row(
            Modifier
                .hiqeoContentWidth()
                .padding(start = 16.dp, top = WindowInsets.safeDrawing.asPaddingValues().calculateTopPadding() + 10.dp, end = 16.dp, bottom = 6.dp)
                .offset(x = (-2).dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            HiqeoIconButton(R.drawable.ic_lucide_chevron_left, "Kembali", onBack)
            Spacer(Modifier.width(10.dp))
            Text(
                "Siapkan Pendakian",
                Modifier.weight(1f).semantics { heading() },
                style = MaterialTheme.typography.headlineSmall.copy(fontSize = 21.sp, fontWeight = FontWeight.ExtraBold),
                color = c.textPrimary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        LazyColumn(
            Modifier.weight(1f).hiqeoContentWidth(),
            state = list,
            contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 10.dp, bottom = 28.dp),
        ) {
            item(key = "top") {
                if (pack == null) EmptyMountainPrompt(highlight, onPick) else MountainHero(pack, trail, state.isDownloaded(pack), onPick)
                if (pack != null && trail != null) {
                    Spacer(Modifier.height(16.dp))
                    PrepShortcuts(state.weatherGlance, state.estimateGlance, { onWeather(pack, trail) }, { onEstimate(pack, trail) })
                }
                OpenCanvasDivider(verticalSpacing = 26.dp)
                PackingHeader(packing, onPacking)
                Spacer(Modifier.height(14.dp))
                if (packing.stage1Done) {
                    PackedProgress(packing, onPacking)
                } else {
                    PackingPicker(packing, routeRecommendedPreset(pack?.let { trail?.maxElevationM ?: it.elevationM.toDouble() }, trail?.distanceM), category, { category = it }, onPacking, onAddCustom)
                }
                HorizontalDivider(thickness = 0.75.dp, color = c.hairline)
            }
            itemsIndexed(visible, key = { _, item -> item.id }) { i, item ->
                if (i > 0) HorizontalDivider(thickness = 0.75.dp, color = c.hairline)
                if (packing.stage1Done) {
                    PackingRow(item, null, item.id in packing.packed, strike = true) { onPacking { it.togglePacked(item.id) } }
                } else {
                    PackingRow(item, item.category.takeIf { category == ALL_CATEGORIES }, item.id in packing.selected, strike = false) { onPacking { it.toggleSelected(item.id) } }
                }
            }
        }
        Column(Modifier.fillMaxWidth().background(c.background.copy(alpha = 0.96f))) {
            HorizontalDivider(thickness = 0.75.dp, color = c.hairline)
            val safeBottom = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
            SwipeToStartSlider(
                label = if (starting) "Memulai pendakian..." else "Geser untuk mulai pendakian",
                onCompleted = onStart,
                modifier = Modifier.hiqeoContentWidth().padding(start = 16.dp, top = 12.dp, end = 16.dp, bottom = maxOf(12.dp, safeBottom + 8.dp)),
                enabled = !starting,
            )
        }
    }
}

@Composable
private fun EmptyMountainPrompt(highlight: Boolean, onPick: () -> Unit) {
    val c = LocalHiqeoColors.current
    val shape = RoundedCornerShape(22.dp)
    Row(
        Modifier
            .fillMaxWidth()
            .clip(shape)
            .clickable(role = Role.Button, onClick = onPick)
            .insetBorder(if (highlight) 1.2.dp else 0.85.dp, if (highlight) c.warning else c.hairline, shape)
            .padding(18.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f)) {
            Text("Pilih gunung yang ingin didaki", style = hiqeoText(18.0, FontWeight.ExtraBold), color = c.textPrimary)
            Spacer(Modifier.height(4.dp))
            Text("Tentukan gunung tujuan dan jalur pendakiannya", style = hiqeoText(13.0), color = c.textSecondary)
        }
        Spacer(Modifier.width(12.dp))
        Icon(painterResource(R.drawable.ic_lucide_chevron_right), null, Modifier.size(18.dp), tint = c.textPrimary)
    }
    if (highlight) {
        Row(Modifier.padding(top = 10.dp).semantics { liveRegion = LiveRegionMode.Polite }, verticalAlignment = Alignment.CenterVertically) {
            Icon(painterResource(R.drawable.ic_lucide_triangle_alert), null, Modifier.size(15.dp), tint = c.warningText)
            Spacer(Modifier.width(6.dp))
            Text(PICK_FIRST, style = hiqeoText(12.0, FontWeight.SemiBold), color = c.warningText)
        }
    }
}

@Composable
private fun MountainHero(pack: MountainPack, trail: MapTrail?, offlineReady: Boolean, onPick: () -> Unit) {
    val description = "${pack.name}, ${trail?.name.orEmpty()}, ${pack.elevationM} mdpl, ${if (offlineReady) "peta offline siap" else "peta belum diunduh"}"
    GradientCard(MeshPalette.PeriwinkleCrest, Modifier.fillMaxWidth(), onClick = onPick, onClickLabel = "Ganti gunung") {
        Column(Modifier.clearAndSetSemantics { contentDescription = description }) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                InkPill {
                    Icon(painterResource(if (offlineReady) R.drawable.ic_lucide_circle_check else R.drawable.ic_lucide_download), null, Modifier.size(13.dp), tint = MeshInk.primary)
                    Spacer(Modifier.width(5.dp))
                    Text(if (offlineReady) "Peta offline siap" else "Belum diunduh", style = hiqeoText(11.0, FontWeight.Bold), color = MeshInk.primary)
                }
                Spacer(Modifier.width(8.dp))
                InkPill {
                    Text("Ganti", style = hiqeoText(11.5, FontWeight.Bold), color = MeshInk.primary)
                    Spacer(Modifier.width(3.dp))
                    Icon(painterResource(R.drawable.ic_lucide_chevron_right), null, Modifier.size(14.dp), tint = MeshInk.primary)
                }
            }
            Spacer(Modifier.height(16.dp))
            Row(verticalAlignment = Alignment.Bottom) {
                Column(Modifier.weight(1f)) {
                    Text(pack.name, style = hiqeoText(21.0, FontWeight.ExtraBold), color = MeshInk.primary, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    Spacer(Modifier.height(3.dp))
                    Text(
                        listOfNotNull(trail?.name, pack.province).joinToString(" · "),
                        style = hiqeoText(13.0, FontWeight.SemiBold),
                        color = MeshInk.secondary,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                Spacer(Modifier.width(12.dp))
                Column(horizontalAlignment = Alignment.End) {
                    DotMatrixText("${pack.elevationM}", dot = 2.9.dp, gap = 0.9.dp, letterSpacing = 2.5.dp, color = MeshInk.primary)
                    Spacer(Modifier.height(3.dp))
                    Text("mdpl", style = hiqeoText(11.0, FontWeight.Bold), color = MeshInk.secondary)
                }
            }
        }
    }
}

/** Pil transparan di atas kartu mesh. */
@Composable
private fun InkPill(content: @Composable () -> Unit) = Row(
    Modifier.background(MeshInk.chipFill, CircleShape).insetBorder(1.dp, MeshInk.chipBorder, CircleShape).padding(horizontal = 10.dp, vertical = 5.dp),
    verticalAlignment = Alignment.CenterVertically,
) { content() }

@Composable
private fun PrepShortcuts(weather: String?, estimate: String?, onWeather: () -> Unit, onEstimate: () -> Unit) {
    TwoColumnRow(gap = 20.dp, right = { PrepShortcut(R.drawable.ic_lucide_clock, "Estimasi", estimate, onEstimate) }) {
        PrepShortcut(R.drawable.ic_lucide_cloud, "Cuaca rute", weather, onWeather)
    }
}

@Composable
private fun PrepShortcut(@DrawableRes icon: Int, label: String, glance: String?, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    Column(
        Modifier
            .fillMaxSize()
            .clip(RoundedCornerShape(14.dp))
            .clickable(role = Role.Button) {
                haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                onClick()
            }
            .heightIn(min = 52.dp)
            .padding(horizontal = 4.dp, vertical = 10.dp),
        verticalArrangement = Arrangement.Center,
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(painterResource(icon), null, Modifier.size(17.dp), tint = c.primary)
            Spacer(Modifier.width(8.dp))
            Text(label, Modifier.weight(1f), style = MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.ExtraBold), color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Icon(painterResource(R.drawable.ic_lucide_chevron_right), null, Modifier.size(15.dp), tint = c.textSecondary)
        }
        if (glance != null) {
            Text(
                glance,
                Modifier.padding(start = 25.dp, top = 4.dp),
                style = hiqeoText(12.0, FontWeight.SemiBold).tabular(),
                color = c.textSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

@Composable
private fun PackingHeader(packing: PackingList, onPacking: ((PackingList) -> PackingList) -> Unit) {
    val c = LocalHiqeoColors.current
    val selected = packing.selected.size
    val packed = packing.packed.size
    val progress = if (packing.stage1Done) packed / selected.coerceAtLeast(1).toFloat() else (selected / 16f).coerceIn(0f, 1f)
    Row(verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(38.dp).clearAndSetSemantics {}, contentAlignment = Alignment.Center) {
            Canvas(Modifier.fillMaxSize()) {
                val radius = size.minDimension / 2 - 2.5.dp.toPx()
                drawCircle(c.hairline.copy(alpha = c.hairline.alpha * 0.9f), radius, style = Stroke(2.4.dp.toPx()))
                drawArc(
                    c.primary, -90f, 360f * progress, useCenter = false,
                    topLeft = Offset(center.x - radius, center.y - radius), size = Size(radius * 2, radius * 2),
                    style = Stroke(2.6.dp.toPx(), cap = StrokeCap.Round), alpha = if (progress > 0f) 1f else 0f,
                )
            }
            Text("${if (packing.stage1Done) packed else selected}", style = hiqeoText(12.0, FontWeight.ExtraBold).tabular(), color = c.primary)
        }
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text("Daftar perlengkapan", Modifier.semantics { heading() }, style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.ExtraBold), color = c.textPrimary)
            Spacer(Modifier.height(2.dp))
            Text(
                if (packing.stage1Done) "$packed / $selected barang masuk tas" else "$selected / ${packing.catalog.size} barang dipilih",
                style = MaterialTheme.typography.bodySmall.copy(fontSize = 12.sp, fontWeight = FontWeight.SemiBold).tabular(),
                color = if (packing.stage1Done && packing.allPacked) c.textPrimary else c.textSecondary,
            )
        }
        if (packing.stage1Done) {
            HiqeoTextButton("Ubah daftar", { onPacking(PackingList::editStage1) })
        } else if (selected > 0) {
            HiqeoTextButton("Reset", { onPacking(PackingList::cleared) }, color = c.textSecondary)
        }
    }
}

private const val ALL_CATEGORIES = "Semua"

/** Tahap 1: paket cepat, barang tambahan, filter kategori, dan tombol Selesai. */
@Composable
private fun PackingPicker(
    packing: PackingList,
    recommended: List<String>,
    category: String,
    onCategory: (String) -> Unit,
    onPacking: ((PackingList) -> PackingList) -> Unit,
    onAddCustom: (String) -> Unit,
) {
    val c = LocalHiqeoColors.current
    val presets = listOf("Rekomendasi jalur ini" to recommended, "Tek-tok Ringan" to TEKTOK_PRESET, "Camp 2H1M" to CAMP_PRESET)
    Text("Paket cepat", style = MaterialTheme.typography.labelMedium, color = c.textSecondary)
    Spacer(Modifier.height(4.dp))
    LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        items(presets, key = { it.first }) { (label, ids) ->
            OpenCanvasChip(label, packing.selected.isNotEmpty() && packing.selected == ids.toSet()) { onPacking { it.applyPreset(ids) } }
        }
    }
    Spacer(Modifier.height(10.dp))
    CustomItemField(onAddCustom)
    Spacer(Modifier.height(10.dp))
    LazyRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        items(listOf(ALL_CATEGORIES) + packing.catalog.map { it.category }.distinct(), key = { it }) { name ->
            OpenCanvasChip(name, name == category) { onCategory(name) }
        }
    }
    Spacer(Modifier.height(10.dp))
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text("${packing.selected.size} barang dipilih", Modifier.weight(1f), style = hiqeoText(13.0, FontWeight.Bold).tabular(), color = c.textSecondary)
        HiqeoButton("Selesai", { onPacking(PackingList::finishStage1) }, Modifier.width(120.dp), enabled = packing.hasPackingList, minHeight = 48.dp)
    }
    Spacer(Modifier.height(10.dp))
}

@Composable
private fun CustomItemField(onAdd: (String) -> Unit) {
    val c = LocalHiqeoColors.current
    var text by rememberSaveable { mutableStateOf("") }
    var focused by remember { mutableStateOf(false) }
    val style = MaterialTheme.typography.bodyLarge
    val submit = {
        onAdd(text)
        text = ""
    }
    Row(verticalAlignment = Alignment.CenterVertically) {
        BasicTextField(
            text,
            { text = it.take(80) },
            Modifier
                .weight(1f)
                .onFocusChanged { focused = it.isFocused }
                .semantics { contentDescription = "Tambah barang sendiri" }
                .drawBehind {
                    val width = (if (focused) 1.4.dp else 0.9.dp).toPx()
                    drawLine(if (focused) c.primary else c.hairline, Offset(0f, size.height - width / 2), Offset(size.width, size.height - width / 2), width)
                }
                .padding(horizontal = 2.dp, vertical = 12.dp),
            textStyle = style.copy(color = c.textPrimary),
            singleLine = true,
            cursorBrush = SolidColor(c.primary),
            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
            keyboardActions = KeyboardActions { submit() },
            decorationBox = { inner ->
                if (text.isEmpty()) Text("Tambah barang sendiri...", style = style, color = c.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                inner()
            },
        )
        Spacer(Modifier.width(10.dp))
        Box(
            Modifier.size(44.dp).clip(CircleShape).background(c.primary).clickable(onClickLabel = "Tambah barang", role = Role.Button, onClick = submit),
            contentAlignment = Alignment.Center,
        ) { Icon(painterResource(R.drawable.ic_lucide_plus), "Tambah barang", Modifier.size(18.dp), tint = c.onPrimary) }
    }
}

/** Port `_OpenCanvasChip`: pil 34 dp di dalam area sentuh 44 dp. */
@Composable
private fun OpenCanvasChip(label: String, selected: Boolean, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    Box(
        Modifier.sizeIn(minWidth = 44.dp, minHeight = 44.dp).clip(CircleShape).selectable(selected, role = Role.Button) {
            haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
            onClick()
        },
        contentAlignment = Alignment.Center,
    ) {
        Box(
            Modifier
                .height(34.dp)
                .background(if (selected) c.primary else Color.Transparent, CircleShape)
                .insetBorder(if (selected) 1.dp else 0.85.dp, if (selected) c.primary else c.hairline, CircleShape)
                .padding(horizontal = 12.dp),
            contentAlignment = Alignment.Center,
        ) { Text(label, style = hiqeoText(12.0, FontWeight.SemiBold), color = if (selected) c.onPrimary else c.textSecondary, maxLines = 1) }
    }
}

@Composable
private fun PackedProgress(packing: PackingList, onPacking: ((PackingList) -> PackingList) -> Unit) {
    val c = LocalHiqeoColors.current
    val fraction = packing.packed.size / packing.selected.size.coerceAtLeast(1).toFloat()
    Row(verticalAlignment = Alignment.CenterVertically) {
        Canvas(Modifier.weight(1f).height(5.dp).semantics { progressBarRangeInfo = ProgressBarRangeInfo(fraction, 0f..1f) }) {
            drawRoundRect(c.hairline, cornerRadius = CornerRadius(4.dp.toPx()))
            if (fraction > 0f) drawRoundRect(c.primary, size = Size(size.width * fraction, size.height), cornerRadius = CornerRadius(4.dp.toPx()))
        }
        Spacer(Modifier.width(12.dp))
        HiqeoTextButton(
            if (packing.allPacked) "Batal semua" else "Ceklis semua",
            { onPacking { it.setAllPacked(!it.allPacked) } },
            contentPadding = PaddingValues(horizontal = 10.dp),
        )
    }
    Spacer(Modifier.height(6.dp))
}

@Composable
private fun PackingRow(item: PackingItem, subtitle: String?, checked: Boolean, strike: Boolean, onToggle: () -> Unit) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    val done = checked && strike
    Row(
        Modifier
            .fillMaxWidth()
            .toggleable(checked, role = Role.Checkbox) {
                haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                onToggle()
            }
            .heightIn(min = 48.dp)
            .padding(vertical = 11.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        CheckCircle(checked)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(
                item.name,
                style = hiqeoText(13.5, if (checked && !strike) FontWeight.Bold else FontWeight.Medium).copy(textDecoration = if (done) TextDecoration.LineThrough else null),
                color = if (done) c.textSecondary else c.textPrimary,
            )
            if (subtitle != null) Text(subtitle, Modifier.padding(top = 1.dp), style = hiqeoText(11.5), color = c.textSecondary)
        }
    }
}

/** Lingkaran centang perlengkapan (20/1,5/12 dp) dan estimasi (18/1,4/11 dp); isi memudar 140 ms. */
@Composable
internal fun CheckCircle(checked: Boolean, compact: Boolean = false) {
    val c = LocalHiqeoColors.current
    val spec = if (LocalVisualEffectPolicy.current.reduceMotion) snap<Color>() else tween(140, easing = LinearEasing)
    val fill by animateColorAsState(if (checked) c.primary else c.primary.copy(alpha = 0f), spec, label = "checkFill")
    val border by animateColorAsState(if (checked) c.primary else c.textSecondary, spec, label = "checkBorder")
    Box(
        Modifier.size(if (compact) 18.dp else 20.dp).background(fill, CircleShape).border(if (compact) 1.4.dp else 1.5.dp, border, CircleShape),
        contentAlignment = Alignment.Center,
    ) { if (checked) Icon(painterResource(R.drawable.ic_lucide_check), null, Modifier.size(if (compact) 11.dp else 12.dp), tint = c.onPrimary) }
}

/** Isi sheet "Pilih gunung & jalur". */
@Composable
private fun MountainPicker(state: PreparationState, onSelect: (MountainPack, MapTrail) -> Unit, onClear: () -> Unit) {
    val c = LocalHiqeoColors.current
    var query by rememberSaveable { mutableStateOf("") }
    var province by rememberSaveable { mutableStateOf<String?>(null) }
    val visible = remember(state.packs, query, province) { state.packs.matching(query, province) }
    GlassSheetPanel(Modifier.fillMaxHeight(PICKER_HEIGHT)) {
        Column(Modifier.fillMaxSize()) {
            Spacer(Modifier.height(10.dp))
            SheetHandle(Modifier.align(Alignment.CenterHorizontally))
            Row(Modifier.padding(start = 20.dp, top = 14.dp, end = 20.dp, bottom = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                Text("Pilih gunung & jalur", Modifier.weight(1f).semantics { heading() }, style = hiqeoText(18.0, FontWeight.ExtraBold), color = c.textPrimary)
                if (state.pack != null) HiqeoTextButton("Hapus pilihan", onClear)
            }
            HiqeoSearchField(query, { query = it }, stringResource(R.string.map_search), Modifier.padding(start = 20.dp, end = 20.dp, bottom = 12.dp), compact = true)
            HorizontalDivider(thickness = 1.dp, color = c.hairline)
            LazyColumn(
                Modifier.weight(1f),
                contentPadding = PaddingValues(start = 20.dp, top = 8.dp, end = 20.dp, bottom = 20.dp + WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()),
            ) {
                // Chip ikut bergulir supaya daftar tetap punya ruang saat keyboard terbuka.
                item(key = "provinces") { ProvinceChips(state.packs.provinces(), province, { province = it }) }
                if (visible.isEmpty() && state.packs.isNotEmpty()) {
                    item(key = "empty") {
                        val searching = query.isNotBlank()
                        val empty = emptyCatalog(searching, province)
                        HiqeoStateView(
                            if (searching) R.drawable.ic_lucide_search else R.drawable.ic_lucide_mountain,
                            empty.title,
                            empty.message,
                            Modifier.padding(top = 12.dp),
                            actionLabel = empty.action,
                            onAction = { if (searching) query = "" else province = null },
                        )
                    }
                }
                itemsIndexed(visible, key = { _, pack -> pack.id }) { i, pack ->
                    if (i > 0) HorizontalDivider(thickness = 0.75.dp, color = c.hairline)
                    MountainEntry(pack, state, onSelect)
                }
            }
        }
    }
}

@Composable
private fun MountainEntry(pack: MountainPack, state: PreparationState, onSelect: (MountainPack, MapTrail) -> Unit) {
    val c = LocalHiqeoColors.current
    val (icon, status) = when {
        state.isLocked(pack) -> R.drawable.ic_lucide_lock to "Terkunci"
        state.isDownloaded(pack) -> R.drawable.ic_lucide_circle_check to "Peta offline siap"
        else -> R.drawable.ic_lucide_download to "Belum diunduh"
    }
    Column(Modifier.padding(vertical = 10.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(pack.name, Modifier.weight(1f), style = hiqeoText(15.0, FontWeight.ExtraBold), color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Spacer(Modifier.width(8.dp))
            Text("${groupDigits(pack.elevationM)} mdpl", style = hiqeoText(12.0, FontWeight.SemiBold).tabular(), color = c.textSecondary)
        }
        Spacer(Modifier.height(4.dp))
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(painterResource(icon), null, Modifier.size(13.dp), tint = c.textSecondary)
            Spacer(Modifier.width(5.dp))
            Text("$status · ${pack.province}", style = hiqeoText(11.5, FontWeight.SemiBold), color = c.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        Spacer(Modifier.height(4.dp))
        pack.pack.trails.forEach { trail ->
            val selected = state.pack?.id == pack.id && state.trail?.id == trail.id
            Row(
                Modifier.fillMaxWidth().selectable(selected, role = Role.Button) { onSelect(pack, trail) }.heightIn(min = 48.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(painterResource(R.drawable.ic_lucide_mountain), null, Modifier.size(17.dp), tint = c.primary)
                Spacer(Modifier.width(16.dp))
                Text(trail.name, Modifier.weight(1f), style = hiqeoText(14.0, FontWeight.SemiBold), color = c.textPrimary)
                Icon(
                    painterResource(if (selected) R.drawable.ic_lucide_circle_check else R.drawable.ic_lucide_chevron_right),
                    null,
                    Modifier.size(18.dp),
                    tint = if (selected) c.primary else c.textSecondary,
                )
            }
        }
    }
}
