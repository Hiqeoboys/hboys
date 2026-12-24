package id.nama.hiqeo.feature.home.ui

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.dto.ProfileDto
import id.nama.hiqeo.core.plus.PlusAccess
import id.nama.hiqeo.core.plus.PlusRepository
import id.nama.hiqeo.feature.achievements.data.AchievementSyncer
import id.nama.hiqeo.feature.home.domain.HomeWeatherPage
import id.nama.hiqeo.feature.home.domain.HomeWeatherReading
import id.nama.hiqeo.feature.home.domain.homeDistanceDigits
import id.nama.hiqeo.feature.home.domain.homeMaxElevationDigits
import id.nama.hiqeo.feature.home.domain.homeWeatherPages
import id.nama.hiqeo.feature.kartu.domain.KartuData
import id.nama.hiqeo.feature.map.data.MountainCatalogRepository
import id.nama.hiqeo.feature.map.domain.MountainPack
import id.nama.hiqeo.feature.notifications.data.NotificationsRepository
import id.nama.hiqeo.feature.preparation.data.PreparationStore
import id.nama.hiqeo.feature.preparation.domain.SoloHikePlan
import id.nama.hiqeo.feature.profile.domain.isMeaningfulCompletedSession
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import id.nama.hiqeo.feature.weather.data.RouteWeatherRepository
import java.time.LocalDateTime
import java.time.temporal.ChronoUnit
import javax.inject.Inject
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.mapLatest
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class BerandaState(
    val user: ProfileDto? = null,
    val access: PlusAccess = PlusAccess.FREE,
    /** Digit DotMatrix; "-" bila belum ada data. */
    val maxElevationDigits: String = "-",
    val lastDistanceDigits: String = "-",
    /** Sesi selesai terbaru (pendakian atau jogging) untuk "LIHAT KARTU". */
    val kartu: KartuData? = null,
    /** Rencana dari Siapkan Pendakian untuk kartu "BERIKUTNYA". */
    val plan: SoloHikePlan? = null,
    val weeklyStreak: Int = 0,
    val hasUnread: Boolean = false,
)

private data class HikeStats(val maxElevationDigits: String, val lastDistanceDigits: String, val kartu: KartuData?)

/** Hanya membaca repositori yang sudah ada: profil, sesi lokal, rencana, streak, status Plus, cuaca, dan notifikasi. */
@OptIn(ExperimentalCoroutinesApi::class)
@HiltViewModel
class BerandaViewModel @Inject constructor(
    private val tokenStore: TokenStore,
    tracking: TrackingRepository,
    private val notifications: NotificationsRepository,
    preparation: PreparationStore,
    private val achievements: AchievementSyncer,
    private val plus: PlusRepository,
    private val catalog: MountainCatalogRepository,
    private val weatherRepository: RouteWeatherRepository,
) : ViewModel() {
    private val stats = tracking.watchSessions().mapLatest { sessions ->
        val latest = sessions.filter(::isMeaningfulCompletedSession).maxByOrNull { it.startedAtUtc }
        val kartu = latest?.let { KartuData.fromSession(it, tracking.points(it.id)) }
        HikeStats(homeMaxElevationDigits(sessions, kartu?.maxElevationM), homeDistanceDigits(latest?.distanceM), kartu)
    }.flowOn(Dispatchers.Default)

    private val plusAndStreak = combine(plus.access, achievements.snapshot) { access, snapshot -> access to (snapshot?.streak?.weeklyCurrent ?: 0) }

    val state: StateFlow<BerandaState> = combine(
        tokenStore.session, stats, notifications.items, preparation.plan, plusAndStreak,
    ) { session, hikes, items, plan, (access, streak) ->
        BerandaState(
            user = session?.user,
            access = access,
            maxElevationDigits = hikes.maxElevationDigits,
            lastDistanceDigits = hikes.lastDistanceDigits,
            kartu = hikes.kartu,
            plan = plan,
            weeklyStreak = streak,
            hasUnread = session?.user != null && items.any { !it.isRead },
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), BerandaState(user = tokenStore.current()?.user))

    /** Diacak sekali per peluncuran supaya kartu cuaca tidak selalu menampilkan gunung yang sama. */
    private val packs = MutableStateFlow<List<MountainPack>>(emptyList())

    /** Per jalur; null = gagal dimuat. */
    private val readings = MutableStateFlow<Map<String, HomeWeatherReading?>>(emptyMap())
    /** Jam prakiraan yang dibaca tiap jalur: kartu berganti tiap 3 detik, jadi cache tidak dibaca ulang di setiap putaran. */
    private val readHours = mutableMapOf<String, LocalDateTime>()
    private var shownTrail: String? = null

    /** Halaman kartu "CUACA RUTE"; kosong hanya selama katalog gunung dibaca. */
    val weather: StateFlow<List<HomeWeatherPage>> = combine(packs, preparation.plan, readings, ::homeWeatherPages)
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), emptyList())

    private val mutableRefreshing = MutableStateFlow(false)
    val refreshing: StateFlow<Boolean> = mutableRefreshing.asStateFlow()
    private val mutableMessage = MutableStateFlow<String?>(null)
    val message: StateFlow<String?> = mutableMessage.asStateFlow()

    init {
        viewModelScope.launch { packs.value = catalog.packs().shuffled() }
        viewModelScope.launch { plus.refresh() }
    }

    /** Saat Beranda tampil: segarkan titik lonceng, streak, dan cuaca. Galat diabaikan (data terakhir tetap tampil). */
    fun refresh() {
        viewModelScope.launch { refreshAll(force = false) }
    }

    fun pullToRefresh() {
        if (mutableRefreshing.value) return
        mutableRefreshing.value = true
        viewModelScope.launch {
            plus.refresh()
            if (!refreshAll(force = true)) mutableMessage.value = "Belum bisa menyegarkan. Data terakhir di HP ini tetap tampil."
            mutableRefreshing.value = false
        }
    }

    fun messageShown() {
        mutableMessage.value = null
    }

    /**
     * Halaman cuaca yang sedang tampil: ia dan halaman berikutnya dimuat, supaya angkanya sudah ada saat kartu bergeser.
     * Yang gagal tidak dicoba lagi di setiap putaran, hanya lewat [retry] atau saat Beranda disegarkan.
     */
    fun showWeather(trailId: String, retry: Boolean = false) {
        shownTrail = trailId
        if (retry) {
            viewModelScope.launch { loadWeather(trailId, force = false) }
            return
        }
        val pages = weather.value
        val next = pages.getOrNull((pages.indexOfFirst { it.trailId == trailId } + 1) % pages.size.coerceAtLeast(1))
        val hour = LocalDateTime.now().truncatedTo(ChronoUnit.HOURS)
        setOfNotNull(trailId, next?.trailId).filter { readHours[it] != hour }.forEach {
            readHours[it] = hour
            viewModelScope.launch { loadWeather(it, force = false) }
        }
    }

    private suspend fun refreshAll(force: Boolean): Boolean = coroutineScope {
        launch { if (force) achievements.recompute() else achievements.recomputeIfStale() }
        readHours.keys.removeAll { readings.value[it] == null }
        val weather = async { shownTrail?.let { loadWeather(it, force) } ?: true }
        val inbox = async {
            try {
                notifications.refresh()
                true
            } catch (_: ApiException) {
                false
            }
        }
        weather.await() && inbox.await()
    }

    /** False bila prakiraan baru tidak didapat; angka yang sudah tampil tetap dipakai. */
    private suspend fun loadWeather(trailId: String, force: Boolean): Boolean {
        val pack = packs.value.firstOrNull { it.pack.trailById(trailId) != null } ?: return true
        val trail = pack.pack.trailById(trailId) ?: return true
        if (readings.value[trailId] == null) readings.update { it - trailId }
        return try {
            val result = weatherRepository.load(pack, trail, force)
            val now = result.forecast.currentSummaryAt(LocalDateTime.now())
            readings.update { it + (trailId to HomeWeatherReading(now.summitTemperatureC.roundToInt(), now.rainPercent, now.condition)) }
            !(force && result.fromCache)
        } catch (_: ApiException) {
            readings.update { it + (trailId to it[trailId]) }
            false
        }
    }
}
