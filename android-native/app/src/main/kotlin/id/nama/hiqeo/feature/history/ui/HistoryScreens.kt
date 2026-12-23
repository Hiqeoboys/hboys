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
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.webkit.WebViewAssetLoader
import androidx.webkit.WebViewClientCompat
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.R
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.feature.history.data.HistoryHydrator
import id.nama.hiqeo.feature.plus.ui.formatPlusDate
import id.nama.hiqeo.feature.profile.domain.isMeaningfulCompletedSession
import id.nama.hiqeo.feature.strava.ui.STRAVA_SHEET_TITLE
import id.nama.hiqeo.feature.strava.ui.StravaImportSheet
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.formatDistanceValue
import id.nama.hiqeo.feature.tracking.domain.formatElevationValue
import id.nama.hiqeo.feature.tracking.domain.formatPaceValue
import id.nama.hiqeo.feature.tracking.domain.formatTimer
import id.nama.hiqeo.feature.tracking.domain.isUsableCoordinate
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.GlassSheetHost
import id.nama.hiqeo.ui.components.HiqeoChip
import id.nama.hiqeo.ui.components.HiqeoPullToRefresh
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.components.insetBorder
import id.nama.hiqeo.ui.theme.HiqeoColors
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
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
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

@Serializable data class RiwayatDetail(val sessionId: String)

/** Judul baris Riwayat: nama gunung, atau nama aktivitas Strava. */
internal fun historyTitle(s: TrackingSession): String {
    val mountain = s.mountainName?.takeIf { it.isNotBlank() }
    return when {
        s.isStravaImport -> s.trailName?.takeIf { it.isNotBlank() } ?: mountain ?: if (s.isJogging) "Jogging Strava" else "Aktivitas Strava"
        s.isJogging -> "Jogging"
        else -> mountain ?: "Pendakian"
    }
}

private fun historySubtitle(s: TrackingSession): String = when {
    s.isStravaImport -> "Impor dari Strava"
    s.isJogging -> "Lari & kebugaran"
    else -> s.trailName?.takeIf { it.isNotBlank() } ?: "Jalur pendakian"
}

/** Metrik baris Riwayat; angka yang tidak ada dilewati, bukan ditulis "—". */
internal fun historyMetrics(s: TrackingSession): List<String> = buildList {
    add("${formatDistanceValue(s.distanceM)} km")
    if (s.isJogging) {
        val pace = if (s.distanceM >= 50) formatPaceValue(s.movingSeconds / (s.distanceM / 1000)) else formatPaceValue(null)
        if (pace != formatPaceValue(null)) add("$pace /km")
    } else {
        s.maxElevationM?.takeIf { it >= 1 }?.let { add("${formatElevationValue(it)} mdpl") } ?: run { if (s.elevationGainM >= 1) add("+${formatElevationValue(s.elevationGainM)} m") }
    }
    add(formatTimer(s.movingSeconds))
}

private enum class HistoryFilter(val label: String) { All("Semua"), Hiking("Pendakian"), Jogging("Jogging") }

data class HistoryUiState(val refreshing: Boolean = false, val message: String? = null)

@HiltViewModel
class HistoryViewModel @Inject constructor(
    private val repository: TrackingRepository,
    private val hydrator: HistoryHydrator,
    tokenStore: TokenStore,
) : ViewModel() {
    /** Null selama Room belum menjawab, supaya keadaan kosong tidak sempat berkedip. */
    val sessions: StateFlow<List<TrackingSession>?> = repository.watchSessions()
        .map { list -> list.filter(::isMeaningfulCompletedSession).sortedByDescending { it.startedAtUtc } }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), null)

    val signedIn = tokenStore.session.map { it != null }.stateIn(viewModelScope, SharingStarted.Eagerly, false)

    private val mutable = MutableStateFlow(HistoryUiState())
    val state: StateFlow<HistoryUiState> = mutable.asStateFlow()

    suspend fun points(id: String): List<TrackPoint> = repository.points(id)

    fun messageShown() {
        mutable.value = mutable.value.copy(message = null)
    }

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
    onStartActivity: () -> Unit,
    viewModel: HistoryViewModel = hiltViewModel(),
) {
    val all by viewModel.sessions.collectAsStateWithLifecycle()
    val state by viewModel.state.collectAsStateWithLifecycle()
    val signedIn by viewModel.signedIn.collectAsStateWithLifecycle()
    var showStravaSheet by rememberSaveable { mutableStateOf(false) }
    var filter by rememberSaveable { mutableStateOf(HistoryFilter.All) }
    SnackbarEffect(state.message, viewModel::messageShown)
    val closeStrava = { showStravaSheet = false }
    GlassSheetHost(
        sheet = if (showStravaSheet) ({ StravaImportSheet(closeStrava, onOpen, onOpenPaywall) }) else null,
        title = STRAVA_SHEET_TITLE,
        onDismiss = closeStrava,
    ) {
        Column(Modifier.fillMaxSize().safeDrawingPadding()) {
            BackTopBar("Riwayat", onBack, trailing = if (signedIn) ({ StravaPill { showStravaSheet = true } }) else null)
            Row(Modifier.hiqeoContentWidth().horizontalScroll(rememberScrollState()).padding(start = 16.dp, top = 4.dp, end = 16.dp, bottom = 8.dp), Arrangement.spacedBy(8.dp)) {
                HistoryFilter.entries.forEach { HiqeoChip(it.label, filter == it, { filter = it }, large = true) }
            }
            if (signedIn) {
                HiqeoPullToRefresh(state.refreshing, viewModel::refresh, Modifier.weight(1f)) { SessionList(all, filter, onOpen, onStartActivity, viewModel::points) }
            } else {
                Box(Modifier.weight(1f)) { SessionList(all, filter, onOpen, onStartActivity, viewModel::points) }
            }
        }
    }
}

/** Pil "Impor Strava" dengan jingga Strava yang cukup kontras di kedua tema. */
@Composable
private fun StravaPill(onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    Row(
        Modifier
            .minimumInteractiveComponentSize()
            .clip(CircleShape)
            .clickable(role = Role.Button, onClick = onClick)
            .insetBorder(1.dp, c.hairline, CircleShape)
            .heightIn(min = 44.dp)
            .padding(horizontal = 12.dp),
        Arrangement.spacedBy(6.dp),
        Alignment.CenterVertically,
    ) {
        val ink = c.stravaInk
        Icon(painterResource(R.drawable.ic_lucide_upload), contentDescription = null, Modifier.size(14.dp), tint = ink)
        Text("Impor Strava", style = hiqeoText(12.5, FontWeight.Bold), color = ink)
    }
}

internal val HiqeoColors.stravaInk: Color get() = if (isDark) Color(0xFFFF8A5B) else Color(0xFFC23800)

@Composable
private fun SessionList(all: List<TrackingSession>?, filter: HistoryFilter, onOpen: (String) -> Unit, onStartActivity: () -> Unit, points: suspend (String) -> List<TrackPoint>) {
    val sessions = when (filter) {
        HistoryFilter.All -> all
        HistoryFilter.Hiking -> all?.filter { !it.isJogging }
        HistoryFilter.Jogging -> all?.filter { it.isJogging }
    }
    LazyColumn(Modifier.fillMaxSize().hiqeoContentWidth(), contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 24.dp)) {
        if (sessions == null) {
            item(key = "loading") { HiqeoSkeleton(rows = 4, rowHeight = 84.dp) }
        } else if (sessions.isEmpty()) {
            item(key = "empty") {
                val jogging = filter == HistoryFilter.Jogging
                HiqeoStateView(
                    if (jogging) R.drawable.ic_lucide_footprints else R.drawable.ic_lucide_mountain,
                    if (jogging) "Belum ada riwayat jogging" else "Belum ada riwayat aktivitas",
                    "Semua sesi selesai tersimpan langsung di HP ini tanpa butuh internet.",
                    actionLabel = "Mulai aktivitas",
                    onAction = onStartActivity,
                )
            }
        } else {
            item(key = "total") {
                Text(
                    "${sessions.size} aktivitas · ${formatDistanceValue(sessions.sumOf { it.distanceM })} km",
                    Modifier.padding(vertical = 4.dp),
                    style = hiqeoText(12.5, FontWeight.Medium).tabular(),
                    color = LocalHiqeoColors.current.textSecondary,
                )
            }
            itemsIndexed(sessions, key = { _, it -> it.id }) { i, s ->
                if (i > 0) OpenCanvasDivider(verticalSpacing = 0.dp)
                SessionRow(s, onClick = { onOpen(s.id) }, points = { points(s.id) })
            }
        }
    }
}

/** "PENDAKIAN · STRAVA" di kiri dan tanggal di kanan; dipakai Riwayat dan Profil pendaki. */
@Composable
internal fun ActivityOverline(jogging: Boolean, isStrava: Boolean, date: String) {
    val c = LocalHiqeoColors.current
    val style = hiqeoText(11.0, FontWeight.ExtraBold, spacing = 0.8)
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text(if (jogging) "JOGGING" else "PENDAKIAN", style = style, color = if (jogging) c.seriesJogging else c.seriesHiking)
        if (isStrava) Text(" · STRAVA", style = style.copy(letterSpacing = 0.8.sp), color = c.stravaInk)
        Spacer(Modifier.weight(1f))
        Text(date, style = hiqeoText(12.0, FontWeight.Medium).tabular(), color = c.textSecondary)
    }
}

/** `seriesHiking` dan `seriesJogging` Flutter: warna jenis aktivitas, sama dengan garis rute di peta. */
internal val HiqeoColors.seriesHiking: Color get() = if (isDark) Color(0xFFFB923C) else Color(0xFFC2410C)
internal val HiqeoColors.seriesJogging: Color get() = if (isDark) Color(0xFF34D399) else Color(0xFF047857)

/** Baris sesi Open Canvas: jenis dan tanggal, judul, metrik, dan bentuk rute di kanan. */
@Composable
private fun SessionRow(s: TrackingSession, onClick: () -> Unit, points: suspend () -> List<TrackPoint>) {
    val c = LocalHiqeoColors.current
    val loaded by produceState(emptyList<TrackPoint>(), s.id) { value = points() }
    val title = historyTitle(s)
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).clickable(onClickLabel = "Buka $title", role = Role.Button, onClick = onClick).padding(vertical = 18.dp)) {
        ActivityOverline(s.isJogging, s.isStravaImport, formatPlusDate(s.startedAtUtc))
        Spacer(Modifier.height(6.dp))
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(title, style = hiqeoText(17.5, FontWeight.ExtraBold, height = 1.3, spacing = -0.25), color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(historySubtitle(s), Modifier.padding(top = 2.dp), style = hiqeoText(13.0), color = c.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                FlowRow(Modifier.padding(top = 10.dp), Arrangement.spacedBy(18.dp), Arrangement.spacedBy(6.dp)) {
                    val metric = hiqeoText(13.5, FontWeight.Bold).tabular()
                    historyMetrics(s).forEach { Text(it, style = metric, color = c.textPrimary) }
                }
            }
            if (loaded.size >= 2) RouteThumbnail(loaded, if (s.isJogging) c.seriesJogging else c.seriesHiking, Modifier.padding(start = 12.dp).size(56.dp))
            Icon(painterResource(R.drawable.ic_lucide_chevron_right), contentDescription = null, Modifier.padding(start = 8.dp).size(18.dp), tint = c.textSecondary)
        }
    }
}

/** Garis rute tanpa peta (K10): murah untuk daftar panjang, tanpa WebView per baris. */
@Composable
private fun RouteThumbnail(points: List<TrackPoint>, color: Color, modifier: Modifier) {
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
        drawPath(path, color, style = Stroke(2.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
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
internal class HistoryMapWebView(
    context: Context,
    private val payload: JsonObject,
    private val onRendererGone: () -> Unit,
    private val onWebGlUnavailable: () -> Unit,
    private val onOffline: (Boolean) -> Unit,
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
        // `progress` tidak dipakai: posisi putar ulang dikendalikan native lewat [showRoute].
        @JavascriptInterface
        fun postMessage(message: String) {
            val json = runCatching { Json.parseToJsonElement(message).jsonObject }.getOrNull() ?: return
            when (json["type"]?.jsonPrimitive?.contentOrNull) {
                "webglUnavailable" -> main.post { if (!released) onWebGlUnavailable() }
                "offline" -> {
                    val offline = json["value"]?.jsonPrimitive?.booleanOrNull == true
                    main.post { if (!released) onOffline(offline) }
                }
            }
        }
    }

    /** Tampilkan bagian rute [from]..[to] (0..1); [withHead] = penanda posisi di ujungnya. */
    fun showRoute(from: Float, to: Float, withHead: Boolean) = run("window.showHistoryRoute && window.showHistoryRoute($from, $to, $withHead);")

    fun setSatellite(enabled: Boolean) = run("window.setBasemap && window.setBasemap('${if (enabled) "satellite" else "default"}');")

    private fun run(script: String) {
        if (initialized && !released && !rendererGone) evaluateJavascript(script, null)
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
