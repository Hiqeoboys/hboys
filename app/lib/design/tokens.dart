import 'package:flutter/material.dart';

/// Warna rancangan UI/UX Hiqeo untuk mode terang dan gelap.
///
/// Ambil lewat [HiqeoColors.of] agar pilihan Terang/Gelap/Ikuti sistem
/// berlaku seragam; jangan menuliskan warna langsung di layar.
@immutable
class HiqeoColors extends ThemeExtension<HiqeoColors> {
  const HiqeoColors({
    required this.brightness,
    required this.background,
    required this.primary,
    required this.onPrimary,
    required this.secondary,
    required this.surface,
    required this.textPrimary,
    required this.textSecondary,
    required this.warning,
    required this.warningText,
    required this.success,
    required this.successText,
    required this.hairline,
    required this.blobTopLeft,
    required this.blobBottomRight,
    required this.glassFill,
    required this.glassFillFallback,
    required this.glassFillSafe,
    required this.glassFillMap,
    required this.glassBorder,
    required this.glassHighlight,
    required this.glassShadow,
    this.notificationBadge = const Color(0xFFE53935),
  });

  /// Token mode terang bawaan: Alpine Frost.
  static const HiqeoColors light = HiqeoColors(
    brightness: Brightness.light,
    background: Color(0xFFEEF2F7),
    primary: Color(0xFF182032),
    onPrimary: Color(0xFFF8FAFC),
    secondary: Color(0xFFD6DFEB),
    surface: Color(0xFFFFFFFF),
    textPrimary: Color(0xFF111827),
    textSecondary: Color(0xFF475569),
    warning: Color(0xFFB82934),
    warningText: Color(0xFFB82934),
    success: Color(0xFF16A34A),
    successText: Color(0xFF166534),
    hairline: Color(0x1A0F172A),
    blobTopLeft: Color(0xFFD2DCE8),
    blobBottomRight: Color(0x28182032),
    glassFill: Color(0x99FFFFFF),
    glassFillFallback: Color(0xEBFFFFFF),
    glassFillSafe: Color(0xDBFFFFFF),
    glassFillMap: Color(0xEBFFFFFF),
    glassBorder: Color(0xE6FFFFFF),
    glassHighlight: Color(0xFFFFFFFF),
    glassShadow: Color(0x1A0F172A),
    notificationBadge: Color(0xFFD32F2F),
  );

  /// Token mode gelap: Obsidian.
  static const HiqeoColors dark = HiqeoColors(
    brightness: Brightness.dark,
    background: Color(0xFF080B12),
    primary: Color(0xFFF4F1EA),
    onPrimary: Color(0xFF121622),
    secondary: Color(0xFF252D3F),
    surface: Color(0xFF161B27),
    textPrimary: Color(0xFFF5F7FA),
    textSecondary: Color(0xFF9BA6B8),
    warning: Color(0xFFE0705C),
    warningText: Color(0xFFF7A191),
    success: Color(0xFF4ADE80),
    successText: Color(0xFF86EFAC),
    hairline: Color(0x1FFFFFFF),
    blobTopLeft: Color(0xFF1E2638),
    blobBottomRight: Color(0x1FF5F7FA),
    glassFill: Color(0x8C161B27),
    glassFillFallback: Color(0xEB161B27),
    glassFillSafe: Color(0xC7161B27),
    glassFillMap: Color(0xEB080B12),
    glassBorder: Color(0x38FFFFFF),
    glassHighlight: Color(0x40FFFFFF),
    glassShadow: Color(0x59000000),
    notificationBadge: Color(0xFFEF4444),
  );

  final Brightness brightness;
  final Color background;
  final Color primary;
  final Color onPrimary;
  final Color secondary;
  final Color surface;
  final Color textPrimary;
  final Color textSecondary;

  /// Hanya untuk SOS dan baterai kritis.
  final Color warning;

  /// Varian [warning] yang aman untuk teks kecil.
  final Color warningText;

  /// Aksen status berhasil, siap, atau aktif.
  final Color success;

  /// Varian [success] yang aman untuk teks kecil.
  final Color successText;

  final Color hairline;
  final Color blobTopLeft;
  final Color blobBottomRight;
  final Color glassFill;

  /// Dipakai saat efek blur dimatikan (perangkat lemah, profil daya Hemat/Kritis).
  final Color glassFillFallback;

  /// Isi kaca aman anti-tembus baca (surface 86% terang, 82% gelap) untuk
  /// navbar, bottom sheet, menu dropdown, dan panel standar.
  final Color glassFillSafe;

  /// Isi kaca rapat khusus overlay di atas peta (terang: surface 92%,
  /// gelap: background #313851 92%).
  final Color glassFillMap;

  final Color glassBorder;
  final Color glassHighlight;
  final Color glassShadow;

  /// Merah tegas ber-kontras tinggi untuk titik lencana notifikasi di mode terang & gelap.
  final Color notificationBadge;

  static HiqeoColors of(BuildContext context) {
    final colors = Theme.of(context).extension<HiqeoColors>();
    assert(colors != null, 'HiqeoColors belum dipasang di tema.');
    return colors!;
  }

  @override
  HiqeoColors copyWith({
    Brightness? brightness,
    Color? background,
    Color? primary,
    Color? onPrimary,
    Color? secondary,
    Color? surface,
    Color? textPrimary,
    Color? textSecondary,
    Color? warning,
    Color? warningText,
    Color? success,
    Color? successText,
    Color? hairline,
    Color? blobTopLeft,
    Color? blobBottomRight,
    Color? glassFill,
    Color? glassFillFallback,
    Color? glassFillSafe,
    Color? glassFillMap,
    Color? glassBorder,
    Color? glassHighlight,
    Color? glassShadow,
    Color? notificationBadge,
  }) {
    return HiqeoColors(
      brightness: brightness ?? this.brightness,
      background: background ?? this.background,
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      secondary: secondary ?? this.secondary,
      surface: surface ?? this.surface,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      warning: warning ?? this.warning,
      warningText: warningText ?? this.warningText,
      success: success ?? this.success,
      successText: successText ?? this.successText,
      hairline: hairline ?? this.hairline,
      blobTopLeft: blobTopLeft ?? this.blobTopLeft,
      blobBottomRight: blobBottomRight ?? this.blobBottomRight,
      glassFill: glassFill ?? this.glassFill,
      glassFillFallback: glassFillFallback ?? this.glassFillFallback,
      glassFillSafe: glassFillSafe ?? this.glassFillSafe,
      glassFillMap: glassFillMap ?? this.glassFillMap,
      glassBorder: glassBorder ?? this.glassBorder,
      glassHighlight: glassHighlight ?? this.glassHighlight,
      glassShadow: glassShadow ?? this.glassShadow,
      notificationBadge: notificationBadge ?? this.notificationBadge,
    );
  }

  @override
  HiqeoColors lerp(covariant ThemeExtension<HiqeoColors>? other, double t) {
    if (other is! HiqeoColors) return this;
    return HiqeoColors(
      brightness: t < 0.5 ? brightness : other.brightness,
      background: Color.lerp(background, other.background, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
      secondary: Color.lerp(secondary, other.secondary, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningText: Color.lerp(warningText, other.warningText, t)!,
      success: Color.lerp(success, other.success, t)!,
      successText: Color.lerp(successText, other.successText, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      blobTopLeft: Color.lerp(blobTopLeft, other.blobTopLeft, t)!,
      blobBottomRight: Color.lerp(blobBottomRight, other.blobBottomRight, t)!,
      glassFill: Color.lerp(glassFill, other.glassFill, t)!,
      glassFillFallback: Color.lerp(glassFillFallback, other.glassFillFallback, t)!,
      glassFillSafe: Color.lerp(glassFillSafe, other.glassFillSafe, t)!,
      glassFillMap: Color.lerp(glassFillMap, other.glassFillMap, t)!,
      glassBorder: Color.lerp(glassBorder, other.glassBorder, t)!,
      glassHighlight: Color.lerp(glassHighlight, other.glassHighlight, t)!,
      glassShadow: Color.lerp(glassShadow, other.glassShadow, t)!,
      notificationBadge: Color.lerp(notificationBadge, other.notificationBadge, t)!,
    );
  }
}

/// Sumber tunggal token warna Sport Science / Data Science (adaptif Dark/Light).
///
/// Seluruh teks UI umum WAJIB memakai token netral tema (`HiqeoColors` /
/// `HiqeoPrismTheme`). Token ini HANYA dipakai oleh elemen visualisasi data
/// (grafik, bar, donut, dot, garis seri) beserta nilai/delta/label statistik
/// yang berpasangan langsung dengannya.
@immutable
class HiqeoAnalyticsColors extends ThemeExtension<HiqeoAnalyticsColors> {
  const HiqeoAnalyticsColors({
    required this.zoneClimb,
    required this.zoneFlat,
    required this.zoneDescent,
    required this.zoneStop,
    required this.acwrRecovery,
    required this.acwrOptimal,
    required this.acwrElevated,
    required this.acwrHighRisk,
    required this.statPositive,
    required this.statCaution,
    required this.gapSeries,
    required this.altitudeLow,
    required this.altitudeMid,
    required this.altitudeHigh,
    required this.paceEasy,
    required this.paceModerate,
    required this.paceFast,
    required this.seriesHiking,
    required this.seriesJogging,
    required this.weatherRain,
    required this.weatherSolar,
    required this.weatherStorm,
  });

  /// Varian Alpine Frost (Light `#EEF2F7` / `#FFFFFF`) dengan kontras WCAG AA >= 4,5:1.
  static const HiqeoAnalyticsColors light = HiqeoAnalyticsColors(
    zoneClimb: Color(0xFF9A4406),
    zoneFlat: Color(0xFF2B5C9E),
    zoneDescent: Color(0xFF0F766E),
    zoneStop: Color(0xFF526074),
    acwrRecovery: Color(0xFF2B5C9E),
    acwrOptimal: Color(0xFF0F766E),
    acwrElevated: Color(0xFF9A4406),
    acwrHighRisk: Color(0xFFB82934),
    statPositive: Color(0xFF0F766E),
    statCaution: Color(0xFFB82934),
    gapSeries: Color(0xFF0F766E),
    altitudeLow: Color(0xFF0F766E),
    altitudeMid: Color(0xFF9A4406),
    altitudeHigh: Color(0xFFB82934),
    paceEasy: Color(0xFF2B5C9E),
    paceModerate: Color(0xFF0F766E),
    paceFast: Color(0xFF9A4406),
    seriesHiking: Color(0xFFC2410C),
    seriesJogging: Color(0xFF047857),
    weatherRain: Color(0xFF0369A1),
    weatherSolar: Color(0xFF9A4406),
    weatherStorm: Color(0xFF4338CA),
  );

  /// Varian Obsidian (Dark `#080B12` / `#161B27`) dengan kontras WCAG AA >= 4,5:1.
  static const HiqeoAnalyticsColors dark = HiqeoAnalyticsColors(
    zoneClimb: Color(0xFFF2A65A),
    zoneFlat: Color(0xFF7FA8D9),
    zoneDescent: Color(0xFF56B89A),
    zoneStop: Color(0xFF9BA6B8),
    acwrRecovery: Color(0xFF7FA8D9),
    acwrOptimal: Color(0xFF56B89A),
    acwrElevated: Color(0xFFF2A65A),
    acwrHighRisk: Color(0xFFF07C69),
    statPositive: Color(0xFF56B89A),
    statCaution: Color(0xFFF07C69),
    gapSeries: Color(0xFF56B89A),
    altitudeLow: Color(0xFF56B89A),
    altitudeMid: Color(0xFFF2A65A),
    altitudeHigh: Color(0xFFF07C69),
    paceEasy: Color(0xFF7FA8D9),
    paceModerate: Color(0xFF56B89A),
    paceFast: Color(0xFFF2A65A),
    seriesHiking: Color(0xFFFB923C),
    seriesJogging: Color(0xFF34D399),
    weatherRain: Color(0xFF60BDF5),
    weatherSolar: Color(0xFFF5BF42),
    weatherStorm: Color(0xFFA5B4FC),
  );

  final Color zoneClimb;
  final Color zoneFlat;
  final Color zoneDescent;
  final Color zoneStop;
  final Color acwrRecovery;
  final Color acwrOptimal;
  final Color acwrElevated;
  final Color acwrHighRisk;
  final Color statPositive;
  final Color statCaution;
  final Color gapSeries;
  final Color altitudeLow;
  final Color altitudeMid;
  final Color altitudeHigh;
  final Color paceEasy;
  final Color paceModerate;
  final Color paceFast;
  final Color seriesHiking;
  final Color seriesJogging;
  final Color weatherRain;
  final Color weatherSolar;
  final Color weatherStorm;

  static HiqeoAnalyticsColors of(BuildContext context) {
    final theme = Theme.of(context);
    final ext = theme.extension<HiqeoAnalyticsColors>();
    if (ext != null) return ext;
    return theme.brightness == Brightness.dark ? dark : light;
  }

  @override
  HiqeoAnalyticsColors copyWith({
    Color? zoneClimb,
    Color? zoneFlat,
    Color? zoneDescent,
    Color? zoneStop,
    Color? acwrRecovery,
    Color? acwrOptimal,
    Color? acwrElevated,
    Color? acwrHighRisk,
    Color? statPositive,
    Color? statCaution,
    Color? gapSeries,
    Color? altitudeLow,
    Color? altitudeMid,
    Color? altitudeHigh,
    Color? paceEasy,
    Color? paceModerate,
    Color? paceFast,
    Color? seriesHiking,
    Color? seriesJogging,
    Color? weatherRain,
    Color? weatherSolar,
    Color? weatherStorm,
  }) {
    return HiqeoAnalyticsColors(
      zoneClimb: zoneClimb ?? this.zoneClimb,
      zoneFlat: zoneFlat ?? this.zoneFlat,
      zoneDescent: zoneDescent ?? this.zoneDescent,
      zoneStop: zoneStop ?? this.zoneStop,
      acwrRecovery: acwrRecovery ?? this.acwrRecovery,
      acwrOptimal: acwrOptimal ?? this.acwrOptimal,
      acwrElevated: acwrElevated ?? this.acwrElevated,
      acwrHighRisk: acwrHighRisk ?? this.acwrHighRisk,
      statPositive: statPositive ?? this.statPositive,
      statCaution: statCaution ?? this.statCaution,
      gapSeries: gapSeries ?? this.gapSeries,
      altitudeLow: altitudeLow ?? this.altitudeLow,
      altitudeMid: altitudeMid ?? this.altitudeMid,
      altitudeHigh: altitudeHigh ?? this.altitudeHigh,
      paceEasy: paceEasy ?? this.paceEasy,
      paceModerate: paceModerate ?? this.paceModerate,
      paceFast: paceFast ?? this.paceFast,
      seriesHiking: seriesHiking ?? this.seriesHiking,
      seriesJogging: seriesJogging ?? this.seriesJogging,
      weatherRain: weatherRain ?? this.weatherRain,
      weatherSolar: weatherSolar ?? this.weatherSolar,
      weatherStorm: weatherStorm ?? this.weatherStorm,
    );
  }

  @override
  HiqeoAnalyticsColors lerp(
    covariant ThemeExtension<HiqeoAnalyticsColors>? other,
    double t,
  ) {
    if (other is! HiqeoAnalyticsColors) return this;
    return HiqeoAnalyticsColors(
      zoneClimb: Color.lerp(zoneClimb, other.zoneClimb, t)!,
      zoneFlat: Color.lerp(zoneFlat, other.zoneFlat, t)!,
      zoneDescent: Color.lerp(zoneDescent, other.zoneDescent, t)!,
      zoneStop: Color.lerp(zoneStop, other.zoneStop, t)!,
      acwrRecovery: Color.lerp(acwrRecovery, other.acwrRecovery, t)!,
      acwrOptimal: Color.lerp(acwrOptimal, other.acwrOptimal, t)!,
      acwrElevated: Color.lerp(acwrElevated, other.acwrElevated, t)!,
      acwrHighRisk: Color.lerp(acwrHighRisk, other.acwrHighRisk, t)!,
      statPositive: Color.lerp(statPositive, other.statPositive, t)!,
      statCaution: Color.lerp(statCaution, other.statCaution, t)!,
      gapSeries: Color.lerp(gapSeries, other.gapSeries, t)!,
      altitudeLow: Color.lerp(altitudeLow, other.altitudeLow, t)!,
      altitudeMid: Color.lerp(altitudeMid, other.altitudeMid, t)!,
      altitudeHigh: Color.lerp(altitudeHigh, other.altitudeHigh, t)!,
      paceEasy: Color.lerp(paceEasy, other.paceEasy, t)!,
      paceModerate: Color.lerp(paceModerate, other.paceModerate, t)!,
      paceFast: Color.lerp(paceFast, other.paceFast, t)!,
      seriesHiking: Color.lerp(seriesHiking, other.seriesHiking, t)!,
      seriesJogging: Color.lerp(seriesJogging, other.seriesJogging, t)!,
      weatherRain: Color.lerp(weatherRain, other.weatherRain, t)!,
      weatherSolar: Color.lerp(weatherSolar, other.weatherSolar, t)!,
      weatherStorm: Color.lerp(weatherStorm, other.weatherStorm, t)!,
    );
  }
}

/// Jarak antar elemen. Skala 4 px.
class HiqeoSpacing {
  const HiqeoSpacing._();

  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;

  static const EdgeInsets page = EdgeInsets.symmetric(horizontal: lg);
}

/// Sudut pembulatan.
class HiqeoRadius {
  const HiqeoRadius._();

  static const double card = 18;
  static const double floating = 16;
  static const double hero = 28;
  static const double navbar = 32;
  static const double pill = 999;
}

/// Ukuran tetap dari rancangan.
class HiqeoMetrics {
  const HiqeoMetrics._();

  static const double navbarHeight = 64;
  static const double navbarBottomMargin = 12;
  static const double navbarInset = 16;
  static const double minTouchTarget = 44;
  static const double iconStroke = 1.8;
  static const double navbarPillWidth = 66;
  static const double navbarPillHeight = 52;
  static const double buttonPairGap = 12;

  /// Jarak dari tepi bawah layar ke atas navbar mengambang: tinggi navbar,
  /// margin bawah 12 px, dan inset sistem (gestur atau tombol navigasi).
  ///
  /// Dipakai untuk padding bawah isi tab supaya tidak tertutup navbar.
  static double floatingBottomInset(double systemInset) =>
      navbarHeight + navbarBottomMargin + systemInset;
}

/// Parameter liquid glass.
class HiqeoGlass {
  const HiqeoGlass._();

  /// Blur latar kaca standar (sigma 14) dan saturasi 1,5 (150%).
  static const double blurSigma = 14;
  static const double saturation = 1.5;
  static const double borderWidth = 1;

  /// Kilau tepi atas 1 px pada sisi atas kaca.
  static const double highlightWidth = 1;

  static BoxShadow shadow(HiqeoColors colors) => BoxShadow(
        color: colors.glassShadow,
        blurRadius: 24,
        offset: const Offset(0, 8),
      );
}

/// Parameter gooey (metaball): bentuk dikaburkan lalu alfa dipangkas dengan
/// alfa' = alfa * [alphaScale] + [alphaShift], sehingga tepi kabur menyatu
/// menjadi jembatan cair.
///
/// [ColorFilter.matrix] bekerja pada kanal 0–255, bukan 0–1 seperti filter CSS.
/// Nilai CSS `alpha' = alpha * 20 - 9` karena itu setara geseran -9 × 255.
class HiqeoGooey {
  const HiqeoGooey._();

  static const double blurSigma = 6;
  static const double alphaScale = 20;
  static const double alphaShift = -2295;
}

/// Durasi dan kurva animasi.
class HiqeoMotion {
  const HiqeoMotion._();

  static const Duration fast = Duration(milliseconds: 140);
  static const Duration press = Duration(milliseconds: 180);
  static const Duration spring = Duration(milliseconds: 420);
  static const Duration screenFade = Duration(milliseconds: 260);

  static const Curve standard = Curves.easeOutCubic;
}
