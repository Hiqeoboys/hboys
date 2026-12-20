package id.nama.hiqeo.core.network

import kotlinx.serialization.json.JsonObject
import okhttp3.ResponseBody
import retrofit2.Response
import retrofit2.http.GET
import retrofit2.http.Header
import retrofit2.http.Headers
import retrofit2.http.Path
import retrofit2.http.Streaming

/** Endpoint katalog publik: tanpa token. */
interface CatalogApi {
    /** `{trails: [baris mountain_trail_guides], cached}`. */
    @Headers(NO_AUTH)
    @GET("v1/catalog/mountains")
    suspend fun mountains(): JsonObject

    /** Teks GPX, ETag `"<checksum>"`, 304 bila [etag] cocok, 404 `GPX_NOT_FOUND`. */
    @Streaming
    @Headers(NO_AUTH)
    @GET("v1/catalog/gpx/{trailId}")
    suspend fun gpx(@Path("trailId") trailId: String, @Header("If-None-Match") etag: String?): Response<ResponseBody>
}
