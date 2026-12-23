package id.nama.hiqeo.feature.preparation.ui

import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.format.formatDecimal
import id.nama.hiqeo.core.format.formatDurationShort
import id.nama.hiqeo.core.format.formatTemperature
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.plus.PlusRepository
import id.nama.hiqeo.feature.map.data.MountainCatalogRepository
import id.nama.hiqeo.feature.map.domain.MapTrail
import id.nama.hiqeo.feature.map.domain.MountainPack
import id.nama.hiqeo.feature.map.offline.OfflinePackRepository
import id.nama.hiqeo.feature.map.offline.OfflinePackRepository.Companion.downloadKeyFor
import id.nama.hiqeo.feature.map.offline.PlusOfflineMapGuard
import id.nama.hiqeo.feature.preparation.data.PreparationStore
import id.nama.hiqeo.feature.preparation.domain.CarrierLoad
import id.nama.hiqeo.feature.preparation.domain.HikingPace
import id.nama.hiqeo.feature.preparation.domain.HikingPlanEstimate
import id.nama.hiqeo.feature.preparation.domain.PackingList
import id.nama.hiqeo.feature.preparation.domain.RouteMetrics
import id.nama.hiqeo.feature.preparation.domain.SoloHikePlan
import id.nama.hiqeo.feature.preparation.domain.routeMetrics
import id.nama.hiqeo.feature.tracking.application.HikeSelection
import id.nama.hiqeo.feature.tracking.application.TrackingController
import id.nama.hiqeo.feature.tracking.application.TrackingPhase
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.trails.data.GpxRepository
import id.nama.hiqeo.feature.weather.data.RouteWeatherRepository
import java.io.IOException
import java.time.LocalDate
import java.time.LocalDateTime
import java.util.UUID
import javax.inject.Inject
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.transformLatest
import kotlinx.coroutines.launch

data class PreparationState(
    val packs: List<MountainPack> = emptyList(),
    val pack: MountainPack? = null,
    val trail: MapTrail? = null,
    val downloaded: Set<String> = emptySet(),
    /** Kunci peta yang memegang slot offline gratis. */
    val slotHolder: String? = null,
    val packing: PackingList = PackingList(),
    val signedIn: Boolean = false,
    val hasPlus: Boolean = false,
    /** Ringkasan Plus di pintasan "Cuaca rute"; null untuk paket gratis. */
    val weatherGlance: String? = null,
    val estimateGlance: String? = null,
) {
    fun isDownloaded(pack: MountainPack, trail: MapTrail): Boolean = pack.id in downloaded || trail.id in downloaded

    fun isDownloaded(pack: MountainPack): Boolean = pack.id in downloaded || pack.pack.trails.any { it.id in downloaded }

    fun isLocked(pack: MountainPack): Boolean = slotHolder != null && slotHolder != pack.id && pack.pack.trails.none { it.id == slotHolder }
}

/** Slot peta offline gratis sedang dipakai gunung lain; [activeName] null bila namanya tidak dikenal. */
data class OfflineGate(val activeName: String?, val targetName: String)

private data class Selection(val packs: List<MountainPack>, val pack: MountainPack?, val trail: MapTrail?)

/** Port `SiapNaikPage`: pilihan gunung tersimpan sebagai [SoloHikePlan], jadi kartu "BERIKUTNYA" Beranda ikut berubah. */
@OptIn(ExperimentalCoroutinesApi::class)
@HiltViewModel
class PreparationViewModel @Inject constructor(
    private val store: PreparationStore,
    private val catalog: MountainCatalogRepository,
    private val offline: OfflinePackRepository,
    private val guard: PlusOfflineMapGuard,
    private val controller: TrackingController,
    private val gpx: GpxRepository,
    private val weather: RouteWeatherRepository,
    private val plus: PlusRepository,
    tokenStore: TokenStore,
) : ViewModel() {
    private val selection: Flow<Selection> = combine(flow { emit(catalog.packs()) }, store.plan) { packs, plan ->
        val pack = packs.firstOrNull { it.id == plan?.mountainId }
        Selection(packs, pack, pack?.pack?.trails?.let { trails -> trails.firstOrNull { it.id == plan?.trailId } ?: trails.firstOrNull() })
    }

    private val hasPlus = plus.access.map { it.hasPlus }.distinctUntilChanged()

    private val glances: Flow<Pair<String?, String?>> = combine(selection, hasPlus) { s, plus -> s.takeIf { plus } }
        .distinctUntilChanged()
        .transformLatest { s ->
            val pack = s?.pack
            val trail = s?.trail
            if (pack == null || trail == null) return@transformLatest emit(null to null)
            val plan = HikingPlanEstimate.calculate(pack.name, routeMetrics(pack, trail), LocalDate.now().atTime(6, 0), HikingPace.Normal, CarrierLoad.Sedang)
            val estimate = "${formatDurationShort(plan.totalRoundTrip.seconds)} · ${formatDecimal(plan.waterLiters)} L"
            emit("Memuat cuaca..." to estimate)
            val glance = try {
                val now = weather.load(pack, trail).forecast.currentSummaryAt(LocalDateTime.now())
                "${formatTemperature(now.summitTemperatureC)} · ${now.rainPercent}% hujan"
            } catch (_: ApiException) {
                "Buka prakiraan"
            }
            emit(glance to estimate)
        }

    private val maps: Flow<Pair<Set<String>, String?>> = combine(offline.downloaded, hasPlus) { downloaded, _ -> downloaded to guard.slotHolder(downloaded) }

    val state: StateFlow<PreparationState> = combine(
        selection, maps, store.packing, combine(tokenStore.session, hasPlus) { session, plus -> (session?.user != null) to plus }, glances,
    ) { s, (downloaded, slotHolder), packing, (signedIn, plus), (weatherGlance, estimateGlance) ->
        PreparationState(s.packs, s.pack, s.trail, downloaded, slotHolder, packing, signedIn, plus, weatherGlance, estimateGlance)
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), PreparationState())

    /** Sesi rekaman sudah berjalan atau disiapkan: layar pindah ke Lacak Live. */
    val recording: StateFlow<Boolean> = controller.state
        .map { it.phase == TrackingPhase.Preparing || it.phase == TrackingPhase.Recording }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), false)

    private val mutableStarting = MutableStateFlow(false)
    val starting: StateFlow<Boolean> = mutableStarting.asStateFlow()

    val gate = MutableStateFlow<OfflineGate?>(null)

    init {
        viewModelScope.launch {
            offline.refresh()
            plus.refresh()
        }
    }

    fun select(pack: MountainPack, trail: MapTrail?) = setPlan(SoloHikePlan(pack.id, pack.name, trail?.id, trail?.name))

    fun clearSelection() = setPlan(null)

    private fun setPlan(plan: SoloHikePlan?) {
        viewModelScope.launch { store.setPlan(plan) }
    }

    fun updatePacking(change: (PackingList) -> PackingList) {
        viewModelScope.launch { store.updatePacking(change) }
    }

    fun addCustomItem(name: String) = updatePacking { it.addCustom("custom_${UUID.randomUUID()}", name) }

    /** Gerbang satu peta offline gratis; [onAllowed] hanya jalan bila peta gunung ini boleh dibuka. */
    fun checkOfflineAccess(onAllowed: () -> Unit) {
        val pack = state.value.pack ?: return
        val trail = state.value.trail ?: return
        viewModelScope.launch {
            val key = downloadKeyFor(pack.id, trail.id)
            val result = guard.evaluateOpen(key, offline.downloaded.value + key)
            if (result.allowed) onAllowed() else gate.value = OfflineGate(result.blockerKey?.let { catalog.mountainDisplayName(it, it) }, pack.name)
        }
    }

    /** Rute GPX dimuat dulu (cache/server) untuk progres pos dan deteksi puncak; gagal muat tetap boleh merekam. */
    fun startHiking() {
        val pack = state.value.pack ?: return
        val trail = state.value.trail ?: return
        if (mutableStarting.value) return
        mutableStarting.value = true
        viewModelScope.launch {
            val route = runCatching { gpx.load(trail.id) }.getOrNull()
            controller.start(
                TrackingSession.ACTIVITY_HIKING,
                HikeSelection(pack.id, pack.name, trail.id, trail.name),
                route,
                offlineMapDownloaded = state.value.isDownloaded(pack, trail),
            )
            mutableStarting.value = false
        }
    }
}

data class EstimateRoute(val mountainName: String, val trailName: String, val metrics: RouteMetrics) {
    val name: String get() = "$mountainName · $trailName"
}

sealed interface EstimateState {
    data object Loading : EstimateState

    /** Gunung atau jalur tidak ada di katalog aplikasi, misalnya tautan lama. */
    data object NotFound : EstimateState

    data class Loaded(val route: EstimateRoute) : EstimateState
}

/** Argumen rute `mountainId` dan `trailId`. Angka katalog tampil dulu, lalu diganti angka GPX bila tersedia. */
@HiltViewModel
class EstimateViewModel @Inject constructor(savedStateHandle: SavedStateHandle, catalog: MountainCatalogRepository, gpx: GpxRepository) : ViewModel() {
    private val mutableState = MutableStateFlow<EstimateState>(EstimateState.Loading)
    val state: StateFlow<EstimateState> = mutableState.asStateFlow()

    init {
        viewModelScope.launch {
            val pack = catalog.pack(savedStateHandle.get<String>("mountainId").orEmpty())
            val trail = pack?.pack?.trailById(savedStateHandle.get<String>("trailId").orEmpty())
            if (pack == null || trail == null) {
                mutableState.value = EstimateState.NotFound
                return@launch
            }
            mutableState.value = EstimateState.Loaded(EstimateRoute(pack.name, trail.name, routeMetrics(pack, trail)))
            val track = gpx.loadCached(trail.id) ?: try {
                gpx.load(trail.id)
            } catch (_: IOException) {
                null
            } catch (_: IllegalArgumentException) {
                null // GPX rusak: angka katalog tetap dipakai
            }
            if (track != null) mutableState.value = EstimateState.Loaded(EstimateRoute(pack.name, trail.name, routeMetrics(pack, trail, track)))
        }
    }
}
