package id.nama.hiqeo.core.network

import id.nama.hiqeo.core.network.dto.PresignRequest
import id.nama.hiqeo.core.network.dto.PresignResponse
import retrofit2.http.Body
import retrofit2.http.POST

interface MediaApi {
    /** 400 `INVALID_CONTENT_TYPE`/`FILE_TOO_LARGE`, 403 Plus untuk `community-media`/`jejak-media`. */
    @POST("v1/media/presign")
    suspend fun presign(@Body body: PresignRequest): PresignResponse
}
