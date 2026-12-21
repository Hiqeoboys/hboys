package id.nama.hiqeo.core.network

import id.nama.hiqeo.core.network.dto.CommunitiesEnvelope
import id.nama.hiqeo.core.network.dto.CommunityEnvelope
import id.nama.hiqeo.core.network.dto.CreateCommunityRequest
import id.nama.hiqeo.core.network.dto.FirstEntryResponse
import id.nama.hiqeo.core.network.dto.LatestUnreadEnvelope
import id.nama.hiqeo.core.network.dto.MembersEnvelope
import id.nama.hiqeo.core.network.dto.MessageEnvelope
import id.nama.hiqeo.core.network.dto.MessagesEnvelope
import id.nama.hiqeo.core.network.dto.MuteRequest
import id.nama.hiqeo.core.network.dto.MutesEnvelope
import id.nama.hiqeo.core.network.dto.NotificationsEnvelope
import id.nama.hiqeo.core.network.dto.ReadRequest
import id.nama.hiqeo.core.network.dto.SendMessageRequest
import id.nama.hiqeo.core.network.dto.UpdateCommunityRequest
import kotlinx.serialization.json.JsonObject
import retrofit2.http.Body
import retrofit2.http.DELETE
import retrofit2.http.GET
import retrofit2.http.PATCH
import retrofit2.http.POST
import retrofit2.http.PUT
import retrofit2.http.Path
import retrofit2.http.Query

interface CommunityApi {
    @GET("v1/communities")
    suspend fun list(): CommunitiesEnvelope

    /** Plus sosial penuh (403 `HIQEO_PLUS_SOCIAL_REQUIRED`). */
    @POST("v1/communities")
    suspend fun create(@Body body: CreateCommunityRequest): CommunityEnvelope

    /** Owner saja (403 `OWNER_REQUIRED`). */
    @PATCH("v1/communities/{id}")
    suspend fun update(@Path("id") id: String, @Body body: UpdateCommunityRequest): CommunityEnvelope

    @DELETE("v1/communities/{id}")
    suspend fun delete(@Path("id") id: String): JsonObject

    @POST("v1/communities/{id}/join")
    suspend fun join(@Path("id") id: String): JsonObject

    @POST("v1/communities/{id}/leave")
    suspend fun leave(@Path("id") id: String): JsonObject

    @GET("v1/communities/{id}/members")
    suspend fun members(@Path("id") id: String): MembersEnvelope

    /** Mencatat kunjungan ruang; riwayat pesan dipotong di `first_entered_at`. */
    @POST("v1/communities/{id}/first-entry")
    suspend fun firstEntry(@Path("id") id: String): FirstEntryResponse

    @GET("v1/communities/{id}/messages")
    suspend fun messages(@Path("id") id: String, @Query("before") before: String?, @Query("limit") limit: Int): MessagesEnvelope

    /** Plus sosial penuh + anggota (403 `COMMUNITY_MEMBERSHIP_REQUIRED`). POST tidak pernah diulang otomatis. */
    @POST("v1/communities/{id}/messages")
    suspend fun send(@Path("id") id: String, @Body body: SendMessageRequest): MessageEnvelope

    /** Pengirim atau owner (403 `FORBIDDEN_DELETE`); soft delete. */
    @DELETE("v1/communities/messages/{messageId}")
    suspend fun deleteMessage(@Path("messageId") messageId: String): JsonObject

    @GET("v1/communities/latest-unread")
    suspend fun latestUnread(): LatestUnreadEnvelope

    @POST("v1/communities/{id}/read")
    suspend fun read(@Path("id") id: String, @Body body: ReadRequest): JsonObject
}

interface MuteApi {
    @GET("v1/mutes")
    suspend fun list(): MutesEnvelope

    /** Idempoten, jadi boleh diulang RetryInterceptor (PUT). */
    @PUT("v1/mutes")
    suspend fun put(@Body body: MuteRequest): JsonObject
}

interface NotificationApi {
    @GET("v1/notifications")
    suspend fun list(@Query("limit") limit: Int = 100): NotificationsEnvelope

    @POST("v1/notifications/{id}/read")
    suspend fun read(@Path("id") id: String): JsonObject

    @POST("v1/notifications/read-all")
    suspend fun readAll(): JsonObject
}
