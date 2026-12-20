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

    fun toJson(): JsonObject = JsonObject(fields)
}
