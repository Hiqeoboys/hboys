package id.nama.hiqeo.core.network.dto

import kotlinx.serialization.Serializable

/** `POST /v1/media/presign`. `bytes` wajib persis ukuran body PUT: ikut ditandatangani sebagai Content-Length. */
@Serializable
data class PresignRequest(val kind: String, val contentType: String, val bytes: Long)

/** URL berlaku 180 detik. `headers` (Content-Type, Cache-Control) wajib dikirim persis sama saat PUT. */
@Serializable
data class PresignResponse(
    val uploadUrl: String,
    /** null untuk bucket privat (`student-ktm`, `private-*`). */
    val publicUrl: String? = null,
    val objectKey: String,
    val bucketTier: String? = null,
    val headers: Map<String, String> = emptyMap(),
)
