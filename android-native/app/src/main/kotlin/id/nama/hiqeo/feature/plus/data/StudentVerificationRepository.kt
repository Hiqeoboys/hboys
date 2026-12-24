package id.nama.hiqeo.feature.plus.data

import id.nama.hiqeo.core.media.R2Uploader
import id.nama.hiqeo.core.network.PlusApi
import id.nama.hiqeo.core.network.apiCall
import id.nama.hiqeo.core.network.dto.StudentCardUploadRequest
import id.nama.hiqeo.core.network.dto.StudentManualRequest
import id.nama.hiqeo.core.network.dto.StudentOtpConfirmRequest
import id.nama.hiqeo.core.network.dto.StudentOtpRequest
import id.nama.hiqeo.core.network.dto.StudentVerificationDto
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.serialization.json.Json

/** Verifikasi pelajar. Sengaja tanpa cache (K11): isinya data pribadi, dan status terverifikasi sudah ada di profil. */
@Singleton
class StudentVerificationRepository @Inject constructor(private val api: PlusApi, private val uploader: R2Uploader, private val json: Json) {
    suspend fun latest(): StudentVerificationDto? = apiCall(json) { api.studentVerification() }.latest

    suspend fun requestOtp(email: String) {
        apiCall(json) { api.requestStudentOtp(StudentOtpRequest(email)) }
    }

    suspend fun confirmOtp(email: String, otp: String) {
        apiCall(json) { api.confirmStudentOtp(StudentOtpConfirmRequest(email, otp)) }
    }

    /** Mengunggah ke bucket privat dan mengembalikan `objectKey`-nya. Belum membuat pengajuan. */
    suspend fun uploadCard(document: StudentDocument): String {
        val grant = apiCall(json) { api.studentCardUpload(StudentCardUploadRequest(document.contentType, document.bytes.size.toLong())) }
        return uploader.uploadPrivate(grant, document.bytes, document.contentType)
    }

    suspend fun submitCard(name: String, institution: String, studentId: String, contentType: String, objectKey: String) {
        apiCall(json) {
            api.submitStudentCard(StudentManualRequest(name.trim(), institution.trim(), studentId.trim().ifEmpty { null }, objectKey, contentType))
        }
    }
}
