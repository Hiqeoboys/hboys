package id.nama.hiqeo.feature.map.ui

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.internetAvailability
import id.nama.hiqeo.core.network.isOnCellularOnly
import id.nama.hiqeo.core.plus.PlusRepository
import id.nama.hiqeo.data.AppPreferences
import id.nama.hiqeo.core.network.dto.TrailGuideDto
import id.nama.hiqeo.feature.map.data.MountainCatalogRepository
import id.nama.hiqeo.feature.map.domain.MapTrail
import id.nama.hiqeo.feature.map.domain.MountainDownloadStatus
import id.nama.hiqeo.feature.map.domain.MountainPack
import id.nama.hiqeo.feature.map.offline.OfflineDownloadState
import id.nama.hiqeo.feature.map.offline.OfflinePackRepository
import id.nama.hiqeo.feature.map.offline.OfflinePackRepository.Companion.downloadKeyFor
import id.nama.hiqeo.feature.map.offline.PlusOfflineMapGuard
import id.nama.hiqeo.feature.preparation.domain.CarrierLoad
import id.nama.hiqeo.feature.preparation.domain.HikingPace
import id.nama.hiqeo.feature.preparation.domain.HikingPlanEstimate
import id.nama.hiqeo.feature.preparation.domain.routeMetrics
import id.nama.hiqeo.feature.tracking.application.TrackingController
import id.nama.hiqeo.feature.trails.data.GpxRepository
import id.nama.hiqeo.feature.trails.domain.TrackRoute
import id.nama.hiqeo.feature.weather.data.RouteWeatherRepository
import id.nama.hiqeo.feature.weather.domain.RouteWeatherForecast
import java.io.IOException
import java.time.LocalDate
import javax.inject.Inject
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.transformLatest
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

data class MountainListUiState(
    val loading: Boolean = true,
    val packs: List<MountainPack> = emptyList(),
    val query: String = "",
    val province: String? = null,
    /** Kunci peta yang memegang slot offline gratis (K4); null berarti tidak ada gunung yang terkunci. */
    val slotHolder: String? = null,
    val online: Boolean = true,
    val refreshing: Boolean = false,
) {
    val provinces: List<String> get() = packs.provinces()
    val visible: List<MountainPack> get() = packs.matching(query, province)

    fun isLocked(pack: MountainPack): Boolean = slotHolder != null && slotHolder != pack.id && pack.pack.trails.none { it.id == slotHolder }
}

internal fun List<MountainPack>.provinces(): List<String> = map { it.province }.distinct().sorted()

/** Saringan tab Peta dan sheet "Pilih gunung & jalur": nama gunung, provinsi, atau nama jalur. */
internal fun List<MountainPack>.matching(query: String, province: String?): List<MountainPack> = filter { p ->
    (province == null || p.province == province) &&
        (query.isBlank() || (listOf(p.name, p.province) + p.pack.trails.map { it.name }).any { it.contains(query.trim(), ignoreCase = true) })
}

internal fun MountainPack.withOfflineStatus(downloaded: Set<String>, states: Map<String, OfflineDownloadState>): MountainPack {
    val keys = pack.trails.map { downloadKeyFor(id, it.id) } + id
    val status = when {
        keys.any { states[it] is OfflineDownloadState.Downloading } -> MountainDownloadStatus.Downloading
        keys.any { it in downloaded } -> MountainDownloadStatus.Downloaded
        keys.any { states[it] is OfflineDownloadState.Failed } -> MountainDownloadStatus.Failed
        else -> MountainDownloadStatus.NotDownloaded
    }
    val progress = keys.mapNotNull { (states[it] as? OfflineDownloadState.Downloading)?.fraction }.maxOrNull() ?: 0.0
    // Kunci gunung = unduhan lama yang memuat semua jalur sekaligus.
    val trails = if (id in downloaded) trailCount else pack.trails.count { downloadKeyFor(id, it.id) in downloaded }
    return copy(status = status, progress = progress, downloadedTrails = trails)
}

@HiltViewModel
class MountainListViewModel @Inject constructor(
    private val catalog: MountainCatalogRepository,
    private val offline: OfflinePackRepository,
    guard: PlusOfflineMapGuard,
    plus: PlusRepository,
    @ApplicationContext context: Context,
) : ViewModel() {
    private val packs = MutableStateFlow(catalog.loadedPacks)
    private val filter = MutableStateFlow("" to (null as String?))
    private val refreshing = MutableStateFlow(false)

    /** Paket gunung dengan status unduhan dan pemegang slot; dihitung ulang saat unduhan atau status Plus berubah. */
    private val offlinePacks = combine(packs, offline.downloaded, offline.states, plus.access.map { it.hasPlus }.distinctUntilChanged()) { all, done, states, _ ->
        all?.map { it.withOfflineStatus(done, states) } to guard.slotHolder(done)
    }

    val state: StateFlow<MountainListUiState> = combine(offlinePacks, filter, context.internetAvailability(), refreshing) { (all, slotHolder), (q, prov), online, refreshing ->
        MountainListUiState(all == null, all.orEmpty(), q, prov, slotHolder, online, refreshing)
    }.stateIn(
        viewModelScope,
        SharingStarted.WhileSubscribed(5_000),
        MountainListUiState(packs.value == null, packs.value.orEmpty().map { it.withOfflineStatus(offline.downloaded.value, offline.states.value) }),
    )

    init {
        viewModelScope.launch { reload() }
    }

    fun refresh() {
        viewModelScope.launch {
            refreshing.value = true
            reload()
            refreshing.value = false
        }
    }

    private suspend fun reload() {
        packs.value = catalog.packs()
        offline.refresh()
    }

    /** Isi kolom cari. Bukan dari [state]: nilainya terlambat satu putaran, dan huruf hilang saat mengetik cepat. */
    var query by mutableStateOf("")
        private set

    fun search(q: String) {
        query = q
        filter.update { q to it.second }
    }

    /** null = "Semua". */
    fun setProvince(p: String?) = filter.update { it.first to p }
}

data class TrailRow(
    val trail: MapTrail,
    val guide: TrailGuideDto?,
    /** Unduhan yang dibutuhkan jalur ini saja; setelah terunduh, ukuran sebenarnya di HP. Null = belum diketahui. */
    val sizeBytes: Long?,
    val downloaded: Boolean,
    val download: OfflineDownloadState?,
    /** Slot peta offline gratis dipakai peta lain (K4). */
    val locked: Boolean = false,
)

sealed interface WeatherGlance {
    data object Loading : WeatherGlance
    data object Unavailable : WeatherGlance
    data class Ready(val forecast: RouteWeatherForecast) : WeatherGlance
}

/** Ringkasan jalur terpilih di Detail Gunung. [route] null sampai GPX termuat; estimasi memakai angka katalog dulu. */
data class TrailInsight(
    val trailId: String,
    val route: TrackRoute? = null,
    val estimate: HikingPlanEstimate,
    val weather: WeatherGlance = WeatherGlance.Loading,
)

data class MountainDetailUiState(
    val pack: MountainPack? = null,
    val trails: List<TrailRow> = emptyList(),
    val mapConfigured: Boolean = false,
    val selected: TrailRow? = null,
    val insight: TrailInsight? = null,
    val signedIn: Boolean = false,
    val hasPlus: Boolean = false,
    val refreshing: Boolean = false,
)

private data class OfflineSnapshot(val sizes: Map<String, Long>, val states: Map<String, OfflineDownloadState>, val slotHolder: String?)

@OptIn(ExperimentalCoroutinesApi::class)
@HiltViewModel
class MountainDetailViewModel @Inject constructor(
    savedStateHandle: SavedStateHandle,
    private val catalog: MountainCatalogRepository,
    private val offline: OfflinePackRepository,
    private val preferences: AppPreferences,
    @param:ApplicationContext private val context: Context,
    private val guard: PlusOfflineMapGuard,
    private val tracking: TrackingController,
    private val gpx: GpxRepository,
    private val weather: RouteWeatherRepository,
    plus: PlusRepository,
    tokenStore: TokenStore,
) : ViewModel() {
    private val mountainId: String = checkNotNull(savedStateHandle["mountainId"])
    private val pack = MutableStateFlow(catalog.loadedPacks?.firstOrNull { it.id == mountainId })
    private val guides = MutableStateFlow<Map<String, TrailGuideDto>>(emptyMap())
    /** Byte per trailId dari Mapbox. Estimasi lokal tidak ditampilkan: hasilnya 9 MB untuk unduhan yang ternyata 110 MB. */
    private val estimates = MutableStateFlow<Map<String, Long>>(emptyMap())

    private val selectedTrailId = MutableStateFlow<String?>(null)
    private val refreshing = MutableStateFlow(false)
    /** Naik tiap tarik-segarkan; nilai > 0 melewati cache cuaca 3 jam. */
    private val reloads = MutableStateFlow(0)
    private val hasPlus = plus.access.map { it.hasPlus }.distinctUntilChanged()

    private val offlineSnapshot = combine(offline.sizes, offline.states, hasPlus) { sizes, states, _ -> OfflineSnapshot(sizes, states, guard.slotHolder(sizes.keys)) }

    private val rows = combine(pack, guides, estimates, offlineSnapshot, ::rowsFor)

    private fun rowsFor(p: MountainPack?, g: Map<String, TrailGuideDto>, est: Map<String, Long>, snapshot: OfflineSnapshot): List<TrailRow> = p?.pack?.trails.orEmpty().map { t ->
        val key = downloadKeyFor(mountainId, t.id)
        val stored = snapshot.sizes[key]
        TrailRow(
            t, g[t.id], stored ?: est[t.id], stored != null, snapshot.states[key],
            locked = snapshot.slotHolder != null && snapshot.slotHolder != key,
        )
    }

    private val insight: Flow<TrailInsight?> = combine(pack, selectedTrailId, reloads) { p, id, reload ->
        val trails = p?.pack?.trails.orEmpty()
        (trails.firstOrNull { it.id == id } ?: trails.firstOrNull())?.let { Triple(p, it, reload) }
    }.transformLatest { target ->
        val (p, trail, reload) = target ?: return@transformLatest emit(null)
        if (p == null) return@transformLatest
        val route = flow {
            emit(null)
            emit(loadRoute(trail.id))
        }
        val forecast = flow {
            emit(WeatherGlance.Loading)
            emit(
                try {
                    WeatherGlance.Ready(weather.load(p, trail, forceRefresh = reload > 0).forecast)
                } catch (_: ApiException) {
                    WeatherGlance.Unavailable
                },
            )
            refreshing.value = false
        }
        emitAll(combine(route, forecast) { r, w -> TrailInsight(trail.id, r, estimateFor(p, trail, r), w) })
    }

    private val account = combine(tokenStore.session, hasPlus) { session, plus -> (session?.user != null) to plus }

    val state: StateFlow<MountainDetailUiState> = combine(pack, rows, insight.onStart { emit(null) }, account, refreshing) { p, trails, insight, (signedIn, plus), refreshing ->
        MountainDetailUiState(
            pack = p,
            trails = trails,
            mapConfigured = offline.isConfigured,
            selected = trails.firstOrNull { it.trail.id == insight?.trailId } ?: trails.firstOrNull(),
            insight = insight,
            signedIn = signedIn,
            hasPlus = plus,
            refreshing = refreshing,
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), initialState())

    /** Katalog yang sudah di memori langsung tampil; status slot dan cuaca menyusul dari [state]. */
    private fun initialState(): MountainDetailUiState {
        val trails = rowsFor(pack.value, emptyMap(), emptyMap(), OfflineSnapshot(offline.sizes.value, offline.states.value, slotHolder = null))
        return MountainDetailUiState(pack.value, trails, offline.isConfigured, trails.firstOrNull())
    }

    fun selectTrail(trailId: String) {
        selectedTrailId.value = trailId
    }

    fun refresh() {
        refreshing.value = true
        reloads.update { it + 1 }
        viewModelScope.launch {
            offline.refresh()
            guides.value = catalog.guides()
        }
    }

    /** GPX dari cache lalu server; null bila keduanya gagal, sehingga layar memakai angka katalog. */
    private suspend fun loadRoute(trailId: String): TrackRoute? = gpx.loadCached(trailId) ?: try {
        gpx.load(trailId)
    } catch (_: IOException) {
        null
    } catch (_: IllegalArgumentException) {
        null
    }

    private fun estimateFor(pack: MountainPack, trail: MapTrail, route: TrackRoute?) =
        HikingPlanEstimate.calculate(pack.name, routeMetrics(pack, trail, route), LocalDate.now().atTime(6, 0), HikingPace.Normal, CarrierLoad.Sedang)

    init {
        viewModelScope.launch {
            val p = catalog.pack(mountainId) ?: return@launch
            pack.value = p
            offline.refresh()
            // Jalur di gunung yang sama berbagi paket ubin, jadi sisa unduhannya dihitung ulang setiap ada peta yang selesai atau dihapus.
            combine(offline.downloaded, reloads) { _, _ -> }.collectLatest {
                for (t in p.pack.trails) {
                    offline.downloadBytes(downloadKeyFor(mountainId, t.id), p, t.id, catalog.geometryFor(p, t.id))?.let { bytes -> estimates.update { it + (t.id to bytes) } }
                }
            }
        }
        viewModelScope.launch { guides.value = catalog.guides() }
    }

    /** trailId yang menunggu konfirmasi unduh lewat data seluler (setelan "Unduh hanya lewat Wi-Fi"). */
    val mobileDataPrompt = MutableStateFlow<String?>(null)

    /** Dua ketukan cepat pada jalur berbeda diperiksa bergantian, supaya keduanya tidak sama-sama lolos slot gratis. */
    private val downloadLock = Mutex()

    /** Mengunduh jalur [trailId] saja, dan menjadikannya jalur yang tampil di layar. */
    fun download(trailId: String, allowMobileData: Boolean = false) {
        mobileDataPrompt.value = null
        selectTrail(trailId)
        viewModelScope.launch {
            val wifiOnly = !allowMobileData && preferences.isWifiOnlyDownload()
            downloadLock.withLock {
                val gate = guard.evaluateDownload(downloadKeyFor(mountainId, trailId), offline.downloaded.value + offline.activeKeys())
                when {
                    !gate.allowed -> gatePrompt.value = gatePromptFor(gate.blockerKey, download = true)
                    wifiOnly && context.isOnCellularOnly() -> mobileDataPrompt.value = trailId
                    else -> offline.download(mountainId, trailId, wifiOnly)
                }
            }
        }
    }

    /** Gerbang Plus (K4) aktif: peta lain memegang slot gratis. */
    val gatePrompt = MutableStateFlow<OfflineGatePrompt?>(null)

    /** Buka peta 2D/3D lewat gerbang. Sesi tracking yang sedang berjalan tidak pernah diblokir. */
    fun open(trailId: String, navigate: () -> Unit) {
        viewModelScope.launch {
            if (tracking.state.value.isActive) return@launch navigate()
            val gate = guard.evaluateOpen(downloadKeyFor(mountainId, trailId), offline.downloaded.value)
            if (gate.allowed) navigate() else gatePrompt.value = gatePromptFor(gate.blockerKey, download = false)
        }
    }

    /** Hapus peta pemegang slot supaya gunung lain bisa dipakai; slot lepas sendiri karena petanya tidak terunduh lagi. */
    fun deleteBlocker() {
        val prompt = gatePrompt.value ?: return
        gatePrompt.value = null
        viewModelScope.launch {
            offline.delete(prompt.blockerKey)
        }
    }

    private fun gatePromptFor(blockerKey: String?, download: Boolean): OfflineGatePrompt? {
        blockerKey ?: return null
        val name = catalog.mountainDisplayName(blockerKey, blockerKey) ?: blockerKey
        return OfflineGatePrompt(blockerKey, name, removable = blockerKey in offline.downloaded.value || offline.states.value.containsKey(blockerKey), download = download)
    }

    fun cancel(trailId: String) = offline.cancel(downloadKeyFor(mountainId, trailId))

    fun delete(trailId: String) {
        viewModelScope.launch { offline.delete(downloadKeyFor(mountainId, trailId)) }
    }
}

/** [removable]: peta pemegang slot masih ada di HP (atau sedang diunduh), jadi bisa dihapus dari dialog. */
data class OfflineGatePrompt(val blockerKey: String, val blockerName: String, val removable: Boolean, val download: Boolean)

sealed interface TrailLoadState {
    data object Loading : TrailLoadState
    data class Loaded(val route: TrackRoute) : TrailLoadState
    data class Failed(val message: String) : TrailLoadState
}

/** Dipakai layar 3D WebView: argumen rute `trailId`. */
@HiltViewModel
class TrailViewModel @Inject constructor(
    savedStateHandle: SavedStateHandle,
    private val gpx: GpxRepository,
) : ViewModel() {
    val trailId: String = checkNotNull(savedStateHandle["trailId"])
    private val _state = MutableStateFlow<TrailLoadState>(TrailLoadState.Loading)
    val state: StateFlow<TrailLoadState> = _state.asStateFlow()

    init {
        load()
    }

    fun load() {
        _state.value = TrailLoadState.Loading
        viewModelScope.launch { _state.value = gpx.loadState(trailId) }
    }
}

internal suspend fun GpxRepository.loadState(trailId: String): TrailLoadState = try {
    TrailLoadState.Loaded(load(trailId))
} catch (e: IOException) {
    TrailLoadState.Failed(e.message ?: "GPX tidak tersedia")
} catch (e: IllegalArgumentException) {
    TrailLoadState.Failed(e.message ?: "GPX tidak valid")
}
