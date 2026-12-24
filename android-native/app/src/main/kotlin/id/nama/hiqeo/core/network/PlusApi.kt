package id.nama.hiqeo.core.network

import id.nama.hiqeo.core.network.dto.PresignResponse
import id.nama.hiqeo.core.network.dto.StudentCardUploadRequest
import id.nama.hiqeo.core.network.dto.StudentManualRequest
import id.nama.hiqeo.core.network.dto.StudentOtpConfirmRequest
import id.nama.hiqeo.core.network.dto.StudentOtpRequest
import id.nama.hiqeo.core.network.dto.StudentVerificationsDto
import kotlinx.serialization.json.JsonObject
import retrofit2.http.Body
import retrofit2.http.GET
import retrofit2.http.Headers
import retrofit2.http.POST
import retrofit2.http.Query

interface PlusApi {
    /** Publik: `{version, graceDays, plans: [{id, title, priceIdr, durationDays}]}`. */
    @Headers(NO_AUTH)
    @GET("v1/plus/config")
    suspend fun config(): JsonObject

    /** `{items: [...]}`, maks 50, `started_at` terbaru dulu. Sering kosong: barisnya hanya ditulis lewat panel admin. */
    @GET("v1/plus/subscription-history")
    suspend fun subscriptionHistory(): JsonObject

    @GET("v1/plus/student-verification")
    suspend fun studentVerification(): StudentVerificationsDto

    /** Server menjawab `ok` walau emailnya gagal terkirim. 429 `OTP_COOLDOWN` (60 detik) dan `OTP_HOURLY_LIMIT` (3 per jam). */
    @POST("v1/plus/student-verification/otp/request")
    suspend fun requestStudentOtp(@Body body: StudentOtpRequest): JsonObject

    /** 400 `OTP_MISMATCH` atau `OTP_EXPIRED_OR_LOCKED` (10 menit, 5 percobaan), 409 `ACADEMIC_EMAIL_ALREADY_USED`. */
    @POST("v1/plus/student-verification/otp/confirm")
    suspend fun confirmStudentOtp(@Body body: StudentOtpConfirmRequest): JsonObject

    /** Izin unggah ke bucket privat: `publicUrl` selalu null, `objectKey` dikirim lagi lewat [submitStudentCard]. */
    @POST("v1/plus/student-verification/ktm-upload-url")
    suspend fun studentCardUpload(@Body body: StudentCardUploadRequest): PresignResponse

    /** Server tidak mencegah pengajuan ganda, jadi status harus diperiksa dulu sebelum mengirim ulang. */
    @POST("v1/plus/student-verification/manual")
    suspend fun submitStudentCard(@Body body: StudentManualRequest): JsonObject
}

interface LeaderboardApi {
    /** Butuh token. `category`: mountains|distance|elevation; `period`: weekly|monthly|yearly|all. */
    @GET("v1/leaderboard")
    suspend fun leaderboard(@Query("category") category: String, @Query("period") period: String): JsonObject
}
