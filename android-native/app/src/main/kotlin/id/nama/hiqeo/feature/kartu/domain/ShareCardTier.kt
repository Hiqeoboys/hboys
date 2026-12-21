package id.nama.hiqeo.feature.kartu.domain

import id.nama.hiqeo.core.plus.PlusAccess
import id.nama.hiqeo.core.plus.SOCIAL_PLANS
import id.nama.hiqeo.core.plus.isLifetimePlan
import id.nama.hiqeo.core.plus.normalizePlanId

// Port share_card_config.dart (ShareCardAccountTier, PresetBrandingPolicy, resolveShareCardAccountTier).
// Subset K15: 4 preset (1 per kebijakan logo) supaya seluruh jalur branding teruji.

enum class ShareCardAccountTier {
    Anon,
    Free,
    Starter,
    Student,
    Annual,
}

enum class PresetBrandingPolicy {
    SignatureAlways,
    StarterAndFree,
    FreeOnly,
    None,
}

fun PresetBrandingPolicy.shouldShowBranding(tier: ShareCardAccountTier): Boolean = when (this) {
    PresetBrandingPolicy.SignatureAlways -> true
    PresetBrandingPolicy.StarterAndFree -> tier == ShareCardAccountTier.Anon ||
        tier == ShareCardAccountTier.Free ||
        tier == ShareCardAccountTier.Starter
    PresetBrandingPolicy.FreeOnly -> tier == ShareCardAccountTier.Anon || tier == ShareCardAccountTier.Free
    PresetBrandingPolicy.None -> false
}

enum class KartuPreset(
    val title: String,
    val subtitle: String,
    val brandingPolicy: PresetBrandingPolicy,
) {
    VerticalIndex("Vertical Index", "Indeks editorial & rute", PresetBrandingPolicy.SignatureAlways),
    RouteSilhouette("Route Silhouette", "Siluet rute & telemetri", PresetBrandingPolicy.StarterAndFree),
    GiantMetric("Giant Metric", "Angka jarak utama", PresetBrandingPolicy.FreeOnly),
    MattePrint("Matte Print", "Bingkai matte 0 derajat", PresetBrandingPolicy.None),
}

fun shouldShowHiqeoBranding(preset: KartuPreset, tier: ShareCardAccountTier): Boolean =
    preset.brandingPolicy.shouldShowBranding(tier)

private val STARTER_PLAN_IDS = setOf(
    "trip_pass_3d",
    "starter",
    "plus_starter",
    "single",
    "single_hike",
    "one_time",
    "ticket",
    "1x",
    "monthly_starter",
)

private val STUDENT_PLAN_IDS = setOf(
    "student_annual",
    "student_yearly",
    "student_monthly",
    "student_alam",
    "mahasiswa",
    "mahasiswa_tahunan",
    "student",
    "pelajar",
    "pelajar_tahunan",
    "plus_student",
    "plus_student_annual",
    "plus_student_yearly",
    "hiqeo_plus_student",
)

/**
 * Menyelesaikan tier branding Kartu dari [PlusAccess] aktif.
 * Anonim -> Anon; gratis/kedaluwarsa -> Free; starter -> Starter; pelajar -> Student; tahunan/lifetime -> Annual.
 */
fun resolveShareCardAccountTier(
    access: PlusAccess?,
    isAuthenticated: Boolean = true,
): ShareCardAccountTier {
    if (!isAuthenticated) return ShareCardAccountTier.Anon
    if (access == null || !access.hasPlus) return ShareCardAccountTier.Free
    val normalized = normalizePlanId(access.planId)
    if (normalized == "free") return ShareCardAccountTier.Free
    if (access.lifetime || isLifetimePlan(normalized)) return ShareCardAccountTier.Annual
    if (normalized in STUDENT_PLAN_IDS) return ShareCardAccountTier.Student
    if (normalized in STARTER_PLAN_IDS) return ShareCardAccountTier.Starter
    if (normalized in SOCIAL_PLANS) return ShareCardAccountTier.Annual
    return ShareCardAccountTier.Starter
}
