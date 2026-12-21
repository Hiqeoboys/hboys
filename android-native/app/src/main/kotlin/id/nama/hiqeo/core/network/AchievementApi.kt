package id.nama.hiqeo.core.network

import id.nama.hiqeo.core.network.dto.AchievementSyncRequest
import id.nama.hiqeo.core.network.dto.AchievementSyncResponse
import id.nama.hiqeo.core.network.dto.PinsRequest
import id.nama.hiqeo.core.network.dto.UserAchievementsDto
import kotlinx.serialization.json.JsonObject
import retrofit2.http.Body
import retrofit2.http.GET
import retrofit2.http.PATCH
import retrofit2.http.POST
import retrofit2.http.Path

// Backend melayani prefiks /api dan /v1 untuk rute yang sama; native memakai /v1 seperti endpoint lain.
interface AchievementApi {
    /** 400 `INVALID_ACHIEVEMENTS_PAYLOAD`. */
    @POST("v1/achievements/sync")
    suspend fun sync(@Body body: AchievementSyncRequest): AchievementSyncResponse

    /** Maks 3; 400 `BADGE_NOT_UNLOCKED` bila lencana belum ada di server. */
    @PATCH("v1/achievements/pins")
    suspend fun pins(@Body body: PinsRequest): JsonObject

    @GET("v1/users/{userId}/achievements")
    suspend fun userAchievements(@Path("userId") userId: String): UserAchievementsDto
}
