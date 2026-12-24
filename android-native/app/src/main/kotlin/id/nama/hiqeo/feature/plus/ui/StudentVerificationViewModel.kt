package id.nama.hiqeo.feature.plus.ui

import android.content.Context
import android.net.Uri
import androidx.core.content.FileProvider
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.plus.PlusAccessState
import id.nama.hiqeo.core.plus.PlusRepository
import id.nama.hiqeo.feature.auth.AuthRepository
import id.nama.hiqeo.feature.plus.data.StudentDocument
import id.nama.hiqeo.feature.plus.data.StudentVerificationRepository
import id.nama.hiqeo.feature.plus.data.readStudentPdf
import id.nama.hiqeo.feature.plus.data.readStudentPhoto
import id.nama.hiqeo.feature.plus.domain.AcademicEmailCheck
import id.nama.hiqeo.feature.plus.domain.StudentStatus
import id.nama.hiqeo.feature.plus.domain.checkAcademicEmail
import id.nama.hiqeo.feature.plus.domain.studentErrorMessage
import id.nama.hiqeo.feature.plus.domain.studentStatus
import java.io.File
import java.io.IOException
import java.time.Instant
import javax.inject.Inject
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class StudentUiState(
    val signedIn: Boolean = true,
    /** null = belum diketahui: form tidak ditampilkan, supaya pengajuan tidak terkirim dua kali. */
    val status: StudentStatus? = null,
    val loadError: String? = null,
    val emailError: String? = null,
    val suggestDocument: Boolean = false,
    val otpError: String? = null,
    val document: StudentDocument? = null,
    val documentError: String? = null,
    val preparing: Boolean = false,
    val busy: Boolean = false,
)

@HiltViewModel
class StudentVerificationViewModel @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val saved: SavedStateHandle,
    private val auth: AuthRepository,
    private val plus: PlusRepository,
    private val repository: StudentVerificationRepository,
) : ViewModel() {
    private val mutable = MutableStateFlow(StudentUiState())
    val state: StateFlow<StudentUiState> = mutable.asStateFlow()
    private val mutableMessage = MutableStateFlow<String?>(null)
    val message: StateFlow<String?> = mutableMessage.asStateFlow()

    /** Tahap OTP bertahan walau proses dimatikan: pengguna pasti berpindah ke aplikasi email. */
    val otpEmail: StateFlow<String?> = saved.getStateFlow(OTP_EMAIL, null)
    val resendAt: StateFlow<Long> = saved.getStateFlow(RESEND_AT, 0L)

    /** Paket yang masih aktif menutup daftar paket di Paywall, jadi ajakan membeli tidak ditampilkan. */
    val canBuyPlan: Boolean get() = plus.access.value.state != PlusAccessState.Active

    val profileName: String get() = auth.session.value?.user?.fullName.orEmpty()

    /** Berkas tetap supaya hasil kamera tetap ditemukan walau proses dibuat ulang saat aplikasi kamera terbuka. */
    private val captureFile get() = File(context.cacheDir, "camera/student_card.jpg")
    private var loading: Job? = null

    /** Dipanggil setiap layar kembali ke depan, karena server tidak memberi tahu saat pengajuan disetujui atau ditolak. */
    fun refresh() {
        if (mutable.value.busy) return
        loading?.cancel()
        loading = viewModelScope.launch { loadStatus() }
    }

    private suspend fun loadStatus() {
        val user = auth.session.value?.user
        if (user == null) {
            mutable.value = StudentUiState(signedIn = false)
            return
        }
        mutable.update { it.copy(signedIn = true, loadError = null) }
        try {
            val status = studentStatus(user, if (user.studentVerifiedAt != null) null else repository.latest())
            mutable.update { it.copy(status = status) }
            if (status is StudentStatus.Approved && user.studentVerifiedAt == null) refreshProfile()
        } catch (e: ApiException) {
            mutable.update { if (it.status == null) it.copy(loadError = studentErrorMessage(e)) else it }
        }
    }

    /** Paywall membaca status pelajar dari profil. Gagal tidak apa-apa: profil disegarkan lagi saat aplikasi dibuka. */
    private suspend fun refreshProfile() {
        try {
            auth.refreshProfile()
        } catch (_: ApiException) {
        }
    }

    fun requestOtp(raw: String) {
        when (val check = checkAcademicEmail(raw)) {
            is AcademicEmailCheck.Invalid -> mutable.update { it.copy(emailError = check.message, suggestDocument = check.suggestDocument) }
            is AcademicEmailCheck.Valid -> whileBusy {
                mutable.update { it.copy(emailError = null, otpError = null, suggestDocument = false) }
                try {
                    repository.requestOtp(check.email)
                    openOtpStep(check.email)
                    mutableMessage.value = "Kode dikirim ke ${check.email}."
                } catch (e: ApiException) {
                    val text = studentErrorMessage(e)
                    when {
                        // Kode sebelumnya masih berlaku, misalnya jawaban server tadi tidak sampai.
                        e.code == "OTP_COOLDOWN" -> {
                            openOtpStep(check.email)
                            mutableMessage.value = text
                        }
                        otpEmail.value != null -> mutable.update { it.copy(otpError = text) }
                        else -> mutable.update { it.copy(emailError = text, suggestDocument = e.statusCode in 400..499) }
                    }
                }
            }
        }
    }

    private fun openOtpStep(email: String) {
        saved[OTP_EMAIL] = email
        saved[RESEND_AT] = System.currentTimeMillis() + RESEND_MS
    }

    fun changeEmail() {
        saved[OTP_EMAIL] = null
        mutable.update { it.copy(otpError = null) }
    }

    fun confirmOtp(otp: String) {
        val email = otpEmail.value ?: return
        if (otp.length != OTP_LENGTH) {
            mutable.update { it.copy(otpError = "Masukkan $OTP_LENGTH angka dari email.") }
            return
        }
        whileBusy {
            mutable.update { it.copy(otpError = null) }
            try {
                repository.confirmOtp(email, otp)
                saved[OTP_EMAIL] = null
                mutable.update { it.copy(status = StudentStatus.Approved(viaEmail = true, email.substringAfter('@'))) }
                mutableMessage.value = "Verifikasi pelajar berhasil."
                refreshProfile()
            } catch (e: ApiException) {
                mutable.update { it.copy(otpError = studentErrorMessage(e)) }
                // Jawaban yang hilang di jalan membuat kode sudah terpakai: statusnya yang menentukan.
                if (e.code != "OTP_MISMATCH") loadStatus()
            }
        }
    }

    fun newCaptureUri(): Uri {
        captureFile.parentFile?.mkdirs()
        return FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", captureFile)
    }

    fun onCaptured(success: Boolean) {
        if (success) pick { readStudentPhoto(context, newCaptureUri()) } else captureFile.delete()
    }

    fun cameraUnavailable() {
        mutable.update { it.copy(documentError = "Aplikasi kamera tidak ditemukan. Pilih dari galeri.") }
    }

    fun pickPhoto(uri: Uri) = pick { readStudentPhoto(context, uri) }

    fun pickPdf(uri: Uri) = pick { readStudentPdf(context, uri) }

    private fun pick(read: suspend () -> StudentDocument) {
        if (mutable.value.preparing) return
        mutable.update { it.copy(preparing = true, documentError = null) }
        viewModelScope.launch {
            try {
                val document = read()
                mutable.update { it.copy(document = document) }
            } catch (e: IOException) {
                mutable.update { it.copy(documentError = e.message ?: "Berkas tidak bisa diproses.") }
            } finally {
                // Foto kamera mentah bisa memuat GPS di EXIF: jangan dibiarkan di cache.
                captureFile.delete()
                mutable.update { it.copy(preparing = false) }
            }
        }
    }

    fun submitCard(name: String, institution: String, studentId: String) {
        val document = mutable.value.document ?: return
        whileBusy {
            mutable.update { it.copy(documentError = null) }
            val key = try {
                repository.uploadCard(document)
            } catch (e: ApiException) {
                mutable.update { it.copy(documentError = studentErrorMessage(e)) }
                return@whileBusy
            }
            try {
                repository.submitCard(name, institution, studentId, document.contentType, key)
                mutable.update { it.copy(status = StudentStatus.Pending(institution.trim(), Instant.now()), document = null) }
                mutableMessage.value = "Kartu terkirim dan menunggu ditinjau."
            } catch (e: ApiException) {
                if (e.statusCode == 0 || e.statusCode >= 500) settleUncertainSubmit() else mutable.update { it.copy(documentError = studentErrorMessage(e)) }
            }
        }
    }

    /** Jawaban server tidak sampai, jadi pengajuannya mungkin sudah tercatat. Form baru dibuka lagi setelah statusnya jelas. */
    private suspend fun settleUncertainSubmit() {
        mutable.update { it.copy(status = null) }
        loadStatus()
        when (mutable.value.status) {
            null -> mutable.update { it.copy(loadError = "Belum pasti apakah kartumu sudah terkirim. Sambungkan ke internet, lalu periksa lagi.") }
            is StudentStatus.Pending, is StudentStatus.Approved -> mutable.update { it.copy(document = null) }
            else -> mutable.update { it.copy(documentError = "Kartu belum terkirim. Coba kirim lagi.") }
        }
    }

    fun messageShown() {
        mutableMessage.value = null
    }

    private fun whileBusy(block: suspend () -> Unit) {
        if (mutable.value.busy) return
        // Status yang sedang dimuat bisa menimpa hasil aksi ini.
        loading?.cancel()
        mutable.update { it.copy(busy = true) }
        viewModelScope.launch {
            try {
                block()
            } finally {
                mutable.update { it.copy(busy = false) }
            }
        }
    }

    private companion object {
        const val OTP_EMAIL = "otp_email"
        const val RESEND_AT = "resend_at"
        const val RESEND_MS = 60_000L
    }
}

internal const val OTP_LENGTH = 6
