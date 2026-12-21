package id.nama.hiqeo.feature.tracking.ui

import android.content.Context
import android.os.BatteryManager
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.BuildConfig
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.plus.PlusAccess
import id.nama.hiqeo.core.plus.PlusRepository
import id.nama.hiqeo.feature.map.data.MountainCatalogRepository
import id.nama.hiqeo.feature.map.domain.MapTrail
import id.nama.hiqeo.feature.map.domain.MountainPack
import id.nama.hiqeo.feature.map.offline.OfflinePackRepository
import id.nama.hiqeo.feature.tracking.application.HikeSelection
import id.nama.hiqeo.feature.tracking.application.TrackingController
import id.nama.hiqeo.feature.tracking.application.TrackingUiState
import id.nama.hiqeo.feature.tracking.domain.FinishArrivalGuard
import id.nama.hiqeo.feature.tracking.domain.NextPostProgress
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.computeNextPostProgress
import id.nama.hiqeo.feature.tracking.service.AndroidLocationSource
import id.nama.hiqeo.feature.trails.data.GpxRepository
import id.nama.hiqeo.feature.weather.data.RouteWeatherRepository
import id.nama.hiqeo.feature.weather.ui.WeatherCardState
import java.time.Instant
import javax.inject.Inject
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.launch

/** Mode turun: tidak merekam sesi, hanya progres ke basecamp dan deteksi tiba (sama dengan Flutter). */
data class DescentState(val progress: NextPostProgress, val arrived: Boolean = false)

@HiltViewModel
class TrackingViewModel @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val controller: TrackingController,
    private val catalog: MountainCatalogRepository,
    private val offline: OfflinePackRepository,
    private val gpx: GpxRepository,
    private val weather: RouteWeatherRepository,
    private val plus: PlusRepository,
) : ViewModel() {
    val state: StateFlow<TrackingUiState> = controller.state
    val downloadedPacks: StateFlow<Set<String>> = offline.downloaded
    val plusAccess: StateFlow<PlusAccess> = plus.access

    private val mutablePacks = MutableStateFlow<List<MountainPack>>(emptyList())
    val packs: StateFlow<List<MountainPack>> = mutablePacks.asStateFlow()

    private val mutableStarting = MutableStateFlow(false)
    val starting: StateFlow<Boolean> = mutableStarting.asStateFlow()

    private val mutableWeather = MutableStateFlow<WeatherCardState>(WeatherCardState.Locked)
    val weatherState: StateFlow<WeatherCardState> = mutableWeather.asStateFlow()
    private var weatherJob: Job? = null

    private val mutableDescent = MutableStateFlow<DescentState?>(null)
    val descent: StateFlow<DescentState?> = mutableDescent.asStateFlow()
    private var descentJob: Job? = null

    init {
        viewModelScope.launch {
            mutablePacks.value = catalog.packs()
            offline.refresh()
        }
    }

    fun batteryPercent(): Int? = context.getSystemService(BatteryManager::class.java)
        ?.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)?.takeIf { it in 0..100 }

    /** Muat cuaca jalur Siap Naik untuk pengguna Plus (`hasPlus`, termasuk masa tenggang). */
    fun loadWeather(pack: MountainPack, trail: MapTrail, forceRefresh: Boolean = false) {
        weatherJob?.cancel()
        weatherJob = viewModelScope.launch {
            val access = plus.refresh()
            if (!access.hasPlus) {
                mutableWeather.value = WeatherCardState.Locked
                return@launch
            }
            mutableWeather.value = WeatherCardState.Loading
            mutableWeather.value = try {
                WeatherCardState.Loaded(weather.load(pack, trail, forceRefresh))
            } catch (e: ApiException) {
                WeatherCardState.Error(e.message ?: "Cuaca jalur tidak tersedia saat ini.")
            }
        }
    }

    fun startJogging() = controller.start(TrackingSession.ACTIVITY_JOGGING, null, null)

    /** Rute GPX dimuat dulu (cache/server) untuk progres pos dan deteksi puncak; gagal muat tetap boleh merekam. */
    fun startHiking(pack: MountainPack, trail: MapTrail) {
        if (mutableStarting.value) return
        mutableStarting.value = true
        viewModelScope.launch {
            val route = runCatching { gpx.load(trail.id) }.getOrNull()
            val downloaded = offline.downloaded.value
            controller.start(
                TrackingSession.ACTIVITY_HIKING,
                HikeSelection(pack.id, pack.name, trail.id, trail.name),
                route,
                offlineMapDownloaded = trail.id in downloaded || pack.id in downloaded,
            )
            mutableStarting.value = false
        }
    }

    fun pause() = controller.requestPause()
    fun resume() = controller.requestResume()
    fun stop() = controller.requestStop()
    fun discard() = controller.requestDiscard()
    fun clearMessages() = controller.clearMessages()

    fun close() {
        stopDescent()
        mutableDescent.value = null
        controller.reset()
    }

    fun startDescent() {
        val route = state.value.route ?: return
        val target = route.startPoint?.position ?: return
        val reversed = route.reversed()
        val guard = FinishArrivalGuard()
        mutableDescent.value = DescentState(computeNextPostProgress(reversed, null, isDescentMode = true))
        controller.setDescentActive(true)
        descentJob?.cancel()
        descentJob = viewModelScope.launch {
            AndroidLocationSource(context).positions(1.seconds).catch { }.collect { fix ->
                val arrived = guard.evaluate(fix, target, Instant.now(), allowMocked = BuildConfig.DEBUG).shouldComplete
                mutableDescent.value = DescentState(
                    computeNextPostProgress(reversed, fix.position, isDescentMode = true),
                    arrived || mutableDescent.value?.arrived == true,
                )
            }
        }
    }

    fun stopDescent() {
        descentJob?.cancel()
        descentJob = null
        controller.setDescentActive(false)
    }

    override fun onCleared() = stopDescent()
}
