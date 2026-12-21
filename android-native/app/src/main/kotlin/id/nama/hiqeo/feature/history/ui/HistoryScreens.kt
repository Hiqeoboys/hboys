package id.nama.hiqeo.feature.history.ui

import android.annotation.SuppressLint
import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.webkit.JavascriptInterface
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import androidx.annotation.DrawableRes
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.navigation.toRoute
import androidx.webkit.WebViewAssetLoader
import androidx.webkit.WebViewClientCompat
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.R
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.feature.history.data.HistoryHydrator
import id.nama.hiqeo.feature.history.domain.HikeSample
import id.nama.hiqeo.feature.history.domain.TrailComparisonGroup
import id.nama.hiqeo.feature.history.domain.TrailSegmentComparisonBuilder
import id.nama.hiqeo.feature.profile.domain.isMeaningfulCompletedSession
import id.nama.hiqeo.feature.strava.ui.StravaImportSheet
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.formatDistanceValue
import id.nama.hiqeo.feature.tracking.domain.formatElevationValue
import id.nama.hiqeo.feature.tracking.domain.formatTimer
import id.nama.hiqeo.feature.tracking.domain.isUsableCoordinate
import id.nama.hiqeo.feature.trails.data.GpxRepository
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.DotMatrixText
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoIconButton
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.MenuRow
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.tabular
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

@Serializable data class RiwayatDetail(val sessionId: String)

private val DATE = DateTimeFormatter.ofPattern("d MMM yyyy, HH:mm", Locale.forLanguageTag("id-ID"))

private fun TrackingSession.title(): String = when {
    isJogging -> "Jogging"
    else -> mountainName?.takeIf { it.isNotBlank() } ?: "Pendakian Gunung"
}

data class HistoryUiState(val refreshing: Boolean = false, val message: String? = null)

@HiltViewModel
class HistoryViewModel @Inject constructor(
    private val repository: TrackingRepository,
    private val hydrator: HistoryHydrator,
    tokenStore: TokenStore,
) : ViewModel() {
    val sessions: StateFlow<List<TrackingSession>> = repository.watchSessions()
        .map { list -> list.filter(::isMeaningfulCompletedSession).sortedByDescending { it.startedAtUtc } }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), emptyList())

    val signedIn = tokenStore.session.map { it != null }.stateIn(viewModelScope, SharingStarted.Eagerly, false)

    private val mutable = MutableStateFlow(HistoryUiState())
    val state: StateFlow<HistoryUiState> = mutable.asStateFlow()

    suspend fun points(id: String): List<TrackPoint> = repository.points(id)

    /** Tarik ulang dari server; sesi lokal tidak pernah dihapus. */
    fun refresh() {
        if (mutable.value.refreshing) return
        mutable.value = HistoryUiState(refreshing = true)
        viewModelScope.launch {
            val message = try {
                val n = hydrator.hydrate()
                if (n > 0) "$n sesi diperbarui dari akun." else null
            } catch (e: ApiException) {
                if (e.statusCode == 0 || e.statusCode == 504) "Offline: menampilkan riwayat di HP ini." else e.message
            }
            mutable.value = HistoryUiState(message = message)
        }
    }
}

@Composable
fun HistoryListScreen(
    onBack: () -> Unit,
    onOpen: (String) -> Unit,
    onOpenPaywall: () -> Unit,
    viewModel: HistoryViewModel = hiltViewModel(),
) {
    val sessions by viewModel.sessions.collectAsStateWithLifecycle()
    val state by viewModel.state.collectAsStateWithLifecycle()
    val signedIn by viewModel.signedIn.collectAsStateWithLifecycle()
    var showStravaSheet by remember { mutableStateOf(false) }
    val colors = LocalHiqeoColors.current
    SnackbarEffect(state.message)
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar("Riwayat", onBack, trailing = if (signedIn) ({ HiqeoIconButton(R.drawable.ic_lucide_refresh_cw, "Muat ulang riwayat", viewModel::refresh) }) else null)
        LazyColumn(
            Modifier.weight(1f).hiqeoContentWidth(),
            contentPadding = PaddingValues(start = 20.dp, end = 20.dp, bottom = HiqeoSpacing.xl),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
        ) {
            if (state.refreshing) item(key = "loading") { HiqeoSkeleton(rows = 1, rowHeight = 8.dp) }
            if (sessions.isNotEmpty()) {
                item(key = "hero") { HistoryHero(sessions) }
            }
            if (signedIn) {
                item(key = "strava") {
                    TelemetrySurface(Modifier.fillMaxWidth(), framed = true, padding = PaddingValues(6.dp), radius = 22.dp) {
                        MenuRow(R.drawable.ic_lucide_upload, "Impor dari Strava", { showStravaSheet = true }, subtitle = "Ambil aktivitas lama sebagai riwayat")
                    }
                }
            }
            if (sessions.isEmpty() && !state.refreshing) {
                item(key = "empty") {
                    HiqeoStateView(R.drawable.ic_lucide_history, "Belum ada aktivitas", "Rekam pendakian atau jogging dari tab Lacak; hasilnya tersimpan di sini.")
                }
            }
            itemsIndexed(sessions, key = { _, it -> it.id }) { i, s ->
                if (i > 0) OpenCanvasDivider()
                SessionRow(s, onClick = { onOpen(s.id) }, points = { viewModel.points(s.id) })
            }
        }
    }
    if (showStravaSheet) {
        StravaImportSheet(
            onDismiss = { showStravaSheet = false },
            onOpenSession = onOpen,
            onOpenPaywall = onOpenPaywall,
        )
    }
}

/** Hero ringkasan `amberMeadow` (ada pendakian) atau `limeFjord` (hanya jogging): jumlah sesi dan total jarak. */
@Composable
private fun HistoryHero(sessions: List<TrackingSession>) {
    val km = formatDistanceValue(sessions.sumOf { it.distanceM })
    val palette = if (sessions.all { it.isJogging }) MeshPalette.LimeFjord else MeshPalette.AmberMeadow
    GradientCard(palette, Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = "${sessions.size} aktivitas, total $km kilometer" }, radius = 26.dp) {
        Text("TOTAL JARAK", style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.ExtraBold, letterSpacing = 1.2.sp), color = MeshInk.secondary)
        Spacer(Modifier.height(12.dp))
        DotMatrixText(km, dot = 4.dp, gap = 1.2.dp, letterSpacing = 3.dp, color = MeshInk.primary)
        Spacer(Modifier.height(10.dp))
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("KM", style = MaterialTheme.typography.labelMedium.copy(fontWeight = FontWeight.ExtraBold, letterSpacing = 1.2.sp), color = MeshInk.secondary)
            Spacer(Modifier.weight(1f))
            Icon(painterResource(R.drawable.ic_lucide_history), contentDescription = null, Modifier.size(16.dp), tint = MeshInk.primary)
            Spacer(Modifier.width(6.dp))
            Text("${sessions.size} aktivitas", style = MaterialTheme.typography.labelLarge, color = MeshInk.primary)
        }
    }
}

/** Baris sesi Open Canvas: bentuk rute, judul, tanggal, dan metrik berikon. */
@Composable
private fun SessionRow(s: TrackingSession, onClick: () -> Unit, points: suspend () -> List<TrackPoint>) {
    val colors = LocalHiqeoColors.current
    val loaded by produceState(emptyList<TrackPoint>(), s.id) { value = points() }
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).clickable(onClickLabel = "Buka ${s.title()}", role = Role.Button, onClick = onClick).padding(vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(60.dp).background(colors.secondary, RoundedCornerShape(16.dp)), contentAlignment = Alignment.Center) {
            if (loaded.size >= 2) {
                RouteThumbnail(loaded, Modifier.size(52.dp))
            } else {
                Icon(painterResource(if (s.isJogging) R.drawable.ic_lucide_footprints else R.drawable.ic_lucide_mountain), contentDescription = null, Modifier.size(22.dp), tint = colors.textSecondary)
            }
        }
        Column(Modifier.weight(1f).padding(start = HiqeoSpacing.md)) {
            Text(s.title(), style = MaterialTheme.typography.titleMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(
                "${s.startedAtUtc.atZone(ZoneId.systemDefault()).format(DATE)}" + if (s.isStravaImport) " · Strava" else "",
                style = MaterialTheme.typography.bodySmall,
                color = colors.textSecondary,
            )
            Spacer(Modifier.height(4.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md)) {
                MiniMetric(R.drawable.ic_lucide_ruler, "${formatDistanceValue(s.distanceM)} km")
                MiniMetric(R.drawable.ic_lucide_timer, formatTimer(s.movingSeconds))
                MiniMetric(R.drawable.ic_lucide_trending_up, "${formatElevationValue(s.elevationGainM)} m")
            }
        }
        Icon(painterResource(R.drawable.ic_lucide_chevron_right), contentDescription = null, Modifier.size(18.dp), tint = colors.textSecondary)
    }
}

@Composable
private fun MiniMetric(@DrawableRes icon: Int, value: String) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Icon(painterResource(icon), contentDescription = null, Modifier.size(13.dp), tint = LocalHiqeoColors.current.textSecondary)
        Spacer(Modifier.width(4.dp))
        Text(value, style = MaterialTheme.typography.labelMedium.tabular())
    }
}

/** Garis rute tanpa peta (K10): murah untuk daftar panjang, tanpa WebView per baris. */
@Composable
private fun RouteThumbnail(points: List<TrackPoint>, modifier: Modifier) {
    val color = LocalHiqeoColors.current.primary
    val usable = remember(points) { points.filter { isUsableCoordinate(it.lat, it.lon) } }
    Canvas(modifier.semantics { contentDescription = "Bentuk rute" }) {
        if (usable.size < 2) return@Canvas
        val minLat = usable.minOf { it.lat }
        val maxLat = usable.maxOf { it.lat }
        val minLon = usable.minOf { it.lon }
        val maxLon = usable.maxOf { it.lon }
        val span = maxOf(maxLat - minLat, maxLon - minLon, 1e-6)
        val pad = 4.dp.toPx()
        val scale = (minOf(size.width, size.height) - pad * 2) / span
        fun offset(p: TrackPoint) = Offset(pad + ((p.lon - minLon) * scale).toFloat(), size.height - pad - ((p.lat - minLat) * scale).toFloat())
        val path = Path().apply {
            moveTo(offset(usable.first()).x, offset(usable.first()).y)
            usable.drop(1).forEach { lineTo(offset(it).x, offset(it).y) }
        }
        drawPath(path, color, style = Stroke(width = 2.dp.toPx()))
    }
}

@HiltViewModel
class HistoryDetailViewModel @Inject constructor(
    savedState: SavedStateHandle,
    private val repository: TrackingRepository,
    private val gpx: GpxRepository,
) : ViewModel() {
    private val sessionId = savedState.toRoute<RiwayatDetail>().sessionId

    data class Detail(val session: TrackingSession?, val points: List<TrackPoint>, val segments: TrailComparisonGroup?)

    val detail: StateFlow<Detail?> = MutableStateFlow<Detail?>(null).also { flow ->
        viewModelScope.launch {
            val session = repository.findSession(sessionId)
            val points = repository.points(sessionId)
            val group = session?.let { s ->
                val waypoints = s.trailId?.trim()?.takeIf { it.isNotEmpty() }?.let { gpx.loadCached(it)?.waypoints }.orEmpty()
                val key = TrailSegmentComparisonBuilder.routeKeyForSession(s)
                TrailSegmentComparisonBuilder.buildGroups(
                    listOf(HikeSample(s, points)),
                    waypointsByRouteKey = if (waypoints.isEmpty()) emptyMap() else mapOf(key to waypoints),
                ).firstOrNull()
            }
            flow.value = Detail(session, points, group)
        }
    }
}

@Composable
fun HistoryDetailScreen(
    onBack: () -> Unit,
    onCreateCard: (String) -> Unit,
    viewModel: HistoryDetailViewModel = hiltViewModel(),
) {
    val detail by viewModel.detail.collectAsStateWithLifecycle()
    val dark = LocalHiqeoColors.current.isDark
    val s = detail?.session
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar(s?.title().orEmpty(), onBack)
        val d = detail ?: return@Column
        if (s == null) {
            HiqeoStateView(R.drawable.ic_lucide_history, "Sesi tidak ditemukan", "Sesi ini mungkin sudah dihapus dari HP.", Modifier.padding(20.dp))
            return@Column
        }
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState())) {
            Box(Modifier.fillMaxWidth().height(320.dp)) {
                if (d.points.count { isUsableCoordinate(it.lat, it.lon) } >= 2) {
                    var rendererGone by remember { mutableStateOf(false) }
                    var webGlUnavailable by remember { mutableStateOf(false) }
                    if (webGlUnavailable) {
                        HistoryMapNotice(R.drawable.ic_lucide_map, "Perangkat ini belum mendukung peta rute (WebGL).")
                    } else if (rendererGone) {
                        HistoryMapNotice(R.drawable.ic_lucide_circle_alert, "Peta berhenti. Buka ulang layar ini.")
                    } else {
                        AndroidView(
                            factory = {
                                HistoryMapWebView(
                                    it,
                                    historyMapPayload(d.points, dark, s.isJogging),
                                    onRendererGone = { rendererGone = true },
                                    onWebGlUnavailable = { webGlUnavailable = true },
                                )
                            },
                            modifier = Modifier.fillMaxSize(),
                            onRelease = { it.release() },
                        )
                    }
                } else {
                    HistoryMapNotice(R.drawable.ic_lucide_map_pin_off, "Rute tidak tersedia untuk sesi ini.")
                }
            }
            val colors = LocalHiqeoColors.current
            Column(Modifier.hiqeoContentWidth().padding(20.dp), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text(s.startedAtUtc.atZone(ZoneId.systemDefault()).format(DATE), style = MaterialTheme.typography.bodyMedium, color = colors.textSecondary)
                        s.trailName?.takeIf { it.isNotBlank() }?.let { Text(it, style = MaterialTheme.typography.titleMedium) }
                    }
                    if (s.reachedSummit) {
                        Row(
                            Modifier.clip(CircleShape).background(colors.success.copy(alpha = 0.14f)).padding(horizontal = 12.dp, vertical = 6.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Icon(painterResource(R.drawable.ic_lucide_mountain_snow), contentDescription = null, Modifier.size(15.dp), tint = colors.successText)
                            Spacer(Modifier.width(5.dp))
                            Text("Mencapai puncak", style = MaterialTheme.typography.labelMedium, color = colors.successText)
                        }
                    }
                }
                val stats = listOfNotNull(
                    Triple(R.drawable.ic_lucide_ruler, "Jarak", "${formatDistanceValue(s.distanceM)} km"),
                    Triple(R.drawable.ic_lucide_timer, "Waktu bergerak", formatTimer(s.movingSeconds)),
                    Triple(R.drawable.ic_lucide_arrow_up, "Naik", "${formatElevationValue(s.elevationGainM)} m"),
                    Triple(R.drawable.ic_lucide_arrow_down, "Turun", "${formatElevationValue(s.elevationLossM)} m"),
                    s.maxElevationM?.let { Triple(R.drawable.ic_lucide_mountain, "Titik tertinggi", "${formatElevationValue(it)} mdpl") },
                )
                stats.chunked(2).forEach { row ->
                    Row(Modifier.height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md)) {
                        row.forEach { (icon, label, value) ->
                            TelemetrySurface(Modifier.weight(1f).fillMaxHeight().semantics(mergeDescendants = true) {}, framed = true, radius = 18.dp, padding = PaddingValues(14.dp)) {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Icon(painterResource(icon), contentDescription = null, Modifier.size(15.dp), tint = colors.textSecondary)
                                    Spacer(Modifier.width(6.dp))
                                    Text(label, style = MaterialTheme.typography.labelMedium, color = colors.textSecondary)
                                }
                                Spacer(Modifier.height(6.dp))
                                Text(value, style = MaterialTheme.typography.titleLarge.tabular())
                            }
                        }
                        if (row.size == 1) Spacer(Modifier.weight(1f))
                    }
                }
                if (s.isStravaImport) {
                    Text("Diimpor dari Strava, hanya bisa dilihat.", style = MaterialTheme.typography.bodySmall, color = colors.textSecondary)
                }
                HiqeoButton(
                    "Buat Kartu Bagikan",
                    { onCreateCard(s.id) },
                    leading = { Icon(painterResource(R.drawable.ic_lucide_share_2), contentDescription = null, Modifier.size(18.dp)) },
                )
                d.segments?.let { SegmentSection(it, Modifier.padding(top = HiqeoSpacing.sm)) }
            }
        }
    }
}

@Composable
private fun BoxScope.HistoryMapNotice(@DrawableRes icon: Int, text: String) {
    Column(Modifier.align(Alignment.Center).padding(HiqeoSpacing.lg), horizontalAlignment = Alignment.CenterHorizontally) {
        Icon(painterResource(icon), contentDescription = null, Modifier.size(28.dp), tint = LocalHiqeoColors.current.textSecondary)
        Spacer(Modifier.height(HiqeoSpacing.sm))
        Text(text, style = MaterialTheme.typography.bodyMedium, color = LocalHiqeoColors.current.textSecondary, textAlign = TextAlign.Center)
    }
}

/** Sama dengan `_serializeCoordinates` + `_buildPayload` Flutter: `[lon, lat]`, maks 2200 titik dengan titik akhir dipertahankan. */
internal fun historyMapPayload(points: List<TrackPoint>, dark: Boolean, jogging: Boolean): JsonObject {
    val valid = points.filter { isUsableCoordinate(it.lat, it.lon) }
    val sampled = if (valid.size <= MAX_JS_ROUTE_POINTS) {
        valid
    } else {
        val step = (valid.size - 1).toDouble() / (MAX_JS_ROUTE_POINTS - 1)
        (0 until MAX_JS_ROUTE_POINTS - 1).map { valid[Math.round(it * step).toInt()] } + valid.last()
    }
    return JsonObject(
        mapOf(
            "coordinates" to JsonArray(sampled.map { JsonArray(listOf(JsonPrimitive(it.lon), JsonPrimitive(it.lat))) }),
            "basemap" to JsonPrimitive("default"),
            "theme" to JsonPrimitive(if (dark) "dark" else "light"),
            "isJogging" to JsonPrimitive(jogging),
            "interactive" to JsonPrimitive(true),
            "autoPlay" to JsonPrimitive(false),
        ),
    )
}

internal const val MAX_JS_ROUTE_POINTS = 2200

private const val HISTORY_MAP_URL = "https://${WebViewAssetLoader.DEFAULT_DOMAIN}/assets/maplibre/history_map.html"

private fun isAllowedHistoryNavigation(url: Uri): Boolean =
    url.toString() == "about:blank" || (url.scheme == "https" && url.host == WebViewAssetLoader.DEFAULT_DOMAIN)

/** WebView `history_map.html` (port history_maplibre_view.dart), pola yang sama dengan peta 3D. */
@SuppressLint("SetJavaScriptEnabled", "ViewConstructor") // JS wajib untuk MapLibre; konten hanya dari asset lokal.
private class HistoryMapWebView(
    context: Context,
    private val payload: JsonObject,
    private val onRendererGone: () -> Unit,
    private val onWebGlUnavailable: () -> Unit,
) : WebView(context) {
    private val main = Handler(Looper.getMainLooper())
    private var initialized = false
    private var released = false
    private var rendererGone = false

    init {
        val loader = WebViewAssetLoader.Builder()
            .addPathHandler("/assets/", WebViewAssetLoader.AssetsPathHandler(context))
            .build()
        setBackgroundColor(0xFF0E1624.toInt())
        settings.javaScriptEnabled = true
        settings.domStorageEnabled = true
        settings.allowFileAccess = false
        settings.allowContentAccess = false
        webViewClient = object : WebViewClientCompat() {
            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? =
                loader.shouldInterceptRequest(request.url)

            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean =
                !isAllowedHistoryNavigation(request.url)

            override fun onPageFinished(view: WebView, url: String) = pushInitialConfig()

            override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
                rendererGone = true
                main.removeCallbacksAndMessages(null)
                onRendererGone()
                return true
            }
        }
        addJavascriptInterface(Bridge(), BRIDGE_NAME)
        loadUrl(HISTORY_MAP_URL)
    }

    private inner class Bridge {
        // progress/offline/basemap belum dipakai UI; `ready` datang setelah init, jadi tidak perlu ditangani.
        @JavascriptInterface
        fun postMessage(message: String) {
            val type = runCatching { Json.parseToJsonElement(message).jsonObject["type"]?.jsonPrimitive?.content }.getOrNull()
            if (type == "webglUnavailable") main.post { if (!released) onWebGlUnavailable() }
        }
    }

    private fun pushInitialConfig() {
        if (initialized || released || rendererGone || url != HISTORY_MAP_URL) return
        initialized = true
        evaluateJavascript("window.initHistoryMap && window.initHistoryMap($payload);") {
            main.post { if (!released && !rendererGone) evaluateJavascript("window.resizeHistoryMap && window.resizeHistoryMap();", null) }
        }
    }

    /** `destroyHistoryMap()` melepas konteks WebGL sebelum WebView dihancurkan. */
    fun release() {
        if (released) return
        released = true
        if (rendererGone) return destroy()
        var done = false
        val once = Runnable {
            if (done) return@Runnable
            done = true
            main.removeCallbacksAndMessages(null)
            removeJavascriptInterface(BRIDGE_NAME)
            loadUrl("about:blank")
            destroy()
        }
        evaluateJavascript("window.destroyHistoryMap && window.destroyHistoryMap();") { main.post(once) }
        main.postDelayed(once, 1_000)
    }

    private companion object {
        const val BRIDGE_NAME = "HiqeoMapBridge"
    }
}
