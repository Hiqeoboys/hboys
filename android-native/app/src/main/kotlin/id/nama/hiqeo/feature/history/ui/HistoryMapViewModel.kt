package id.nama.hiqeo.feature.history.ui

import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.navigation.toRoute
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.dto.HikeRouteDto
import id.nama.hiqeo.feature.history.domain.RouteReplay
import id.nama.hiqeo.feature.profile.data.UserDirectory
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import java.time.Instant
import java.time.OffsetDateTime
import javax.inject.Inject
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable

/** Tanpa [userId]: sesi di HP ini. Dengan [userId]: aktivitas di profil publik pengguna itu, diambil dari server. */
@Serializable data class PetaRiwayat(val sessionId: String, val userId: String? = null)

internal sealed interface HistoryMapState {
    data object Loading : HistoryMapState

    /** Tidak ada rute yang bisa digambar, atau server menolak membukanya. */
    data object Missing : HistoryMapState
    data object Unreachable : HistoryMapState

    /** [trimmed]: awal dan akhir rute dibuang server, jadi ujung garis bukan titik mulai dan selesai. */
    data class Ready(val session: TrackingSession, val replay: RouteReplay, val summitM: Double?, val trimmed: Boolean) : HistoryMapState
}

@HiltViewModel
class HistoryMapViewModel @Inject constructor(
    savedState: SavedStateHandle,
    private val repository: TrackingRepository,
    private val directory: UserDirectory,
    private val tokens: TokenStore,
) : ViewModel() {
    private val route = savedState.toRoute<PetaRiwayat>()
    val isLocal: Boolean get() = route.userId == null

    private val mutable = MutableStateFlow<HistoryMapState>(HistoryMapState.Loading)
    internal val state: StateFlow<HistoryMapState> = mutable.asStateFlow()

    init {
        load()
    }

    fun load() {
        mutable.value = HistoryMapState.Loading
        viewModelScope.launch {
            mutable.value = try {
                if (route.userId == null) local() else remote(route.userId)
            } catch (e: ApiException) {
                if (e.statusCode == 404) HistoryMapState.Missing else HistoryMapState.Unreachable
            }
        }
    }

    private suspend fun local(): HistoryMapState {
        val session = repository.findSession(route.sessionId) ?: return HistoryMapState.Missing
        return ready(session, repository.points(route.sessionId), trimmed = false)
    }

    private suspend fun remote(userId: String): HistoryMapState {
        val dto = directory.hikeRoute(userId, route.sessionId)
        return ready(dto.toSession(), dto.toTrackPoints(), trimmed = tokens.current()?.user?.id != userId)
    }

    // Sesi panjang berisi puluhan ribu titik, jadi hitungannya tidak di thread utama.
    private suspend fun ready(session: TrackingSession, points: List<TrackPoint>, trimmed: Boolean): HistoryMapState = withContext(Dispatchers.Default) {
        val replay = RouteReplay(session, points)
        if (replay.isPlayable) HistoryMapState.Ready(session, replay, summitElevation(session, points), trimmed) else HistoryMapState.Missing
    }
}

/** Elevasi tertinggi dari ringkasan atau titik GPS; null bila keduanya kosong. */
internal fun summitElevation(session: TrackingSession, points: List<TrackPoint>): Double? =
    listOfNotNull(session.maxElevationM, points.mapNotNull { it.altitudeM }.maxOrNull()).maxOrNull()?.takeIf { it >= 1 }

internal fun HikeRouteDto.toSession() = TrackingSession(
    id = hike.id,
    startedAtUtc = startedAt(),
    distanceM = hike.distanceM,
    movingSeconds = hike.movingSeconds,
    elevationGainM = hike.elevationGainM,
    reachedSummit = hike.reachedSummit,
    mountainName = hike.mountainName ?: hike.trailName,
    trailName = hike.trailName,
    activityType = TrackingSession.normalizeActivityType(hike.activityType),
    maxElevationM = hike.maxElevationM,
)

/** Server tidak mengirim waktu per titik, jadi semuanya memakai waktu mulai dan tidak boleh ditampilkan. */
internal fun HikeRouteDto.toTrackPoints(): List<TrackPoint> {
    val at = startedAt()
    return points.mapNotNull { p -> TrackPoint(p.getOrNull(0) ?: return@mapNotNull null, p.getOrNull(1) ?: return@mapNotNull null, at, accuracyM = 10.0, altitudeM = p.getOrNull(2)) }
}

private fun HikeRouteDto.startedAt(): Instant = hike.startedAt?.let { runCatching { OffsetDateTime.parse(it).toInstant() }.getOrNull() } ?: Instant.EPOCH
