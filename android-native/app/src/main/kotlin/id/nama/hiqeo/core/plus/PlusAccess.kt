package id.nama.hiqeo.core.plus

import java.time.Duration
import java.time.Instant
import java.time.OffsetDateTime
import java.time.format.DateTimeParseException
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.intOrNull

// Port 1:1 plus_entitlement.dart (EntitlementPayload, PlusAccess, evaluatePlusAccess). Daftar paket memakai set server
// dari PlusEligibility.kt, bukan daftar Flutter.

/** Masa tenggang setelah kedaluwarsa. Server mengirim `graceDays: 3` dan Flutter meng-clamp ke 3..3, jadi tetap. */
const val PLUS_GRACE_DAYS = 3L

/** Isi token entitlement yang tanda tangannya sudah sah. [expiresAt] null berarti seumur hidup. */
data class EntitlementPayload(val subject: String, val planId: String, val issuedAt: Instant, val expiresAt: Instant?) {
    companion object {
        const val CURRENT_VERSION = 1

        /** Null bila payload tidak lengkap, versinya tidak dikenal, atau `exp` sebelum `iat`. */
        fun parse(element: JsonElement): EntitlementPayload? {
            val obj = element as? JsonObject ?: return null
            val version = obj["v"] as? JsonPrimitive ?: return null
            if (version.isString || version.intOrNull != CURRENT_VERSION) return null
            val subject = obj.text("sub")?.takeIf { it.isNotBlank() } ?: return null
            val planId = obj.text("plan")?.takeIf { it.isNotBlank() } ?: return null
            val issuedAt = obj.text("iat")?.let(::parseInstant) ?: return null
            val rawExp = obj["exp"]
            val expiresAt = if (rawExp == null || rawExp is JsonNull) null else obj.text("exp")?.let(::parseInstant) ?: return null
            if (expiresAt != null && expiresAt.isBefore(issuedAt)) return null
            return EntitlementPayload(subject, planId, issuedAt, expiresAt)
        }

        private fun JsonObject.text(key: String): String? = (this[key] as? JsonPrimitive)?.takeIf { it.isString }?.content

        private fun parseInstant(raw: String): Instant? = try {
            Instant.parse(raw)
        } catch (_: DateTimeParseException) {
            try {
                OffsetDateTime.parse(raw).toInstant()
            } catch (_: DateTimeParseException) {
                null
            }
        }
    }
}

enum class PlusAccessState { Free, Active, Grace, Expired }

/**
 * Status Plus pada satu titik waktu. Selama [PlusAccessState.Grace] fitur klien (peta offline, cuaca) tetap terbuka.
 * Fitur sosial dan leaderboard langsung terkunci begitu masa aktif berakhir, sama seperti server.
 */
data class PlusAccess(
    val state: PlusAccessState,
    val planId: String? = null,
    val issuedAt: Instant? = null,
    val expiresAt: Instant? = null,
    val graceEndsAt: Instant? = null,
    val lifetime: Boolean = false,
) {
    val hasPlus: Boolean get() = state == PlusAccessState.Active || state == PlusAccessState.Grace
    val isGrace: Boolean get() = state == PlusAccessState.Grace
    val hasFullSocialAccess: Boolean get() = state == PlusAccessState.Active && normalizePlanId(planId) in SOCIAL_PLANS

    /** Analitik lanjutan dan Rekap tahunan: paket yang sama dengan sosial, tetapi tetap terbuka selama masa tenggang. */
    val hasFullPlanIncludingGrace: Boolean get() = hasPlus && normalizePlanId(planId) in SOCIAL_PLANS

    companion object {
        val FREE = PlusAccess(PlusAccessState.Free)
    }
}

fun isLifetimePlan(planId: String?): Boolean = normalizePlanId(planId) in LIFETIME_PLANS

/** Status murni dari payload dan waktu; tanpa jaringan. */
fun evaluatePlusAccess(payload: EntitlementPayload?, now: Instant, graceDays: Long = PLUS_GRACE_DAYS): PlusAccess {
    payload ?: return PlusAccess.FREE
    val expiresAt = payload.expiresAt
    if (expiresAt == null || isLifetimePlan(payload.planId)) {
        return PlusAccess(PlusAccessState.Active, payload.planId, payload.issuedAt, lifetime = true)
    }
    val graceEndsAt = expiresAt.plus(Duration.ofDays(graceDays))
    val state = when {
        now.isBefore(expiresAt) -> PlusAccessState.Active
        now.isBefore(graceEndsAt) -> PlusAccessState.Grace
        else -> PlusAccessState.Expired
    }
    return PlusAccess(state, payload.planId, payload.issuedAt, expiresAt, graceEndsAt)
}

/**
 * Status dari profil akun (`is_plus`, `plus_plan_id`, `plus_expires_at`). Paket yang tidak dikenal server berarti gratis,
 * sama seperti `isActivePlus`. `is_plus` false dengan jejak paket lama berarti kedaluwarsa (tanpa tenggang: dicabut).
 */
fun evaluateAccountPlus(isPlus: Boolean, planId: String?, expiresAt: String?, now: Instant): PlusAccess {
    val plan = normalizePlanId(planId)
    if (plan == "free" || plan !in KNOWN_PLUS_PLANS) return PlusAccess.FREE
    if (!isPlus) return PlusAccess(PlusAccessState.Expired, plan)
    if (plan in LIFETIME_PLANS || expiresAt.isNullOrBlank()) return PlusAccess(PlusAccessState.Active, plan, lifetime = true)
    val exp = runCatching { Instant.parse(expiresAt) }.getOrNull() ?: runCatching { OffsetDateTime.parse(expiresAt).toInstant() }.getOrNull()
        ?: return PlusAccess(PlusAccessState.Expired, plan)
    // iat tidak diketahui dari profil; hanya dipakai untuk tampilan, jadi diisi saat kedaluwarsa.
    return evaluatePlusAccess(EntitlementPayload("account", plan, exp, exp), now)
}

private fun PlusAccessState.priority(): Int = when (this) {
    PlusAccessState.Active -> 3
    PlusAccessState.Grace -> 2
    PlusAccessState.Expired -> 1
    PlusAccessState.Free -> 0
}

/** Aturan gabungan PlusController Flutter: status lebih tinggi menang; seri dimenangkan akun bila lifetime atau sosial penuh. */
fun mergePlusAccess(account: PlusAccess, token: PlusAccess): PlusAccess {
    val a = account.state.priority()
    val t = token.state.priority()
    val accountWins = a > t || (a == t && (account.lifetime || (account.hasFullSocialAccess && !token.hasFullSocialAccess)))
    return if (accountWins) account else token
}
