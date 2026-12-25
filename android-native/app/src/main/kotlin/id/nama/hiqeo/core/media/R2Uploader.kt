package id.nama.hiqeo.core.media

import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.BareHttpClient
import id.nama.hiqeo.core.network.MediaApi
import id.nama.hiqeo.core.network.apiCall
import id.nama.hiqeo.core.network.dto.PresignRequest
import id.nama.hiqeo.core.network.dto.PresignResponse
import java.io.File
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody
import okhttp3.RequestBody.Companion.asRequestBody
import okhttp3.RequestBody.Companion.toRequestBody

/** Berkas publik yang sudah terunggah; [objectKey] diminta endpoint yang memeriksa kepemilikan media (Jejak). */
class UploadedMedia(val objectKey: String, val publicUrl: String)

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
    suspend fun upload(kind: String, bytes: ByteArray, contentType: String, communityId: String? = null): String =
        put(kind, contentType, bytes.size.toLong(), communityId) { bytes.toRequestBody(it) }.publicUrl

    suspend fun uploadMedia(kind: String, bytes: ByteArray, contentType: String): UploadedMedia =
        put(kind, contentType, bytes.size.toLong(), communityId = null) { bytes.toRequestBody(it) }

    /** Video chat (sampai 25 MiB) dialirkan dari berkas, tidak dimuat ke memori. */
    suspend fun upload(kind: String, file: File, contentType: String, communityId: String? = null): String =
        put(kind, contentType, file.length(), communityId) { file.asRequestBody(it) }.publicUrl

    private suspend fun put(kind: String, contentType: String, size: Long, communityId: String?, body: (MediaType) -> RequestBody): UploadedMedia {
        val grant = apiCall(json) { api.presign(PresignRequest(kind, contentType, size, communityId)) }
        val publicUrl = grant.publicUrl?.takeIf { it.startsWith("https://") && !it.contains("X-Amz-", ignoreCase = true) }
            ?: throw ApiException(0, "INVALID_PUBLIC_URL", "URL publik media tidak valid.")
        put(grant, contentType, body)
        return UploadedMedia(grant.objectKey, publicUrl)
    }

    /** Bucket privat (kartu pelajar): izinnya berasal dari endpoint lain dan hasilnya `objectKey`, bukan URL publik. */
    suspend fun uploadPrivate(grant: PresignResponse, bytes: ByteArray, contentType: String): String {
        put(grant, contentType) { bytes.toRequestBody(it) }
        return grant.objectKey
    }

    private suspend fun put(grant: PresignResponse, contentType: String, body: (MediaType) -> RequestBody) {
        val url = grant.uploadUrl.toHttpUrlOrNull()?.takeIf { it.isHttps }
            ?: throw ApiException(0, "INVALID_UPLOAD_URL", "Izin unggah media tidak valid.")
        // Content-Type body menimpa header; string presign dipakai apa adanya (byte array tidak diberi charset).
        val type = grant.headers.entries.firstOrNull { it.key.equals("Content-Type", true) }?.value ?: contentType
        val request = Request.Builder().url(url).put(body(type.toMediaType())).apply {
            grant.headers.forEach { (name, value) -> if (!name.equals("Content-Type", true)) header(name, value) }
        }.build()
        apiCall(json) {
            withContext(Dispatchers.IO) {
                bare.newCall(request).execute().use { response ->
                    if (!response.isSuccessful) throw ApiException(response.code, "R2_UPLOAD_FAILED", "Unggah media gagal (HTTP ${response.code}).")
                }
            }
        }
    }
}
