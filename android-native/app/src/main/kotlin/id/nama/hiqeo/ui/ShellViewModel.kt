package id.nama.hiqeo.ui

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.data.AppPreferences
import id.nama.hiqeo.feature.social.data.BlockRepository
import id.nama.hiqeo.feature.social.data.CommunityRepository
import id.nama.hiqeo.feature.tracking.application.TrackingPhase
import id.nama.hiqeo.feature.tracking.application.TrackingUiState
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

/**
 * Membuka kembali Lacak Live satu kali per peluncuran bila sesi masih berjalan. Bertahan saat rotasi (disimpan di
 * ViewModel), dan sesudahnya pengguna bebas pindah tab.
 */
internal class LiveRestore {
    private var decided = false
    private val mutablePending = MutableStateFlow(false)
    val pending: StateFlow<Boolean> = mutablePending.asStateFlow()

    /** Dipanggil setelah pemulihan sesi, setiap aplikasi kembali terlihat. */
    fun onRecovered(state: TrackingUiState) {
        // Sesi ditemukan tetapi GPS atau izinnya mati: diputuskan nanti, saat pengguna kembali dari pengaturan.
        val blocked = state.phase == TrackingPhase.Idle && state.notice != null
        if (decided || blocked) return
        decided = true
        mutablePending.value = state.isActive
    }

    fun consume() {
        mutablePending.value = false
    }
}

/** Status cangkang lima tab: titik unread tab Sosial, tawaran notifikasi, dan pemulihan Lacak Live saat aplikasi dibuka. */
@HiltViewModel
class ShellViewModel @Inject constructor(
    private val communities: CommunityRepository,
    private val blocks: BlockRepository,
    private val tokenStore: TokenStore,
    private val preferences: AppPreferences,
) : ViewModel() {
    internal val liveRestore = LiveRestore()

    /** Permintaan sekali pakai dari tab Lacak: Profil dibuka di tab Riwayat. Layar tab tidak menerima argumen rute. */
    private val mutableHistoryRequested = MutableStateFlow(false)
    val historyRequested: StateFlow<Boolean> = mutableHistoryRequested.asStateFlow()

    fun requestHistory(open: Boolean) {
        mutableHistoryRequested.value = open
    }

    /** Dianggap sudah sampai preferensinya terbaca, supaya dialognya tidak sempat berkedip. */
    val notificationOffered: StateFlow<Boolean> = preferences.notificationOffered.stateIn(viewModelScope, SharingStarted.Eagerly, true)

    fun onNotificationOffered() {
        viewModelScope.launch { preferences.setNotificationOffered() }
    }

    val socialUnread: StateFlow<Boolean> = communities.list.map { it?.hasAnyUnread == true }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), false)

    val userId: StateFlow<String?> = tokenStore.session.map { it?.user?.id }
        .stateIn(viewModelScope, SharingStarted.Eagerly, tokenStore.current()?.user?.id)

    /** Saat aplikasi ke depan atau akun masuk. Galat diabaikan: badge dan daftar blokir tetap dari data terakhir. */
    fun refresh() {
        if (tokenStore.current()?.user == null) return
        viewModelScope.launch {
            try {
                blocks.load()
            } catch (_: ApiException) {
            }
        }
        viewModelScope.launch {
            try {
                communities.refresh()
            } catch (_: ApiException) {
            }
        }
    }
}
