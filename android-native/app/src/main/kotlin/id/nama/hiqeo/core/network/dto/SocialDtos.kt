package id.nama.hiqeo.core.network.dto

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject

/** Baris `GET /v1/friends`: pertemanan `accepted|pending` dua arah, digabung profil pihak lain. */
@Serializable
data class FriendshipDto(
    val id: String,
    @SerialName("requester_id") val requesterId: String,
    @SerialName("addressee_id") val addresseeId: String,
    val status: String,
    @SerialName("other_id") val otherId: String? = null,
    val username: String? = null,
    @SerialName("full_name") val fullName: String? = null,
    @SerialName("avatar_url") val avatarUrl: String? = null,
    @SerialName("is_official") val isOfficial: Boolean = false,
    @SerialName("has_plus_rim") val hasPlusRim: Boolean = false,
    @SerialName("plus_plan_id") val plusPlanId: String? = null,
    @SerialName("updated_at") val updatedAt: String? = null,
) {
    val label: String
        get() = fullName?.trim()?.takeIf { it.isNotEmpty() }
            ?: username?.trim()?.removePrefix("@")?.takeIf { it.isNotEmpty() }?.let { "@$it" }
            ?: "Pendaki"
}

@Serializable
data class FriendshipsEnvelope(val friendships: List<FriendshipDto> = emptyList())

@Serializable
data class FriendRequestBody(val targetUserId: String)

@Serializable
data class FriendRespondBody(val accept: Boolean)

/** `POST /v1/reports` `.strict()`; `metadata` selalu dikirim (boleh `{}`), sama dengan Flutter. */
@Serializable
data class ReportRequest(
    @SerialName("report_type") val reportType: String,
    @SerialName("target_id") val targetId: String,
    val reason: String,
    @SerialName("content_snippet") val contentSnippet: String? = null,
    val metadata: JsonObject,
)
