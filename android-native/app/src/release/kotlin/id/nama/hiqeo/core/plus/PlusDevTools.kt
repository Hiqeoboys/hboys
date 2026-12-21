package id.nama.hiqeo.core.plus

import java.time.Duration
import java.time.Instant

/**
 * Padanan release dari `src/debug/.../PlusDevTools.kt`: tanpa seed, tanpa kunci dev, tanpa penerbit token.
 * Verifier hanya memakai `PLUS_PUBLIC_KEY`; bila kosong, semua token ditolak.
 */
object PlusDevTools {
    val fallbackPublicKey: String? = null

    const val canIssueTestToken: Boolean = false

    @Suppress("UNUSED_PARAMETER", "FunctionOnlyReturningConstant")
    fun issueTestToken(subject: String, planId: String, issuedAt: Instant, duration: Duration?): String? = null
}
