package id.nama.hiqeo.feature.history.ui

import android.annotation.SuppressLint
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.mapbox.bindgen.Value
import com.mapbox.maps.CameraOptions
import com.mapbox.maps.EdgeInsets
import com.mapbox.maps.Style
import com.mapbox.maps.extension.style.layers.addLayer
import com.mapbox.maps.extension.style.layers.generated.circleLayer
import com.mapbox.maps.extension.style.sources.addSource
import com.mapbox.maps.extension.style.sources.generated.geoJsonSource
import com.mapbox.maps.plugin.animation.MapAnimationOptions
import com.mapbox.maps.plugin.animation.easeTo
import id.nama.hiqeo.BuildConfig
import id.nama.hiqeo.R
import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.feature.history.domain.RouteReplay
import id.nama.hiqeo.feature.map.ui.MapCircleButton
import id.nama.hiqeo.feature.map.ui.MapFloatingPill
import id.nama.hiqeo.feature.map.ui.MapGlass
import id.nama.hiqeo.feature.map.ui.MapIconButton
import id.nama.hiqeo.feature.map.ui.MapIssue
import id.nama.hiqeo.feature.map.ui.MapIssueCard
import id.nama.hiqeo.feature.map.ui.MapListeners
import id.nama.hiqeo.feature.map.ui.MapOrnaments
import id.nama.hiqeo.feature.map.ui.MapOverlayTheme
import id.nama.hiqeo.feature.map.ui.MapPill
import id.nama.hiqeo.feature.map.ui.MapStateView
import id.nama.hiqeo.feature.map.ui.MapStatusBarScrim
import id.nama.hiqeo.feature.map.ui.MapTopBar
import id.nama.hiqeo.feature.map.ui.NorthButton
import id.nama.hiqeo.feature.map.ui.PITCH_3D
import id.nama.hiqeo.feature.map.ui.addDimLayer
import id.nama.hiqeo.feature.map.ui.fitTo
import id.nama.hiqeo.feature.map.ui.lineFeatures
import id.nama.hiqeo.feature.map.ui.pointFeature
import id.nama.hiqeo.feature.map.ui.putEnds
import id.nama.hiqeo.feature.map.ui.putLine
import id.nama.hiqeo.feature.map.ui.putSource
import id.nama.hiqeo.feature.map.ui.rememberMapStyle
import id.nama.hiqeo.feature.map.ui.setData
import id.nama.hiqeo.feature.map.ui.setDim
import id.nama.hiqeo.feature.map.ui.setTerrain3D
import id.nama.hiqeo.feature.map.ui.trailMapView
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.formatDistanceValue
import id.nama.hiqeo.feature.tracking.domain.formatElevationValue
import id.nama.hiqeo.feature.tracking.domain.formatPaceValue
import id.nama.hiqeo.feature.tracking.domain.formatTimer
import id.nama.hiqeo.ui.components.ScaleDownText
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
import kotlin.math.roundToInt
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.conflate

/** Port `HistoryFullscreenMapPage` di atas peta Mapbox yang sama dengan Peta Jalur. */
@Composable
fun HistoryMapScreen(onBack: () -> Unit, viewModel: HistoryMapViewModel = hiltViewModel()) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val ready = state as? HistoryMapState.Ready
    if (ready != null && BuildConfig.MAPBOX_ACCESS_TOKEN.isNotBlank()) {
        HistoryMap(ready, onBack)
    } else {
        HistoryMapMessage(state, viewModel.isLocal, onBack, viewModel::load)
    }
}

@Composable
internal fun HistoryMapMessage(state: HistoryMapState, isLocal: Boolean, onBack: () -> Unit, onRetry: () -> Unit) {
    Box(Modifier.fillMaxSize()) {
        when (state) {
            HistoryMapState.Loading -> CircularProgressIndicator(Modifier.align(Alignment.Center).semantics { contentDescription = "Memuat peta rute" }, color = LocalHiqeoColors.current.primary)
            HistoryMapState.Missing -> MapStateView(
                R.drawable.ic_lucide_map_pin_off,
                "Rute tidak bisa ditampilkan",
                if (isLocal) "Sesi ini tidak punya titik GPS yang bisa digambar." else "Rute ini terlalu pendek setelah titik awal dan akhirnya disembunyikan, atau pemiliknya sudah menutupnya.",
                "Kembali",
                onBack,
            )
            HistoryMapState.Unreachable -> MapStateView(R.drawable.ic_lucide_wifi_off, "Rute belum bisa dimuat", "Periksa sinyal lalu coba lagi.", "Coba lagi", onRetry)
            is HistoryMapState.Ready -> MapStateView(R.drawable.ic_lucide_map, "Peta belum siap", stringResource(R.string.map_not_configured))
        }
        Box(Modifier.safeDrawingPadding()) { MapTopBar("", onBack) }
    }
}

@SuppressLint("Lifecycle") // Dibuang manual: peta bisa hilang sebelum lifecycle layarnya berakhir.
@Composable
private fun HistoryMap(ready: HistoryMapState.Ready, onBack: () -> Unit) {
    val context = LocalContext.current
    val density = LocalDensity.current
    val layoutDirection = LocalLayoutDirection.current
    val colors = LocalHiqeoColors.current
    val reduceMotion = LocalVisualEffectPolicy.current.reduceMotion
    val safe = WindowInsets.safeDrawing
    val route = ready.replay
    val accent = if (ready.session.isJogging) colors.seriesJogging else colors.seriesHiking

    var satellite by rememberSaveable { mutableStateOf(false) }
    var threeD by rememberSaveable { mutableStateOf(false) }
    var autoPlayed by rememberSaveable { mutableStateOf(false) }
    var cameraMoved by remember { mutableStateOf(false) }
    var bottomHeight by remember { mutableIntStateOf(0) }
    val bearing = remember { mutableDoubleStateOf(0.0) }
    val replay = remember { ReplayState() }
    RunReplay(replay)

    val mapView = remember { trailMapView(context) }
    val base = rememberMapStyle(mapView, satellite, saved = false) { it.addHistoryLayers(route.path, accent, colors.background, showEnds = !ready.trimmed) }
    val style = base.style

    fun fitRoute(animate: Boolean = true) {
        cameraMoved = false
        val insets = with(density) {
            EdgeInsets(
                (safe.getTop(this) + 72.dp.toPx()).toDouble(),
                (safe.getLeft(this, layoutDirection) + 36.dp.toPx()).toDouble(),
                (safe.getBottom(this) + bottomHeight + 56.dp.toPx()).toDouble(),
                // Kolom tombol di kanan tidak menutupi rute.
                (safe.getRight(this, layoutDirection) + 72.dp.toPx()).toDouble(),
            )
        }
        mapView.fitTo(route.path, insets, pitch = if (threeD) PITCH_3D else 0.0, maxZoom = 17.0, animateMs = if (animate && !reduceMotion) 500 else 0)
    }
    fun easeTo(camera: CameraOptions.Builder) = mapView.mapboxMap.easeTo(camera.build(), MapAnimationOptions.mapAnimationOptions { duration(if (reduceMotion) 0 else 300) })
    fun zoomBy(delta: Double) {
        cameraMoved = true
        easeTo(CameraOptions.Builder().zoom(mapView.mapboxMap.cameraState.zoom + delta))
    }

    // Bingkai pertama menunggu tinggi panel supaya rute tidak tertutup.
    LaunchedEffect(Unit) {
        repeat(2) { withFrameNanos {} }
        fitRoute(animate = false)
    }
    LaunchedEffect(style, threeD) {
        val s = style ?: return@LaunchedEffect
        s.setDim(colors.isDark && !satellite && !threeD)
        s.setTerrain3D(threeD)
    }
    LaunchedEffect(style) {
        val s = style ?: return@LaunchedEffect
        if (!autoPlayed) {
            autoPlayed = true
            replay.playing = !reduceMotion
        }
        snapshotFlow { replay.progress }.conflate().collect {
            s.showProgress(route, it)
            delay(MAP_FRAME_MS)
        }
    }
    val lightOrnaments = satellite || (colors.isDark && !threeD)
    MapOrnaments(mapView, bottomHeight, lightOrnaments)
    MapListeners(mapView, emptyList(), onSelect = {}, onMoved = { cameraMoved = true }, onBearing = { bearing.doubleValue = it })

    Box(Modifier.fillMaxSize()) {
        AndroidView(
            factory = { mapView },
            modifier = Modifier.fillMaxSize().semantics { contentDescription = "Peta rute ${historyTitle(ready.session)}" },
            // MapView memegang konteks GL dan listener; lepas bersih saat composable dibuang.
            onRelease = { it.onDestroy() },
        )
        if (lightOrnaments) MapStatusBarScrim()
        MapOverlayTheme {
            Column(Modifier.fillMaxSize().safeDrawingPadding()) {
                Box(Modifier.weight(1f).fillMaxWidth().padding(start = 14.dp, top = 8.dp, end = 14.dp)) {
                    MapIconButton(R.drawable.ic_lucide_chevron_left, stringResource(R.string.back), onBack)
                    Column(Modifier.align(Alignment.TopEnd).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        MapIconButton(R.drawable.ic_lucide_layers, if (satellite) "Ganti gaya peta ke Default" else "Ganti gaya peta ke Satelit", { satellite = !satellite }, active = satellite)
                        MapCircleButton(if (threeD) "Kembali ke peta 2D" else "Lihat peta 3D", {
                            threeD = !threeD
                            fitRoute()
                        }, active = threeD) {
                            Text(if (threeD) "2D" else "3D", style = hiqeoText(12.5, FontWeight.Bold, height = 1.0, spacing = 0.2), color = Color.White)
                        }
                        MapIconButton(R.drawable.ic_lucide_plus, "Perbesar peta", { zoomBy(1.0) })
                        MapCircleButton("Perkecil peta", { zoomBy(-1.0) }) { MinusIcon() }
                        NorthButton({ bearing.doubleValue }) { easeTo(CameraOptions.Builder().bearing(0.0)) }
                    }
                    androidx.compose.animation.AnimatedVisibility(
                        cameraMoved,
                        Modifier.align(Alignment.BottomCenter).padding(bottom = 10.dp),
                        enter = fadeIn(tween(200)),
                        exit = fadeOut(tween(140)),
                    ) {
                        MapFloatingPill("Lihat rute", onClick = { fitRoute() }) {
                            Icon(painterResource(R.drawable.ic_lucide_crosshair), contentDescription = null, Modifier.size(16.dp), tint = Color.White)
                        }
                    }
                }
                Column(Modifier.hiqeoContentWidth().onSizeChanged { bottomHeight = it.height }.padding(start = 16.dp, top = 8.dp, end = 16.dp, bottom = 12.dp)) {
                    base.issue?.let { MapIssueCard(it, onRetry = base::retry, onClose = base::dismissIssue, Modifier.padding(bottom = 10.dp), message = historyIssueMessage(it)) }
                    HistoryMapPanel(ready, replay)
                }
            }
        }
    }
}

/** Lucide tidak punya padanan `minus` di Flutter, jadi garisnya digambar setebal ikon lain. */
@Composable
private fun MinusIcon() = Box(
    Modifier.size(20.dp).drawBehind {
        val inset = size.width * 5 / 24
        drawLine(Color.White, Offset(inset, center.y), Offset(size.width - inset, center.y), strokeWidth = size.width * 1.8f / 24, cap = StrokeCap.Round)
    },
)

/** Judul, tiga angka sesi, tombol putar, dan penggeser posisi. */
@Composable
internal fun HistoryMapPanel(ready: HistoryMapState.Ready, replay: ReplayState) {
    val c = LocalHiqeoColors.current
    val s = ready.session
    val accent = if (s.isJogging) c.seriesJogging else c.seriesHiking
    val muted = Color.White.copy(alpha = 0.78f)
    val position = historyMapPosition(ready.replay, replay.progress, ready.trimmed)
    MapGlass(Modifier.fillMaxWidth(), RoundedCornerShape(24.dp)) {
        Column(Modifier.padding(start = 18.dp, top = 16.dp, end = 18.dp, bottom = 14.dp)) {
            Text(historyTitle(s), Modifier.semantics { heading() }, style = hiqeoText(18.0, FontWeight.ExtraBold, height = 1.25, spacing = -0.2), color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (ready.trimmed) Text("Titik awal dan akhir disembunyikan untuk privasi.", Modifier.padding(top = 3.dp), style = hiqeoText(12.0, FontWeight.Medium, height = 1.35), color = muted)
            Row(Modifier.fillMaxWidth().padding(top = 12.dp), Arrangement.spacedBy(10.dp)) {
                historyMapMetrics(s, ready.summitM).forEach { (label, value) ->
                    Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}) {
                        ScaleDownText(label, hiqeoText(11.5, FontWeight.Medium, height = 1.35), muted)
                        ScaleDownText(value, hiqeoText(15.0, FontWeight.ExtraBold, height = 1.4, spacing = 0.0).tabular(), Color.White)
                    }
                }
            }
            Row(Modifier.fillMaxWidth().padding(top = 10.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                // Tanpa animasi, putar otomatis hanya melompat; penggeser tetap tersedia.
                if (!LocalVisualEffectPolicy.current.reduceMotion) {
                    MapPill(if (replay.playing) "Jeda" else "Putar", { replay.playing = !replay.playing }, primary = true, icon = if (replay.playing) R.drawable.ic_lucide_pause else R.drawable.ic_lucide_play)
                }
                Slider(
                    replay.progress ?: 1f,
                    replay::scrub,
                    Modifier.weight(1f).semantics {
                        contentDescription = "Posisi di rute"
                        stateDescription = position
                    },
                    colors = SliderDefaults.colors(thumbColor = accent, activeTrackColor = accent, inactiveTrackColor = Color.White.copy(alpha = 0.24f)),
                )
            }
            Text(position, Modifier.padding(top = 4.dp), style = hiqeoText(12.0, FontWeight.Bold, height = 1.35).tabular(), color = muted, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}

internal fun historyMapMetrics(s: TrackingSession, summitM: Double?): List<Pair<String, String>> = listOf(
    "Jarak" to "${formatDistanceValue(s.distanceM)} km",
    if (s.isJogging) {
        "Pace rata-rata" to formatPaceValue(s.averagePace).let { if (it == formatPaceValue(null)) it else "$it /km" }
    } else {
        "Elevasi maks" to (summitM?.let { "${formatElevationValue(it)} mdpl" } ?: "--")
    },
    "Durasi" to formatTimer(s.movingSeconds),
)

/** Rute [trimmed] hanya sebagian dan tanpa waktu, jadi posisinya berupa persen, bukan kilometer atau jam. */
internal fun historyMapPosition(replay: RouteReplay, t: Float?, trimmed: Boolean): String {
    if (t == null) return "Geser untuk menjelajahi rute"
    val at = if (trimmed) "${(t * 100).roundToInt()}% rute" else "${formatDistanceValue(replay.distanceM(t))} km · ${formatTimer(replay.movingSeconds(t))}"
    return listOfNotNull(at, replay.altitudeM(t)?.let { "${formatElevationValue(it)} mdpl" }).joinToString(" · ")
}

/** Sesi riwayat tidak punya unduhan peta, jadi pesannya tidak menyuruh mengunduh. */
internal fun historyIssueMessage(issue: MapIssue): String = when (issue) {
    MapIssue.NotSaved -> "Garis rute tetap tampil. Peta dimuat lagi saat ada internet."
    MapIssue.LoadFailed -> "Garis rute tetap tampil. Periksa internet, lalu coba lagi."
}

private const val ROUTE_SOURCE = "history"
private const val HEAD_SOURCE = "history-head"
private const val DONE_LAYER = "history-done"

private fun Style.addHistoryLayers(path: List<LatLng>, accent: Color, casing: Color, showEnds: Boolean) {
    addDimLayer()
    // `line-trim-offset` butuh `lineMetrics`.
    addSource(
        geoJsonSource(ROUTE_SOURCE) {
            featureCollection(lineFeatures(listOf(path)))
            lineMetrics(true)
        },
    )
    putLine("history-casing", ROUTE_SOURCE, casing, 8.5)
    putLine("history-rest", ROUTE_SOURCE, accent.copy(alpha = 0.38f), 4.5)
    putLine(DONE_LAYER, ROUTE_SOURCE, accent, 4.5)
    if (showEnds) putEnds(path)
    putSource(HEAD_SOURCE)
    addLayer(
        circleLayer("history-head-dot", HEAD_SOURCE) {
            circleRadius(8.0)
            circleColor(accent.toArgb())
            circleStrokeColor(Color.White.toArgb())
            circleStrokeWidth(3.0)
        },
    )
}

/** Garis dipotong di GPU, jadi GeoJSON rute tidak dikirim ulang setiap frame. Null = rute penuh tanpa penanda. */
private fun Style.showProgress(replay: RouteReplay, t: Float?) {
    setStyleLayerProperty(DONE_LAYER, "line-trim-offset", Value.valueOf(listOf(Value.valueOf((t ?: 1f).toDouble()), Value.valueOf(1.0))))
    setData(HEAD_SOURCE, pointFeature(t?.let(replay::positionAt)))
}
