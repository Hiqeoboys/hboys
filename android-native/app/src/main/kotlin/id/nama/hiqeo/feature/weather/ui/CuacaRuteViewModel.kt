package id.nama.hiqeo.feature.weather.ui

import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.feature.map.data.MountainCatalogRepository
import id.nama.hiqeo.feature.trails.data.GpxRepository
import id.nama.hiqeo.feature.weather.data.RouteWeatherRepository
import id.nama.hiqeo.feature.weather.data.RouteWeatherResult
import id.nama.hiqeo.feature.weather.domain.WeatherPost
import id.nama.hiqeo.feature.weather.domain.weatherPosts
import java.time.Duration
import java.time.Instant
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class CuacaRuteState(
    val routeName: String = "",
    val result: RouteWeatherResult? = null,
    val posts: List<WeatherPost> = emptyList(),
    val loading: Boolean = true,
    val error: String? = null,
)

/** Argumen rute `mountainId` dan `trailId`. Cache 3 jam dan data offline ditangani [RouteWeatherRepository]. */
@HiltViewModel
class CuacaRuteViewModel @Inject constructor(
    private val savedStateHandle: SavedStateHandle,
    private val catalog: MountainCatalogRepository,
    private val weather: RouteWeatherRepository,
    private val gpx: GpxRepository,
) : ViewModel() {
    private val mutableState = MutableStateFlow(CuacaRuteState())
    val state: StateFlow<CuacaRuteState> = mutableState.asStateFlow()

    init {
        load()
    }

    fun load(forceRefresh: Boolean = false) {
        mutableState.update { it.copy(loading = true, error = null) }
        viewModelScope.launch {
            val pack = catalog.packs().firstOrNull { it.id == savedStateHandle.get<String>("mountainId") }
            val trail = pack?.pack?.trailById(savedStateHandle.get<String>("trailId").orEmpty())
            if (pack == null || trail == null) {
                mutableState.update { it.copy(loading = false, error = "Jalur tidak ditemukan di katalog.") }
                return@launch
            }
            mutableState.update { it.copy(routeName = "${pack.name} · ${trail.name}") }
            try {
                val result = weather.load(pack, trail, forceRefresh)
                val forecast = result.forecast
                val route = gpx.loadCached(trail.id)
                // Elevasi basecamp dari GPX lebih tepat daripada perkiraan katalog yang dipakai saat meminta prakiraan.
                val posts = weatherPosts(route, route?.startPoint?.ele ?: forecast.basecampElevationM ?: 0.0, forecast.summitElevationM ?: pack.elevationM.toDouble())
                // Repositori mengembalikan cache lama saat jaringan gagal; cache yang masih segar bukan kegagalan.
                val stale = result.fromCache && (forceRefresh || Duration.between(result.savedAtUtc, Instant.now()).toMillis() >= RouteWeatherRepository.CACHE_TTL_MS)
                mutableState.update { it.copy(result = result, posts = posts, loading = false, error = "Tidak bisa terhubung ke Open-Meteo.".takeIf { stale }) }
            } catch (e: ApiException) {
                mutableState.update { it.copy(loading = false, error = e.message ?: "Cuaca rute belum dapat dimuat.") }
            }
        }
    }
}
