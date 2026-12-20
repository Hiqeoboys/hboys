package id.nama.hiqeo.core.network.dto

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** Respons `/v1/auth/google`, `/v1/auth/oauth/exchange`, dan `/v1/auth/refresh`. Field token camelCase. */
@Serializable
data class TokenPairResponse(
    val accessToken: String,
    val refreshToken: String,
    val expiresIn: Int,
    val tokenType: String = "Bearer",
    val user: ProfileDto? = null,
)

@Serializable
data class GoogleLoginRequest(val idToken: String)

@Serializable
data class OAuthExchangeRequest(val code: String)

@Serializable
data class RefreshRequest(val refreshToken: String)

/** `refreshToken` null tidak dikirim (explicitNulls = false), sesuai zod `.optional()`. */
@Serializable
data class LogoutRequest(val refreshToken: String? = null)

@Serializable
data class LinkRequest(val provider: String, val idToken: String)

@Serializable
data class IdentitiesResponse(val identities: List<IdentityDto> = emptyList())

@Serializable
data class IdentityDto(
    val id: String,
    val provider: String,
    val email: String? = null,
    @SerialName("created_at") val createdAt: String? = null,
)

@Serializable
data class OkResponse(val ok: Boolean = false)
