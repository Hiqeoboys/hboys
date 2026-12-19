import 'package:flutter/material.dart';

import '../../plus/domain/plus_entitlement.dart';

/// 20 Preset Kartu Bagikan Hiqeo (Preset 1-10 dari ref_01..ref_10 dan
/// Preset 11-20 dari ref_11..ref_20), seluruhnya memakai engine kanvas
/// sudut tajam 0 derajat (`BorderRadius.zero`) dan responsif lintas rasio.
///
/// Seluruh preset lama (map2d, map3d, alpenglowDot, editorialPoster,
/// prismGlassHud, alpinePolaroid, splitTelemetry, radialDial,
/// clearStoryStamp, obsidianTopo) dihapus total; ID lama di cache dipetakan
/// aman ke [KartuPreset.editorialStem] lewat [KartuPresetCodec.fromStorageId].
enum KartuPreset {
  // Tahap 1 (ref_01..ref_10)
  editorialStem,
  giantMetric,
  routeSilhouette,
  modularDeck,
  verticalIndex,
  mattePrint,
  heroNumeral,
  elevationTable,
  slicedBands,
  spikyTrend,

  // Tahap 2 (ref_11..ref_20)
  peakWindow,
  smokedPanel,
  paceDualWave,
  waypointLine,
  kineticDash,
  splitAxisStats,
  microEditorial,
  hairlineLog,
  routeReceipt,
  cockpitHud,
}

typedef KartuStyle = KartuPreset;

/// Codec aman untuk menyimpan/membaca ID preset dari penyimpanan lokal.
abstract final class KartuPresetCodec {
  static const KartuPreset defaultPreset = KartuPreset.editorialStem;

  static const Set<String> removedLegacyIds = <String>{
    'map2d',
    'map3d',
    'alpenglowDot',
    'editorialPoster',
    'prismGlassHud',
    'alpinePolaroid',
    'splitTelemetry',
    'radialDial',
    'clearStoryStamp',
    'obsidianTopo',
  };

  /// Memetakan ID tersimpan (termasuk ID preset lama yang telah dihapus)
  /// secara aman ke preset #1 ([KartuPreset.editorialStem]) tanpa crash.
  static KartuPreset fromStorageId(String? rawId) {
    final normalized = rawId?.trim();
    if (normalized == null || normalized.isEmpty) return defaultPreset;
    if (removedLegacyIds.contains(normalized)) return defaultPreset;
    for (final preset in KartuPreset.values) {
      if (preset.name == normalized) return preset;
    }
    return defaultPreset;
  }

  static String toStorageId(KartuPreset preset) => preset.name;
}

/// Tier akun/langganan untuk mengevaluasi kebijakan logo/tipografi Hiqeo.
enum ShareCardAccountTier {
  anon,
  free,
  starter,
  student,
  annual,
}

const Set<String> _starterPlanIds = <String>{
  'trip_pass_3d',
  'starter',
  'plus_starter',
  'single',
  'single_hike',
  'one_time',
  'ticket',
  '1x',
  'monthly_starter',
};

const Set<String> _studentPlanIds = <String>{
  'student_annual',
  'student_yearly',
  'student_monthly',
  'student_alam',
  'mahasiswa',
  'mahasiswa_tahunan',
  'student',
  'pelajar',
  'pelajar_tahunan',
  'plus_student',
};

/// Menyelesaikan [ShareCardAccountTier] dari status [PlusAccess] aktif.
///
/// Anonim (belum masuk) -> [ShareCardAccountTier.anon].
/// Free / Expired -> [ShareCardAccountTier.free].
/// Starter / Tiket 1x Naik -> [ShareCardAccountTier.starter].
/// Mahasiswa -> [ShareCardAccountTier.student].
/// Tahunan / Founding / Ultima -> [ShareCardAccountTier.annual].
ShareCardAccountTier resolveShareCardAccountTier(
  PlusAccess? access, {
  bool isAuthenticated = true,
}) {
  if (!isAuthenticated) {
    return ShareCardAccountTier.anon;
  }
  if (access == null || !access.hasPlus) {
    return ShareCardAccountTier.free;
  }
  final normalized = access.planId?.trim().toLowerCase() ?? '';
  if (normalized == 'free') return ShareCardAccountTier.free;
  if (access.lifetime || PlusAccess.isLifetimePlanId(normalized)) {
    return ShareCardAccountTier.annual;
  }
  if (_studentPlanIds.contains(normalized)) {
    return ShareCardAccountTier.student;
  }
  if (_starterPlanIds.contains(normalized)) {
    return ShareCardAccountTier.starter;
  }
  if (PlusAccess.isFullSocialPlan(normalized)) {
    return ShareCardAccountTier.annual;
  }
  return ShareCardAccountTier.starter;
}

/// Kebijakan logo dan tipografi Hiqeo per preset.
enum PresetBrandingPolicy {
  /// Logo/tipografi menyatu secara editorial, selalu tampil di semua tier.
  /// Terkunci tepat 3 preset dari total 20 preset.
  signatureAlways,

  /// Tampil pada Anonim, Free, & Starter; hilang total pada Mahasiswa & Tahunan.
  starterAndFree,

  /// Tampil hanya pada Anonim & Free; hilang total pada Starter, Mahasiswa, & Tahunan.
  freeOnly,

  /// Preset sangat minimalis tanpa logo di semua tier.
  none,
}

extension PresetBrandingPolicyEvaluation on PresetBrandingPolicy {
  bool shouldShowBranding(ShareCardAccountTier tier) => switch (this) {
        PresetBrandingPolicy.signatureAlways => true,
        PresetBrandingPolicy.starterAndFree =>
          tier == ShareCardAccountTier.anon ||
              tier == ShareCardAccountTier.free ||
              tier == ShareCardAccountTier.starter,
        PresetBrandingPolicy.freeOnly =>
          tier == ShareCardAccountTier.anon ||
              tier == ShareCardAccountTier.free,
        PresetBrandingPolicy.none => false,
      };
}

/// Fungsi murni tunggal untuk memeriksa apakah logo/tipografi Hiqeo tampil
/// untuk pasangan [preset] dan [tier].
bool shouldShowHiqeoBranding(KartuPreset preset, ShareCardAccountTier tier) =>
    preset.brandingPolicy.shouldShowBranding(tier);

/// Pilihan rasio aspek dinamis kanvas kartu bagikan.
enum ShareCardAspectRatio {
  original,
  ratio9x16,
  ratio4x5,
  ratio3x4,
  ratio1x1,
  ratio4x3,
  ratio16x9,
}

extension ShareCardAspectRatioMeta on ShareCardAspectRatio {
  String get label => switch (this) {
        ShareCardAspectRatio.original => 'Asli',
        ShareCardAspectRatio.ratio9x16 => '9:16',
        ShareCardAspectRatio.ratio4x5 => '4:5',
        ShareCardAspectRatio.ratio3x4 => '3:4',
        ShareCardAspectRatio.ratio1x1 => '1:1',
        ShareCardAspectRatio.ratio4x3 => '4:3',
        ShareCardAspectRatio.ratio16x9 => '16:9',
      };

  /// Rasio lebar/tinggi aktual yang aman untuk layout responsif.
  double resolve({double? mediaNaturalAspectRatio}) => switch (this) {
        ShareCardAspectRatio.original =>
          (mediaNaturalAspectRatio != null &&
                  mediaNaturalAspectRatio.isFinite &&
                  mediaNaturalAspectRatio > 0)
              ? mediaNaturalAspectRatio.clamp(0.45, 2.20).toDouble()
              : (4 / 5),
        ShareCardAspectRatio.ratio9x16 => 9 / 16,
        ShareCardAspectRatio.ratio4x5 => 4 / 5,
        ShareCardAspectRatio.ratio3x4 => 3 / 4,
        ShareCardAspectRatio.ratio1x1 => 1.0,
        ShareCardAspectRatio.ratio4x3 => 4 / 3,
        ShareCardAspectRatio.ratio16x9 => 16 / 9,
      };
}

/// Spesifikasi deklaratif untuk setiap preset kartu bagikan.
@immutable
class ShareCardPresetSpec {
  const ShareCardPresetSpec({
    required this.preset,
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.supportsVideo,
    required this.supportsCustomTitle,
    required this.supportsCustomSubtitle,
    required this.defaultTitle,
    required this.defaultSubtitle,
    required this.titleHint,
    required this.subtitleHint,
    required this.defaultTextColor,
    required this.defaultAccentColor,
    required this.brandingPolicy,
    this.requiresBackdropMedia = false,
  });

  final KartuPreset preset;
  final String title;
  final String subtitle;
  final String badge;
  final bool supportsVideo;
  final bool supportsCustomTitle;
  final bool supportsCustomSubtitle;
  final String defaultTitle;
  final String defaultSubtitle;
  final String titleHint;
  final String subtitleHint;
  final Color defaultTextColor;
  final Color defaultAccentColor;
  final PresetBrandingPolicy brandingPolicy;
  final bool requiresBackdropMedia;
}

/// Registry lengkap 20 preset kartu bagikan Hiqeo (ref_01..ref_20).
///
/// Distribusi terkunci [PresetBrandingPolicy] (total 20 preset):
/// - signatureAlways (3): verticalIndex (#5), slicedBands (#9), routeReceipt (#19)
/// - starterAndFree (7): editorialStem (#1), routeSilhouette (#3), heroNumeral (#7),
///   elevationTable (#8), smokedPanel (#12), hairlineLog (#18), cockpitHud (#20)
/// - freeOnly (9): giantMetric (#2), modularDeck (#4), spikyTrend (#10),
///   peakWindow (#11), paceDualWave (#13), waypointLine (#14), kineticDash (#15),
///   splitAxisStats (#16), microEditorial (#17)
/// - none (1): mattePrint (#6)
const Map<KartuPreset, ShareCardPresetSpec> kShareCardPresetSpecs =
    <KartuPreset, ShareCardPresetSpec>{
  // --- TAHAP 1 (Preset 1-10) ---
  KartuPreset.editorialStem: ShareCardPresetSpec(
    preset: KartuPreset.editorialStem,
    title: 'Editorial Stem',
    subtitle: 'Judul vertikal & catatan',
    badge: 'STEM',
    supportsVideo: true,
    supportsCustomTitle: true,
    supportsCustomSubtitle: true,
    defaultTitle: 'TRAIL',
    defaultSubtitle: 'Langkah stabil menyusuri lintasan hari ini.',
    titleHint: 'Judul singkat (mis. TRAIL, TREK)',
    subtitleHint: 'Catatan atau kutipan singkat',
    defaultTextColor: Color(0xFFFFFFFF),
    defaultAccentColor: Color(0xFFFFFFFF),
    brandingPolicy: PresetBrandingPolicy.starterAndFree,
  ),
  KartuPreset.giantMetric: ShareCardPresetSpec(
    preset: KartuPreset.giantMetric,
    title: 'Giant Metric',
    subtitle: 'Kapsul metrik & angka besar',
    badge: 'METRIC',
    supportsVideo: true,
    supportsCustomTitle: true,
    supportsCustomSubtitle: true,
    defaultTitle: 'pagi',
    defaultSubtitle: 'lintasan',
    titleHint: 'Kata kiri (mis. pagi, senja)',
    subtitleHint: 'Kata kanan miring (mis. lintasan, trek)',
    defaultTextColor: Color(0xFFFFFFFF),
    defaultAccentColor: Color(0xFFECECE6),
    brandingPolicy: PresetBrandingPolicy.freeOnly,
  ),
  KartuPreset.routeSilhouette: ShareCardPresetSpec(
    preset: KartuPreset.routeSilhouette,
    title: 'Route Silhouette',
    subtitle: 'Telemetri & garis rute',
    badge: 'RUTE',
    supportsVideo: true,
    supportsCustomTitle: true,
    supportsCustomSubtitle: false,
    defaultTitle: 'CATATAN RUTE',
    defaultSubtitle: '',
    titleHint: 'Judul aktivitas netral',
    subtitleHint: '',
    defaultTextColor: Color(0xFFFFFFFF),
    defaultAccentColor: Color(0xFF2DD4BF),
    brandingPolicy: PresetBrandingPolicy.starterAndFree,
  ),
  KartuPreset.modularDeck: ShareCardPresetSpec(
    preset: KartuPreset.modularDeck,
    title: 'Modular Deck',
    subtitle: 'Strip instrumen presisi',
    badge: 'DECK',
    supportsVideo: false,
    supportsCustomTitle: true,
    supportsCustomSubtitle: false,
    defaultTitle: 'TELEMETRI',
    defaultSubtitle: '',
    titleHint: 'Label header modul',
    subtitleHint: '',
    defaultTextColor: Color(0xFF101318),
    defaultAccentColor: Color(0xFFC84E1A),
    brandingPolicy: PresetBrandingPolicy.freeOnly,
  ),
  KartuPreset.verticalIndex: ShareCardPresetSpec(
    preset: KartuPreset.verticalIndex,
    title: 'Vertical Index',
    subtitle: 'Indeks editorial & tag',
    badge: 'INDEX',
    supportsVideo: true,
    supportsCustomTitle: true,
    supportsCustomSubtitle: true,
    defaultTitle: 'Catatan Lintasan',
    defaultSubtitle: 'Ringkasan perjalanan luar ruang',
    titleHint: 'Judul editorial serif',
    subtitleHint: 'Subjudul ringkas',
    defaultTextColor: Color(0xFFFFFFFF),
    defaultAccentColor: Color(0xFFFFFFFF),
    brandingPolicy: PresetBrandingPolicy.signatureAlways,
  ),
  KartuPreset.mattePrint: ShareCardPresetSpec(
    preset: KartuPreset.mattePrint,
    title: 'Matte Print',
    subtitle: 'Bingkai matte 0 derajat',
    badge: 'MATTE',
    supportsVideo: false,
    supportsCustomTitle: true,
    supportsCustomSubtitle: true,
    defaultTitle: 'LANGKAH JAUH',
    defaultSubtitle: 'TERUS BERGERAK',
    titleHint: 'Pernyataan atas',
    subtitleHint: 'Pernyataan bawah',
    defaultTextColor: Color(0xFF0C1B33),
    defaultAccentColor: Color(0xFFF1EFE8),
    brandingPolicy: PresetBrandingPolicy.none,
  ),
  KartuPreset.heroNumeral: ShareCardPresetSpec(
    preset: KartuPreset.heroNumeral,
    title: 'Hero Numeral',
    subtitle: 'Angka raksasa & 3 stat',
    badge: 'HERO',
    supportsVideo: true,
    supportsCustomTitle: true,
    supportsCustomSubtitle: false,
    defaultTitle: 'Rekaman Lintasan',
    defaultSubtitle: '',
    titleHint: 'Label bawah angka utama',
    subtitleHint: '',
    defaultTextColor: Color(0xFFFFFFFF),
    defaultAccentColor: Color(0xFF2DD4BF),
    brandingPolicy: PresetBrandingPolicy.starterAndFree,
  ),
  KartuPreset.elevationTable: ShareCardPresetSpec(
    preset: KartuPreset.elevationTable,
    title: 'Elevation Table',
    subtitle: 'Tabel data & profil puncak',
    badge: 'ELEV',
    supportsVideo: false,
    supportsCustomTitle: true,
    supportsCustomSubtitle: false,
    defaultTitle: 'PROFIL ELEVASI',
    defaultSubtitle: '',
    titleHint: 'Judul tajuk kanan tabel',
    subtitleHint: '',
    defaultTextColor: Color(0xFFFFFFFF),
    defaultAccentColor: Color(0xFFD8EE1B),
    brandingPolicy: PresetBrandingPolicy.starterAndFree,
  ),
  KartuPreset.slicedBands: ShareCardPresetSpec(
    preset: KartuPreset.slicedBands,
    title: 'Sliced Bands',
    subtitle: '4 pita metrik horizontal',
    badge: 'BANDS',
    supportsVideo: true,
    supportsCustomTitle: true,
    supportsCustomSubtitle: false,
    defaultTitle: 'REKAMAN AKTIVITAS',
    defaultSubtitle: '',
    titleHint: 'Tagline pojok kiri atas',
    subtitleHint: '',
    defaultTextColor: Color(0xFFFFFFFF),
    defaultAccentColor: Color(0xFFFFFFFF),
    brandingPolicy: PresetBrandingPolicy.signatureAlways,
  ),
  KartuPreset.spikyTrend: ShareCardPresetSpec(
    preset: KartuPreset.spikyTrend,
    title: 'Spiky Trend',
    subtitle: 'Grafik tren vertikal tajam',
    badge: 'TREND',
    supportsVideo: false,
    supportsCustomTitle: true,
    supportsCustomSubtitle: false,
    defaultTitle: 'RITME PERJALANAN',
    defaultSubtitle: '',
    titleHint: 'Judul periode / catatan',
    subtitleHint: '',
    defaultTextColor: Color(0xFFFFFFFF),
    defaultAccentColor: Color(0xFFF97316),
    brandingPolicy: PresetBrandingPolicy.freeOnly,
  ),

  // --- TAHAP 2 (Preset 11-20) ---
  KartuPreset.peakWindow: ShareCardPresetSpec(
    preset: KartuPreset.peakWindow,
    title: 'Peak Window Matte',
    subtitle: 'Matte jendela siluet puncak',
    badge: 'PEAK',
    supportsVideo: true,
    supportsCustomTitle: true,
    supportsCustomSubtitle: true,
    defaultTitle: 'GARIS CAKRAWALA',
    defaultSubtitle: 'LANGKAH TENANG DI ATAS KONTUR',
    titleHint: 'Tajuk atas bingkai matte',
    subtitleHint: 'Catatan bawah bingkai matte',
    defaultTextColor: Color(0xFF1A241B),
    defaultAccentColor: Color(0xFFF7F6F2),
    brandingPolicy: PresetBrandingPolicy.freeOnly,
  ),
  KartuPreset.smokedPanel: ShareCardPresetSpec(
    preset: KartuPreset.smokedPanel,
    title: 'Smoked Telemetry Panel',
    subtitle: 'Panel gelap, grafik & split',
    badge: 'PANEL',
    supportsVideo: true,
    supportsCustomTitle: true,
    supportsCustomSubtitle: true,
    defaultTitle: 'Catatan Tempo',
    defaultSubtitle: 'Ringkasan elevasi, pace, dan split',
    titleHint: 'Judul sesi kustom',
    subtitleHint: 'Subjudul ringkas sesi',
    defaultTextColor: Color(0xFFFFFFFF),
    defaultAccentColor: Color(0xFF2DD4BF),
    brandingPolicy: PresetBrandingPolicy.starterAndFree,
  ),
  KartuPreset.paceDualWave: ShareCardPresetSpec(
    preset: KartuPreset.paceDualWave,
    title: 'Pace-Gradient & Wave',
    subtitle: 'Rute gradasi & grafik ganda',
    badge: 'WAVE',
    supportsVideo: false,
    supportsCustomTitle: true,
    supportsCustomSubtitle: false,
    defaultTitle: 'REKAMAN TELEMETRI',
    defaultSubtitle: '',
    titleHint: 'Label tajuk atas',
    subtitleHint: '',
    defaultTextColor: Color(0xFFFFFFFF),
    defaultAccentColor: Color(0xFF76FF03),
    brandingPolicy: PresetBrandingPolicy.freeOnly,
  ),
  KartuPreset.waypointLine: ShareCardPresetSpec(
    preset: KartuPreset.waypointLine,
    title: 'Waypoint Journey Line',
    subtitle: 'Garis rute & titik pos',
    badge: 'NODE',
    supportsVideo: true,
    supportsCustomTitle: true,
    supportsCustomSubtitle: true,
    defaultTitle: 'TITIK KONTROL',
    defaultSubtitle: 'Pergerakan lintas elevasi',
    titleHint: 'Label tajuk garis datum',
    subtitleHint: 'Catatan samping titik rute',
    defaultTextColor: Color(0xFFFFFFFF),
    defaultAccentColor: Color(0xFFFFFFFF),
    brandingPolicy: PresetBrandingPolicy.freeOnly,
  ),
  KartuPreset.kineticDash: ShareCardPresetSpec(
    preset: KartuPreset.kineticDash,
    title: 'Kinetic Dash Poster',
    subtitle: 'Pola garis & judul outline',
    badge: 'DASH',
    supportsVideo: false,
    supportsCustomTitle: true,
    supportsCustomSubtitle: false,
    defaultTitle: 'TRAIL',
    defaultSubtitle: '',
    titleHint: 'Kata hero miring (mis. TRAIL, TREK)',
    subtitleHint: '',
    defaultTextColor: Color(0xFF0C6A60),
    defaultAccentColor: Color(0xFF92D42B),
    brandingPolicy: PresetBrandingPolicy.freeOnly,
  ),
  KartuPreset.splitAxisStats: ShareCardPresetSpec(
    preset: KartuPreset.splitAxisStats,
    title: 'Split-Axis Floating',
    subtitle: 'Stat 2x3 lega & rute sudut',
    badge: 'SPLIT',
    supportsVideo: true,
    supportsCustomTitle: true,
    supportsCustomSubtitle: false,
    defaultTitle: 'REKAMAN LINTASAN',
    defaultSubtitle: '',
    titleHint: 'Label kecil kiri atas',
    subtitleHint: '',
    defaultTextColor: Color(0xFFFFFFFF),
    defaultAccentColor: Color(0xFFFF5A26),
    brandingPolicy: PresetBrandingPolicy.freeOnly,
  ),
  KartuPreset.microEditorial: ShareCardPresetSpec(
    preset: KartuPreset.microEditorial,
    title: 'Micro Editorial Center',
    subtitle: 'Blok mikro atas & foto luas',
    badge: 'MICRO',
    supportsVideo: true,
    supportsCustomTitle: true,
    supportsCustomSubtitle: true,
    defaultTitle: 'Lintasan Senja',
    defaultSubtitle: 'Catatan ringkas',
    titleHint: 'Judul mikro editorial',
    subtitleHint: 'Tag kecil di atas judul',
    defaultTextColor: Color(0xFFFFFFFF),
    defaultAccentColor: Color(0xFF2DD4BF),
    brandingPolicy: PresetBrandingPolicy.freeOnly,
  ),
  KartuPreset.hairlineLog: ShareCardPresetSpec(
    preset: KartuPreset.hairlineLog,
    title: 'Hairline Session Log',
    subtitle: 'Log hairline & kotak sorotan',
    badge: 'LOG',
    supportsVideo: true,
    supportsCustomTitle: true,
    supportsCustomSubtitle: true,
    defaultTitle: 'Sesi Lintasan',
    defaultSubtitle: 'Catatan luar ruang terverifikasi',
    titleHint: 'Judul log sesi',
    subtitleHint: 'Catatan footer bawah',
    defaultTextColor: Color(0xFFFFFFFF),
    defaultAccentColor: Color(0xFFF97316),
    brandingPolicy: PresetBrandingPolicy.starterAndFree,
  ),
  KartuPreset.routeReceipt: ShareCardPresetSpec(
    preset: KartuPreset.routeReceipt,
    title: 'Route & Dotted Receipt',
    subtitle: 'Rute aksen & indeks titik',
    badge: 'RECEIPT',
    supportsVideo: true,
    supportsCustomTitle: true,
    supportsCustomSubtitle: false,
    defaultTitle: 'LOG',
    defaultSubtitle: '',
    titleHint: 'Label tajuk indeks',
    subtitleHint: '',
    defaultTextColor: Color(0xFFFFFFFF),
    defaultAccentColor: Color(0xFFFF551F),
    brandingPolicy: PresetBrandingPolicy.signatureAlways,
  ),
  KartuPreset.cockpitHud: ShareCardPresetSpec(
    preset: KartuPreset.cockpitHud,
    title: 'Modular Cockpit HUD',
    subtitle: '4 modul HUD bingkai media',
    badge: 'HUD',
    supportsVideo: true,
    supportsCustomTitle: true,
    supportsCustomSubtitle: false,
    defaultTitle: 'EKSPEDISI',
    defaultSubtitle: '',
    titleHint: 'Judul modul kiri atas',
    subtitleHint: '',
    defaultTextColor: Color(0xFFFFFFFF),
    defaultAccentColor: Color(0xFFF97316),
    brandingPolicy: PresetBrandingPolicy.starterAndFree,
  ),
};

extension KartuPresetSpecMeta on KartuPreset {
  ShareCardPresetSpec get spec => kShareCardPresetSpecs[this]!;
  String get title => spec.title;
  String get subtitle => spec.subtitle;
  String get badge => spec.badge;
  bool get supportsVideo => spec.supportsVideo;
  PresetBrandingPolicy get brandingPolicy => spec.brandingPolicy;
}

/// Konfigurasi kustomisasi penuh untuk satu kanvas kartu bagikan.
@immutable
class ShareCardCustomization {
  const ShareCardCustomization({
    this.aspectRatio = ShareCardAspectRatio.original,
    this.customTitle,
    this.customSubtitle,
    this.textColor,
    this.accentColor,
    this.mediaOffset = Offset.zero,
    this.mediaScale = 1.0,
    this.overlayOffset = Offset.zero,
    this.overlayScale = 1.0,
  });

  final ShareCardAspectRatio aspectRatio;
  final String? customTitle;
  final String? customSubtitle;
  final Color? textColor;
  final Color? accentColor;

  /// Pergeseran media latar ternormalisasi terhadap lebar/tinggi kanvas (-0.5..0.5).
  final Offset mediaOffset;

  /// Faktor zoom media latar relatif terhadap skala cover-fit (1.0..4.5).
  final double mediaScale;

  /// Pergeseran blok overlay ternormalisasi terhadap lebar/tinggi kanvas (-0.38..0.38).
  final Offset overlayOffset;

  /// Skala blok overlay utama (0.60..1.85).
  final double overlayScale;

  bool get hasTransformEdits =>
      mediaOffset != Offset.zero ||
      (mediaScale - 1.0).abs() > 0.005 ||
      overlayOffset != Offset.zero ||
      (overlayScale - 1.0).abs() > 0.005;

  String resolvedTitle(KartuPreset preset) {
    final trimmed = customTitle?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return preset.spec.defaultTitle;
  }

  String resolvedSubtitle(KartuPreset preset) {
    final trimmed = customSubtitle?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return preset.spec.defaultSubtitle;
  }

  Color resolvedTextColor(KartuPreset preset) =>
      textColor ?? preset.spec.defaultTextColor;

  Color resolvedAccentColor(KartuPreset preset) =>
      accentColor ?? preset.spec.defaultAccentColor;

  ShareCardCustomization copyWith({
    ShareCardAspectRatio? aspectRatio,
    String? customTitle,
    bool clearCustomTitle = false,
    String? customSubtitle,
    bool clearCustomSubtitle = false,
    Color? textColor,
    bool clearTextColor = false,
    Color? accentColor,
    bool clearAccentColor = false,
    Offset? mediaOffset,
    double? mediaScale,
    Offset? overlayOffset,
    double? overlayScale,
  }) =>
      ShareCardCustomization(
        aspectRatio: aspectRatio ?? this.aspectRatio,
        customTitle: clearCustomTitle ? null : (customTitle ?? this.customTitle),
        customSubtitle: clearCustomSubtitle
            ? null
            : (customSubtitle ?? this.customSubtitle),
        textColor: clearTextColor ? null : (textColor ?? this.textColor),
        accentColor: clearAccentColor ? null : (accentColor ?? this.accentColor),
        mediaOffset: mediaOffset ?? this.mediaOffset,
        mediaScale: mediaScale ?? this.mediaScale,
        overlayOffset: overlayOffset ?? this.overlayOffset,
        overlayScale: overlayScale ?? this.overlayScale,
      );

  ShareCardCustomization resetTransforms() => copyWith(
        mediaOffset: Offset.zero,
        mediaScale: 1.0,
        overlayOffset: Offset.zero,
        overlayScale: 1.0,
      );

  ShareCardCustomization resetColors() => copyWith(
        clearTextColor: true,
        clearAccentColor: true,
      );

  @override
  bool operator ==(Object other) =>
      other is ShareCardCustomization &&
      other.aspectRatio == aspectRatio &&
      other.customTitle == customTitle &&
      other.customSubtitle == customSubtitle &&
      other.textColor == textColor &&
      other.accentColor == accentColor &&
      other.mediaOffset == mediaOffset &&
      other.mediaScale == mediaScale &&
      other.overlayOffset == overlayOffset &&
      other.overlayScale == overlayScale;

  @override
  int get hashCode => Object.hash(
        aspectRatio,
        customTitle,
        customSubtitle,
        textColor,
        accentColor,
        mediaOffset,
        mediaScale,
        overlayOffset,
        overlayScale,
      );
}

/// Palet warna teks kurasi (netral terang, hangat, dan gelap kontras tinggi).
const List<Color> kShareCardCuratedTextColors = <Color>[
  Color(0xFFFFFFFF),
  Color(0xFFF4F1EA),
  Color(0xFFE2E8F0),
  Color(0xFFFDE68A),
  Color(0xFF99F6E4),
  Color(0xFF0C6A60),
  Color(0xFF111827),
  Color(0xFF0C1B33),
];

/// Palet warna aksen kurasi outdoor dan editorial Hiqeo.
const List<Color> kShareCardCuratedAccentColors = <Color>[
  Color(0xFFFFFFFF),
  Color(0xFFF1EFE8),
  Color(0xFF2DD4BF),
  Color(0xFF92D42B),
  Color(0xFFD8EE1B),
  Color(0xFFF97316),
  Color(0xFFFF551F),
  Color(0xFFC84E1A),
  Color(0xFF38BDF8),
  Color(0xFF141820),
];

/// Menghasilkan 120 swatch (12 kolom x 10 baris) untuk pemilih warna Grid:
/// Baris 1 = skala abu-abu putih ke hitam; Baris 2..10 = 12 hue dari gelap ke lembut.
List<Color> buildColorPickerMatrix12x10() {
  final swatches = <Color>[];
  for (var col = 0; col < 12; col++) {
    final v = (255 * (1.0 - col / 11.0)).round().clamp(0, 255);
    swatches.add(Color.fromARGB(255, v, v, v));
  }
  const hues = <double>[
    195,
    212,
    230,
    262,
    295,
    332,
    4,
    22,
    38,
    50,
    66,
    118,
  ];
  const lightnessSteps = <double>[
    0.16,
    0.24,
    0.32,
    0.42,
    0.50,
    0.58,
    0.68,
    0.78,
    0.88,
  ];
  const saturationSteps = <double>[
    0.72,
    0.82,
    0.88,
    0.92,
    0.94,
    0.90,
    0.82,
    0.72,
    0.64,
  ];
  for (var row = 0; row < 9; row++) {
    for (var col = 0; col < 12; col++) {
      swatches.add(
        HSLColor.fromAHSL(
          1.0,
          hues[col],
          saturationSteps[row],
          lightnessSteps[row],
        ).toColor(),
      );
    }
  }
  return List<Color>.unmodifiable(swatches);
}

/// Memilih tinta gelap atau terang otomatis untuk permukaan terbalik (tag,
/// kapsul, border matte) agar selalu memenuhi kontras WCAG AA.
Color readableInkOn(Color surface) =>
    surface.computeLuminance() > 0.42
        ? const Color(0xFF0E131B)
        : const Color(0xFFF8FAFC);

/// Shadow tipis agar teks di atas foto/video cerah tetap terbaca jelas.
List<Shadow> readableTextShadows(Color ink) {
  final isLight = ink.computeLuminance() > 0.42;
  return <Shadow>[
    Shadow(
      color: isLight
          ? const Color(0x8A000000)
          : const Color(0x66FFFFFF),
      blurRadius: 10,
      offset: const Offset(0, 1.5),
    ),
  ];
}
