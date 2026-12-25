package id.nama.hiqeo.feature.history.ui

import androidx.annotation.DrawableRes
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animate
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.navigation.toRoute
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.R
import id.nama.hiqeo.core.format.formatDecimal
import id.nama.hiqeo.core.format.formatDurationShort
import id.nama.hiqeo.core.format.groupDigits
import id.nama.hiqeo.feature.achievements.domain.estimateStepsForSession
import id.nama.hiqeo.feature.analytics.ui.reveal
import id.nama.hiqeo.feature.history.domain.HikeSample
import id.nama.hiqeo.feature.history.domain.RouteReplay
import id.nama.hiqeo.feature.history.domain.SegmentDeltaRow
import id.nama.hiqeo.feature.history.domain.SessionReport
import id.nama.hiqeo.feature.history.domain.TrailComparisonGroup
import id.nama.hiqeo.feature.history.domain.TrailSegmentComparisonBuilder
import id.nama.hiqeo.feature.history.domain.segmentRanges
import id.nama.hiqeo.feature.jejak.ui.isShareableToJejak
import id.nama.hiqeo.feature.map.ui.MapPillButton
import id.nama.hiqeo.feature.plus.ui.formatPlusDate
import id.nama.hiqeo.feature.profile.domain.canonicalSessionElevationGain
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.formatDistanceValue
import id.nama.hiqeo.feature.tracking.domain.formatElevationValue
import id.nama.hiqeo.feature.tracking.domain.formatPaceValue
import id.nama.hiqeo.feature.tracking.domain.formatTimer
import id.nama.hiqeo.feature.trails.data.GpxRepository
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.DotMatrixText
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.HiqeoPillButton
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.HiqeoTextButton
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.TwoColumnRow
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.components.scaleDownToWidth
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
import javax.inject.Inject
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private const val REPLAY_MS = 9_000

@HiltViewModel
class HistoryDetailViewModel @Inject constructor(
    savedState: SavedStateHandle,
    private val repository: TrackingRepository,
    private val gpx: GpxRepository,
) : ViewModel() {
    private val sessionId = savedState.toRoute<RiwayatDetail>().sessionId

    /** [session] null = sesi sudah tidak ada di HP. */
    class Detail(val session: TrackingSession?, val points: List<TrackPoint>, val segments: TrailComparisonGroup?, val replay: RouteReplay?, val report: SessionReport?)

    val detail: StateFlow<Detail?> = MutableStateFlow<Detail?>(null).also { flow ->
        viewModelScope.launch {
            val session = repository.findSession(sessionId)
            val points = repository.points(sessionId)
            // Sesi panjang berisi puluhan ribu titik, jadi hitungannya tidak di thread utama.
            flow.value = withContext(Dispatchers.Default) {
                val group = session?.let { s ->
                    val waypoints = s.trailId?.trim()?.takeIf { it.isNotEmpty() }?.let { gpx.loadCached(it)?.waypoints }.orEmpty()
                    val key = TrailSegmentComparisonBuilder.routeKeyForSession(s)
                    TrailSegmentComparisonBuilder.buildGroups(
                        listOf(HikeSample(s, points)),
                        waypointsByRouteKey = if (waypoints.isEmpty()) emptyMap() else mapOf(key to waypoints),
                    ).firstOrNull()
                }
                Detail(session, points, group, session?.let { RouteReplay(it, points) }, session?.let { SessionReport.from(it, points) })
            }
        }
    }
}

/** Port `HistoryDetailPage`: satu kolom Open Canvas dari ringkasan, putar ulang rute, sampai catatan latihan. */
@Composable
fun HistoryDetailScreen(
    onBack: () -> Unit,
    onCreateCard: (String) -> Unit,
    onOpenMap: (String) -> Unit,
    onShareJejak: (String) -> Unit,
    viewModel: HistoryDetailViewModel = hiltViewModel(),
) {
    val detail = viewModel.detail.collectAsStateWithLifecycle().value
    val s = detail?.session
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar(if (s == null) "" else if (s.isJogging && !s.isStravaImport) "Detail Jogging" else historyTitle(s), onBack)
        if (detail == null) {
            HiqeoSkeleton(Modifier.hiqeoContentWidth().padding(16.dp), rows = 3, rowHeight = 132.dp)
            return@Column
        }
        if (s == null || detail.replay == null || detail.report == null) {
            HiqeoStateView(R.drawable.ic_lucide_history, "Sesi tidak ditemukan", "Sesi ini mungkin sudah dihapus dari HP.", Modifier.padding(16.dp), actionLabel = "Kembali", onAction = onBack)
            return@Column
        }
        val c = LocalHiqeoColors.current
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).hiqeoContentWidth().padding(start = 16.dp, top = 8.dp, end = 16.dp, bottom = 28.dp)) {
            // Satu angka puncak untuk hero, kotak telemetri, dan ringkasan.
            val summit = remember(detail) { summitElevation(s, detail.points) }
            SessionHero(s, summit)
            Spacer(Modifier.height(24.dp))
            RouteReplaySection(s, detail.points, detail.replay, detail.segments, summit) { onOpenMap(s.id) }
            OpenCanvasDivider(verticalSpacing = 26.dp)
            Summary(s, detail.report, summit)
            detail.segments?.takeIf { it.segments.isNotEmpty() }?.let {
                OpenCanvasDivider(verticalSpacing = 26.dp)
                SegmentSection(it)
            }
            OpenCanvasDivider(verticalSpacing = 26.dp)
            TerrainSection(detail.report.terrain)
            OpenCanvasDivider(verticalSpacing = 26.dp)
            SplitSection(detail.report.splits)
            OpenCanvasDivider(verticalSpacing = 26.dp)
            RecoverySection(detail.report.recovery)
            OpenCanvasDivider(verticalSpacing = 22.dp)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(painterResource(R.drawable.ic_lucide_shield_check), contentDescription = null, Modifier.padding(top = 1.dp).size(15.dp), tint = c.textSecondary)
                Text(
                    "Perkiraan fisiologis berbasis sensor GPS ini disusun sebagai panduan latihan, bukan diagnosis medis.",
                    style = hiqeoText(11.5, height = 1.4),
                    color = c.textSecondary,
                )
            }
            Spacer(Modifier.height(18.dp))
            HiqeoButton("Buat Kartu Bagikan", { onCreateCard(s.id) }, minHeight = 52.dp)
            if (isShareableToJejak(s)) HiqeoButton("Bagikan ke Jejak", { onShareJejak(s.id) }, Modifier.padding(top = 10.dp), HiqeoButtonVariant.Secondary, minHeight = 52.dp)
        }
    }
}

internal val HISTORY_SECTION_TITLE = hiqeoText(16.0, FontWeight.ExtraBold, height = 1.4, spacing = 0.15)

internal val TrackingSession.averagePace: Double? get() = if (distanceM >= 50 && movingSeconds > 0) movingSeconds / (distanceM / 1000) else null

/** Hero mesh: jarak untuk jogging, elevasi maksimum untuk pendakian; tanpa data elevasi kembali ke jarak. */
@Composable
private fun SessionHero(s: TrackingSession, summit: Double?) {
    val showDistance = s.isJogging || summit == null
    val km = formatDistanceValue(s.distanceM)
    val value = if (showDistance) km else summit.roundToInt().toString()
    val label = (if (showDistance) "Jarak tempuh (km)" else "Elevasi maks (mdpl)") + if (s.reachedSummit) " · Puncak" else ""
    val overline = listOfNotNull(
        if (s.isStravaImport) "Strava" else null,
        if (s.isJogging) "Catatan jogging" else s.trailName?.takeIf { it.isNotBlank() && it != historyTitle(s) } ?: "Pendakian",
        formatPlusDate(s.startedAtUtc),
    ).joinToString(" · ").uppercase()
    val pace = formatPaceValue(s.averagePace).takeIf { s.averagePace != null && it != formatPaceValue(null) }
    val steps = estimateStepsForSession(s)
    GradientCard(if (s.isJogging) MeshPalette.LimeFjord else MeshPalette.AmberMeadow, Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, radius = 26.dp, padding = PaddingValues(horizontal = 18.dp, vertical = 16.dp)) {
        Text(overline, style = hiqeoText(11.0, FontWeight.Bold, spacing = 1.2), color = MeshInk.secondary, maxLines = 2, overflow = TextOverflow.Ellipsis)
        Spacer(Modifier.height(12.dp))
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Bottom) {
            Column(Modifier.weight(6f)) {
                DotMatrixText(value, Modifier.scaleDownToWidth(), dot = 3.1.dp, gap = 1.1.dp, letterSpacing = 2.8.dp, color = MeshInk.primary)
                Text(label, Modifier.padding(top = 6.dp), style = hiqeoText(12.5, FontWeight.SemiBold, height = 1.35), color = MeshInk.secondary)
            }
            Column(Modifier.weight(4f), horizontalAlignment = Alignment.End) {
                if (!showDistance) Text("$km km", style = hiqeoText(14.0, FontWeight.ExtraBold, height = 1.35).tabular(), color = MeshInk.primary)
                if (s.isJogging) Text("${pace ?: "-"} /km", style = hiqeoText(14.0, FontWeight.ExtraBold, height = 1.35).tabular(), color = MeshInk.primary)
                Text(formatTimer(s.movingSeconds), Modifier.padding(top = 3.dp), style = hiqeoText(12.5, FontWeight.Bold, height = 1.35).tabular(), color = MeshInk.secondary)
                if (steps > 0) Text("${groupDigits(steps)} langkah", Modifier.padding(top = 3.dp), style = hiqeoText(12.0, FontWeight.SemiBold, height = 1.35).tabular(), color = MeshInk.secondary)
            }
        }
    }
}

@Composable
private fun Summary(s: TrackingSession, report: SessionReport, summit: Double?) {
    val pace = formatPaceValue(s.averagePace).takeIf { it != formatPaceValue(null) } ?: "-"
    val cells = listOf(
        "Jarak tempuh" to "${formatDistanceValue(s.distanceM)} km",
        if (s.isJogging) "Pace rata-rata" to "$pace /km" else "Elevasi maks" to (summit?.let { "${formatElevationValue(it)} mdpl" } ?: "-"),
        "Waktu bergerak" to formatTimer(s.movingSeconds),
        "Tanjakan" to "+${formatElevationValue(canonicalSessionElevationGain(s))} m",
        "Langkah" to groupDigits(estimateStepsForSession(s)),
        "Perkiraan kalori" to "${groupDigits(report.recovery.kcal.roundToInt())} kkal",
    )
    Text("Ringkasan telemetri", Modifier.semantics { heading() }, style = HISTORY_SECTION_TITLE, color = LocalHiqeoColors.current.textPrimary)
    Spacer(Modifier.height(14.dp))
    cells.chunked(2).forEachIndexed { i, pair ->
        if (i > 0) OpenCanvasDivider()
        TwoColumnRow(right = { SummaryCell(pair[1].first, pair[1].second) }) { SummaryCell(pair[0].first, pair[0].second) }
    }
    if (s.isStravaImport) Text("Diimpor dari Strava, hanya bisa dilihat.", Modifier.padding(top = 12.dp), style = MaterialTheme.typography.bodySmall, color = LocalHiqeoColors.current.textSecondary)
}

@Composable
internal fun SummaryCell(label: String, value: String, size: Double = 16.5) {
    val c = LocalHiqeoColors.current
    Column(Modifier.semantics(mergeDescendants = true) {}) {
        Text(label, style = hiqeoText(12.0, FontWeight.Medium, height = 1.35), color = c.textSecondary)
        Text(value, Modifier.padding(top = 3.dp), style = hiqeoText(size, FontWeight.ExtraBold, height = 1.3, spacing = 0.0).tabular(), color = c.textPrimary)
    }
}

/** Posisi putar ulang: [progress] null = rute penuh tanpa penanda. */
@Stable
internal class ReplayState {
    var progress by mutableStateOf<Float?>(null)
    var playing by mutableStateOf(false)
    var segment by mutableStateOf<Int?>(null)

    fun scrub(to: Float) {
        playing = false
        segment = null
        progress = to.coerceIn(0f, 1f)
    }
}

/** Menjalankan [ReplayState.playing]; selesai berarti kembali ke rute penuh. */
@Composable
internal fun RunReplay(state: ReplayState) = LaunchedEffect(state.playing) {
    if (!state.playing) return@LaunchedEffect
    val from = state.progress?.takeIf { it < 1f } ?: 0f
    animate(from, 1f, animationSpec = tween(((1 - from) * REPLAY_MS).toInt(), easing = LinearEasing)) { value, _ -> state.progress = value }
    state.playing = false
    state.progress = null
}

/** Peta, tombol putar, empat angka, grafik elevasi, dan pil segmen; semuanya membaca [ReplayState] yang sama. */
@Composable
private fun RouteReplaySection(s: TrackingSession, points: List<TrackPoint>, replay: RouteReplay, segments: TrailComparisonGroup?, summit: Double?, onOpenMap: () -> Unit) {
    val c = LocalHiqeoColors.current
    val accent = if (s.isJogging) c.seriesJogging else c.seriesHiking
    val state = remember { ReplayState() }
    val rows = segments?.segments.orEmpty().takeIf { !s.isJogging }.orEmpty()
    val ranges = remember(rows) { segmentRanges(rows.map { it.latest.distanceM }) }
    var offline by remember { mutableStateOf(false) }

    RunReplay(state)

    Row(verticalAlignment = Alignment.CenterVertically) {
        Text("Peta rute & profil elevasi", Modifier.weight(1f).semantics { heading() }, style = HISTORY_SECTION_TITLE, color = c.textPrimary)
        if (offline) Text("Offline", style = hiqeoText(11.5, FontWeight.Bold), color = c.textSecondary)
    }
    Spacer(Modifier.height(12.dp))
    if (!replay.isPlayable) {
        Notice(R.drawable.ic_lucide_map_pin_off, "Rute tidak tersedia untuk sesi ini.", 120.dp)
        return
    }
    RouteMap(points, s.isJogging, state, ranges, onOpenMap) { offline = it }
    ReplayStrip(s, replay, state, rows, accent)
    TelemetryCells(s, replay, state, accent, summit)
    Spacer(Modifier.height(12.dp))
    val profile = remember(replay) { replay.elevationProfile() }
    if (profile.isEmpty()) {
        Text("GPS tidak merekam ketinggian di sesi ini, jadi profil elevasi tidak tersedia.", style = MaterialTheme.typography.bodySmall, color = c.textSecondary)
    } else {
        ElevationScrubber(profile, ranges, rows, replay, state, accent)
    }
    if (ranges.isNotEmpty()) SegmentPills(rows, state, accent)
}

@Composable
private fun Notice(@DrawableRes icon: Int, text: String, height: Dp, actionLabel: String = "", onAction: (() -> Unit)? = null) {
    val c = LocalHiqeoColors.current
    Column(
        Modifier.fillMaxWidth().height(height).background(c.secondary.copy(alpha = 0.4f), RoundedCornerShape(18.dp)).padding(16.dp),
        Arrangement.spacedBy(8.dp, Alignment.CenterVertically),
        Alignment.CenterHorizontally,
    ) {
        Icon(painterResource(icon), contentDescription = null, Modifier.size(24.dp), tint = c.textSecondary)
        Text(text, style = MaterialTheme.typography.bodyMedium, color = c.textSecondary, textAlign = TextAlign.Center)
        if (onAction != null) HiqeoPillButton(actionLabel, onAction)
    }
}

private enum class MapFailure(val text: String) {
    Stopped("Peta berhenti. Memori HP mungkin sedang penuh."),
    Unsupported("Perangkat ini belum mendukung peta rute (WebGL)."),
}

@Composable
private fun RouteMap(points: List<TrackPoint>, jogging: Boolean, state: ReplayState, ranges: List<ClosedFloatingPointRange<Float>>, onOpenMap: () -> Unit, onOffline: (Boolean) -> Unit) {
    val dark = LocalHiqeoColors.current.isDark
    var failure by remember { mutableStateOf<MapFailure?>(null) }
    var satellite by rememberSaveable { mutableStateOf(false) }
    var web by remember { mutableStateOf<HistoryMapWebView?>(null) }
    failure?.let {
        val retry = {
            // Peta baru selalu mulai dari gaya topografi.
            satellite = false
            failure = null
        }
        // Peta layar penuh memakai Mapbox, jadi tetap jalan di HP tanpa WebGL.
        return if (it == MapFailure.Stopped) {
            Notice(R.drawable.ic_lucide_circle_alert, it.text, 232.dp, "Coba lagi", retry)
        } else {
            Notice(R.drawable.ic_lucide_circle_alert, it.text, 232.dp, "Buka layar penuh", onOpenMap)
        }
    }
    LaunchedEffect(web, ranges) {
        val view = web ?: return@LaunchedEffect
        snapshotFlow { state.progress to state.segment }.conflate().collect { (progress, segment) ->
            val range = segment?.let(ranges::getOrNull)
            when {
                progress != null -> view.showRoute(0f, progress, withHead = true)
                range != null -> view.showRoute(range.start, range.endInclusive, withHead = false)
                else -> view.showRoute(0f, 1f, withHead = false)
            }
            delay(MAP_FRAME_MS)
        }
    }
    Box(Modifier.fillMaxWidth().height(232.dp).clip(RoundedCornerShape(18.dp))) {
        AndroidView(
            factory = { context ->
                HistoryMapWebView(
                    context,
                    historyMapPayload(points, dark, jogging),
                    onRendererGone = { failure = MapFailure.Stopped },
                    onWebGlUnavailable = { failure = MapFailure.Unsupported },
                    onOffline = onOffline,
                ).also { web = it }
            },
            modifier = Modifier.fillMaxSize().semantics { contentDescription = "Peta rute. Geser dan perbesar dengan dua jari." },
            onRelease = {
                web = null
                it.release()
            },
        )
        MapPillButton(
            if (satellite) "Satelit" else "Default",
            if (satellite) "Tampilkan peta topografi" else "Tampilkan citra satelit",
            Modifier.align(Alignment.TopEnd).padding(horizontal = 10.dp, vertical = 5.dp),
        ) {
            satellite = !satellite
            web?.setSatellite(satellite)
        }
        MapPillButton("Layar penuh", "Buka peta layar penuh", Modifier.align(Alignment.BottomEnd).padding(horizontal = 10.dp, vertical = 5.dp), R.drawable.ic_lucide_maximize_2, onOpenMap)
    }
}

internal const val MAP_FRAME_MS = 33L

/** Tombol putar dan keterangan posisi; di kanan total tanjakan, lama segmen terpilih, atau "Reset" saat menjelajah. */
@Composable
private fun ReplayStrip(s: TrackingSession, replay: RouteReplay, state: ReplayState, rows: List<SegmentDeltaRow>, accent: Color) {
    val c = LocalHiqeoColors.current
    val progress = state.progress
    val segment = state.segment?.let(rows::getOrNull)?.latest
    val status = hiqeoText(11.0, FontWeight.Bold, spacing = 0.45).tabular()
    Row(Modifier.fillMaxWidth().padding(top = 14.dp), verticalAlignment = Alignment.CenterVertically) {
        // Tanpa animasi, putar otomatis hanya melompat; menggeser grafik tetap tersedia.
        if (!LocalVisualEffectPolicy.current.reduceMotion) {
            val shape = RoundedCornerShape(10.dp)
            Row(
                Modifier
                    .clip(shape)
                    .border(1.dp, if (state.playing) accent else c.hairline, shape)
                    .clickable(role = Role.Button) {
                        state.segment = null
                        state.playing = !state.playing
                    }
                    .heightIn(min = 48.dp)
                    .padding(horizontal = 12.dp),
                Arrangement.spacedBy(6.dp),
                Alignment.CenterVertically,
            ) {
                Icon(painterResource(if (state.playing) R.drawable.ic_lucide_pause else R.drawable.ic_lucide_play), contentDescription = null, Modifier.size(13.dp), tint = if (state.playing) accent else c.textPrimary)
                Text(if (state.playing) "Jeda" else "Putar", style = hiqeoText(12.0, FontWeight.Bold), color = if (state.playing) accent else c.textPrimary)
            }
            Spacer(Modifier.width(10.dp))
        }
        Text(
            when {
                segment != null -> "${segment.label.uppercase()} · ${formatDistanceValue(segment.distanceM)} km"
                progress != null -> "${formatDistanceValue(replay.distanceM(progress))} km · ${formatTimer(replay.movingSeconds(progress))}"
                else -> "${formatTimer(s.movingSeconds)} GERAK"
            },
            Modifier.weight(1f),
            style = status,
            color = c.textSecondary,
        )
        if (progress != null) {
            HiqeoTextButton("Reset", {
                state.playing = false
                state.progress = null
            }, color = accent, contentPadding = PaddingValues(horizontal = 8.dp), style = hiqeoText(11.5, FontWeight.Bold))
        } else {
            Text(
                segment?.let { formatDurationShort(it.durationSeconds.toLong()) } ?: "↑ ${formatElevationValue(canonicalSessionElevationGain(s))} m",
                Modifier.padding(start = 8.dp).clearAndSetSemantics { contentDescription = segment?.let { "Lama segmen ${formatDurationShort(it.durationSeconds.toLong())}" } ?: "Total tanjakan ${formatElevationValue(canonicalSessionElevationGain(s))} meter" },
                style = status,
                color = c.textSecondary,
            )
        }
    }
    OpenCanvasDivider(Modifier.padding(top = 8.dp), verticalSpacing = 0.dp)
}

/** Elevasi, gradien, pace, dan jarak di posisi putar; tanpa posisi menampilkan nilai seluruh sesi. */
@Composable
private fun TelemetryCells(s: TrackingSession, replay: RouteReplay, state: ReplayState, accent: Color, summit: Double?) {
    val t = state.progress
    val elevation = if (t == null) summit else replay.altitudeM(t)
    val grade = if (t == null) replay.maxGradePercent else replay.gradePercent(t)
    val pace = if (t == null) s.averagePace else replay.paceSecondsPerKm(t)
    Row(Modifier.fillMaxWidth().padding(top = 14.dp), Arrangement.spacedBy(6.dp)) {
        val scrubbing = t != null
        TelemetryCell("ELEVASI", elevation?.let(::formatElevationValue), if (scrubbing) "m" else "m maks", scrubbing, accent)
        TelemetryCell("GRADIEN", grade?.let { "${formatDecimal(it)}%" }, if (scrubbing) "" else "maks", scrubbing, accent)
        TelemetryCell("PACE", pace?.let(::formatPaceValue), "/km", scrubbing, accent)
        TelemetryCell("JARAK", formatDistanceValue(replay.distanceM(t ?: 1f)), "km", scrubbing, accent)
    }
}

@Composable
private fun RowScope.TelemetryCell(label: String, value: String?, unit: String, scrubbing: Boolean, accent: Color) {
    val c = LocalHiqeoColors.current
    Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}) {
        Text(label, style = hiqeoText(11.0, FontWeight.Bold, height = 1.35, spacing = 0.6), color = c.textSecondary, maxLines = 1)
        Row(Modifier.padding(top = 3.dp).scaleDownToWidth()) {
            Text(value ?: "-", Modifier.alignByBaseline(), style = hiqeoText(14.0, FontWeight.ExtraBold, height = 1.35, spacing = 0.0).tabular(), color = if (scrubbing && value != null) accent else c.textPrimary, maxLines = 1, softWrap = false)
            if (value != null && unit.isNotEmpty()) Text(unit, Modifier.padding(start = 2.5.dp).alignByBaseline(), style = hiqeoText(11.0, FontWeight.SemiBold, height = 1.3, spacing = 0.0), color = c.textSecondary, maxLines = 1, softWrap = false)
        }
    }
}

/**
 * Port `_ElevationScrubberPainter`: kurva elevasi 116 dp yang juga menjadi penggeser posisi. Pita segmen yang tanjakannya
 * ≥ 20 m diberi arsiran; segmen terpilih ditebalkan dan diberi label tanjakan.
 */
@Composable
private fun ElevationScrubber(profile: List<Float>, ranges: List<ClosedFloatingPointRange<Float>>, rows: List<SegmentDeltaRow>, replay: RouteReplay, state: ReplayState, accent: Color) {
    val c = LocalHiqeoColors.current
    val measurer = rememberTextMeasurer()
    val gridStyle = hiqeoText(11.0, FontWeight.Medium, height = 1.2, spacing = 0.1).copy(color = c.textSecondary)
    val tagStyle = hiqeoText(11.0, FontWeight.ExtraBold, height = 1.2, spacing = 0.0).copy(color = accent)
    val open = reveal(profile)
    val low = profile.min()
    // Rentang minimal 20 m supaya derau GPS di rute datar tidak tampak seperti gunung.
    val span = maxOf(profile.max() - low, 20f)
    val dark = c.isDark
    Canvas(
        Modifier
            .fillMaxWidth()
            .height(116.dp)
            .clearAndSetSemantics {
                contentDescription = "Profil elevasi ${formatElevationValue(low.toDouble())} sampai ${formatElevationValue(profile.max().toDouble())} mdpl"
                val at = state.progress ?: 1f
                stateDescription = "Kilometer ${formatDistanceValue(replay.distanceM(at))}, ${formatElevationValue(replay.altitudeM(at) ?: 0.0)} mdpl"
                progressBarRangeInfo = ProgressBarRangeInfo(at, 0f..1f, steps = 19)
                setProgress {
                    state.scrub(it)
                    true
                }
            }
            .pointerInput(state) { detectTapGestures { state.scrub(it.x / size.width) } }
            .pointerInput(state) {
                detectHorizontalDragGestures(onDragStart = { state.scrub(it.x / size.width) }) { change, _ ->
                    change.consume()
                    state.scrub(change.position.x / size.width)
                }
            },
    ) {
        val top = 20.dp.toPx()
        val floor = size.height - 6.dp.toPx()
        val usable = floor - top
        fun y(altitude: Float) = floor - (altitude - low) / span * usable
        val step = size.width / (profile.size - 1)
        val curve = Path().apply {
            moveTo(0f, y(profile[0]))
            for (i in 1 until profile.size) {
                val mid = step * (i - 0.5f)
                cubicTo(mid, y(profile[i - 1]), mid, y(profile[i]), step * i, y(profile[i]))
            }
        }
        val area = Path().apply {
            addPath(curve)
            lineTo(size.width, floor)
            lineTo(0f, floor)
            close()
        }
        val dash = PathEffect.dashPathEffect(floatArrayOf(3.5.dp.toPx(), 4.dp.toPx()))
        for (share in listOf(0.14f, 0.56f)) {
            val lineY = top + usable * share
            drawLine(c.hairline, Offset(0f, lineY), Offset(size.width, lineY), 0.75.dp.toPx(), pathEffect = dash)
        }
        drawLine(c.hairline, Offset(0f, floor), Offset(size.width, floor), 0.75.dp.toPx())
        val selected = state.segment
        val progress = state.progress
        clipRect(right = size.width * open.value) {
            drawPath(area, Brush.verticalGradient(listOf(accent.copy(alpha = if (selected != null) 0.06f else if (dark) 0.14f else 0.10f), Color.Transparent), top, floor))
            ranges.forEachIndexed { i, range ->
                val active = i == selected
                if (!active && (rows[i].latest.elevationGainM < 20 || selected != null)) return@forEachIndexed
                val strong = if (active) (if (dark) 0.52f else 0.38f) else if (dark) 0.30f else 0.22f
                clipRect(left = size.width * range.start, right = size.width * range.endInclusive) {
                    drawPath(area, Brush.verticalGradient(listOf(accent.copy(alpha = strong), accent.copy(alpha = if (active) 0.12f else 0.04f)), top, floor))
                }
            }
            val stroke = Stroke((if (selected != null) 1.5 else 1.9).dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round)
            drawPath(curve, accent.copy(alpha = if (selected != null) 0.3f else if (progress != null) 0.55f else 1f), style = stroke)
            selected?.let(ranges::getOrNull)?.let { range ->
                clipRect(left = size.width * range.start, right = size.width * range.endInclusive) { drawPath(curve, accent, style = Stroke(2.4.dp.toPx(), join = StrokeJoin.Round)) }
            }
            if (progress != null) clipRect(right = size.width * progress) { drawPath(curve, accent, style = Stroke(2.3.dp.toPx(), join = StrokeJoin.Round)) }
        }
        // Digambar setelah kurva supaya tetap terbaca di puncak yang tinggi.
        for (share in listOf(0.14f, 0.56f)) {
            val label = measurer.measure("${formatElevationValue((low + span * (1 - share)).toDouble())} M", gridStyle)
            drawText(label, topLeft = Offset(0f, top + usable * share - label.size.height - 1.dp.toPx()))
        }
        selected?.let(ranges::getOrNull)?.let { range ->
            val indices = (range.start * (profile.size - 1)).toInt()..(range.endInclusive * (profile.size - 1)).toInt()
            val peak = indices.maxBy { profile[it] }
            val tag = measurer.measure("+${formatElevationValue(rows[selected].latest.elevationGainM)} m", tagStyle)
            drawText(tag, topLeft = Offset((peak * step - tag.size.width / 2f).coerceIn(0f, size.width - tag.size.width), (y(profile[peak]) - tag.size.height - 4.dp.toPx()).coerceAtLeast(0f)))
        }
        if (progress != null) {
            val x = size.width * progress
            val at = Offset(x, y((replay.altitudeM(progress) ?: low.toDouble()).toFloat().coerceIn(low, low + span)))
            drawLine(c.textPrimary.copy(alpha = 0.42f), Offset(x, top / 2), Offset(x, floor), 1.dp.toPx())
            drawCircle(accent.copy(alpha = 0.28f), 7.dp.toPx(), at)
            drawCircle(if (dark) Color(0xFF080B12) else Color.White, 4.4.dp.toPx(), at)
            drawCircle(accent, 2.9.dp.toPx(), at)
        }
    }
    Row(Modifier.fillMaxWidth().padding(top = 6.dp).clearAndSetSemantics {}, Arrangement.SpaceBetween) {
        val tick = hiqeoText(11.0, FontWeight.Medium, height = 1.3, spacing = 0.1).tabular()
        listOf(0f, 1 / 3f, 2 / 3f).forEach { Text(if (it == 0f) "0" else formatDistanceValue(replay.distanceM(it)), style = tick, color = c.textSecondary) }
        Text("${formatDistanceValue(replay.distanceM(1f))} KM", style = tick.copy(fontWeight = FontWeight.Bold), color = c.textSecondary)
    }
}

@Composable
private fun SegmentPills(rows: List<SegmentDeltaRow>, state: ReplayState, accent: Color) {
    val c = LocalHiqeoColors.current
    val shape = RoundedCornerShape(10.dp)
    Row(Modifier.fillMaxWidth().padding(top = 12.dp).horizontalScroll(rememberScrollState()), Arrangement.spacedBy(8.dp)) {
        rows.forEachIndexed { i, row ->
            val selected = state.segment == i
            Row(
                Modifier
                    .clip(shape)
                    .background(if (selected) accent.copy(alpha = if (c.isDark) 0.14f else 0.10f) else c.surface.copy(alpha = if (c.isDark) 0.4f else 0.65f))
                    .border(if (selected) 1.4.dp else 0.9.dp, if (selected) accent else c.hairline, shape)
                    .selectable(selected, role = Role.Button) {
                        state.playing = false
                        state.progress = null
                        state.segment = if (selected) null else i
                    }
                    .heightIn(min = 48.dp)
                    .padding(horizontal = 12.dp),
                Arrangement.spacedBy(8.dp),
                Alignment.CenterVertically,
            ) {
                Text(row.label, style = hiqeoText(12.0, if (selected) FontWeight.ExtraBold else FontWeight.Bold), color = c.textPrimary, maxLines = 1)
                Text("${formatDecimal(row.latest.avgGradePercent)}%", style = hiqeoText(11.5, FontWeight.Bold).tabular(), color = if (selected) accent else c.textSecondary)
            }
        }
    }
}
