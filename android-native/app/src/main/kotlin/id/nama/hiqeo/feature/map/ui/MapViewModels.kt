package id.nama.hiqeo.feature.map.ui

import android.content.Context
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.core.network.isOnCellularOnly
import id.nama.hiqeo.data.AppPreferences
import id.nama.hiqeo.core.network.dto.TrailGuideDto
import id.nama.hiqeo.feature.map.data.MountainCatalogRepository
import id.nama.hiqeo.feature.map.domain.MapTrail
import id.nama.hiqeo.feature.map.domain.MountainDownloadStatus
import id.nama.hiqeo.feature.map.domain.MountainPack
import id.nama.hiqeo.feature.map.domain.OfflineMapSizeEstimator
import id.nama.hiqeo.feature.map.offline.OfflineDownloadState
import id.nama.hiqeo.feature.map.offline.OfflinePackRepository
import id.nama.hiqeo.feature.map.offline.OfflinePackRepository.Companion.downloadKeyFor
import id.nama.hiqeo.feature.map.offline.PlusOfflineMapGuard
import id.nama.hiqeo.feature.tracking.application.TrackingController
import id.nama.hiqeo.feature.trails.data.GpxRepository
import id.nama.hiqeo.feature.trails.domain.TrackRoute
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class MountainListUiState(
    val loading: Boolean = true,
    val packs: List<MountainPack> = emptyList(),
    val query: String = "",
    val province: String? = null,
) {
    val provinces: List<String> get() = packs.map { it.province }.distinct().sorted()
    val visible: List<MountainPack>
        get() = packs.filter { p ->
            (province == null || p.province == province) &&
                (query.isBlank() || p.name.contains(query.trim(), ignoreCase = true) || p.province.contains(query.trim(), ignoreCase = true))
        }
}

private fun MountainPack.withOfflineStatus(downloaded: Set<String>, states: Map<String, OfflineDownloadState>): MountainPack {
    val keys = pack.trails.map { downloadKeyFor(id, it.id) } + id
    val status = when {
        keys.any { states[it] is OfflineDownloadState.Downloading } -> MountainDownloadStatus.Downloading
        keys.any { it in downloaded } -> MountainDownloadStatus.Downloaded
        keys.any { states[it] is OfflineDownloadState.Failed } -> MountainDownloadStatus.Failed
        else -> MountainDownloadStatus.NotDownloaded
    }
    val progress = keys.mapNotNull { (states[it] as? OfflineDownloadState.Downloading)?.fraction }.maxOrNull() ?: 0.0
    return copy(status = status, progress = progress)
}

@HiltViewModel
class MountainListViewModel @Inject constructor(
    catalog: MountainCatalogRepository,
    offline: OfflinePackRepository,
) : ViewModel() {
    private val packs = MutableStateFlow<List<MountainPack>?>(null)
    private val filter = MutableStateFlow("" to (null as String?))

    val state: StateFlow<MountainListUiState> = combine(packs, filter, offline.downloaded, offline.states) { all, (q, prov), done, states ->
        MountainListUiState(all == null, all.orEmpty().map { it.withOfflineStatus(done, states) }, q, prov)
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), MountainListUiState())

    init {
        viewModelScope.launch {
            packs.value = catalog.packs()
            offline.refresh()
        }
    }

    fun setQuery(q: String) = filter.update { q to it.second }

    /** null = "Semua". */
    fun setProvince(p: String?) = filter.update { it.first to p }
}

data class TrailRow(
    val trail: MapTrail,
    val guide: TrailGuideDto?,
    val estimateMb: Int,
    val downloaded: Boolean,
    val download: OfflineDownloadState?,
)

data class MountainDetailUiState(
    val pack: MountainPack? = null,
    val trails: List<TrailRow> = emptyList(),
    val mapConfigured: Boolean = false,
)

@HiltViewModel
class MountainDetailViewModel @Inject constructor(
    savedStateHandle: SavedStateHandle,
    private val catalog: MountainCatalogRepository,
    private val offline: OfflinePackRepository,
    private val preferences: AppPreferences,
    @param:ApplicationContext private val context: Context,
    private val guard: PlusOfflineMapGuard,
    private val tracking: TrackingController,
) : ViewModel() {
    private val mountainId: String = checkNotNull(savedStateHandle["mountainId"])
    private val pack = MutableStateFlow<MountainPack?>(null)
    private val guides = MutableStateFlow<Map<String, TrailGuideDto>>(emptyMap())
    /** Byte per trailId: estimasi lokal, diganti estimasi TileStore bila tersedia. */
    private val estimates = MutableStateFlow<Map<String, Long>>(emptyMap())

    val state: StateFlow<MountainDetailUiState> = combine(pack, guides, estimates, offline.downloaded, offline.states) { p, g, est, done, states ->
        MountainDetailUiState(
            pack = p,
            trails = p?.pack?.trails.orEmpty().map { t ->
                val key = downloadKeyFor(mountainId, t.id)
                TrailRow(t, g[t.id], ((est[t.id] ?: 0L) / (1024 * 1024)).toInt(), key in done, states[key])
            },
            mapConfigured = offline.isConfigured,
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), MountainDetailUiState())

    init {
        viewModelScope.launch {
            val p = catalog.pack(mountainId) ?: return@launch
            pack.value = p
            offline.refresh()
            for (t in p.pack.trails) {
                val geometry = catalog.geometryFor(p, t.id)
                val local = OfflineMapSizeEstimator.estimateForGeometry(geometry, p.pack.offline.minZoom, p.pack.offline.maxZoom).totalBytes
                estimates.update { it + (t.id to local) }
                offline.estimateBytes(downloadKeyFor(mountainId, t.id), p, geometry)?.let { real -> estimates.update { it + (t.id to real) } }
            }
        }
        viewModelScope.launch { guides.value = catalog.guides() }
    }

    /** trailId yang menunggu konfirmasi unduh lewat data seluler (setelan "Unduh hanya lewat Wi-Fi"). */
    val mobileDataPrompt = MutableStateFlow<String?>(null)

    fun download(trailId: String, allowMobileData: Boolean = false) {
        val p = pack.value ?: return
        mobileDataPrompt.value = null
        viewModelScope.launch {
            if (!allowMobileData && preferences.isWifiOnlyDownload() && context.isOnCellularOnly()) {
                mobileDataPrompt.value = trailId
                return@launch
            }
            val key = downloadKeyFor(mountainId, trailId)
            val occupied = offline.downloaded.value + offline.states.value.filterValues { it is OfflineDownloadState.Downloading }.keys
            val gate = guard.evaluateDownload(key, occupied)
            if (!gate.allowed) {
                gatePrompt.value = gatePromptFor(gate.blockerKey, download = true)
                return@launch
            }
            offline.download(p, trailId, catalog.geometryFor(p, trailId), estimates.value[trailId] ?: 0L)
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
            if (offline.states.value[prompt.blockerKey] is OfflineDownloadState.Downloading) offline.cancel(prompt.blockerKey)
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

/** Dipakai layar 2D dan 3D: argumen rute `trailId`. */
@HiltViewModel
class TrailViewModel @Inject constructor(
    savedStateHandle: SavedStateHandle,
    private val gpx: GpxRepository,
) : ViewModel() {
    val trailId: String = checkNotNull(savedStateHandle["trailId"])
    private val _state = MutableStateFlow<TrailLoadState>(TrailLoadState.Loading)
    val state: StateFlow<TrailLoadState> = _state.asStateFlow()

    init {
        viewModelScope.launch {
            _state.value = try {
                TrailLoadState.Loaded(gpx.load(trailId))
            } catch (e: java.io.IOException) {
                TrailLoadState.Failed(e.message ?: "GPX tidak tersedia")
            } catch (e: IllegalArgumentException) {
                TrailLoadState.Failed(e.message ?: "GPX tidak valid")
            }
        }
    }
}
