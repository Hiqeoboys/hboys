package id.nama.hiqeo.core.network

import id.nama.hiqeo.core.network.dto.BackupListResponse
import id.nama.hiqeo.core.network.dto.PutBackupRequest
import id.nama.hiqeo.core.network.dto.PutBackupResponse
import retrofit2.http.Body
import retrofit2.http.GET
import retrofit2.http.Headers
import retrofit2.http.PUT
import retrofit2.http.Path

interface BackupApi {
    @GET("v1/backups/sessions")
    suspend fun list(): BackupListResponse

    /** Opt-out retry eksplisit: mutasi backup tidak boleh diulang otomatis oleh [RetryInterceptor]. */
    @Headers(NO_RETRY)
    @PUT("v1/backups/sessions/{sessionId}")
    suspend fun put(
        @Path("sessionId") sessionId: String,
        @Body body: PutBackupRequest,
    ): PutBackupResponse
}
