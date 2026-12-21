package id.nama.hiqeo.core.plus

import com.google.crypto.tink.subtle.Ed25519Verify
import java.security.GeneralSecurityException
import java.util.Base64
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json

/**
 * Verifikasi offline token entitlement `payloadB64url.signatureB64url` (port Ed25519EntitlementVerifier Flutter).
 * Yang ditandatangani adalah byte ASCII segmen payload apa adanya, jadi tidak ada normalisasi JSON.
 *
 * Konstruktor `Ed25519Verify(byte[])` Tink memakai implementasi Java murni (tanpa JCE `KeyFactory("Ed25519")` yang baru
 * ada di API 33), jadi aman di minSdk 26. Kunci kosong atau rusak berarti semua token ditolak.
 */
class EntitlementVerifier(publicKeyBase64Url: String) {
    private val verifier: Ed25519Verify? = publicKeyBase64Url.trim().takeIf { it.isNotEmpty() }?.let {
        try {
            Ed25519Verify(decodeBase64Url(it))
        } catch (_: IllegalArgumentException) {
            null
        }
    }

    val isConfigured: Boolean get() = verifier != null

    /** Null bila format, tanda tangan, atau isi token tidak sah. Tidak pernah melempar. */
    fun verify(token: String): EntitlementPayload? {
        val v = verifier ?: return null
        val parts = token.trim().split('.')
        if (parts.size != 2 || parts[0].isEmpty() || parts[1].isEmpty()) return null
        return try {
            v.verify(decodeBase64Url(parts[1]), parts[0].toByteArray(Charsets.US_ASCII))
            EntitlementPayload.parse(Json.parseToJsonElement(decodeBase64Url(parts[0]).decodeToString()))
        } catch (_: GeneralSecurityException) {
            null
        } catch (_: IllegalArgumentException) {
            null // base64 rusak
        } catch (_: SerializationException) {
            null
        }
    }

    companion object {
        /** Menerima base64url dengan atau tanpa padding `=`, seperti `base64Url.normalize` Dart. */
        fun decodeBase64Url(value: String): ByteArray = Base64.getUrlDecoder().decode(value.trimEnd('='))

        fun encodeBase64Url(bytes: ByteArray): String = Base64.getUrlEncoder().withoutPadding().encodeToString(bytes)
    }
}
