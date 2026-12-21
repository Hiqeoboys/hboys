package id.nama.hiqeo.core.plus

import com.google.crypto.tink.subtle.Ed25519Sign
import java.time.Duration
import java.time.Instant
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/**
 * HANYA build debug (source set `src/debug`). Padanan release ada di `src/release` dan tidak membawa seed.
 *
 * Kunci pengembangan dari Flutter (`DevelopmentPlusKeys`): seed 0x00..0x1f. Bukan rahasia produksi dan tidak pernah
 * dipakai untuk hak akses nyata. Token uji hanya membuka gerbang klien; server tetap menolak (403) fitur bergerbang.
 */
object PlusDevTools {
    private const val SEED_BASE64_URL = "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8="
    const val PUBLIC_KEY_BASE64_URL = "A6EHv_POEL4dcN0Y50vAmWfk1jCbpQ1fHdyGZBJVMbg="

    /** Dipakai bila `PLUS_PUBLIC_KEY` kosong. */
    val fallbackPublicKey: String? = PUBLIC_KEY_BASE64_URL

    const val canIssueTestToken: Boolean = true

    /** Port DevEntitlementIssuer Flutter: payload `{v, sub, plan, iat, exp}` lalu tanda tangan atas segmen ASCII-nya. */
    fun issueTestToken(subject: String, planId: String, issuedAt: Instant, duration: Duration?): String? {
        val payload = JsonObject(
            mapOf(
                "v" to JsonPrimitive(EntitlementPayload.CURRENT_VERSION),
                "sub" to JsonPrimitive(subject),
                "plan" to JsonPrimitive(planId),
                "iat" to JsonPrimitive(issuedAt.toString()),
                "exp" to (duration?.let { JsonPrimitive(issuedAt.plus(it).toString()) } ?: JsonNull),
            ),
        )
        val segment = EntitlementVerifier.encodeBase64Url(payload.toString().encodeToByteArray())
        val signature = Ed25519Sign(EntitlementVerifier.decodeBase64Url(SEED_BASE64_URL)).sign(segment.toByteArray(Charsets.US_ASCII))
        return "$segment.${EntitlementVerifier.encodeBase64Url(signature)}"
    }
}
