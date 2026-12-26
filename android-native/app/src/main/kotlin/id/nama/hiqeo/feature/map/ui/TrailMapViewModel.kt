package id.nama.hiqeo.feature.map.ui

import android.content.Context
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.BuildConfig
import id.nama.hiqeo.feature.map.data.MountainCatalogRepository
import id.nama.hiqeo.feature.map.domain.MapTrail
import id.nama.hiqeo.feature.map.domain.MountainPack
import id.nama.hiqeo.feature.map.offline.OfflinePackRepository
import id.nama.hiqeo.feature.map.offline.OfflinePackRepository.Companion.downloadKeyFor
import id.nama.hiqeo.feature.map.offline.PlusOfflineMapGuard
import id.nama.hiqeo.feature.preparation.data.PreparationStore
import id.nama.hiqeo.feature.preparation.domain.SoloHikePlan
import id.nama.hiqeo.feature.tracking.application.TrackingController
import id.nama.hiqeo.feature.tracking.application.TrackingUiState
import id.nama.hiqeo.feature.tracking.domain.FinishArrivalGuard
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import id.nama.hiqeo.feature.tracking.domain.computeNextPostProgress
import id.nama.hiqeo.feature.tracking.service.AndroidLocationSource
import id.nama.hiqeo.feature.tracking.service.hasFineLocation
import id.nama.hiqeo.feature.tracking.service.isLocationEnabled
import id.nama.hiqeo.feature.tracking.ui.DescentState
import id.nama.hiqeo.feature.trails.data.GpxRepository
import id.nama.hiqeo.feature.trails.domain.GuidanceState
import id.nama.hiqeo.feature.trails.domain.GuidanceUnavailableReason
import id.nama.hiqeo.feature.trails.domain.RecoveryGuidanceEngine
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import id.nama.hiqeo.feature.trails.domain.TrackRoute
import java.time.Instant
import javax.inject.Inject
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.transformLatest
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class TrailMapInfo(val pack: MountainPack, val trail: MapTrail)

/**
 * Peta Jalur 2D/3D (argumen rute `mountainId` dan `trailId`). Data dibaca saja dari katalog, GPX, dan [TrackingController];
 * mode turun dan pemandu jalur hanya hidup selama layar ini ada dan tidak direkam ke Riwayat.
 */
@OptIn(ExperimentalCoroutinesApi::class)
@HiltViewModel
class TrailMapViewModel @Inject constructor(
    savedStateHandle: SavedStateHandle,
    @param:ApplicationContext private val context: Context,
    private val gpx: GpxRepository,
    private val catalog: MountainCatalogRepository,
    private val offline: OfflinePackRepository,
    private val guard: PlusOfflineMapGuard,
    private val preparation: PreparationStore,
    private val controller: TrackingController,
    private val repository: TrackingRepository,
) : ViewModel() {
    private val mountainId: String = checkNotNull(savedStateHandle["mountainId"])
    private val trailId = MutableStateFlow<String>(checkNotNull(savedStateHandle["trailId"]))

    val info: StateFlow<TrailMapInfo?> = trailId.map { id ->
        val pack = catalog.pack(mountainId)
        pack?.pack?.trailById(id)?.let { TrailMapInfo(pack, it) }
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), null)

    /** Peta offline jalur ini (atau seluruh gunungnya) sudah tersimpan. */
    val saved: StateFlow<Boolean> = combine(trailId, offline.downloaded) { id, done -> downloadKeyFor(mountainId, id) in done || mountainId in done }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), false)

    private val attempts = MutableStateFlow(0)

    val route: StateFlow<TrailLoadState> = combine(trailId, attempts) { id, _ -> id }.transformLatest { id ->
        // Rute tersimpan tampil dulu; versi server menggantikannya bila berbeda.
        emit(gpx.loadCached(id)?.let(TrailLoadState::Loaded) ?: TrailLoadState.Loading)
        emit(gpx.loadState(id))
    }.stateIn(viewModelScope, SharingStarted.Eagerly, TrailLoadState.Loading)

    /** Sesi rekaman untuk jalur ini; null bila tidak merekam atau merekam jalur lain. */
    val hike: StateFlow<TrackingUiState?> = combine(controller.state, trailId) { tracking, id ->
        tracking.takeIf { it.isActive && !it.isJogging && it.selection?.trailId == id }
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), null)

    /** Rekaman apa pun sedang berjalan, termasuk jalur lain. */
    val isRecording: Boolean get() = controller.state.value.isActive

    private val locationReason = MutableStateFlow(readLocationReason())

    /** Alasan posisi tidak terbaca; null bila izin dan layanan lokasi siap. */
    val locationBlock: StateFlow<GuidanceUnavailableReason?> = locationReason.asStateFlow()

    /** Fix GPS selama layar terlihat (atau selama mode turun). */
    val fix: StateFlow<TrackPoint?> = locationReason.flatMapLatest { blocked ->
        if (blocked != null) flowOf(null) else AndroidLocationSource(context).positions(1.seconds).map<TrackPoint, TrackPoint?> { it }.catch { emit(null) }
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(2_000), null)

    private val descending = MutableStateFlow<TrackRoute?>(null)

    /** Progres mode turun; sama dengan `TrackingViewModel.startDescent`, tetapi tanpa sesi rekaman. */
    val descent: StateFlow<DescentState?> = descending.flatMapLatest { route ->
        val target = route?.startPoint?.position ?: return@flatMapLatest flowOf(null)
        val reversed = route.reversed()
        val arrival = FinishArrivalGuard()
        flow<DescentState?> {
            var arrived = false
            emit(DescentState(computeNextPostProgress(reversed, null, isDescentMode = true)))
            fix.filterNotNull().collect { point ->
                arrived = arrived || arrival.evaluate(point, target, Instant.now(), allowMocked = BuildConfig.DEBUG).shouldComplete
                emit(DescentState(computeNextPostProgress(reversed, point.position, isDescentMode = true), arrived))
            }
        }.flowOn(Dispatchers.Default)
    }.stateIn(viewModelScope, SharingStarted.Eagerly, null)

    private val guiding = MutableStateFlow(false)

    /** Petunjuk kembali ke jalur; null saat panel tertutup. */
    val guidance: StateFlow<GuidanceState?> = combine(guiding, route, descending) { on, loaded, down ->
        if (on) down?.reversed() ?: (loaded as? TrailLoadState.Loaded)?.route else null
    }.flatMapLatest { route -> if (route == null) flowOf(null) else guidanceFor(route).flowOn(Dispatchers.Default) }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(2_000), null)

    private fun guidanceFor(route: TrackRoute): Flow<GuidanceState?> = flow {
        emit(GuidanceState.CheckingPosition)
        val engine = RecoveryGuidanceEngine().apply { setRoute(route) }
        val recorded = hike.value?.status?.sessionId?.let { repository.points(it) }.orEmpty().toMutableList()
        var explicit = true
        // Pemeriksaan pertama menunggu fix maksimal 3 detik seperti Flutter; sesudahnya fix basi (> 10 detik) kembali ke "mencari GPS".
        val ticks = flow {
            delay(CHECKING_TIMEOUT)
            while (true) {
                emit(Unit)
                delay(2.seconds)
            }
        }
        val fixes = fix.map { it to true }
        var last: TrackPoint? = null
        merge(fixes, ticks.map { null to false }).collect { (point, isFix) ->
            if (isFix) {
                last = point ?: return@collect
                if (hike.value != null && recorded.lastOrNull()?.timestampUtc?.isBefore(point.timestampUtc) != false) recorded += point
            }
            val blocked = locationReason.value
            emit(if (blocked != null) GuidanceState.Unavailable(blocked) else engine.update(last, recorded, Instant.now(), isExplicitRequest = explicit))
            if (last != null) explicit = false
        }
    }

    /** Dipanggil saat layar kembali terlihat dan setelah dialog izin. */
    fun refreshLocationAccess() {
        locationReason.value = readLocationReason()
    }

    private fun readLocationReason(): GuidanceUnavailableReason? = when {
        !hasFineLocation(context) -> GuidanceUnavailableReason.NeedsPermission
        !isLocationEnabled(context) -> GuidanceUnavailableReason.NeedsLocation
        else -> null
    }

    fun retry() = attempts.update { it + 1 }

    fun setGuiding(on: Boolean) {
        guiding.value = on
    }

    /** Pindah jalur di gunung yang sama lewat gerbang satu peta gratis (K4). [onBlocked] bila jalur tujuan terkunci. */
    fun selectTrail(id: String, onBlocked: () -> Unit) {
        viewModelScope.launch {
            if (guard.evaluateOpen(downloadKeyFor(mountainId, id), offline.downloaded.value).allowed) trailId.value = id else onBlocked()
        }
    }

    /** `_startAscent` Flutter: rencana disimpan dulu, lalu persiapan dan rekaman dimulai dari Siap Naik. */
    fun planAscent(onSaved: () -> Unit) {
        viewModelScope.launch {
            val current = info.filterNotNull().first()
            preparation.setPlan(SoloHikePlan(current.pack.id, current.pack.name, current.trail.id, current.trail.name))
            onSaved()
        }
    }

    fun startDescent() {
        descending.value = (route.value as? TrailLoadState.Loaded)?.route ?: return
        controller.setDescentActive(true)
    }

    fun stopDescent() {
        if (descending.value == null) return
        descending.value = null
        controller.setDescentActive(false)
    }

    override fun onCleared() = stopDescent()

    private companion object {
        val CHECKING_TIMEOUT = 3.seconds
    }
}
