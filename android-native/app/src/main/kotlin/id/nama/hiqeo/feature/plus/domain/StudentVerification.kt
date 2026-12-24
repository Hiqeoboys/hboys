package id.nama.hiqeo.feature.plus.domain

import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.dto.ProfileDto
import id.nama.hiqeo.core.network.dto.StudentVerificationDto
import java.time.Instant

/** Batas bucket `student-ktm` di server. */
const val STUDENT_DOCUMENT_MAX_BYTES = 5 * 1024 * 1024

sealed interface StudentStatus {
    data object NotSubmitted : StudentStatus

    data class Pending(val institution: String?, val submittedAt: Instant?) : StudentStatus

    data class Rejected(val reason: String) : StudentStatus

    data class Approved(val viaEmail: Boolean, val institution: String?) : StudentStatus
}

/** Profil menang: `student_verified_at` adalah yang dibaca Paywall dan tetap ada saat offline. */
fun studentStatus(user: ProfileDto, latest: StudentVerificationDto?): StudentStatus = when {
    user.studentVerifiedAt != null -> StudentStatus.Approved(
        // Klien Flutter lama pernah menulis `academic_email`.
        viaEmail = user.studentVerificationMethod?.startsWith("academic_email") == true,
        institution = user.studentInstitutionDomain ?: latest?.takeIf { it.status == "approved" }?.institutionName,
    )
    latest == null -> StudentStatus.NotSubmitted
    latest.status == "approved" -> StudentStatus.Approved(latest.method != "manual_ktm", latest.academicEmailDomain ?: latest.institutionName)
    latest.status == "pending" -> StudentStatus.Pending(latest.institutionName, instantOrNull(latest.createdAt))
    latest.status == "rejected" -> StudentStatus.Rejected(latest.rejectionReason?.trim()?.ifEmpty { null } ?: "Foto atau data belum sesuai ketentuan.")
    else -> StudentStatus.NotSubmitted
}

data class StudentFormErrors(val name: String?, val institution: String?, val document: String?) {
    val any: Boolean get() = name != null || institution != null || document != null
}

fun studentFormErrors(name: String, institution: String, hasDocument: Boolean) = StudentFormErrors(
    name = "Isi nama lengkap sesuai kartu.".takeIf { name.trim().length < 2 },
    institution = "Isi nama kampus atau sekolah.".takeIf { institution.trim().length < 2 },
    document = "Pilih foto atau PDF kartu dulu.".takeIf { !hasDocument },
)

/** Banyak galat backend hanya membawa `code` tanpa `message`, jadi kalimatnya ditulis di sini. */
fun studentErrorMessage(e: ApiException): String = when (e.code) {
    "NETWORK_UNREACHABLE" -> "Tidak ada koneksi internet. Sambungkan lalu coba lagi."
    "REQUEST_TIMEOUT" -> "Server terlalu lama menjawab. Coba lagi."
    "INVALID_EMAIL", "INVALID_EMAIL_FORMAT" -> "Format alamat email tidak valid."
    "NON_ACADEMIC_EMAIL_DOMAIN", "UNSUPPORTED_ACADEMIC_DOMAIN" -> "Domain email ini belum didukung. Unggah kartu pelajar sebagai gantinya."
    "NON_STUDENT_DOMAIN" -> "Email staf, guru, atau alumni tidak bisa dipakai. Unggah kartu pelajar sebagai gantinya."
    "ACADEMIC_EMAIL_ALREADY_USED" -> "Email akademik ini sudah dipakai akun lain."
    "OTP_COOLDOWN" -> "Kode baru saja diminta. Periksa email kampusmu, atau tunggu 60 detik untuk meminta lagi."
    "OTP_HOURLY_LIMIT" -> "Sudah 3 kali meminta kode dalam sejam. Coba lagi nanti atau unggah kartu pelajar."
    "OTP_MISMATCH" -> "Kode salah. Periksa lagi 6 angka di email terbaru."
    "OTP_EXPIRED_OR_LOCKED" -> "Kode sudah kedaluwarsa atau 5 kali salah. Minta kode baru."
    "FILE_TOO_LARGE" -> "Berkas melebihi 5 MB. Pilih yang lebih kecil."
    "INVALID_CONTENT_TYPE", "INVALID_FILE_MAGIC_BYTES" -> "Berkas ini tidak terbaca sebagai foto atau PDF. Pilih berkas lain."
    "R2_NOT_CONFIGURED" -> "Unggah kartu sedang tidak tersedia. Pakai email kampus atau coba lagi nanti."
    "R2_HOURLY_QUOTA_EXCEEDED", "R2_DAILY_QUOTA_EXCEEDED" -> "Batas unggah tercapai. Coba lagi nanti."
    "R2_UPLOAD_FAILED" -> "Kartu gagal diunggah. Coba kirim lagi."
    "INVALID_VERIFICATION_INPUT" -> "Data belum sesuai. Periksa nama dan institusi."
    else -> e.message ?: "Permintaan gagal. Coba lagi."
}
