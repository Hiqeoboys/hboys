package id.nama.hiqeo.feature.auth

import android.app.Activity
import android.content.Context
import android.util.Log
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.dto.IdentityDto
import id.nama.hiqeo.core.network.dto.ProfileDto
import id.nama.hiqeo.core.network.dto.ProfilePatch
import java.time.LocalDate
import javax.inject.Inject
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class AuthUiState(
    val signedIn: Boolean = false,
    val user: ProfileDto? = null,
    val identities: List<IdentityDto> = emptyList(),
    val busy: Boolean = false,
    val error: String? = null,
    /** Kode server untuk [error], misalnya `USERNAME_UNAVAILABLE`. */
    val errorCode: String? = null,
    /** Masuk lewat Credential Manager gagal di HP ini: tawarkan alur browser yang tidak bergantung pada Play services. */
    val offerBrowser: Boolean = false,
) {
    val needsOnboarding: Boolean get() = signedIn && user?.username == null
}

@HiltViewModel
class AuthViewModel @Inject constructor(private val repository: AuthRepository, private val saved: SavedStateHandle) : ViewModel() {
    private val local = MutableStateFlow(AuthUiState())

    val state: StateFlow<AuthUiState> = combine(repository.session, local) { session, ui ->
        ui.copy(signedIn = session != null, user = session?.user)
    }.stateIn(viewModelScope, SharingStarted.Eagerly, AuthUiState())

    init {
        // HP dengan RAM kecil bisa mematikan aplikasi selama pemilih akun terbuka; hasil pilihannya hilang bersama proses.
        val interrupted = saved.remove<Boolean>(PICKING_ACCOUNT) == true
        viewModelScope.launch {
            repository.restore()
            if (interrupted && repository.session.value == null) {
                local.update { it.copy(error = "Proses masuk terputus karena aplikasi ditutup sistem. Coba masuk lagi.", errorCode = "GOOGLE_INTERRUPTED", offerBrowser = true) }
            }
        }
        viewModelScope.launch {
            var had = false
            repository.session.collect { session ->
                // Keluar, ganti akun, dan hapus akun berjalan selama `busy`; di luar itu sesi hilang karena ditolak server.
                if (had && session == null && !local.value.busy) {
                    local.update { it.copy(error = "Sesi kamu berakhir. Masuk lagi untuk melanjutkan.", errorCode = "SESSION_EXPIRED") }
                }
                had = session != null
            }
        }
    }

    fun signInWithGoogle(activity: Activity) = launchBusy { pickingAccount { repository.signInWithGoogle(activity) } }

    /** Cadangan [signInWithGoogle] dan satu-satunya jalur Apple. */
    fun signInWithBrowser(context: Context, provider: String) = launchBusy { repository.startBrowserSignIn(context, provider) }

    fun completeOAuth(code: String) = launchBusy { repository.completeOAuth(code) }

    fun loadIdentities() = launchBusy { local.update { it.copy(identities = repository.identities()) } }

    fun linkGoogle(activity: Activity) = launchBusy {
        repository.linkGoogle(activity)
        local.update { it.copy(identities = repository.identities()) }
    }

    /** Isian sudah lolos [onboardingErrors]; galat server muncul di [AuthUiState.error]. */
    fun completeOnboarding(username: String, fullName: String, birthDate: LocalDate, onSaved: () -> Unit) = launchBusy {
        repository.completeOnboarding(username, fullName, birthDate)
        onSaved()
    }

    /** Simpan satu data dari layar Akun; [onSaved] hanya dipanggil bila server menerima. */
    fun updateProfile(patch: ProfilePatch, onSaved: () -> Unit) = launchBusy {
        repository.patchProfile(patch)
        onSaved()
    }

    fun changeUsername(username: String, onSaved: () -> Unit) = launchBusy {
        repository.setUsername(username)
        onSaved()
    }

    fun clearError() = local.update { it.copy(error = null) }

    fun signOut(context: Context) = launchBusy {
        repository.signOut(context)
        local.update { it.copy(identities = emptyList()) }
    }

    fun switchAccount(activity: Activity) = launchBusy {
        pickingAccount { repository.switchGoogleAccount(activity) }
        local.update { it.copy(identities = emptyList()) }
    }

    fun deleteAccount(context: Context) = launchBusy {
        repository.deleteAccount(context)
        local.update { it.copy(identities = emptyList()) }
    }

    private fun launchBusy(block: suspend () -> Unit) {
        if (local.value.busy) return
        local.update { it.copy(busy = true, error = null, errorCode = null) }
        viewModelScope.launch {
            try {
                block()
            } catch (e: ApiException) {
                local.update { it.copy(error = e.message, errorCode = e.code, offerBrowser = it.offerBrowser || e.offersBrowser) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                // Galat di luar kontrak (misalnya dari layanan Google di HP tertentu) tetap harus terlihat, bukan menutup aplikasi.
                Log.e("AuthViewModel", "Alur akun gagal", e)
                local.update { it.copy(error = "Ada kendala saat memproses akun. Coba lagi.", errorCode = "UNEXPECTED", offerBrowser = true) }
            } finally {
                local.update { it.copy(busy = false) }
            }
        }
    }

    private suspend fun pickingAccount(block: suspend () -> Unit) {
        saved[PICKING_ACCOUNT] = true
        try {
            block()
        } finally {
            saved.remove<Boolean>(PICKING_ACCOUNT)
        }
    }

    private companion object {
        const val PICKING_ACCOUNT = "picking_account"
    }
}

/** Kegagalan yang tidak terjadi di alur browser; `GOOGLE_NOT_CONFIGURED` berarti build tanpa klien Google. */
private val ApiException.offersBrowser: Boolean get() = code.startsWith("GOOGLE_") && code != "GOOGLE_NOT_CONFIGURED"
