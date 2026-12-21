package id.nama.hiqeo.feature.home.ui

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.dto.ProfileDto
import id.nama.hiqeo.feature.notifications.data.NotificationsRepository
import id.nama.hiqeo.feature.profile.domain.ProfileSummary
import id.nama.hiqeo.feature.profile.domain.isMeaningfulCompletedSession
import id.nama.hiqeo.feature.profile.domain.validCompletedHikingSessions
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import javax.inject.Inject
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

data class BerandaState(
    val user: ProfileDto? = null,
    /** Elevasi maks dari semua pendakian selesai (digit DotMatrix). */
    val maxElevationDigits: String = "0",
    val hasMaxElevation: Boolean = false,
    /** Jarak pendakian hiking terakhir dalam km (digit DotMatrix). */
    val lastHikeKmDigits: String = "0",
    val hasLastHike: Boolean = false,
    /** Sesi selesai terbaru untuk "Lihat Kartu". */
    val lastSessionId: String? = null,
    val hasUnread: Boolean = false,
)

/** Hanya membaca repositori yang sudah ada (K16): profil, sesi lokal, dan titik lonceng notifikasi. */
@HiltViewModel
class BerandaViewModel @Inject constructor(
    private val tokenStore: TokenStore,
    tracking: TrackingRepository,
    private val notifications: NotificationsRepository,
) : ViewModel() {
    val state: StateFlow<BerandaState> = combine(tokenStore.session, tracking.watchSessions(), notifications.items) { session, sessions, items ->
        val summary = ProfileSummary.fromSessions(sessions)
        val lastHike = validCompletedHikingSessions(sessions).maxByOrNull { it.startedAtUtc }
        BerandaState(
            user = session?.user,
            maxElevationDigits = summary.maxElevationDigits,
            hasMaxElevation = summary.maxElevationM > 0,
            lastHikeKmDigits = lastHike?.let { ProfileSummary(1, it.distanceM, 0.0).distanceKmDigits } ?: "0",
            hasLastHike = lastHike != null && lastHike.distanceM > 0,
            lastSessionId = sessions.filter(::isMeaningfulCompletedSession).maxByOrNull { it.startedAtUtc }?.id,
            hasUnread = session?.user != null && items.any { !it.isRead },
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), BerandaState(user = tokenStore.current()?.user))

    /** Saat Beranda tampil: segarkan titik lonceng. Galat diabaikan (titik tetap dari data terakhir). */
    fun refresh() {
        if (tokenStore.current()?.user == null) return
        viewModelScope.launch {
            try {
                notifications.refresh()
            } catch (_: ApiException) {
            }
        }
    }
}
