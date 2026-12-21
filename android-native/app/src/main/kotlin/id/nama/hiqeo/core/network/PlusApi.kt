package id.nama.hiqeo.core.network

import kotlinx.serialization.json.JsonObject
import retrofit2.http.GET
import retrofit2.http.Headers
import retrofit2.http.Query

interface PlusApi {
    /** Publik: `{version, graceDays, plans: [{id, title, priceIdr, durationDays}]}`. */
    @Headers(NO_AUTH)
    @GET("v1/plus/config")
    suspend fun config(): JsonObject
}

interface LeaderboardApi {
    /** Butuh token. `category`: mountains|distance|elevation; `period`: weekly|monthly|yearly|all. */
    @GET("v1/leaderboard")
    suspend fun leaderboard(@Query("category") category: String, @Query("period") period: String): JsonObject
}
