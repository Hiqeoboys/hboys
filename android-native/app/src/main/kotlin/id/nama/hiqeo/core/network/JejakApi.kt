package id.nama.hiqeo.core.network

import id.nama.hiqeo.core.network.dto.CreateJejakBody
import id.nama.hiqeo.core.network.dto.JejakCommentBody
import id.nama.hiqeo.core.network.dto.JejakCommentEnvelope
import id.nama.hiqeo.core.network.dto.JejakCommentHiddenBody
import id.nama.hiqeo.core.network.dto.JejakCommentsEnvelope
import id.nama.hiqeo.core.network.dto.JejakPageDto
import id.nama.hiqeo.core.network.dto.JejakReportBody
import kotlinx.serialization.json.JsonObject
import retrofit2.http.Body
import retrofit2.http.DELETE
import retrofit2.http.GET
import retrofit2.http.POST
import retrofit2.http.PUT
import retrofit2.http.Path
import retrofit2.http.Query

/** Server tidak mencegah Jejak atau komentar ganda, jadi dibuat dengan `withoutSilentRetry()`. */
interface JejakApi {
    @GET("v1/jejak/feed")
    suspend fun feed(@Query("cursor") cursor: String? = null, @Query("limit") limit: Int = PAGE_SIZE): JejakPageDto

    /** 404 `PROFILE_NOT_FOUND`; 404 tanpa kode berarti server belum punya endpoint ini. */
    @GET("v1/profiles/{userId}/jejak")
    suspend fun byUser(@Path("userId") userId: String, @Query("cursor") cursor: String? = null, @Query("limit") limit: Int = PAGE_SIZE): JejakPageDto

    /** 403 `HIQEO_PLUS_REQUIRED` bila ada foto tanpa Plus aktif, 403 `INVALID_HIKE_SESSION_OWNERSHIP` bila sesinya belum ada di server. */
    @POST("v1/jejak/posts")
    suspend fun create(@Body body: CreateJejakBody): JsonObject

    @DELETE("v1/jejak/posts/{id}")
    suspend fun delete(@Path("id") postId: String): JsonObject

    @POST("v1/jejak/posts/{id}/like")
    suspend fun like(@Path("id") postId: String): JsonObject

    @DELETE("v1/jejak/posts/{id}/like")
    suspend fun unlike(@Path("id") postId: String): JsonObject

    /** Jejak yang dilaporkan tidak lagi dikirim ke pelapornya. */
    @POST("v1/jejak/posts/{id}/report")
    suspend fun report(@Path("id") postId: String, @Body body: JejakReportBody): JsonObject

    /** Halaman terbaru, diurutkan dari yang lama ke yang baru. [before]: `created_at` komentar terlama yang sudah ada. */
    @GET("v1/jejak/posts/{id}/comments")
    suspend fun comments(@Path("id") postId: String, @Query("before") before: String? = null, @Query("limit") limit: Int = COMMENT_PAGE_SIZE): JejakCommentsEnvelope

    /** 429 `JEJAK_COMMENT_RATE_LIMITED` setelah 30 komentar dalam 10 menit. */
    @POST("v1/jejak/posts/{id}/comments")
    suspend fun comment(@Path("id") postId: String, @Body body: JejakCommentBody): JejakCommentEnvelope

    /** Hanya penulis komentar. */
    @DELETE("v1/jejak/posts/{id}/comments/{commentId}")
    suspend fun deleteComment(@Path("id") postId: String, @Path("commentId") commentId: String): JsonObject

    /** Hanya pemilik Jejak. */
    @PUT("v1/jejak/posts/{id}/comments/{commentId}/hidden")
    suspend fun setCommentHidden(@Path("id") postId: String, @Path("commentId") commentId: String, @Body body: JejakCommentHiddenBody): JsonObject

    companion object {
        const val PAGE_SIZE = 20
        const val COMMENT_PAGE_SIZE = 25
    }
}
