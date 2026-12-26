package id.nama.hiqeo.core.plus

import java.time.Instant

// Port dari backend/src/utils/plus.ts (isActivePlus, hasFullPlusSocial). Hanya untuk menyembunyikan tombol di UI:
// server tetap yang memutuskan (403 HIQEO_PLUS_SOCIAL_REQUIRED). Daftar Flutter (PlusAccess.isFullSocialPlan) berbeda,
// misalnya `monthly` dan `student_monthly`, dan sengaja tidak dipakai karena server menolaknya.

internal val LIFETIME_PLANS = setOf(
    "lifetime", "founding", "founder", "ultima", "plus_ultima", "plus_founding", "lifetime_ultima", "hiqeo_plus_ultima", "hiqeo_plus_lifetime",
)

internal val STUDENT_PLANS = setOf(
    "student", "student_annual", "student_yearly", "student_alam", "mahasiswa", "mahasiswa_tahunan", "pelajar", "pelajar_tahunan",
    "plus_student", "plus_student_annual", "plus_student_yearly", "hiqeo_plus_student",
)

internal val ANNUAL_PLANS = setOf("annual", "tahunan", "yearly", "plus_annual", "plus_yearly", "hiqeo_plus_annual")

internal val SOCIAL_PLANS = STUDENT_PLANS + ANNUAL_PLANS + LIFETIME_PLANS

internal val KNOWN_PLUS_PLANS = SOCIAL_PLANS + setOf(
    "starter", "trip_pass_3d", "plus_starter", "single", "single_hike", "one_time", "ticket", "1x", "alam_monthly", "monthly", "monthly_starter",
)

fun normalizePlanId(planId: String?): String = planId?.trim()?.lowercase()?.ifEmpty { null } ?: "free"

/** Plus aktif: paket dikenal, lifetime tidak pernah kedaluwarsa, selain itu `expiresAt` kosong atau di masa depan. */
fun isActivePlus(isPlus: Boolean?, planId: String?, expiresAt: String?, now: Instant = Instant.now()): Boolean {
    if (isPlus != true) return false
    val plan = normalizePlanId(planId)
    if (plan == "free" || plan !in KNOWN_PLUS_PLANS) return false
    if (plan in LIFETIME_PLANS || expiresAt.isNullOrEmpty()) return true
    val expires = runCatching { Instant.parse(expiresAt) }.getOrNull() ?: return false
    return expires.isAfter(now)
}

/** Fitur sosial penuh (buat komunitas, kirim pesan, minta pertemanan, unggah media komunitas). */
fun hasFullPlusSocial(isPlus: Boolean?, planId: String?, expiresAt: String?, now: Instant = Instant.now()): Boolean =
    isActivePlus(isPlus, planId, expiresAt, now) && normalizePlanId(planId) in SOCIAL_PLANS

/** 403 gerbang Plus dari server (kirim pesan, buat komunitas, unggah media komunitas, minta pertemanan). */
val id.nama.hiqeo.core.network.ApiException.requiresPlusSocial: Boolean
    get() = statusCode == 403 && code == "HIQEO_PLUS_SOCIAL_REQUIRED"
