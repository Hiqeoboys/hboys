package id.nama.hiqeo.core.network

import id.nama.hiqeo.core.auth.StoredSession
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.dto.RefreshRequest
import id.nama.hiqeo.core.network.dto.TokenPairResponse
import java.io.IOException
import kotlinx.serialization.json.Json
import okhttp3.Authenticator
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import okhttp3.Route

/**
 * Refresh JWT single-flight. Backend memutar refresh token setiap dipakai dan mencabut semua sesi
 * bila token lama dipakai ulang, jadi hanya satu refresh boleh berjalan dan token baru disimpan
 * sebelum lock dilepas.
 *
 * [refreshClient] wajib klien tanpa AuthInterceptor/Authenticator supaya refresh tidak memicu dirinya sendiri.
 */
class TokenAuthenticator(
    private val tokenStore: TokenStore,
    private val refreshClient: OkHttpClient,
    private val refreshUrl: String,
    private val json: Json,
) : Authenticator {
    private val lock = Any()

    override fun authenticate(route: Route?, response: Response): Request? {
        val sentAuth = response.request.header("Authorization") ?: return null
        // Maksimal satu percobaan per request: request ini sudah pernah diulang.
        if (response.priorResponse != null) return null
        // 401 STRAVA_NOT_CONNECTED berasal dari token OAuth Strava, bukan JWT Hiqeo: jangan putar refresh token atau ulangi POST.
        if (runCatching { response.peekBody(4096).string() }.getOrNull()?.contains("STRAVA_NOT_CONNECTED") == true) return null

        synchronized(lock) {
            val current = tokenStore.current() ?: return null
            if (sentAuth != "Bearer ${current.accessToken}") {
                return response.request.withBearer(current.accessToken)
            }
            val rotated = refresh(current) ?: return null
            return response.request.withBearer(rotated.accessToken)
        }
    }

    private fun refresh(current: StoredSession): StoredSession? {
        val body = json.encodeToString(RefreshRequest(current.refreshToken)).toRequestBody(JSON_MEDIA_TYPE)
        val call = refreshClient.newCall(Request.Builder().url(refreshUrl).post(body).build())
        val response = try {
            call.execute()
        } catch (_: IOException) {
            return null // Offline: sesi dipertahankan, request berikutnya mencoba lagi.
        }
        response.use {
            val same = { stored: StoredSession -> stored.refreshToken == current.refreshToken }
            if (it.code == 400 || it.code == 401) {
                tokenStore.replaceBlocking(same) { null }
                return null
            }
            if (!it.isSuccessful) return null
            val pair = try {
                json.decodeFromString<TokenPairResponse>(it.body.string())
            } catch (_: IllegalArgumentException) {
                return null
            }
            val next = StoredSession(pair.accessToken, pair.refreshToken, pair.user ?: current.user)
            return try {
                next.takeIf { tokenStore.replaceBlocking(same) { next } }
            } catch (_: ApiException) {
                next // Gagal ditulis ke disk, tetapi token baru sudah berlaku di memori.
            }
        }
    }

    private fun Request.withBearer(token: String): Request =
        newBuilder().header("Authorization", "Bearer $token").build()

    private companion object {
        val JSON_MEDIA_TYPE = "application/json".toMediaType()
    }
}
