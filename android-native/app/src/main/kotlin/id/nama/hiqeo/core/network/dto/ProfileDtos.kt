package id.nama.hiqeo.core.network.dto

import java.time.LocalDate
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** Baris `public.profiles` yang sudah disaring backend (`sanitizeProfile`). Snake_case. */
@Serializable
data class ProfileDto(
    val id: String,
    val username: String? = null,
    @SerialName("public_key") val publicKey: String? = null,
    @SerialName("full_name") val fullName: String? = null,
    @SerialName("avatar_url") val avatarUrl: String? = null,
    val email: String? = null,
    @SerialName("birth_date") val birthDate: String? = null,
    val role: String = "user",
    @SerialName("is_plus") val isPlus: Boolean = false,
    @SerialName("plus_plan_id") val plusPlanId: String? = null,
    @SerialName("plus_started_at") val plusStartedAt: String? = null,
    @SerialName("plus_expires_at") val plusExpiresAt: String? = null,
    @SerialName("is_official") val isOfficial: Boolean = false,
    @SerialName("last_seen_at") val lastSeenAt: String? = null,
    @SerialName("username_changed_at") val usernameChangedAt: String? = null,
    @SerialName("stats_visibility") val statsVisibility: String? = null,
    /** Null: server belum mengenal setelan ini, jadi pilihannya tidak ditampilkan. */
    @SerialName("jejak_visibility") val jejakVisibility: String? = null,
    @SerialName("student_verified_at") val studentVerifiedAt: String? = null,
    @SerialName("student_verification_method") val studentVerificationMethod: String? = null,
    @SerialName("student_institution_domain") val studentInstitutionDomain: String? = null,
    @SerialName("created_at") val createdAt: String? = null,
    @SerialName("updated_at") val updatedAt: String? = null,
)

@Serializable
data class ProfileEnvelope(val profile: ProfileDto? = null)

@Serializable
data class RegisterRequest(val username: String, val publicKeyBase64: String)

@Serializable
data class UsernameRequest(val username: String)

@Serializable
data class UsernameAvailabilityDto(val available: Boolean, val reason: String? = null)

/**
 * Body `PATCH /v1/profiles/me`. Backend memakai zod `.strict()`, jadi hanya field yang diubah yang dikirim,
 * dan `birth_date` boleh `null` eksplisit untuk menghapus. Dibangun sebagai [JsonObject] karena
 * `explicitNulls = false` global akan membuang `null` dari kelas biasa.
 */
class ProfilePatch {
    private val fields = linkedMapOf<String, JsonElement>()

    fun fullName(value: String) = apply { fields["full_name"] = JsonPrimitive(value) }

    fun birthDate(value: LocalDate?) = apply {
        fields["birth_date"] = value?.let { JsonPrimitive(it.toString()) } ?: JsonNull
    }

    /** https, maks 512 karakter (dicek server). */
    fun avatarUrl(value: String) = apply { fields["avatar_url"] = JsonPrimitive(value) }

    /** `everyone|friends|none`. */
    fun statsVisibility(value: String) = apply { fields["stats_visibility"] = JsonPrimitive(value) }

    /** `everyone|friends|none`. */
    fun jejakVisibility(value: String) = apply { fields["jejak_visibility"] = JsonPrimitive(value) }

    fun toJson(): JsonObject = JsonObject(fields)
}

/** Hasil `GET /v1/profiles/search` dan baris profil ringkas lain. `has_plus_rim` dihitung server. */
@Serializable
data class UserSummaryDto(
    val id: String,
    val username: String? = null,
    @SerialName("full_name") val fullName: String? = null,
    @SerialName("avatar_url") val avatarUrl: String? = null,
    @SerialName("is_official") val isOfficial: Boolean = false,
    @SerialName("has_plus_rim") val hasPlusRim: Boolean = false,
    @SerialName("plus_plan_id") val plusPlanId: String? = null,
) {
    val label: String get() = fullName?.trim()?.takeIf { it.isNotEmpty() } ?: "@${username.orEmpty()}"
}

@Serializable
data class UsersEnvelope(val users: List<UserSummaryDto> = emptyList())

@Serializable
data class RecentHikeDto(
    val id: String,
    @SerialName("mountain_name") val mountainName: String? = null,
    @SerialName("trail_name") val trailName: String? = null,
    @SerialName("activity_type") val activityType: String? = null,
    @SerialName("distance_m") val distanceM: Double = 0.0,
    @SerialName("moving_seconds") val movingSeconds: Int = 0,
    @SerialName("elevation_gain_m") val elevationGainM: Double = 0.0,
    @SerialName("max_elevation_m") val maxElevationM: Double? = null,
    @SerialName("reached_summit") val reachedSummit: Boolean = false,
    @SerialName("started_at") val startedAt: String? = null,
    /** Server lama tidak mengirimnya. True belum menjamin rute terbuka: rute pendek habis terpotong dan dijawab 404. */
    @SerialName("has_route") val hasRoute: Boolean = false,
)

/** `GET /v1/profiles/{userId}/hikes/{hikeId}/route`. [points]: `[lat, lon, ketinggian atau null]`. */
@Serializable
data class HikeRouteDto(val hike: RecentHikeDto, val points: List<List<Double?>> = emptyList())

/** `GET /v1/profiles/{id}`. Statistik dan `recent_hikes` nol/kosong bila `can_view_stats` false. */
@Serializable
data class PublicProfileDto(
    val id: String,
    val username: String? = null,
    @SerialName("full_name") val fullName: String? = null,
    @SerialName("avatar_url") val avatarUrl: String? = null,
    @SerialName("is_official") val isOfficial: Boolean = false,
    @SerialName("has_plus_rim") val hasPlusRim: Boolean = false,
    @SerialName("plus_plan_id") val plusPlanId: String? = null,
    @SerialName("stats_visibility") val statsVisibility: String? = null,
    @SerialName("can_view_stats") val canViewStats: Boolean = false,
    @SerialName("blocked_by_me") val blockedByMe: Boolean = false,
    @SerialName("jejak_visibility") val jejakVisibility: String? = null,
    @SerialName("mountains_climbed") val mountainsClimbed: Int = 0,
    @SerialName("total_distance_m") val totalDistanceM: Double = 0.0,
    @SerialName("total_moving_seconds") val totalMovingSeconds: Long = 0,
    @SerialName("recent_hikes") val recentHikes: List<RecentHikeDto> = emptyList(),
) {
    val label: String get() = fullName?.trim()?.takeIf { it.isNotEmpty() } ?: "@${username.orEmpty()}"
}

@Serializable
data class PublicProfileEnvelope(val profile: PublicProfileDto)
