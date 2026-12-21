package id.nama.hiqeo.ui

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.feature.social.data.CommunityRepository
import javax.inject.Inject
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

/** Status cangkang lima tab: titik unread tab Sosial dari daftar komunitas, tanpa harus membuka tab itu dulu. */
@HiltViewModel
class ShellViewModel @Inject constructor(
    private val communities: CommunityRepository,
    private val tokenStore: TokenStore,
) : ViewModel() {
    val socialUnread: StateFlow<Boolean> = communities.list.map { it?.hasAnyUnread == true }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), false)

    val userId: StateFlow<String?> = tokenStore.session.map { it?.user?.id }
        .stateIn(viewModelScope, SharingStarted.Eagerly, tokenStore.current()?.user?.id)

    /** Saat aplikasi ke depan atau akun masuk. Galat diabaikan: badge tetap dari data terakhir. */
    fun refresh() {
        if (tokenStore.current()?.user == null) return
        viewModelScope.launch {
            try {
                communities.refresh()
            } catch (_: ApiException) {
            }
        }
    }
}
