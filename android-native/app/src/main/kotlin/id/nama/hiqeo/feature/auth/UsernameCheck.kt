package id.nama.hiqeo.feature.auth

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.dto.ProfileDto
import id.nama.hiqeo.core.network.dto.UsernameAvailabilityDto
import java.time.LocalDate
import javax.inject.Inject
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.transformLatest
import kotlinx.coroutines.flow.update

/** Hasil pemeriksaan username yang sedang diketik di Lengkapi Profil. */
sealed interface UsernameCheck {
    data object Empty : UsernameCheck

    /** Ditolak aturan lokal. [unfinished] = masih bisa benar bila ketikan diteruskan ("ra", "raka_"), jadi belum disebut galat. */
    data class Invalid(val message: String, val unfinished: Boolean) : UsernameCheck

    data object Checking : UsernameCheck

    data class Available(val username: String) : UsernameCheck

    data class Taken(val username: String, val reason: String) : UsernameCheck

    /** Server tidak terjangkau atau menolak menjawab; bisa dicoba lagi. */
    data class Failed(val message: String) : UsernameCheck
}

/** [attempt] dinaikkan untuk memeriksa ulang teks yang sama. */
internal data class UsernameQuery(val text: String = "", val attempt: Int = 0)

internal const val USERNAME_DEBOUNCE_MS = 450L

/**
 * Aturan lokal dijawab seketika; server baru ditanya setelah ketikan berhenti [USERNAME_DEBOUNCE_MS]. Ketikan baru
 * membatalkan pertanyaan lama, jadi jawaban yang terlambat tidak pernah menimpa teks yang sedang tampil.
 */
@OptIn(ExperimentalCoroutinesApi::class)
internal fun usernameChecks(queries: Flow<UsernameQuery>, user: () -> ProfileDto?, lookup: suspend (String) -> UsernameAvailabilityDto): Flow<UsernameCheck> =
    queries.transformLatest { query ->
        val local = UsernamePolicy.validate(query.text, user()?.email)
        val username = local.normalized
        when {
            query.text.isBlank() -> emit(UsernameCheck.Empty)
            local.errorMessage != null -> emit(
                UsernameCheck.Invalid(
                    local.errorMessage,
                    unfinished = local.charsOk && local.noDoubleDot && username.first() !in "._" && (username.length < UsernamePolicy.MIN_LENGTH || !local.edgesOk),
                ),
            )
            // Server menjawab "sudah dipakai" untuk username milik sendiri.
            username == user()?.username -> emit(UsernameCheck.Available(username))
            else -> {
                emit(UsernameCheck.Checking)
                delay(USERNAME_DEBOUNCE_MS)
                emit(
                    try {
                        val answer = lookup(username)
                        if (answer.available) UsernameCheck.Available(username) else UsernameCheck.Taken(username, answer.reason ?: "Username sudah dipakai.")
                    } catch (e: ApiException) {
                        UsernameCheck.Failed(if (e.statusCode == 0 || e.statusCode == 504) "Belum bisa memeriksa username tanpa internet." else "Username belum bisa diperiksa. Coba lagi.")
                    },
                )
            }
        }
    }

@HiltViewModel
class UsernameCheckViewModel @Inject constructor(repository: AuthRepository) : ViewModel() {
    private val query = MutableStateFlow(UsernameQuery())

    val check: StateFlow<UsernameCheck> = usernameChecks(query, { repository.session.value?.user }, repository::usernameAvailability)
        .stateIn(viewModelScope, SharingStarted.Eagerly, UsernameCheck.Empty)

    fun onInput(text: String) = query.update { it.copy(text = text) }

    fun retry() = query.update { it.copy(attempt = it.attempt + 1) }
}

/** Pesan di bawah kolom username: galat (merah) atau keterangan biasa. */
internal class UsernameFeedback(val error: String?, val note: String)

/** [submitted]: tombol simpan sudah pernah ditekan, jadi isian yang kosong atau belum selesai ikut ditandai. */
internal fun usernameFeedback(check: UsernameCheck, submitted: Boolean): UsernameFeedback = when (check) {
    UsernameCheck.Empty -> UsernameFeedback("Username wajib diisi.".takeIf { submitted }, "3–20 huruf kecil, angka, titik, atau garis bawah.")
    is UsernameCheck.Invalid -> UsernameFeedback(check.message.takeIf { submitted || !check.unfinished }, check.message)
    UsernameCheck.Checking -> UsernameFeedback(null, "Memeriksa ketersediaan…")
    is UsernameCheck.Available -> UsernameFeedback(null, "@${check.username} tersedia.")
    is UsernameCheck.Taken -> UsernameFeedback(check.reason, check.reason)
    is UsernameCheck.Failed -> UsernameFeedback(null, check.message)
}

internal data class OnboardingErrors(val username: String?, val name: String?, val birthDate: String?) {
    val any: Boolean get() = username != null || name != null || birthDate != null
}

/**
 * Isian yang menghalangi penyimpanan. Pemeriksaan server yang masih berjalan atau gagal tidak menghalangi:
 * `POST /v1/profiles/register` memeriksa ulang dan menjawab dengan alasan yang sama.
 */
internal fun onboardingErrors(username: String, name: String, birthDate: LocalDate?, email: String?, check: UsernameCheck): OnboardingErrors {
    val local = UsernamePolicy.validate(username, email)
    return OnboardingErrors(
        username = local.errorMessage ?: (check as? UsernameCheck.Taken)?.takeIf { it.username == local.normalized }?.reason,
        name = UsernamePolicy.validateDisplayName(name, email),
        birthDate = if (birthDate == null) "Pilih tanggal lahirmu dulu." else null,
    )
}
