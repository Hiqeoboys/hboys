package id.nama.hiqeo.feature.auth

import android.app.Activity
import android.content.Context
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.dto.IdentityDto
import id.nama.hiqeo.core.network.dto.ProfileDto
import id.nama.hiqeo.core.network.dto.ProfilePatch
import java.time.LocalDate
import javax.inject.Inject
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
) {
    val needsOnboarding: Boolean get() = signedIn && user?.username == null
}

@HiltViewModel
class AuthViewModel @Inject constructor(private val repository: AuthRepository) : ViewModel() {
    private val local = MutableStateFlow(AuthUiState())

    val state: StateFlow<AuthUiState> = combine(repository.session, local) { session, ui ->
        ui.copy(signedIn = session != null, user = session?.user)
    }.stateIn(viewModelScope, SharingStarted.Eagerly, AuthUiState())

    init {
        viewModelScope.launch { repository.restore() }
    }

    fun signInWithGoogle(activity: Activity) = launchBusy { repository.signInWithGoogle(activity) }

    fun startAppleSignIn(context: Context) = launchBusy { repository.startAppleSignIn(context) }

    fun completeOAuth(code: String) = launchBusy { repository.completeOAuth(code) }

    fun loadIdentities() = launchBusy { local.update { it.copy(identities = repository.identities()) } }

    fun linkGoogle(activity: Activity) = launchBusy {
        repository.linkGoogle(activity)
        local.update { it.copy(identities = repository.identities()) }
    }

    fun completeOnboarding(username: String, fullName: String, birthDate: LocalDate?, onSaved: () -> Unit) {
        val email = state.value.user?.email
        val usernameCheck = UsernamePolicy.validate(username, email)
        val localError = usernameCheck.errorMessage
            ?: UsernamePolicy.validateDisplayName(fullName, email)
            ?: if (birthDate == null) "Pilih tanggal lahirmu terlebih dahulu." else null
        if (localError != null) {
            local.update { it.copy(error = localError) }
            return
        }
        launchBusy {
            repository.completeOnboarding(usernameCheck.normalized, fullName.trim(), birthDate)
            onSaved()
        }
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

    /** Keluar dulu supaya pemilih akun Google muncul lagi; bila dibatalkan, pengguna tetap di mode tamu. */
    fun switchAccount(activity: Activity) = launchBusy {
        repository.signOut(activity)
        local.update { it.copy(identities = emptyList()) }
        repository.signInWithGoogle(activity)
    }

    fun deleteAccount(context: Context) = launchBusy {
        repository.deleteAccount(context)
        local.update { it.copy(identities = emptyList()) }
    }

    private fun launchBusy(block: suspend () -> Unit) {
        if (local.value.busy) return
        local.update { it.copy(busy = true, error = null) }
        viewModelScope.launch {
            try {
                block()
            } catch (e: ApiException) {
                local.update { it.copy(error = e.message) }
            } finally {
                local.update { it.copy(busy = false) }
            }
        }
    }
}
