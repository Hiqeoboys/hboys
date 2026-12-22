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
import id.nama.hiqeo.feature.home.domain.HomeWeatherEntry
import id.nama.hiqeo.feature.home.domain.baselineWeatherEntries
import id.nama.hiqeo.feature.home.domain.homeDistanceDigits
import id.nama.hiqeo.feature.home.domain.homeMaxElevationDigits
import id.nama.hiqeo.feature.home.domain.shuffledDeck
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
import javax.inject.Inject
import kotlin.random.Random
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.mapLatest
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlin.math.roundToInt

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

    private var packs: List<MountainPack> = emptyList()
    private var entries: List<HomeWeatherEntry> = emptyList()
    private var deck: List<Int> = emptyList()
    private var cursor = 0
    private val hydrated = mutableSetOf<Int>()
    private var hydration: Job? = null

    private val mutableWeather = MutableStateFlow<HomeWeatherEntry?>(null)

    /** Gunung yang sedang tampil di kartu "CUACA RUTE". */
    val weather: StateFlow<HomeWeatherEntry?> = mutableWeather.asStateFlow()

    init {
        viewModelScope.launch {
            packs = catalog.packs()
            entries = baselineWeatherEntries(packs)
            deck = shuffledDeck(entries.size, Random)
            showCurrentWeather()
        }
        viewModelScope.launch { plus.refresh() }
    }

    /** Saat Beranda tampil: segarkan titik lonceng dan streak. Galat diabaikan (data terakhir tetap tampil). */
    fun refresh() {
        viewModelScope.launch(Dispatchers.Default) { achievements.recompute() }
        if (tokenStore.current()?.user == null) return
        viewModelScope.launch {
            try {
                notifications.refresh()
            } catch (_: ApiException) {
            }
        }
    }

    /** Pindah ke gunung berikutnya di antrean acak; dipanggil kartu setiap 3 detik selama tampil. */
    fun advanceWeather() {
        if (deck.size <= 1) return
        val previous = deck[cursor]
        if (cursor + 1 < deck.size) {
            cursor++
        } else {
            deck = shuffledDeck(deck.size, Random, avoidFirst = previous)
            cursor = 0
        }
        showCurrentWeather()
    }

    private fun showCurrentWeather() {
        mutableWeather.value = deck.getOrNull(cursor)?.let(entries::get)
        if (hydration?.isActive != true) hydration = viewModelScope.launch { hydrateAroundCursor() }
    }

    /** Memuat prakiraan asli untuk gunung ini dan dua berikutnya; gagal memuat menyisakan perkiraan awal. */
    private suspend fun hydrateAroundCursor() {
        val window = List(minOf(3, deck.size)) { deck[(cursor + it) % deck.size] }.filter { it !in hydrated }
        for (index in window) {
            val pack = packs[index]
            val trail = pack.pack.trails.firstOrNull() ?: continue
            val current = try {
                weatherRepository.load(pack, trail).forecast.currentSummaryAt(LocalDateTime.now())
            } catch (_: ApiException) {
                continue
            }
            hydrated += index
            val updated = entries[index].copy(temperatureC = current.summitTemperatureC.roundToInt(), rainPercent = current.rainPercent, condition = current.condition)
            entries = entries.toMutableList().also { it[index] = updated }
            if (deck[cursor] == index) mutableWeather.value = updated
        }
    }
}
