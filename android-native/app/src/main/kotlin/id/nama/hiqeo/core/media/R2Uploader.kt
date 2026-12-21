package id.nama.hiqeo.core.media

import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.BareHttpClient
import id.nama.hiqeo.core.network.MediaApi
import id.nama.hiqeo.core.network.apiCall
import id.nama.hiqeo.core.network.dto.PresignRequest
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

/**
 * Unggah ke R2 lewat URL PUT bertanda tangan dari `POST /v1/media/presign` (klien ber-token).
 * PUT memakai klien bersih: header `Authorization` Hiqeo akan merusak signature R2, dan token tidak boleh keluar
 * dari backend. Content-Type, Cache-Control, dan Content-Length ikut ditandatangani, jadi dikirim persis.
 * PUT tidak diulang: URL hidup 180 detik dan ulangan dilakukan pengguna.
 */
@Singleton
class R2Uploader @Inject constructor(
    private val api: MediaApi,
    @param:BareHttpClient private val bare: OkHttpClient,
    private val json: Json,
) {
    /** Mengembalikan URL publik https berkas. */
    suspend fun upload(kind: String, bytes: ByteArray, contentType: String, communityId: String? = null): String {
        val grant = apiCall(json) { api.presign(PresignRequest(kind, contentType, bytes.size.toLong(), communityId)) }
        val publicUrl = grant.publicUrl?.takeIf { it.startsWith("https://") && !it.contains("X-Amz-", ignoreCase = true) }
            ?: throw ApiException(0, "INVALID_PUBLIC_URL", "URL publik media tidak valid.")
        val url = grant.uploadUrl.toHttpUrlOrNull()?.takeIf { it.isHttps }
            ?: throw ApiException(0, "INVALID_UPLOAD_URL", "Izin unggah media tidak valid.")
        // Content-Type body menimpa header; string presign dipakai apa adanya (byte array tidak diberi charset).
        val type = grant.headers.entries.firstOrNull { it.key.equals("Content-Type", true) }?.value ?: contentType
        val request = Request.Builder().url(url).put(bytes.toRequestBody(type.toMediaType())).apply {
            grant.headers.forEach { (name, value) -> if (!name.equals("Content-Type", true)) header(name, value) }
        }.build()
        apiCall(json) {
            withContext(Dispatchers.IO) {
                bare.newCall(request).execute().use { response ->
                    if (!response.isSuccessful) throw ApiException(response.code, "R2_UPLOAD_FAILED", "Unggah media gagal (HTTP ${response.code}).")
                }
            }
        }
        return publicUrl
    }
}
