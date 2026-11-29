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
