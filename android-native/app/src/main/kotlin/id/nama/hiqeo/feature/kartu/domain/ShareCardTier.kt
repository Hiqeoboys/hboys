package id.nama.hiqeo.feature.kartu.domain

import id.nama.hiqeo.core.plus.PlusAccess
import id.nama.hiqeo.core.plus.SOCIAL_PLANS
import id.nama.hiqeo.core.plus.isLifetimePlan
import id.nama.hiqeo.core.plus.normalizePlanId

// Port share_card_config.dart (ShareCardAccountTier, PresetBrandingPolicy, resolveShareCardAccountTier).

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

/** Bidang tempat teks preset berdiri; menentukan warna teks bawaan saat latar atau aksen diganti. */
enum class InkOn { Backdrop, Accent, Panel }

/**
 * Preset kartu. [ridge] kosong berarti latar bawaannya tanpa siluet punggungan. Dua yang terakhir adalah kartu pencapaian
 * dan tidak muncul di pemilih preset sesi ([HIKE_PRESETS]).
 */
enum class KartuPreset(
    val title: String,
    val brandingPolicy: PresetBrandingPolicy,
    val defaultSubtitle: String?,
    ink: Long,
    accent: Long,
    val inkOn: InkOn,
    top: Long,
    mid: Long,
    bottom: Long,
    ridge: Long?,
) {
    RouteSilhouette("Siluet rute", PresetBrandingPolicy.StarterAndFree, null, 0xFFFFFFFF, 0xFF2DD4BF, InkOn.Backdrop, 0xFF203538, 0xFF132225, 0xFF080F12, 0xFF182C30),
    VerticalIndex("Indeks", PresetBrandingPolicy.SignatureAlways, "Ringkasan perjalanan luar ruang", 0xFFFFFFFF, 0xFFFFFFFF, InkOn.Backdrop, 0xFF2D3C33, 0xFF1C2721, 0xFF0D1410, 0xFF233229),
    GiantMetric("Angka besar", PresetBrandingPolicy.FreeOnly, "catatan lintasan", 0xFFFFFFFF, 0xFFECECE6, InkOn.Backdrop, 0xFF5A564D, 0xFF33302B, 0xFF141311, 0xFF23211D),
    MattePrint("Cetak matte", PresetBrandingPolicy.None, "Terus bergerak", 0xFF0C1B33, 0xFFF1EFE8, InkOn.Accent, 0xFF6B2D22, 0xFF3E1C17, 0xFF1A0F0E, 0xFF4F231B),
    Badge("Lencana", PresetBrandingPolicy.FreeOnly, null, 0xFFF4F1EA, 0xFF2DD4BF, InkOn.Backdrop, 0xFF252D3F, 0xFF131927, 0xFF080B12, null),
    Streak("Streak", PresetBrandingPolicy.FreeOnly, null, 0xFFF4F1EA, 0xFF2DD4BF, InkOn.Backdrop, 0xFF252D3F, 0xFF131927, 0xFF080B12, null),
    ;

    val ink: Int = ink.toInt()
    val accent: Int = accent.toInt()
    /** Gradien latar bawaan: atas, tengah, bawah. */
    val backdrop: List<Int> = listOf(top.toInt(), mid.toInt(), bottom.toInt())
    val ridge: Int? = ridge?.toInt()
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
