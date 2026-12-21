package id.nama.hiqeo.core.network

import kotlinx.serialization.json.JsonObject
import retrofit2.http.Body
import retrofit2.http.GET
import retrofit2.http.POST

interface HikeApi {
    /** Satu sesi (skema zod `.strict()` hikeSessionSchema). `{ok, synced: [{id, leaderboard_eligible}]}`. Idempoten per id. */
    @POST("v1/hikes/sync")
    suspend fun sync(@Body session: JsonObject): JsonObject

    /** `{items: [...]}`, maks 200 sesi terbaru tanpa paginasi; membawa `route_polyline_b64`, tanpa `route_points`. */
    @GET("v1/hikes")
    suspend fun list(): JsonObject
}
