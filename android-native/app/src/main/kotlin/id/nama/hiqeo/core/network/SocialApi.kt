package id.nama.hiqeo.core.network

import id.nama.hiqeo.core.network.dto.FriendRequestBody
import id.nama.hiqeo.core.network.dto.FriendRespondBody
import id.nama.hiqeo.core.network.dto.FriendshipsEnvelope
import id.nama.hiqeo.core.network.dto.ReportRequest
import id.nama.hiqeo.core.network.dto.UsersEnvelope
import kotlinx.serialization.json.JsonObject
import retrofit2.http.Body
import retrofit2.http.DELETE
import retrofit2.http.GET
import retrofit2.http.POST
import retrofit2.http.PUT
import retrofit2.http.Path

interface FriendApi {
    @GET("v1/friends")
    suspend fun list(): FriendshipsEnvelope

    /** Butuh Plus sosial penuh (403 `HIQEO_PLUS_SOCIAL_REQUIRED`). Permintaan ganda dijawab 200 `{duplicate: true}`. */
    @POST("v1/friends/request")
    suspend fun request(@Body body: FriendRequestBody): JsonObject

    /** Hanya penerima; selain itu 403 `ADDRESSEE_REQUIRED`. */
    @POST("v1/friends/{id}/respond")
    suspend fun respond(@Path("id") friendshipId: String, @Body body: FriendRespondBody): JsonObject

    @DELETE("v1/friends/{id}")
    suspend fun delete(@Path("id") friendshipId: String): JsonObject

    /** Pengguna yang diblokir pemanggil, terbaru dulu. */
    @GET("v1/blocks")
    suspend fun blocks(): UsersEnvelope

    /** Juga menghapus pertemanan dan permintaannya. Aman diulang. */
    @PUT("v1/blocks/{userId}")
    suspend fun block(@Path("userId") userId: String): JsonObject

    @DELETE("v1/blocks/{userId}")
    suspend fun unblock(@Path("userId") userId: String): JsonObject
}

interface ReportApi {
    @POST("v1/reports")
    suspend fun report(@Body body: ReportRequest): JsonObject
}
