package id.nama.hiqeo.core.network

import id.nama.hiqeo.core.network.dto.StravaActivitiesResponse
import id.nama.hiqeo.core.network.dto.StravaImportRequest
import id.nama.hiqeo.core.network.dto.StravaImportResponse
import id.nama.hiqeo.core.network.dto.StravaOAuthStartResponse
import id.nama.hiqeo.core.network.dto.StravaStatusDto
import retrofit2.Response
import retrofit2.http.Body
import retrofit2.http.GET
import retrofit2.http.Headers
import retrofit2.http.POST
import retrofit2.http.Path

interface StravaApi {
    @GET("v1/strava/status")
    suspend fun status(): StravaStatusDto

    /** 503 berarti OAuth Strava belum dikonfigurasi di server, jadi jangan diulang otomatis. */
    @Headers(NO_RETRY)
    @GET("v1/strava/oauth/start")
    suspend fun oauthStart(): StravaOAuthStartResponse

    @Headers(NO_RETRY)
    @GET("v1/strava/activities")
    suspend fun activities(): StravaActivitiesResponse

    /** POST tidak pernah diulang oleh [RetryInterceptor]; [Response] mempertahankan body kuota 403. */
    @POST("v1/strava/import")
    suspend fun importFile(@Body body: StravaImportRequest): Response<StravaImportResponse>

    @POST("v1/strava/activities/{id}/import")
    suspend fun importActivity(@Path("id") activityId: String): Response<StravaImportResponse>
}
