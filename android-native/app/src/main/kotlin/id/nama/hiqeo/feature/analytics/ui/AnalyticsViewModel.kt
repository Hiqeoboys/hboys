package id.nama.hiqeo.feature.analytics.ui

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.core.plus.PlusRepository
import id.nama.hiqeo.feature.analytics.domain.AnalyticsActivity
import id.nama.hiqeo.feature.analytics.domain.AnalyticsRange
import id.nama.hiqeo.feature.analytics.domain.HikeAnalytics
import id.nama.hiqeo.feature.analytics.domain.SportScienceReport
import id.nama.hiqeo.feature.analytics.domain.rangeSamples
import id.nama.hiqeo.feature.analytics.domain.scopeSamples
import id.nama.hiqeo.feature.history.domain.HikeSample
import id.nama.hiqeo.feature.history.domain.SegmentPairComparison
import id.nama.hiqeo.feature.history.domain.TrailComparisonGroup
import id.nama.hiqeo.feature.history.domain.TrailSegmentComparisonBuilder
import id.nama.hiqeo.feature.profile.domain.isMeaningfulCompletedSession
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.trails.data.GpxRepository
import java.time.Instant
import java.time.ZoneId
import javax.inject.Inject
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.mapLatest
import kotlinx.coroutines.flow.stateIn

data class AnalyticsFilter(val range: AnalyticsRange = AnalyticsRange.Recent, val activity: AnalyticsActivity = AnalyticsActivity.All)

sealed interface AnalyticsUi {
    data object Loading : AnalyticsUi

    data object Locked : AnalyticsUi

    data object Failed : AnalyticsUi

    /** [filter] milik angka ini, jadi label tidak mendahului data saat filter baru sedang dihitung. */
    data class Ready(val filter: AnalyticsFilter, val analytics: HikeAnalytics, val science: SportScienceReport, val canCompare: Boolean) : AnalyticsUi
}

/** Pilihan di lembar "Bandingkan segmen jalur"; [baseline] null = belum ada sesi kedua di jalur ini. */
data class CompareUi(
    val routes: List<TrailComparisonGroup>,
    val route: TrailComparisonGroup,
    val primary: TrackingSession,
    val baseline: TrackingSession?,
    val result: SegmentPairComparison,
)

private data class CompareChoice(val routeKey: String? = null, val primaryId: String? = null, val baselineId: String? = null)

@OptIn(ExperimentalCoroutinesApi::class)
@HiltViewModel
class AnalyticsViewModel @Inject constructor(
    private val tracking: TrackingRepository,
    private val gpx: GpxRepository,
    plus: PlusRepository,
) : ViewModel() {
    private val retry = MutableStateFlow(0)
    private val mutableFilter = MutableStateFlow(AnalyticsFilter())
    val filter: StateFlow<AnalyticsFilter> = mutableFilter
    private val compareChoice = MutableStateFlow<CompareChoice?>(null)

    /** Sesi selesai, terbaru dulu. Perubahan pada sesi yang sedang direkam tidak memicu hitung ulang. */
    private val sessions: Flow<List<TrackingSession>> =
        tracking.watchSessions().map { list -> list.filter(::isMeaningfulCompletedSession).sortedByDescending { it.startedAtUtc } }.distinctUntilChanged()

    val ui: StateFlow<AnalyticsUi> = combine(plus.access.map { it.hasFullPlanIncludingGrace }.distinctUntilChanged(), retry) { open, _ -> open }
        .flatMapLatest { open -> if (open) report() else flowOf(AnalyticsUi.Locked) }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), AnalyticsUi.Loading)

    val compare: StateFlow<CompareUi?> = combine(sessions, compareChoice) { list, choice -> choice?.let { list to it } }
        .mapLatest { it?.let { (list, choice) -> buildCompare(list, choice) } }
        .catch { emit(null) }
        .flowOn(Dispatchers.Default)
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), null)

    fun setRange(range: AnalyticsRange) { mutableFilter.value = mutableFilter.value.copy(range = range) }
    fun setActivity(activity: AnalyticsActivity) { mutableFilter.value = mutableFilter.value.copy(activity = activity) }
    fun retry() { retry.value++ }

    fun openCompare() { compareChoice.value = CompareChoice() }
    fun closeCompare() { compareChoice.value = null }
    fun chooseRoute(key: String) { compareChoice.value = CompareChoice(key) }

    fun chooseSessions(primaryId: String, baselineId: String?) { compareChoice.value = compareChoice.value?.copy(primaryId = primaryId, baselineId = baselineId) }

    private fun report(): Flow<AnalyticsUi> = flow<AnalyticsUi> {
        emit(AnalyticsUi.Loading)
        emitAll(
            combine(sessions, mutableFilter, ::Pair).mapLatest { (list, filter) ->
                val now = Instant.now()
                val zone = ZoneId.systemDefault()
                // ACWR hanya butuh ringkasan sesi. shortcut: titik GPS semua sesi dalam rentang dimuat sekaligus; hitung per sesi bila riwayat ratusan pendakian terasa berat.
                val scoped = scopeSamples(list.map { HikeSample(it, emptyList()) }, filter.activity)
                val inRange = rangeSamples(scoped, filter.range, now, zone).map { it.copy(points = tracking.points(it.session.id)) }
                AnalyticsUi.Ready(filter, HikeAnalytics.build(inRange), SportScienceReport.build(scoped, inRange, now, zone), canCompare = list.any { !it.isJogging })
            },
        )
    }.catch { emit(AnalyticsUi.Failed) }.flowOn(Dispatchers.Default)

    private suspend fun buildCompare(list: List<TrackingSession>, choice: CompareChoice): CompareUi? {
        val routes = TrailSegmentComparisonBuilder.buildGroups(list.filter { !it.isJogging }.map { HikeSample(it, emptyList()) })
        val route = routes.firstOrNull { it.routeKey == choice.routeKey } ?: routes.firstOrNull() ?: return null
        val primary = route.sessions.firstOrNull { it.id == choice.primaryId } ?: route.latestSession
        val baseline = route.sessions.firstOrNull { it.id == choice.baselineId && it.id != primary.id } ?: route.sessions.firstOrNull { it.id != primary.id }
        val waypoints = primary.trailId?.trim()?.takeIf { it.isNotEmpty() }?.let { gpx.loadCached(it)?.waypoints }.orEmpty()
        val result = TrailSegmentComparisonBuilder.comparePair(
            HikeSample(primary, tracking.points(primary.id)),
            baseline?.let { HikeSample(it, tracking.points(it.id)) },
            waypoints,
        )
        return CompareUi(routes, route, primary, baseline, result)
    }
}
