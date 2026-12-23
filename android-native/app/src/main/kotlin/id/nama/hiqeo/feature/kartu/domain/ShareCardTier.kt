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
    PeakWindow("Jendela puncak", PresetBrandingPolicy.FreeOnly, "Langkah tenang di atas kontur", 0xFF0E131B, 0xFFF7F6F2, InkOn.Accent, 0xFF4F6B48, 0xFF2F452C, 0xFF131F13, 0xFF233521),
    EditorialStem("Editorial", PresetBrandingPolicy.StarterAndFree, "Langkah stabil menyusuri lintasan hari ini.", 0xFFFFFFFF, 0xFFFFFFFF, InkOn.Backdrop, 0xFF47525E, 0xFF28313B, 0xFF0E1319, 0xFF1A222C),
    HeroNumeral("Angka hero", PresetBrandingPolicy.StarterAndFree, null, 0xFFFFFFFF, 0xFF2DD4BF, InkOn.Backdrop, 0xFF2B3B31, 0xFF1B2720, 0xFF0C120E, 0xFF1D2C23),
    ModularDeck("Panel modul", PresetBrandingPolicy.FreeOnly, null, 0xFF101318, 0xFFC84E1A, InkOn.Panel, 0xFF050608, 0xFF050608, 0xFF050608, null),
    CockpitHud("Kokpit", PresetBrandingPolicy.StarterAndFree, null, 0xFFFFFFFF, 0xFFF97316, InkOn.Panel, 0xFF364B59, 0xFF1E2D38, 0xFF0B1218, 0xFF1A2934),
    WaypointLine("Titik kontrol", PresetBrandingPolicy.FreeOnly, "Pergerakan lintas elevasi", 0xFFFFFFFF, 0xFFFFFFFF, InkOn.Backdrop, 0xFF535D67, 0xFF2F3841, 0xFF11171D, 0xFF242D36),
    ElevationTable("Tabel elevasi", PresetBrandingPolicy.StarterAndFree, null, 0xFFFFFFFF, 0xFFD8EE1B, InkOn.Backdrop, 0xFF34383D, 0xFF1E2126, 0xFF0D0F12, 0xFF25292E),
    KineticDash("Kinetik", PresetBrandingPolicy.FreeOnly, null, 0xFFFFFFFF, 0xFF92D42B, InkOn.Backdrop, 0xFF0C6A60, 0xFF09564E, 0xFF063C37, null),
    RouteReceipt("Struk", PresetBrandingPolicy.SignatureAlways, null, 0xFFFFFFFF, 0xFFFF551F, InkOn.Backdrop, 0xFF34383F, 0xFF20242A, 0xFF0B0D11, 0xFF1B1F25),
    SlicedBands("Pita metrik", PresetBrandingPolicy.SignatureAlways, null, 0xFFFFFFFF, 0xFFFFFFFF, InkOn.Backdrop, 0xFF3F4A56, 0xFF232B34, 0xFF10141A, 0xFF1E2630),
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
