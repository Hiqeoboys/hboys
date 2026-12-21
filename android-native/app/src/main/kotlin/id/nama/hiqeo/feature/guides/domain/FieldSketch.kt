package id.nama.hiqeo.feature.guides.domain

/** Jenis konstruksi tenda untuk pemilih interaktif Panduan Pemula (port `TentType` field_sketch_spec.dart). */
enum class TentType(val label: String) {
    DomeCross("Dome Silang (2 Frame X)"),
    DomeHub("Dome Hub / Y-Frame"),
    Tunnel("Tunnel (Terowongan)"),
    TrekkingPole("Trekking Pole / Pyramid"),
}

/** Kapasitas tenda yang mengubah anotasi overlay serta jumlah kru dan pasak. */
enum class TentSizeCategory(val label: String, val shortTag: String) {
    SoloDuo1to2("1-2 Orang (Solo/Duo)", "1-2P"),
    SmallGroup3to4("3-4 Orang (Grup Kecil)", "3-4P"),
    Family4to6("4-6 Orang (Besar/Keluarga)", "4-6P"),
}

/** Anotasi teknis yang digambar sebagai pil di atas sketsa tenda yang sama saat ukuran diganti. */
data class FieldSketchOverlay(
    val personBadge: String,
    val stakesBadge: String,
    val guylineSpanLabel: String,
    val showVestibuleRidgePole: Boolean,
    val showExtraStormGuys: Boolean,
    val sizeTag: String,
)

/**
 * Sketsa langkah Panduan Pemula: `assets/guides/<assetSlug>.webp` (dikompres `tools/compress-guides.py`).
 * Sketsa P3K & Survival tidak ada di sini karena `first_aid.json` sudah memakai slug langsung.
 */
enum class FieldSketchId(val assetSlug: String) {
    // Bab 1
    LayeringBase("layering_step1_base"),
    LayeringMid("layering_step2_mid"),
    LayeringOuter("layering_step3_outer"),
    CarrierZoneBottom("carrier_zone1_bottom"),
    CarrierZoneCoreBack("carrier_zone2_core_back"),
    CarrierZoneMidOuter("carrier_zone3_mid_outer"),
    CarrierZoneTopHip("carrier_zone4_top_hip"),
    WaterBalanceLeftRight("water_balance_left_right"),
    WaterHydrationAccess("water_hydration_access"),
    LogisticsQuickVsCamp("logistics_quick_vs_camp"),

    // Bab 2
    CampSiteHighFlat("camp_site_high_flat"),
    CampSiteOverheadCheck("camp_site_overhead_check"),
    CampSiteWindDoor("camp_site_wind_door"),
    CampSiteFootprintMargin("camp_site_footprint_margin"),
    DomeCrossStep1Spread("tent_dome_cross_step1"),
    DomeCrossStep2PolesX("tent_dome_cross_step2"),
    DomeCrossStep3RaiseClip("tent_dome_cross_step3"),
    DomeCrossStep4FlysheetGuyline("tent_dome_cross_step4"),
    DomeHubStep1HubAssemble("tent_dome_hub_step1"),
    DomeHubStep2PoleInsert("tent_dome_hub_step2"),
    DomeHubStep3ClipFly("tent_dome_hub_step3"),
    TunnelStep1RearStake("tent_tunnel_step1"),
    TunnelStep2Hoops("tent_tunnel_step2"),
    TunnelStep3PullFront("tent_tunnel_step3"),
    TrekkingPoleStep1FourCorners("tent_trekking_pole_step1"),
    TrekkingPoleStep2CenterPole("tent_trekking_pole_step2"),
    TrekkingPoleStep3GuylineTension("tent_trekking_pole_step3"),
    TentStake45Vs90("tent_stake_45_vs_90"),
    KitchenSafeDistance("kitchen_safe_distance"),
    KitchenNoClosedTentCo("kitchen_no_closed_tent_co"),
    KitchenFlatCanister("kitchen_flat_canister"),

    // Bab 3
    PaceRestStepVsWide("pace_rest_step_vs_wide"),
    PaceBreathingRhythm("pace_breathing_rhythm"),
    PaceMicroBreak("pace_micro_break"),
    PoleFlat90Deg("pole_flat_90deg"),
    PoleUphillShorten("pole_uphill_shorten"),
    PoleDownhillLengthen("pole_downhill_lengthen"),
    EtiquetteRightOfWay("etiquette_right_of_way"),
    EtiquetteCarryTrash("etiquette_carry_trash"),
    EtiquetteCathole60m("etiquette_cathole_60m"),
    ;

    val assetPath: String get() = "guides/$assetSlug.webp"
}

/** Satu langkah materi yang terikat 1:1 dengan satu sketsa. */
data class GuideStep(
    val title: String,
    val instruction: String,
    val sketchId: FieldSketchId,
    val tip: String? = null,
    val warning: String? = null,
    val overlay: FieldSketchOverlay? = null,
)
