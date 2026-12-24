package id.nama.hiqeo.core.network.dto

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement

/** Satu paket dari `GET /v1/plus/config` (format server: `priceIdr`, `durationDays`; tanpa label siap tampil). */
@Serializable
data class PlusPlanDto(
    val id: String,
    val title: String,
    val priceIdr: Long,
    val durationDays: Int? = null,
)

/** `plans` dibaca per entri supaya satu paket rusak tidak menjatuhkan seluruh Paywall (sama dengan Flutter). */
@Serializable
data class PlusConfigDto(
    val graceDays: Int = 3,
    val plans: List<JsonElement> = emptyList(),
)

/** Satu baris `GET /v1/plus/subscription-history`. [status] bisa sudah basi; lihat `subscriptionEntries`. */
@Serializable
data class SubscriptionHistoryDto(
    val id: String,
    @SerialName("plan_id") val planId: String? = null,
    @SerialName("plan_title") val planTitle: String? = null,
    val status: String? = null,
    @SerialName("started_at") val startedAt: String? = null,
    @SerialName("expires_at") val expiresAt: String? = null,
)

@Serializable
data class SubscriptionHistoryEnvelope(val items: List<SubscriptionHistoryDto> = emptyList())

/** Pengajuan verifikasi pelajar. Nama dan nomor induk ikut dikirim server, tetapi sengaja tidak dibaca karena tidak ditampilkan. */
@Serializable
data class StudentVerificationDto(
    val id: String,
    /** `pending|approved|rejected`. */
    val status: String,
    /** `manual_ktm|academic_email_otp`. */
    @SerialName("verification_method") val method: String? = null,
    @SerialName("institution_name") val institutionName: String? = null,
    @SerialName("academic_email_domain") val academicEmailDomain: String? = null,
    @SerialName("rejection_reason") val rejectionReason: String? = null,
    @SerialName("created_at") val createdAt: String? = null,
)

@Serializable
data class StudentVerificationsDto(val latest: StudentVerificationDto? = null)

@Serializable
data class StudentOtpRequest(val email: String)

@Serializable
data class StudentOtpConfirmRequest(val email: String, val otp: String)

@Serializable
data class StudentCardUploadRequest(val contentType: String, val bytes: Long)

/** Batas server: nama 2-120, institusi 2-160, nomor induk maks 80 karakter. */
@Serializable
data class StudentManualRequest(
    val fullName: String,
    val institutionName: String,
    val studentIdNumber: String? = null,
    val documentPath: String,
    val contentType: String,
)

/** Satu baris `GET /v1/leaderboard`. Maks 100 baris, sudah diurutkan server. */
@Serializable
data class LeaderboardEntryDto(
    @SerialName("rank_pos") val rank: Int,
    @SerialName("user_id") val userId: String,
    val username: String = "",
    @SerialName("display_name") val displayName: String = "Pendaki Hiqeo",
    @SerialName("avatar_url") val avatarUrl: String? = null,
    @SerialName("mountains_count") val mountainsCount: Int = 0,
    @SerialName("total_distance_m") val totalDistanceM: Double = 0.0,
    @SerialName("max_elevation_m") val maxElevationM: Double = 0.0,
    @SerialName("is_official") val isOfficial: Boolean = false,
    @SerialName("has_plus_rim") val hasPlusRim: Boolean = false,
    @SerialName("plus_plan_id") val plusPlanId: String? = null,
)

@Serializable
data class LeaderboardDto(val entries: List<LeaderboardEntryDto> = emptyList())
