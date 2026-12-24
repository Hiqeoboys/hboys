package id.nama.hiqeo.core.network

import id.nama.hiqeo.core.network.dto.HikeRouteDto
import id.nama.hiqeo.core.network.dto.ProfileEnvelope
import id.nama.hiqeo.core.network.dto.PublicProfileEnvelope
import id.nama.hiqeo.core.network.dto.RegisterRequest
import id.nama.hiqeo.core.network.dto.UsernameAvailabilityDto
import id.nama.hiqeo.core.network.dto.UsernameRequest
import id.nama.hiqeo.core.network.dto.UsersEnvelope
import kotlinx.serialization.json.JsonObject
import retrofit2.http.Body
import retrofit2.http.GET
import retrofit2.http.PATCH
import retrofit2.http.POST
import retrofit2.http.Path
import retrofit2.http.Query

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

    /**
     * Server tidak mengenali pemanggilnya di sini, jadi username milik sendiri dijawab "sudah dipakai": jangan ditanyakan.
     * `reason` sudah berupa kalimat Indonesia.
     */
    @GET("v1/profiles/username-availability")
    suspend fun usernameAvailability(@Query("username") username: String): UsernameAvailabilityDto

    /** Prefiks username 1–32 karakter, maks 15 hasil, tanpa diri sendiri. Query tidak valid dijawab `{users: []}`. */
    @GET("v1/profiles/search")
    suspend fun search(@Query("q") query: String, @Query("limit") limit: Int = 15): UsersEnvelope

    /** 404 `PROFILE_NOT_FOUND`. */
    @GET("v1/profiles/{userId}")
    suspend fun publicProfile(@Path("userId") userId: String): PublicProfileEnvelope

    /** Selain untuk pemiliknya, awal dan akhir rute sudah dipotong server. 404 `ROUTE_NOT_FOUND` untuk semua penolakan. */
    @GET("v1/profiles/{userId}/hikes/{hikeId}/route")
    suspend fun hikeRoute(@Path("userId") userId: String, @Path("hikeId") hikeId: String): HikeRouteDto
}
