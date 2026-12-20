package id.nama.hiqeo.core.network

import id.nama.hiqeo.core.network.dto.GoogleLoginRequest
import id.nama.hiqeo.core.network.dto.IdentitiesResponse
import id.nama.hiqeo.core.network.dto.LinkRequest
import id.nama.hiqeo.core.network.dto.LogoutRequest
import id.nama.hiqeo.core.network.dto.OAuthExchangeRequest
import id.nama.hiqeo.core.network.dto.OkResponse
import id.nama.hiqeo.core.network.dto.TokenPairResponse
import retrofit2.http.Body
import retrofit2.http.DELETE
import retrofit2.http.GET
import retrofit2.http.Headers
import retrofit2.http.POST

/** `/v1/auth/refresh` sengaja tidak ada di sini: hanya [TokenAuthenticator] yang boleh memanggilnya. */
interface AuthApi {
    @Headers(NO_AUTH)
    @POST("v1/auth/google")
    suspend fun google(@Body body: GoogleLoginRequest): TokenPairResponse

    @Headers(NO_AUTH)
    @POST("v1/auth/oauth/exchange")
    suspend fun exchange(@Body body: OAuthExchangeRequest): TokenPairResponse

    @Headers(NO_AUTH)
    @POST("v1/auth/logout")
    suspend fun logout(@Body body: LogoutRequest): OkResponse

    @GET("v1/auth/identities")
    suspend fun identities(): IdentitiesResponse

    @POST("v1/auth/link")
    suspend fun link(@Body body: LinkRequest): OkResponse

    @DELETE("v1/auth/account")
    suspend fun deleteAccount(): OkResponse
}
