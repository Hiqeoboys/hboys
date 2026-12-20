package id.nama.hiqeo.core.network

import id.nama.hiqeo.core.network.dto.ProfileEnvelope
import id.nama.hiqeo.core.network.dto.RegisterRequest
import id.nama.hiqeo.core.network.dto.UsernameRequest
import kotlinx.serialization.json.JsonObject
import retrofit2.http.Body
import retrofit2.http.GET
import retrofit2.http.PATCH
import retrofit2.http.POST

interface ProfileApi {
    @GET("v1/profiles/me")
    suspend fun me(): ProfileEnvelope

    /** Body dari [id.nama.hiqeo.core.network.dto.ProfilePatch.toJson]. */
    @PATCH("v1/profiles/me")
    suspend fun patchMe(@Body body: JsonObject): ProfileEnvelope

    @POST("v1/profiles/register")
    suspend fun register(@Body body: RegisterRequest): ProfileEnvelope

    @POST("v1/profiles/username")
    suspend fun changeUsername(@Body body: UsernameRequest): ProfileEnvelope
}
