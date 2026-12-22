package id.nama.hiqeo.feature.tracking.ui

import android.content.Context
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.BuildConfig
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.plus.PlusRepository
import id.nama.hiqeo.feature.tracking.application.TrackingController
import id.nama.hiqeo.feature.tracking.application.TrackingUiState
import id.nama.hiqeo.feature.tracking.domain.FinishArrivalGuard
import id.nama.hiqeo.feature.tracking.domain.NextPostProgress
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.computeNextPostProgress
import id.nama.hiqeo.feature.tracking.service.AndroidLocationSource
import java.time.Instant
import javax.inject.Inject
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

/** Mode turun: tidak merekam sesi, hanya progres ke basecamp dan deteksi tiba (sama dengan Flutter). */
data class DescentState(val progress: NextPostProgress, val arrived: Boolean = false)

data class HubAccess(val signedIn: Boolean = false, val fullPlan: Boolean = false)

@HiltViewModel
class TrackingViewModel @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val controller: TrackingController,
    tokenStore: TokenStore,
    plus: PlusRepository,
) : ViewModel() {
    val state: StateFlow<TrackingUiState> = controller.state

    /** Pintu Analitik dan Rekap di Hub Lacak. */
    val hubAccess: StateFlow<HubAccess> = combine(tokenStore.session, plus.access) { session, access -> HubAccess(session?.user != null, access.hasFullPlanIncludingGrace) }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), HubAccess(tokenStore.current()?.user != null, plus.access.value.hasFullPlanIncludingGrace))

    private val mutableDescent = MutableStateFlow<DescentState?>(null)
    val descent: StateFlow<DescentState?> = mutableDescent.asStateFlow()
    private var descentJob: Job? = null

    /** Sebelum layar persiapan jogging dibuka: hasil sesi sebelumnya dibersihkan. */
    fun prepareJogging() = controller.reset()

    fun startJogging() = controller.start(TrackingSession.ACTIVITY_JOGGING, null, null)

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
