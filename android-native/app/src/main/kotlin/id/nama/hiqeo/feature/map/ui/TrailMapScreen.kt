package id.nama.hiqeo.feature.map.ui

import android.Manifest
import android.annotation.SuppressLint
import android.graphics.Color as AndroidColor
import androidx.activity.compose.BackHandler
import androidx.activity.compose.LocalActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.annotation.DrawableRes
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.app.ActivityCompat
import androidx.core.view.WindowCompat
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.mapbox.android.gestures.MoveGestureDetector
import com.mapbox.maps.CameraOptions
import com.mapbox.maps.EdgeInsets
import com.mapbox.maps.MapLoadingErrorType
import com.mapbox.maps.MapView
import com.mapbox.maps.Style
import com.mapbox.maps.plugin.animation.MapAnimationOptions
import com.mapbox.maps.plugin.animation.easeTo
import com.mapbox.maps.plugin.attribution.attribution
import com.mapbox.maps.plugin.gestures.OnMapClickListener
import com.mapbox.maps.plugin.gestures.OnMoveListener
import com.mapbox.maps.plugin.gestures.gestures
import com.mapbox.maps.plugin.logo.logo
import id.nama.hiqeo.BuildConfig
import id.nama.hiqeo.R
import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.core.network.internetAvailability
import id.nama.hiqeo.feature.tracking.service.hasFineLocation
import id.nama.hiqeo.feature.tracking.service.isLocationEnabled
import id.nama.hiqeo.feature.tracking.ui.openLocationSettings
import id.nama.hiqeo.feature.trails.domain.GuidanceState
import id.nama.hiqeo.feature.trails.domain.GuidanceUnavailableReason
import id.nama.hiqeo.ui.components.HiqeoDialog
import id.nama.hiqeo.ui.components.HiqeoIconButton
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.LocalHiqeoSnackbar
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.glass.GlassSurface
import id.nama.hiqeo.ui.glass.GlassTier
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.HiqeoMotion
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import kotlin.math.abs
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Panel bawah; hanya satu yang tampil. Prioritas: petunjuk, kompas, HUD pendakian, lalu pratinjau. */
private enum class MapPanel { Directions, Compass, Hud, Preview }

@Composable
fun TrailMapScreen(onBack: () -> Unit, onSiapNaik: () -> Unit, onOpenLive: () -> Unit, onSos: () -> Unit, viewModel: TrailMapViewModel = hiltViewModel()) {
    if (BuildConfig.MAPBOX_ACCESS_TOKEN.isBlank()) {
        Box(Modifier.fillMaxSize()) {
            MapStateView(R.drawable.ic_lucide_map, "Peta belum siap", stringResource(R.string.map_not_configured))
            Box(Modifier.safeDrawingPadding()) { MapTopBar("", onBack) }
        }
    } else {
        TrailMap(onBack, onSiapNaik, onOpenLive, onSos, viewModel)
    }
}

/** Port `map_page.dart`: peta penuh layar, kontrol kaca di kanan atas, dan satu panel di bawah. */
@SuppressLint("Lifecycle") // Dibuang manual: peta bisa hilang sebelum lifecycle layarnya berakhir.
@Composable
private fun TrailMap(onBack: () -> Unit, onSiapNaik: () -> Unit, onOpenLive: () -> Unit, onSos: () -> Unit, viewModel: TrailMapViewModel) {
    val context = LocalContext.current
    val density = LocalDensity.current
    val layoutDirection = LocalLayoutDirection.current
    val colors = LocalHiqeoColors.current
    val haptics = LocalHapticFeedback.current
    val snackbar = LocalHiqeoSnackbar.current
    val scope = rememberCoroutineScope()
    val reduceMotion = LocalVisualEffectPolicy.current.reduceMotion
    val safe = WindowInsets.safeDrawing

    val info by viewModel.info.collectAsStateWithLifecycle()
    val routeState by viewModel.route.collectAsStateWithLifecycle()
    val hike by viewModel.hike.collectAsStateWithLifecycle()
    val descent by viewModel.descent.collectAsStateWithLifecycle()
    val fix by viewModel.fix.collectAsStateWithLifecycle()
    val guidance by viewModel.guidance.collectAsStateWithLifecycle()
    val locationBlock by viewModel.locationBlock.collectAsStateWithLifecycle()

    var satellite by rememberSaveable { mutableStateOf(false) }
    var threeD by rememberSaveable { mutableStateOf(false) }
    var menuOpen by rememberSaveable { mutableStateOf(false) }
    var compassOpen by rememberSaveable { mutableStateOf(false) }
    var directionsOpen by rememberSaveable { mutableStateOf(false) }
    var minimized by rememberSaveable { mutableStateOf(false) }
    var selected by remember { mutableStateOf<WaypointItem?>(null) }
    var cameraMoved by remember { mutableStateOf(false) }
    var awaitingFix by remember { mutableStateOf(false) }
    var bottomHeight by remember { mutableIntStateOf(0) }
    var blockDialog by remember { mutableStateOf<GuidanceUnavailableReason?>(null) }
    /** Aksi setelah mode turun diakhiri; null berarti dialog konfirmasi tertutup. */
    var endDescent by remember { mutableStateOf<(() -> Unit)?>(null) }

    val route = (routeState as? TrailLoadState.Loaded)?.route
    val active = hike != null || descent != null
    val items = remember(route) { route?.let(::waypointItems).orEmpty() }
    // Garis katalog tampil lebih dulu, lalu diganti jalur GPX yang lebih rinci.
    val segments: List<List<LatLng>> = remember(route, info) {
        route?.simplifiedSegments?.filter { it.size >= 2 }?.map { segment -> segment.map { it.position } }?.ifEmpty { null }
            ?: listOfNotNull(info?.trail?.points)
    }
    val panel = when {
        directionsOpen && active -> MapPanel.Directions
        compassOpen -> MapPanel.Compass
        active -> MapPanel.Hud
        else -> MapPanel.Preview
    }

    val mapView = remember { trailMapView(context) }
    val bearing = remember { mutableDoubleStateOf(0.0) }
    var style by remember { mutableStateOf<Style?>(null) }

    fun insets(top: Dp = 88.dp, side: Dp = 44.dp, bottom: Dp = 56.dp) = with(density) {
        EdgeInsets(
            (safe.getTop(this) + top.toPx()).toDouble(),
            (safe.getLeft(this, layoutDirection) + side.toPx()).toDouble(),
            (safe.getBottom(this) + bottomHeight + bottom.toPx()).toDouble(),
            (safe.getRight(this, layoutDirection) + side.toPx()).toDouble(),
        )
    }
    val animateMs = if (reduceMotion) 0L else 500L
    fun fitTrail(animate: Boolean = true) {
        cameraMoved = false
        mapView.fitTo(segments.flatten(), insets(), pitch = if (threeD) PITCH_3D else 0.0, animateMs = if (animate) animateMs else 0)
    }
    val guidanceTarget = when (val g = guidance) {
        is GuidanceState.StraightLine -> g.targetPoint
        is GuidanceState.FollowingTrail -> g.targetPoint
        else -> null
    }
    fun fitGuidance() {
        val path = (guidance as? GuidanceState.FollowingTrail)?.guidePath.orEmpty()
        cameraMoved = false
        mapView.fitTo(listOfNotNull(fix?.position, guidanceTarget) + path, insets(top = 72.dp, bottom = 40.dp), maxZoom = 17.0, animateMs = animateMs)
    }

    // Gaya peta dan isinya.
    var styleAttempt by remember { mutableIntStateOf(0) }
    var styleFailed by remember { mutableStateOf(false) }
    var tilesFailed by remember { mutableStateOf(false) }
    var issueDismissed by remember { mutableStateOf(false) }
    val online by remember(context) { context.internetAvailability() }.collectAsStateWithLifecycle(true)
    val saved by viewModel.saved.collectAsStateWithLifecycle()
    fun onStyleReady(loaded: Style) {
        loaded.addTrailLayers(route = colors.primary, casing = colors.background, warning = colors.warning)
        style = loaded
    }
    fun useBlankStyle() {
        if (style != null || styleFailed) return
        styleFailed = true
        mapView.loadBlankStyle(::onStyleReady)
    }
    LaunchedEffect(satellite, colors.isDark, styleAttempt) {
        style = null
        styleFailed = false
        tilesFailed = false
        issueDismissed = false
        mapView.loadTrailStyle(satellite, ::onStyleReady)
        // Sinyal lemah bisa menggantung lama tanpa galat: jalur tetap harus tampil.
        delay(STYLE_TIMEOUT_MS)
        useBlankStyle()
    }
    // Internet kembali: peta dasar yang tadi gagal dimuat ulang tanpa menunggu pengguna.
    LaunchedEffect(online) { if (online && (styleFailed || tilesFailed)) styleAttempt++ }
    val issue = mapIssue(styleFailed, tilesFailed, online, saved).takeUnless { issueDismissed }
    LaunchedEffect(style, threeD) {
        val s = style ?: return@LaunchedEffect
        s.setDim(colors.isDark && !satellite && !threeD)
        s.setTerrain3D(threeD)
    }
    LaunchedEffect(style, segments) { style?.setData(TrailSource.ROUTE, lineFeatures(segments)) }
    LaunchedEffect(style, items) { style?.setData(TrailSource.POINTS, waypointFeatures(items)) }
    LaunchedEffect(style, hike?.track) { style?.setData(TrailSource.TRACK, lineFeatures(listOfNotNull(hike?.track))) }
    LaunchedEffect(style, fix) { style?.setData(TrailSource.USER, pointFeature(fix?.position)) }
    LaunchedEffect(style, guidance, fix) {
        val s = style ?: return@LaunchedEffect
        val from = fix?.position
        val follow = guidance as? GuidanceState.FollowingTrail
        val direct = guidance as? GuidanceState.StraightLine
        s.setData(TrailSource.GUIDE, lineFeatures(listOfNotNull(follow?.guidePath)))
        s.setData(TrailSource.DIRECT, lineFeatures(if (direct != null && from != null) listOf(listOf(from, direct.targetPoint)) else emptyList()))
    }
    LaunchedEffect(style, guidanceTarget, selected) { style?.setData(TrailSource.RING, pointFeature(guidanceTarget ?: selected?.position)) }

    // Kamera: bingkai pertama menunggu tinggi panel supaya kedua ujung jalur tidak tertutup.
    var framedTrail by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(info?.trail?.id, segments.isEmpty()) {
        val id = info?.trail?.id
        if (id == null || segments.isEmpty() || id == framedTrail) return@LaunchedEffect
        repeat(2) { withFrameNanos {} }
        fitTrail(animate = framedTrail != null)
        framedTrail = id
        selected = null
    }
    LaunchedEffect(directionsOpen, guidanceTarget != null, bottomHeight) {
        if (!directionsOpen || guidanceTarget == null || cameraMoved) return@LaunchedEffect
        // Tinggi panel berubah beberapa kali selama animasi; bingkai sekali setelah diam supaya posisi pengguna tidak tertutup.
        delay(150)
        fitGuidance()
    }
    LaunchedEffect(awaitingFix, fix) {
        val at = fix?.position
        if (!awaitingFix || at == null) return@LaunchedEffect
        awaitingFix = false
        mapView.fitTo(listOf(at), insets(), pitch = if (threeD) PITCH_3D else 0.0, maxZoom = 14.5, animateMs = animateMs)
        cameraMoved = true
    }
    // Atribusi Mapbox wajib terlihat, jadi selalu ditaruh tepat di atas panel.
    val lightOrnaments = satellite || (colors.isDark && !threeD)
    LaunchedEffect(bottomHeight, lightOrnaments) {
        with(density) {
            val bottom = safe.getBottom(this) + bottomHeight + 14.dp.toPx()
            val left = safe.getLeft(this, layoutDirection) + 16.dp.toPx()
            mapView.logo.updateSettings {
                marginBottom = bottom
                marginLeft = left
            }
            mapView.attribution.updateSettings {
                marginBottom = bottom
                marginLeft = left + 92.dp.toPx()
                iconColor = if (lightOrnaments) AndroidColor.WHITE else MAPBOX_ATTRIBUTION_BLUE
            }
        }
    }
    LaunchedEffect(directionsOpen) { viewModel.setGuiding(directionsOpen) }
    LaunchedEffect(active) { if (!active) directionsOpen = false }

    MapListeners(mapView, items, onSelect = { selected = it }, onMoved = { cameraMoved = true }, onBearing = { bearing.doubleValue = it }) { error ->
        when (error) {
            MapLoadingErrorType.STYLE -> useBlankStyle()
            MapLoadingErrorType.TILE, MapLoadingErrorType.SOURCE -> tilesFailed = true
            else -> Unit
        }
    }
    MapStatusBarIcons(darkIcons = !lightOrnaments)

    // Lokasi: izin diminta hanya saat fitur yang membutuhkannya dipakai.
    val activity = LocalActivity.current
    var pending by remember { mutableStateOf<(() -> Unit)?>(null) }
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
        viewModel.refreshLocationAccess()
        when {
            !hasFineLocation(context) ->
                // Ditolak permanen: Android tidak lagi menampilkan dialog, jadi arahkan ke pengaturan.
                if (activity != null && !ActivityCompat.shouldShowRequestPermissionRationale(activity, Manifest.permission.ACCESS_FINE_LOCATION)) {
                    blockDialog = GuidanceUnavailableReason.NeedsPermission
                }
            !isLocationEnabled(context) -> blockDialog = GuidanceUnavailableReason.NeedsLocation
            else -> pending?.invoke()
        }
        pending = null
    }
    fun withLocation(action: () -> Unit) = when (locationBlock) {
        null -> action()
        GuidanceUnavailableReason.NeedsPermission -> {
            pending = action
            permission.launch(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION))
        }
        else -> blockDialog = GuidanceUnavailableReason.NeedsLocation
    }
    LifecycleResumeEffect(Unit) {
        viewModel.refreshLocationAccess()
        onPauseOrDispose {}
    }

    fun leave() {
        if (descent != null) endDescent = onBack else onBack()
    }
    BackHandler(directionsOpen || compassOpen || selected != null || descent != null) {
        when {
            directionsOpen -> directionsOpen = false
            compassOpen -> compassOpen = false
            selected != null -> selected = null
            else -> leave()
        }
    }

    Box(Modifier.fillMaxSize()) {
        AndroidView(
            factory = { mapView },
            modifier = Modifier.fillMaxSize().semantics { contentDescription = "Peta jalur ${info?.trail?.name.orEmpty()}" },
            // MapView memegang konteks GL dan listener; lepas bersih saat composable dibuang.
            onRelease = { it.onDestroy() },
        )
        // Peta yang diredupkan masih abu-abu sedang dan satelit bisa bersalju: tanpa tirai ini ikon putih hanya ±3:1.
        if (lightOrnaments) {
            Box(Modifier.fillMaxWidth().background(Brush.verticalGradient(listOf(Color.Black.copy(alpha = 0.55f), Color.Transparent))).statusBarsPadding().height(20.dp))
        }
        MapOverlayTheme {
            Column(Modifier.fillMaxSize().safeDrawingPadding()) {
                Box(Modifier.weight(1f).fillMaxWidth().padding(start = 14.dp, top = 8.dp, end = 14.dp)) {
                    MapIconButton(R.drawable.ic_lucide_chevron_left, stringResource(R.string.back), ::leave)
                    if (locationBlock == null && fix == null && (awaitingFix || active) && panel != MapPanel.Directions) {
                        MapFloatingPill("Membaca sinyal GPS...", Modifier.align(Alignment.TopCenter).padding(top = 6.dp)) {
                            CircularProgressIndicator(Modifier.size(14.dp), color = Color.White, strokeWidth = 2.dp)
                        }
                    }
                    Column(Modifier.align(Alignment.TopEnd).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        MapIconButton(
                            if (menuOpen) R.drawable.ic_lucide_x else R.drawable.ic_lucide_menu,
                            if (menuOpen) "Tutup kontrol peta" else "Buka kontrol peta",
                            onClick = {
                                haptics.performHapticFeedback(HapticFeedbackType.ContextClick)
                                menuOpen = !menuOpen
                            },
                            active = menuOpen,
                        )
                        AnimatedVisibility(
                            menuOpen,
                            enter = if (reduceMotion) EnterTransition.None else fadeIn(tween(240)) + expandVertically(tween(240, easing = HiqeoMotion.standard), Alignment.Top, clip = false),
                            exit = if (reduceMotion) ExitTransition.None else fadeOut(tween(140)) + shrinkVertically(tween(240, easing = HiqeoMotion.standard), Alignment.Top, clip = false),
                        ) {
                            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                MapIconButton(R.drawable.ic_lucide_compass, if (compassOpen) "Tutup kompas" else "Buka kompas", {
                                    directionsOpen = false
                                    compassOpen = !compassOpen
                                }, active = compassOpen)
                                MapIconButton(R.drawable.ic_lucide_crosshair, "Lokasiku", { withLocation { awaitingFix = true } })
                                MapIconButton(R.drawable.ic_lucide_layers, if (satellite) "Ganti gaya peta ke Default" else "Ganti gaya peta ke Satelit", { satellite = !satellite }, active = satellite)
                                if (active) {
                                    MapIconButton(R.drawable.ic_lucide_navigation, "Petunjuk ke jalur", {
                                        compassOpen = false
                                        minimized = false
                                        menuOpen = false
                                        selected = null
                                        cameraMoved = false
                                        directionsOpen = true
                                    }, active = directionsOpen)
                                }
                                MapCircleButton(if (threeD) "Kembali ke peta 2D" else "Lihat peta 3D", {
                                    threeD = !threeD
                                    fitTrail()
                                }, active = threeD) {
                                    Text(if (threeD) "2D" else "3D", style = hiqeoText(12.5, FontWeight.Bold, height = 1.0, spacing = 0.2), color = Color.White)
                                }
                            }
                        }
                        NorthButton({ bearing.doubleValue }) {
                            val north = CameraOptions.Builder().bearing(0.0).build()
                            mapView.mapboxMap.easeTo(north, MapAnimationOptions.mapAnimationOptions { duration(if (reduceMotion) 0 else 400) })
                        }
                    }
                    androidx.compose.animation.AnimatedVisibility(
                        cameraMoved && segments.isNotEmpty(),
                        Modifier.align(Alignment.BottomCenter).padding(bottom = 10.dp),
                        enter = fadeIn(tween(200)),
                        exit = fadeOut(tween(140)),
                    ) {
                        val guiding = directionsOpen && guidanceTarget != null
                        MapFloatingPill(if (guiding) "Pusatkan" else "Lihat jalur", onClick = { if (guiding) fitGuidance() else fitTrail() }) {
                            Icon(painterResource(R.drawable.ic_lucide_crosshair), contentDescription = null, Modifier.size(16.dp), tint = Color.White)
                        }
                    }
                }
                Column(Modifier.hiqeoContentWidth().onSizeChanged { bottomHeight = it.height }.padding(start = 16.dp, top = 8.dp, end = 16.dp, bottom = 12.dp)) {
                    if (issue != null) MapIssueCard(issue, onRetry = { styleAttempt++ }, onClose = { issueDismissed = true }, Modifier.padding(bottom = 10.dp))
                    selected?.let { WaypointCard(it, onClose = { selected = null }, Modifier.padding(bottom = 10.dp)) }
                    val rise = with(density) { 28.dp.roundToPx() }
                    AnimatedContent(
                        panel,
                        transitionSpec = {
                            if (reduceMotion) EnterTransition.None togetherWith ExitTransition.None
                            else (fadeIn(tween(300)) + slideInVertically(tween(300, easing = HiqeoMotion.navHide)) { rise } togetherWith fadeOut(tween(140))).using(SizeTransform(clip = false))
                        },
                        contentAlignment = Alignment.BottomCenter,
                        label = "mapPanel",
                    ) { shown ->
                        when (shown) {
                            MapPanel.Directions -> DirectionsPanel(
                                guidance ?: GuidanceState.CheckingPosition, fix, minimized,
                                onMinimize = { minimized = it },
                                onClose = { directionsOpen = false },
                                onFixLocation = { withLocation {} },
                                onSos = onSos,
                            )
                            MapPanel.Compass -> MapCompassCard(
                                fix,
                                target = when {
                                    descent != null -> items.firstOrNull { it.kind == WaypointKind.Basecamp }
                                    hike != null -> items.firstOrNull { it.kind == WaypointKind.Summit }
                                    else -> null
                                }?.let { CompassTarget(it.name, it.position) },
                                onClose = { compassOpen = false },
                            )
                            MapPanel.Hud -> {
                                val progress = descent?.progress ?: hike?.progress
                                HikeHud(info?.pack?.name ?: "Pendakian Aktif", progress?.nextPostName ?: "Puncak", progress?.percent ?: 0, progress?.fraction ?: 0.0) {
                                    if (descent != null) PanelIconButton(R.drawable.ic_lucide_x, "Akhiri mode turun", { endDescent = {} }) else PeakLogoButton(onOpenLive)
                                }
                            }
                            MapPanel.Preview -> TrailPreviewPanel(
                                info, routeState,
                                onSelectTrail = { id -> viewModel.selectTrail(id) { scope.launch { snackbar.showSnackbar("Jalur ini terkunci. Akun gratis memakai satu peta offline.") } } },
                                onAscend = { if (viewModel.isRecording) onOpenLive() else viewModel.planAscent(onSiapNaik) },
                                onDescend = {
                                    withLocation {
                                        viewModel.startDescent()
                                        scope.launch { snackbar.showSnackbar("Mode turun aktif: rute dibalik dari puncak ke awal dan tidak direkam ke Riwayat.") }
                                    }
                                },
                                onRetry = viewModel::retry,
                            )
                        }
                    }
                }
            }
        }
    }

    blockDialog?.let { reason ->
        val permissionDenied = reason == GuidanceUnavailableReason.NeedsPermission
        HiqeoDialog(
            title = if (permissionDenied) "Izin lokasi ditolak" else "Lokasi mati",
            message = if (permissionDenied) "Buka pengaturan aplikasi lalu izinkan lokasi presisi agar posisimu terbaca di peta." else "Nyalakan lokasi di HP agar posisimu terbaca di peta.",
            confirmLabel = "Buka pengaturan",
            onConfirm = {
                blockDialog = null
                context.openLocationSettings(permissionDenied)
            },
            onDismiss = { blockDialog = null },
            icon = R.drawable.ic_lucide_map_pin_off,
        )
    }
    endDescent?.let { after ->
        HiqeoDialog(
            title = "Akhiri mode turun?",
            message = "Panduan turun berhenti. Tidak ada rekaman yang hilang karena mode ini tidak disimpan ke Riwayat.",
            confirmLabel = "Akhiri",
            onConfirm = {
                endDescent = null
                viewModel.stopDescent()
                after()
            },
            onDismiss = { endDescent = null },
            dismissLabel = "Lanjut turun",
        )
    }
    if (descent?.arrived == true) {
        HiqeoDialog(
            title = "Sampai di Basecamp!",
            message = "Selamat, kamu sudah kembali dengan selamat.",
            confirmLabel = "Tutup",
            onConfirm = viewModel::stopDescent,
            onDismiss = {},
            dismissLabel = null,
            icon = R.drawable.ic_lucide_tent,
            dismissible = false,
        )
    }
}

private const val PITCH_3D = 60.0
private const val STYLE_TIMEOUT_MS = 15_000L
private const val MAPBOX_ATTRIBUTION_BLUE = 0xFF1E8CAB.toInt()

/** Ketukan titik, geseran, dan arah kamera. Plugin disimpan dulu karena MapView bisa sudah dihancurkan saat onDispose. */
@Composable
private fun MapListeners(
    mapView: MapView,
    items: List<WaypointItem>,
    onSelect: (WaypointItem?) -> Unit,
    onMoved: () -> Unit,
    onBearing: (Double) -> Unit,
    onLoadError: (MapLoadingErrorType) -> Unit,
) {
    val loadError by rememberUpdatedState(onLoadError)
    val radius = with(LocalDensity.current) { 38.dp.toPx().toDouble() }
    DisposableEffect(mapView, items) {
        val gestures = mapView.gestures
        val click = OnMapClickListener { point ->
            val map = mapView.mapboxMap
            val tap = map.pixelForCoordinate(point)
            val pixels = items.map { item -> map.pixelForCoordinate(item.position.toPoint()).let { it.x to it.y } }
            onSelect(nearestWithin(pixels, tap.x, tap.y, radius)?.let(items::get))
            true
        }
        gestures.addOnMapClickListener(click)
        onDispose { gestures.removeOnMapClickListener(click) }
    }
    DisposableEffect(mapView) {
        val gestures = mapView.gestures
        val move = object : OnMoveListener {
            override fun onMoveBegin(detector: MoveGestureDetector) = onMoved()
            override fun onMove(detector: MoveGestureDetector) = false
            override fun onMoveEnd(detector: MoveGestureDetector) = Unit
        }
        gestures.addOnMoveListener(move)
        val camera = mapView.mapboxMap.subscribeCameraChanged { onBearing(it.cameraState.bearing) }
        val errors = mapView.mapboxMap.subscribeMapLoadingError { loadError(it.type) }
        onDispose {
            gestures.removeOnMoveListener(move)
            camera.cancel()
            errors.cancel()
        }
    }
}

/** Ikon status bar mengikuti terang-gelapnya peta, bukan tema aplikasi; dikembalikan saat layar ditutup. */
@Composable
private fun MapStatusBarIcons(darkIcons: Boolean) {
    val window = LocalActivity.current?.window ?: return
    DisposableEffect(window, darkIcons) {
        val controller = WindowCompat.getInsetsController(window, window.decorView)
        val previous = controller.isAppearanceLightStatusBars
        controller.isAppearanceLightStatusBars = darkIcons
        onDispose { controller.isAppearanceLightStatusBars = previous }
    }
}

/** Jarum utara; hanya muncul saat peta diputar. Ketukan meluruskan peta kembali. */
@Composable
private fun NorthButton(bearing: () -> Double, onClick: () -> Unit) {
    val rotated by remember { derivedStateOf { abs(angleDelta(0.0, bearing())) >= 0.8 } }
    AnimatedVisibility(
        rotated,
        enter = fadeIn(tween(220)) + scaleIn(tween(220, easing = HiqeoMotion.easeOutBack), initialScale = 0.6f),
        exit = fadeOut(tween(140)) + scaleOut(tween(140), targetScale = 0.6f),
    ) {
        MapCircleButton("Hadapkan peta ke utara", onClick) {
            Box(
                Modifier.size(22.dp).drawBehind {
                    fun needle(tipY: Float) = Path().apply {
                        moveTo(size.width / 2, size.height * tipY)
                        lineTo(size.width * 0.72f, size.height / 2)
                        lineTo(size.width * 0.28f, size.height / 2)
                        close()
                    }
                    rotate(-bearing().toFloat()) {
                        drawPath(needle(0.08f), TrailColors.summit)
                        drawPath(needle(0.92f), Color.White.copy(alpha = 0.45f))
                    }
                },
            )
        }
    }
}

/** Bilah atas di atas peta: tombol kembali kaca 44 dp + pil judul (`GlassTier.OverMap`, tanpa blur). */
@Composable
internal fun MapTopBar(title: String, onBack: () -> Unit) {
    Row(Modifier.fillMaxWidth().padding(horizontal = HiqeoSpacing.md, vertical = HiqeoSpacing.sm), verticalAlignment = Alignment.CenterVertically) {
        HiqeoIconButton(R.drawable.ic_lucide_chevron_left, stringResource(R.string.back), onBack, tier = GlassTier.OverMap)
        if (title.isNotBlank()) {
            Spacer(Modifier.width(HiqeoSpacing.sm))
            GlassSurface(Modifier.weight(1f, fill = false), tier = GlassTier.OverMap, shape = CircleShape) {
                Text(
                    title,
                    Modifier.padding(horizontal = 16.dp, vertical = 11.dp).semantics { heading() },
                    style = MaterialTheme.typography.titleSmall,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}

/** Status kosong/galat di tengah layar peta. */
@Composable
internal fun BoxScope.MapStateView(@DrawableRes icon: Int, title: String, message: String, actionLabel: String? = null, onAction: (() -> Unit)? = null) {
    HiqeoStateView(icon, title, message, Modifier.align(Alignment.Center).padding(HiqeoSpacing.xl), actionLabel = actionLabel, onAction = onAction)
}
