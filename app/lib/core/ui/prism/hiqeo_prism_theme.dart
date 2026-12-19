import 'dart:async';
import 'dart:collection';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

/// Token desain Hiqeo 2.0 (Alpine Frost Light & Obsidian Dark).
@immutable
class HiqeoPrismTheme extends ThemeExtension<HiqeoPrismTheme> {
  const HiqeoPrismTheme({
    required this.brightness,
    required this.canvasColor,
    required this.microDotColor,
    required this.cardSurface,
    required this.cardSpecularTop,
    required this.cardBorderSubtle,
    required this.textPrimary,
    required this.textSecondary,
    required this.ctaBackground,
    required this.ctaForeground,
    required this.accentTeal,
    required this.crimson,
    required this.emerald,
  });

  /// Tema bawaan mode terang: Alpine Frost.
  static const HiqeoPrismTheme alpineFrost = HiqeoPrismTheme(
    brightness: Brightness.light,
    canvasColor: Color(0xFFEEF2F7),
    microDotColor: Color(0x16111827),
    cardSurface: Color(0xDBFFFFFF), // #FFFFFF 86%
    cardSpecularTop: Color(0xE6FFFFFF),
    cardBorderSubtle: Color(0x1A0F172A),
    textPrimary: Color(0xFF111827),
    textSecondary: Color(0xFF475569),
    ctaBackground: Color(0xFF182032),
    ctaForeground: Color(0xFFF8FAFC),
    accentTeal: Color(0xFF0F766E),
    crimson: Color(0xFFB82934),
    emerald: Color(0xFF15803D),
  );

  /// Tema mode gelap: Obsidian.
  static const HiqeoPrismTheme obsidian = HiqeoPrismTheme(
    brightness: Brightness.dark,
    canvasColor: Color(0xFF080B12),
    microDotColor: Color(0x1AF5F7FA),
    cardSurface: Color(0xC7161B27), // #161B27 78%
    cardSpecularTop: Color(0x38FFFFFF),
    cardBorderSubtle: Color(0x1FFFFFFF),
    textPrimary: Color(0xFFF5F7FA),
    textSecondary: Color(0xFF9BA6B8),
    ctaBackground: Color(0xFFF4F1EA),
    ctaForeground: Color(0xFF121622),
    accentTeal: Color(0xFF2DD4BF),
    crimson: Color(0xFFF87171),
    emerald: Color(0xFF4ADE80),
  );

  final Brightness brightness;
  final Color canvasColor;
  final Color microDotColor;
  final Color cardSurface;
  final Color cardSpecularTop;
  final Color cardBorderSubtle;
  final Color textPrimary;
  final Color textSecondary;
  final Color ctaBackground;
  final Color ctaForeground;
  final Color accentTeal;
  final Color crimson;
  final Color emerald;

  bool get isDark => brightness == Brightness.dark;

  static HiqeoPrismTheme of(BuildContext context) {
    final theme = Theme.of(context);
    final ext = theme.extension<HiqeoPrismTheme>();
    if (ext != null) return ext;
    return theme.brightness == Brightness.dark ? obsidian : alpineFrost;
  }

  @override
  HiqeoPrismTheme copyWith({
    Brightness? brightness,
    Color? canvasColor,
    Color? microDotColor,
    Color? cardSurface,
    Color? cardSpecularTop,
    Color? cardBorderSubtle,
    Color? textPrimary,
    Color? textSecondary,
    Color? ctaBackground,
    Color? ctaForeground,
    Color? accentTeal,
    Color? crimson,
    Color? emerald,
  }) {
    return HiqeoPrismTheme(
      brightness: brightness ?? this.brightness,
      canvasColor: canvasColor ?? this.canvasColor,
      microDotColor: microDotColor ?? this.microDotColor,
      cardSurface: cardSurface ?? this.cardSurface,
      cardSpecularTop: cardSpecularTop ?? this.cardSpecularTop,
      cardBorderSubtle: cardBorderSubtle ?? this.cardBorderSubtle,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      ctaBackground: ctaBackground ?? this.ctaBackground,
      ctaForeground: ctaForeground ?? this.ctaForeground,
      accentTeal: accentTeal ?? this.accentTeal,
      crimson: crimson ?? this.crimson,
      emerald: emerald ?? this.emerald,
    );
  }

  @override
  HiqeoPrismTheme lerp(
      covariant ThemeExtension<HiqeoPrismTheme>? other, double t) {
    if (other is! HiqeoPrismTheme) return this;
    return HiqeoPrismTheme(
      brightness: t < 0.5 ? brightness : other.brightness,
      canvasColor: Color.lerp(canvasColor, other.canvasColor, t)!,
      microDotColor: Color.lerp(microDotColor, other.microDotColor, t)!,
      cardSurface: Color.lerp(cardSurface, other.cardSurface, t)!,
      cardSpecularTop: Color.lerp(cardSpecularTop, other.cardSpecularTop, t)!,
      cardBorderSubtle:
          Color.lerp(cardBorderSubtle, other.cardBorderSubtle, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      ctaBackground: Color.lerp(ctaBackground, other.ctaBackground, t)!,
      ctaForeground: Color.lerp(ctaForeground, other.ctaForeground, t)!,
      accentTeal: Color.lerp(accentTeal, other.accentTeal, t)!,
      crimson: Color.lerp(crimson, other.crimson, t)!,
      emerald: Color.lerp(emerald, other.emerald, t)!,
    );
  }
}

/// Lapisan kisi mikro-titik ringan yang di-cache sebagai [ui.Picture].
class HiqeoMicroDotGrid extends StatelessWidget {
  const HiqeoMicroDotGrid({
    super.key,
    this.dotColor,
    this.spacing = 18.0,
    this.dotRadius = 0.85,
  });

  final Color? dotColor;
  final double spacing;
  final double dotRadius;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          isComplex: true,
          willChange: false,
          painter: HiqeoMicroDotGridPainter(
            dotColor: dotColor ?? prism.microDotColor,
            spacing: spacing,
            dotRadius: dotRadius,
          ),
        ),
      ),
    );
  }
}

class HiqeoMicroDotGridPainter extends CustomPainter {
  const HiqeoMicroDotGridPainter({
    required this.dotColor,
    this.spacing = 18.0,
    this.dotRadius = 0.85,
  });

  final Color dotColor;
  final double spacing;
  final double dotRadius;

  static final LinkedHashMap<String, ui.Picture> _pictureCache =
      LinkedHashMap<String, ui.Picture>();
  static const int _maxCacheEntries = 8;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0 || spacing <= 0) return;
    final wBucket = (size.width / 8.0).ceil() * 8;
    final hBucket = (size.height / 8.0).ceil() * 8;
    final key =
        '$wBucket:$hBucket:${dotColor.toARGB32()}:${spacing.toStringAsFixed(1)}';

    var picture = _pictureCache.remove(key);
    if (picture == null) {
      final recorder = ui.PictureRecorder();
      final recCanvas = Canvas(
        recorder,
        Rect.fromLTWH(0, 0, wBucket.toDouble(), hBucket.toDouble()),
      );
      final paint = Paint()
        ..color = dotColor
        ..isAntiAlias = true;
      final startOffset = spacing * 0.5;
      for (double y = startOffset; y < hBucket; y += spacing) {
        for (double x = startOffset; x < wBucket; x += spacing) {
          recCanvas.drawCircle(Offset(x, y), dotRadius, paint);
        }
      }
      picture = recorder.endRecording();
      if (_pictureCache.length >= _maxCacheEntries) {
        final oldestKey = _pictureCache.keys.first;
        _pictureCache.remove(oldestKey)?.dispose();
      }
    }
    _pictureCache[key] = picture;

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawPicture(picture);
    canvas.restore();
  }

  @override
  bool shouldRepaint(HiqeoMicroDotGridPainter oldDelegate) =>
      oldDelegate.dotColor != dotColor ||
      oldDelegate.spacing != spacing ||
      oldDelegate.dotRadius != dotRadius;
}

/// Fitur tipografi tabular-nums wajib untuk angka telemetri, jarak, pace, mdpl, dan langkah.
const List<ui.FontFeature> kHiqeoTabularFigures = <ui.FontFeature>[
  ui.FontFeature.tabularFigures(),
];

/// Garis pemisah tipis Open Canvas (0,5-1 px beropasitas rendah) dengan whitespace lega.
class HiqeoOpenCanvasDivider extends StatelessWidget {
  const HiqeoOpenCanvasDivider({
    super.key,
    this.verticalSpacing = 24.0,
    this.thickness = 0.75,
    this.indent = 0.0,
    this.endIndent = 0.0,
  });

  final double verticalSpacing;
  final double thickness;
  final double indent;
  final double endIndent;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final half = (verticalSpacing * 0.5).clamp(0.0, 48.0);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: half),
      child: Divider(
        height: thickness,
        thickness: thickness,
        indent: indent,
        endIndent: endIndent,
        color: prism.cardBorderSubtle,
      ),
    );
  }
}

/// Scope yang mempertahankan bingkai & tonal surface kartu standar hanya pada
/// halaman pengecualian: Beranda, Panduan Pemula & Keselamatan, dan Pengaturan.
class HiqeoSurfaceStyleScope extends InheritedWidget {
  const HiqeoSurfaceStyleScope({
    super.key,
    required this.framedCards,
    required super.child,
  });

  final bool framedCards;

  static bool isFramed(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<HiqeoSurfaceStyleScope>();
    return scope?.framedCards ?? false;
  }

  @override
  bool updateShouldNotify(HiqeoSurfaceStyleScope oldWidget) =>
      oldWidget.framedCards != framedCards;
}

/// Permukaan kartu telemetri yang mengikuti aturan Open Canvas secara global
/// (tanpa border & tanpa tonal surface), kecuali di dalam [HiqeoSurfaceStyleScope]
/// (`framedCards: true`), saat `framed: true`, atau kontrol kapsul pil (`borderRadius >= 900`).
class HiqeoTelemetrySurface extends StatelessWidget {
  const HiqeoTelemetrySurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.borderRadius = 24,
    this.backgroundColor,
    this.borderColor,
    this.onTap,
    this.semanticLabel,
    this.framed,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final Color? backgroundColor;
  final Color? borderColor;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final bool? framed;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final useFramed = framed ??
        (HiqeoSurfaceStyleScope.isFramed(context) || borderRadius >= 900.0);
    final radius = BorderRadius.circular(borderRadius);

    Widget content;
    if (!useFramed) {
      content = onTap != null
          ? Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: radius,
                onTap: onTap,
                child: Padding(padding: padding, child: child),
              ),
            )
          : Padding(padding: padding, child: child);
    } else {
      final fill = backgroundColor ?? prism.cardSurface;
      content = CustomPaint(
        foregroundPainter: _PrismSpecularBorderPainter(
          borderRadius: borderRadius,
          topColor: borderColor ?? prism.cardSpecularTop,
          bottomColor: borderColor ?? prism.cardBorderSubtle,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: fill,
            borderRadius: radius,
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: prism.isDark
                    ? const Color(0x3D000000)
                    : const Color(0x140F172A),
                blurRadius: 18,
                spreadRadius: -4,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: onTap != null
                ? Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      borderRadius: radius,
                      onTap: onTap,
                      child: Padding(padding: padding, child: child),
                    ),
                  )
                : Padding(padding: padding, child: child),
          ),
        ),
      );
    }

    if (margin != null) {
      content = Padding(padding: margin!, child: content);
    }
    if (semanticLabel != null) {
      content = Semantics(
        label: semanticLabel,
        button: onTap != null,
        container: true,
        child: content,
      );
    }
    return content;
  }
}

class _PrismSpecularBorderPainter extends CustomPainter {
  const _PrismSpecularBorderPainter({
    required this.borderRadius,
    required this.topColor,
    required this.bottomColor,
  });

  final double borderRadius;
  final Color topColor;
  final Color bottomColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(0.5),
      Radius.circular((borderRadius - 0.5).clamp(0.0, 999.0)),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[topColor, bottomColor],
      ).createShader(rect);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(_PrismSpecularBorderPainter oldDelegate) =>
      oldDelegate.borderRadius != borderRadius ||
      oldDelegate.topColor != topColor ||
      oldDelegate.bottomColor != bottomColor;
}

/// Cache global [ui.FragmentProgram] agar seluruh kartu mesh 4-hue berbagi satu
/// instans shader terkompilasi tanpa membebani RAM pada perangkat Android 3-4 GB.
class _HiqeoMeshShaderStore {
  _HiqeoMeshShaderStore._();

  static const String _assetPath = 'shaders/hiqeo_mesh.frag';
  static ui.FragmentProgram? _cachedProgram;
  static Future<ui.FragmentProgram?>? _pendingLoad;
  static bool _failed = false;

  static ui.FragmentProgram? get cachedProgram => _cachedProgram;

  static Future<ui.FragmentProgram?> load() {
    if (_cachedProgram != null) {
      return Future<ui.FragmentProgram?>.value(_cachedProgram);
    }
    if (_failed) {
      return Future<ui.FragmentProgram?>.value(null);
    }
    final existing = _pendingLoad;
    if (existing != null) return existing;

    final future = () async {
      try {
        final program = await ui.FragmentProgram.fromAsset(_assetPath);
        _cachedProgram = program;
        return program;
      } catch (_) {
        _failed = true;
        return null;
      } finally {
        _pendingLoad = null;
      }
    }();
    _pendingLoad = future;
    return future;
  }
}

/// Identifier palet unik untuk setiap kartu gradien mesh 4-hue di seluruh Hiqeo.
/// Setiap kartu wajib memakai 1 ID unik (0 duplikat antar fitur).
enum HiqeoMeshPaletteId {
  sunburstSummit,
  mintGlacier,
  alpineSky,
  alpineCloudMist,
  alpineMonsoon,
  irisSilk,
  peachSunrise,
  auroraOrchid,
  alpenglowRose,
  cobaltMist,
  twilightCitrus,
  glacierSapphire,
  coralBlossom,
  emeraldBreeze,
  veridianLagoon,
  amberMeadow,
  limeFjord,
  apricotRidge,
  aquaSprint,
  rosewoodSummit,
  jadePulse,
  periwinkleCrest,
  crimsonBeacon,
  solsticeGold,
  plusStarterAmber,
  plusStudentTeal,
  plusAnnualViolet,
  plusUltimaChampagne,
  subActiveEmerald,
  subGraceOchre,
  subExpiredPlum,
  subFreeSlate,
  kartuAlpenglowDot,
  kartuEditorialPoster,
  kartuPrismGlassHud,
  kartuAlpinePolaroid,
  kartuSplitTelemetry,
  kartuRadialDial,
  kartuClearStoryStamp,
  kartuObsidianTopo,
  leaderboardCrown,
  streakPrismAurora,
  storyBadgeCanvas,
}

@immutable
class HiqeoResolvedMeshSpec {
  const HiqeoResolvedMeshSpec({
    required this.colors,
    required this.glowColor,
    required this.secondaryGlowColor,
    required this.foregroundColor,
    required this.secondaryForegroundColor,
    required this.isBrightSurface,
  });

  final List<Color> colors;
  final Color glowColor;
  final Color secondaryGlowColor;
  final Color foregroundColor;
  final Color secondaryForegroundColor;
  final bool isBrightSurface;

  static HiqeoResolvedMeshSpec lerp(
    HiqeoResolvedMeshSpec a,
    HiqeoResolvedMeshSpec b,
    double t,
  ) {
    return HiqeoResolvedMeshSpec(
      colors: <Color>[
        for (var i = 0; i < 4; i++) Color.lerp(a.colors[i], b.colors[i], t)!,
      ],
      glowColor: Color.lerp(a.glowColor, b.glowColor, t)!,
      secondaryGlowColor:
          Color.lerp(a.secondaryGlowColor, b.secondaryGlowColor, t)!,
      foregroundColor: Color.lerp(a.foregroundColor, b.foregroundColor, t)!,
      secondaryForegroundColor: Color.lerp(
        a.secondaryForegroundColor,
        b.secondaryForegroundColor,
        t,
      )!,
      isBrightSurface: t < 0.5 ? a.isBrightSurface : b.isBrightSurface,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HiqeoResolvedMeshSpec &&
          glowColor == other.glowColor &&
          secondaryGlowColor == other.secondaryGlowColor &&
          foregroundColor == other.foregroundColor &&
          secondaryForegroundColor == other.secondaryForegroundColor &&
          isBrightSurface == other.isBrightSurface &&
          _colorListsEqual(colors, other.colors);

  @override
  int get hashCode => Object.hash(
        Object.hashAll(colors),
        glowColor,
        secondaryGlowColor,
        foregroundColor,
        secondaryForegroundColor,
        isBrightSurface,
      );

  static bool _colorListsEqual(List<Color> a, List<Color> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Palet 4-hue cerah terpadu (Obsidian & Alpine Frost menggunakan gradien yang
/// sama persis) dengan tinta kontras tinggi berstandar WCAG AA.
@immutable
class HiqeoMeshPaletteSpec {
  const HiqeoMeshPaletteSpec({
    required this.colors,
    required this.glowColor,
    required this.secondaryGlowColor,
  });

  static const Color gradientPrimaryInk = Color(0xFF0B1020);
  static const Color gradientSecondaryInk = Color(0xFF1E293B);

  /// Mengangkat kecerahan stop warna gradien fallback bila luminansinya terlalu
  /// gelap bagi tinta gelap, menyamai `brightLift` di shader GLSL.
  @visibleForTesting
  static Color ensureBrightGradientStopContrast(
    Color stop, {
    double minLuminance = 0.34,
  }) {
    if (stop.computeLuminance() >= minLuminance) return stop;
    var candidate = stop;
    for (var step = 1; step <= 12; step++) {
      candidate = Color.lerp(stop, const Color(0xFFF5F8FF), step / 12.0)!;
      if (candidate.computeLuminance() >= minLuminance) {
        return candidate;
      }
    }
    return const Color(0xFFF5F8FF);
  }

  final List<Color> colors;
  final Color glowColor;
  final Color secondaryGlowColor;

  HiqeoResolvedMeshSpec resolve(Brightness brightness) {
    return HiqeoResolvedMeshSpec(
      colors: colors,
      glowColor: glowColor,
      secondaryGlowColor: secondaryGlowColor,
      foregroundColor: gradientPrimaryInk,
      secondaryForegroundColor: gradientSecondaryInk,
      isBrightSurface: true,
    );
  }

  static HiqeoResolvedMeshSpec resolveId(
    HiqeoMeshPaletteId id,
    Brightness brightness,
  ) =>
      of(id).resolve(brightness);

  static HiqeoMeshPaletteSpec of(HiqeoMeshPaletteId id) => switch (id) {
        // 1. Beranda - Elevasi Maks (Sunburst Summit)
        HiqeoMeshPaletteId.sunburstSummit => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFFFB703),
              Color(0xFFFFE45E),
              Color(0xFFF3E8CE),
              Color(0xFF7EB8DC),
            ],
            glowColor: Color(0xFFFFB703),
            secondaryGlowColor: Color(0xFF7EB8DC),
          ),
        // 2. Beranda - Hiking Terakhir (Mint Glacier)
        HiqeoMeshPaletteId.mintGlacier => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFE6FFF7),
              Color(0xFF6EE7B7),
              Color(0xFF2DD4BF),
              Color(0xFF38BDF8),
            ],
            glowColor: Color(0xFF2DD4BF),
            secondaryGlowColor: Color(0xFF38BDF8),
          ),
        // 3. Beranda - Cuaca Rute: Cerah (Alpine Sky)
        HiqeoMeshPaletteId.alpineSky => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFF87CEFA),
              Color(0xFFF4EDE4),
              Color(0xFF60A5FA),
              Color(0xFF2563EB),
            ],
            glowColor: Color(0xFF60A5FA),
            secondaryGlowColor: Color(0xFF2563EB),
          ),
        // 4. Beranda - Cuaca Rute: Berawan (Alpine Cloud Mist)
        HiqeoMeshPaletteId.alpineCloudMist => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFF0F7FF),
              Color(0xFFCBD5E1),
              Color(0xFF93C5FD),
              Color(0xFF818CF8),
            ],
            glowColor: Color(0xFF93C5FD),
            secondaryGlowColor: Color(0xFF818CF8),
          ),
        // 5. Beranda - Cuaca Rute: Hujan (Alpine Monsoon)
        HiqeoMeshPaletteId.alpineMonsoon => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFE0F7FF),
              Color(0xFF7DD3FC),
              Color(0xFF60A5FA),
              Color(0xFF3B82F6),
            ],
            glowColor: Color(0xFF3B82F6),
            secondaryGlowColor: Color(0xFF7DD3FC),
          ),
        // 6. Profil - Pendakian (Iris Silk)
        HiqeoMeshPaletteId.irisSilk => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFF8FAFF),
              Color(0xFFD4B3FF),
              Color(0xFF5C6CFF),
              Color(0xFF85D8FF),
            ],
            glowColor: Color(0xFF5C6CFF),
            secondaryGlowColor: Color(0xFFD4B3FF),
          ),
        // 7. Profil - Km Jarak (Peach Sunrise)
        HiqeoMeshPaletteId.peachSunrise => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFFFF4E6),
              Color(0xFFFFCC80),
              Color(0xFFFF8A65),
              Color(0xFFF48FB1),
            ],
            glowColor: Color(0xFFFF8A65),
            secondaryGlowColor: Color(0xFFF48FB1),
          ),
        // 8. Profil - Maks mdpl (Aurora Orchid)
        HiqeoMeshPaletteId.auroraOrchid => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFF00D4FF),
              Color(0xFFC2D9FF),
              Color(0xFFD99BFF),
              Color(0xFF7C3AED),
            ],
            glowColor: Color(0xFF00D4FF),
            secondaryGlowColor: Color(0xFF7C3AED),
          ),
        // 9. Detail Gunung - Hero Elevasi Puncak (Alpenglow Rose)
        HiqeoMeshPaletteId.alpenglowRose => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFFFF1F2),
              Color(0xFFFDA4AF),
              Color(0xFFC084FC),
              Color(0xFF60A5FA),
            ],
            glowColor: Color(0xFFC084FC),
            secondaryGlowColor: Color(0xFFFDA4AF),
          ),
        // 10. Cuaca Rute - Hero Suhu Puncak (Cobalt Mist)
        HiqeoMeshPaletteId.cobaltMist => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFE0F2FE),
              Color(0xFF7DD3FC),
              Color(0xFF818CF8),
              Color(0xFF34D399),
            ],
            glowColor: Color(0xFF7DD3FC),
            secondaryGlowColor: Color(0xFF818CF8),
          ),
        // 11. Estimasi - Hero Total Pulang-Pergi (Twilight Citrus)
        HiqeoMeshPaletteId.twilightCitrus => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFFEF9C3),
              Color(0xFFFDE047),
              Color(0xFFFB923C),
              Color(0xFFE879F9),
            ],
            glowColor: Color(0xFFFB923C),
            secondaryGlowColor: Color(0xFFE879F9),
          ),
        // 12. Profil Pendaki Lain - Gunung Didaki (Glacier Sapphire)
        HiqeoMeshPaletteId.glacierSapphire => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFECFEFF),
              Color(0xFF67E8F9),
              Color(0xFF60A5FA),
              Color(0xFFA5B4FC),
            ],
            glowColor: Color(0xFF67E8F9),
            secondaryGlowColor: Color(0xFFA5B4FC),
          ),
        // 13. Profil Pendaki Lain - Total Jarak (Coral Blossom)
        HiqeoMeshPaletteId.coralBlossom => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFFFF7ED),
              Color(0xFFFDBA74),
              Color(0xFFFB7185),
              Color(0xFFF472B6),
            ],
            glowColor: Color(0xFFFB7185),
            secondaryGlowColor: Color(0xFFFDBA74),
          ),
        // 14. Profil Pendaki Lain - Total Waktu (Emerald Breeze)
        HiqeoMeshPaletteId.emeraldBreeze => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFECFDF5),
              Color(0xFF86EFAC),
              Color(0xFF2DD4BF),
              Color(0xFF60A5FA),
            ],
            glowColor: Color(0xFF2DD4BF),
            secondaryGlowColor: Color(0xFF86EFAC),
          ),
        // 15. Analitik Lanjutan - Hero Ringkasan (Veridian Lagoon)
        HiqeoMeshPaletteId.veridianLagoon => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFF0FDFA),
              Color(0xFF5EEAD4),
              Color(0xFF38BDF8),
              Color(0xFFA78BFA),
            ],
            glowColor: Color(0xFF5EEAD4),
            secondaryGlowColor: Color(0xFFA78BFA),
          ),
        // 16. Detail Riwayat - Hero Hiking (Amber Meadow)
        HiqeoMeshPaletteId.amberMeadow => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFFFFBEB),
              Color(0xFFFCD34D),
              Color(0xFFA3E635),
              Color(0xFF38BDF8),
            ],
            glowColor: Color(0xFFFCD34D),
            secondaryGlowColor: Color(0xFFA3E635),
          ),
        // 17. Detail Riwayat - Hero Jogging (Lime Fjord)
        HiqeoMeshPaletteId.limeFjord => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFF7FEE7),
              Color(0xFFBEF264),
              Color(0xFF34D399),
              Color(0xFF22D3EE),
            ],
            glowColor: Color(0xFF34D399),
            secondaryGlowColor: Color(0xFF22D3EE),
          ),
        // 18. Pilih Mode Lacak - Kartu Hiking (Apricot Ridge)
        HiqeoMeshPaletteId.apricotRidge => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFFFF5EB),
              Color(0xFFFDBA74),
              Color(0xFFFBBF24),
              Color(0xFFC084FC),
            ],
            glowColor: Color(0xFFFBBF24),
            secondaryGlowColor: Color(0xFFC084FC),
          ),
        // 19. Pilih Mode Lacak - Kartu Jogging (Aqua Sprint)
        HiqeoMeshPaletteId.aquaSprint => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFE0FCFF),
              Color(0xFF22D3EE),
              Color(0xFF34D399),
              Color(0xFF60A5FA),
            ],
            glowColor: Color(0xFF22D3EE),
            secondaryGlowColor: Color(0xFF34D399),
          ),
        // 20. Lacak Aktif - Timer Hiking (Rosewood Summit)
        HiqeoMeshPaletteId.rosewoodSummit => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFFDF2F8),
              Color(0xFFF9A8D4),
              Color(0xFFFBBF24),
              Color(0xFF818CF8),
            ],
            glowColor: Color(0xFFF9A8D4),
            secondaryGlowColor: Color(0xFF818CF8),
          ),
        // 21. Lacak Aktif - Timer Jogging (Jade Pulse)
        HiqeoMeshPaletteId.jadePulse => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFE6FFFA),
              Color(0xFF4ADE80),
              Color(0xFF2DD4BF),
              Color(0xFF38BDF8),
            ],
            glowColor: Color(0xFF4ADE80),
            secondaryGlowColor: Color(0xFF2DD4BF),
          ),
        // 22. Siap Naik - Kartu Gunung & Jalur Terpilih (Periwinkle Crest)
        HiqeoMeshPaletteId.periwinkleCrest => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFEEF2FF),
              Color(0xFFA5B4FC),
              Color(0xFF67E8F9),
              Color(0xFFF9A8D4),
            ],
            glowColor: Color(0xFFA5B4FC),
            secondaryGlowColor: Color(0xFF67E8F9),
          ),
        // 23. SOS Darurat - Hero SOS (Crimson Beacon)
        HiqeoMeshPaletteId.crimsonBeacon => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFFFF1F2),
              Color(0xFFFCA5A5),
              Color(0xFFFB7185),
              Color(0xFFFDBA74),
            ],
            glowColor: Color(0xFFFB7185),
            secondaryGlowColor: Color(0xFFFCA5A5),
          ),
        // 24. Rekap Tahunan - Hero Rekap (Solstice Gold)
        HiqeoMeshPaletteId.solsticeGold => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFFFFBEB),
              Color(0xFFFDE68A),
              Color(0xFFFB7185),
              Color(0xFFA78BFA),
            ],
            glowColor: Color(0xFFFDE68A),
            secondaryGlowColor: Color(0xFFFB7185),
          ),
        // 25. Paywall Hiqeo Plus - Paket Starter (Plus Starter Amber)
        HiqeoMeshPaletteId.plusStarterAmber => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFFEFCE8),
              Color(0xFFFDE047),
              Color(0xFFFDBA74),
              Color(0xFFFCA5A5),
            ],
            glowColor: Color(0xFFFDBA74),
            secondaryGlowColor: Color(0xFFFDE047),
          ),
        // 26. Paywall Hiqeo Plus - Paket Pelajar (Plus Student Teal)
        HiqeoMeshPaletteId.plusStudentTeal => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFECFEFF),
              Color(0xFF5EEAD4),
              Color(0xFF34D399),
              Color(0xFF93C5FD),
            ],
            glowColor: Color(0xFF5EEAD4),
            secondaryGlowColor: Color(0xFF93C5FD),
          ),
        // 27. Paywall Hiqeo Plus - Paket Tahunan (Plus Annual Violet)
        HiqeoMeshPaletteId.plusAnnualViolet => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFF5F3FF),
              Color(0xFFC4B5FD),
              Color(0xFFF0ABFC),
              Color(0xFF93C5FD),
            ],
            glowColor: Color(0xFFC4B5FD),
            secondaryGlowColor: Color(0xFFF0ABFC),
          ),
        // 28. Paywall Hiqeo Plus - Paket Ultima / Founding (Plus Ultima Champagne)
        HiqeoMeshPaletteId.plusUltimaChampagne => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFFFFDF2),
              Color(0xFFFDE68A),
              Color(0xFFFBBF24),
              Color(0xFFF472B6),
            ],
            glowColor: Color(0xFFFBBF24),
            secondaryGlowColor: Color(0xFFF472B6),
          ),
        // 29. Kelola Langganan - Active (Sub Active Emerald)
        HiqeoMeshPaletteId.subActiveEmerald => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFECFDF5),
              Color(0xFF6EE7B7),
              Color(0xFFA3E635),
              Color(0xFF67E8F9),
            ],
            glowColor: Color(0xFF6EE7B7),
            secondaryGlowColor: Color(0xFF67E8F9),
          ),
        // 30. Kelola Langganan - Masa Tenggang (Sub Grace Ochre)
        HiqeoMeshPaletteId.subGraceOchre => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFFFFBEB),
              Color(0xFFFDE047),
              Color(0xFFFB923C),
              Color(0xFFFDA4AF),
            ],
            glowColor: Color(0xFFFB923C),
            secondaryGlowColor: Color(0xFFFDE047),
          ),
        // 31. Kelola Langganan - Berakhir (Sub Expired Plum)
        HiqeoMeshPaletteId.subExpiredPlum => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFFDF4FF),
              Color(0xFFF0ABFC),
              Color(0xFFFDA4AF),
              Color(0xFFC4B5FD),
            ],
            glowColor: Color(0xFFF0ABFC),
            secondaryGlowColor: Color(0xFFC4B5FD),
          ),
        // 32. Kelola Langganan - Gratis (Sub Free Slate)
        HiqeoMeshPaletteId.subFreeSlate => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFF1F5F9),
              Color(0xFFBAE6FD),
              Color(0xFFC7D2FE),
              Color(0xFF99F6E4),
            ],
            glowColor: Color(0xFFBAE6FD),
            secondaryGlowColor: Color(0xFFC7D2FE),
          ),
        // 33. Kartu Bagikan - Alpenglow Dot
        HiqeoMeshPaletteId.kartuAlpenglowDot => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFFFF5F5),
              Color(0xFFFDBA74),
              Color(0xFFF472B6),
              Color(0xFFA78BFA),
            ],
            glowColor: Color(0xFFF472B6),
            secondaryGlowColor: Color(0xFFA78BFA),
          ),
        // 34. Kartu Bagikan - Editorial Poster
        HiqeoMeshPaletteId.kartuEditorialPoster => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFFAF5FF),
              Color(0xFFE9D5FF),
              Color(0xFFF9A8D4),
              Color(0xFF93C5FD),
            ],
            glowColor: Color(0xFFE9D5FF),
            secondaryGlowColor: Color(0xFF93C5FD),
          ),
        // 35. Kartu Bagikan - Prism Glass HUD
        HiqeoMeshPaletteId.kartuPrismGlassHud => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFF0F9FF),
              Color(0xFF7DD3FC),
              Color(0xFF5EEAD4),
              Color(0xFFC4B5FD),
            ],
            glowColor: Color(0xFF7DD3FC),
            secondaryGlowColor: Color(0xFF5EEAD4),
          ),
        // 36. Kartu Bagikan - Alpine Polaroid
        HiqeoMeshPaletteId.kartuAlpinePolaroid => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFFFFDF0),
              Color(0xFFFDE68A),
              Color(0xFFA7F3D0),
              Color(0xFF93C5FD),
            ],
            glowColor: Color(0xFFFDE68A),
            secondaryGlowColor: Color(0xFFA7F3D0),
          ),
        // 37. Kartu Bagikan - Split Telemetry
        HiqeoMeshPaletteId.kartuSplitTelemetry => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFF0FDF4),
              Color(0xFF86EFAC),
              Color(0xFF67E8F9),
              Color(0xFFFDBA74),
            ],
            glowColor: Color(0xFF86EFAC),
            secondaryGlowColor: Color(0xFF67E8F9),
          ),
        // 38. Kartu Bagikan - Radial Dial
        HiqeoMeshPaletteId.kartuRadialDial => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFEEF6FF),
              Color(0xFF93C5FD),
              Color(0xFFA5B4FC),
              Color(0xFF5EEAD4),
            ],
            glowColor: Color(0xFF93C5FD),
            secondaryGlowColor: Color(0xFF5EEAD4),
          ),
        // 39. Kartu Bagikan - Clear Story Stamp
        HiqeoMeshPaletteId.kartuClearStoryStamp => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFECFDF5),
              Color(0xFF6EE7B7),
              Color(0xFF38BDF8),
              Color(0xFFC4B5FD),
            ],
            glowColor: Color(0xFF6EE7B7),
            secondaryGlowColor: Color(0xFF38BDF8),
          ),
        // 40. Kartu Bagikan - Obsidian Topo
        HiqeoMeshPaletteId.kartuObsidianTopo => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFEBF8FF),
              Color(0xFF67E8F9),
              Color(0xFF818CF8),
              Color(0xFFF0ABFC),
            ],
            glowColor: Color(0xFF67E8F9),
            secondaryGlowColor: Color(0xFFF0ABFC),
          ),
        // 41. Peringkat #1 Leaderboard Eksklusif (Championship Gold-Bronze-Jade)
        HiqeoMeshPaletteId.leaderboardCrown => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFFAF3DF),
              Color(0xFFE5C158),
              Color(0xFFE6B597),
              Color(0xFFA8D8C8),
            ],
            glowColor: Color(0xFFE5C158),
            secondaryGlowColor: Color(0xFFE6B597),
          ),
        // 42. Pencapaian - Hero Dual-Layer Streak (Streak Prism Aurora)
        HiqeoMeshPaletteId.streakPrismAurora => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFECFDF7),
              Color(0xFF5EEAD4),
              Color(0xFF93C5FD),
              Color(0xFFFDE68A),
            ],
            glowColor: Color(0xFF5EEAD4),
            secondaryGlowColor: Color(0xFFFDE68A),
          ),
        // 43. Editor Kartu Story 9:16 - Kanvas Default (Story Badge Canvas)
        HiqeoMeshPaletteId.storyBadgeCanvas => const HiqeoMeshPaletteSpec(
            colors: <Color>[
              Color(0xFFF8FAFF),
              Color(0xFFA7F3D0),
              Color(0xFFBAE6FD),
              Color(0xFFFED7AA),
            ],
            glowColor: Color(0xFFBAE6FD),
            secondaryGlowColor: Color(0xFFFED7AA),
          ),
      };
}

/// Palet mesh luminis dengan struktur seragam sesuai referensi prism:
/// kanvas terang `#F7F9FF`, jangkar kiri-bawah, mid-left, sky/cyan kanan-bawah,
/// dan *pure soft white bloom* di kanan-atas/tepi atas.
@immutable
class HiqeoMeshPalette {
  const HiqeoMeshPalette({
    required this.topHighlight,
    required this.midLeft,
    required this.bottomLeft,
    required this.centerRight,
    required this.glowColor,
    required this.secondaryGlowColor,
  });

  /// Palet default: Prism Cobalt-Lavender-Cyan (`gradient_style_ref_2.png`).
  const HiqeoMeshPalette.prismCobalt()
      : topHighlight = const Color(0xFFF7F9FF),
        midLeft = const Color(0xFFC596FF),
        bottomLeft = const Color(0xFF4658FF),
        centerRight = const Color(0xFF7BB3FF),
        glowColor = const Color(0xFF5E7BFF),
        secondaryGlowColor = const Color(0xFFA8E0FF);

  /// Variasi dingin gletser/cuaca.
  const HiqeoMeshPalette.glacierCyan()
      : topHighlight = const Color(0xFFF7FAFF),
        midLeft = const Color(0xFF93C5FD),
        bottomLeft = const Color(0xFF2563EB),
        centerRight = const Color(0xFF67E8F9),
        glowColor = const Color(0xFF3B82F6),
        secondaryGlowColor = const Color(0xFF67E8F9);

  /// Variasi hangat keemasan untuk elevasi puncak & rekap tahunan.
  const HiqeoMeshPalette.solarAmber()
      : topHighlight = const Color(0xFFFFFDF7),
        midLeft = const Color(0xFFFDE68A),
        bottomLeft = const Color(0xFFF59E0B),
        centerRight = const Color(0xFF7EB8DC),
        glowColor = const Color(0xFFF59E0B),
        secondaryGlowColor = const Color(0xFF7EB8DC);

  /// Variasi segar mint-lagoon untuk analitik & performa.
  const HiqeoMeshPalette.veridianMint()
      : topHighlight = const Color(0xFFF4FEFC),
        midLeft = const Color(0xFF99F6E4),
        bottomLeft = const Color(0xFF0EA5E9),
        centerRight = const Color(0xFF6EE7B7),
        glowColor = const Color(0xFF2DD4BF),
        secondaryGlowColor = const Color(0xFF38BDF8);

  factory HiqeoMeshPalette.fromId(HiqeoMeshPaletteId id) {
    final spec = HiqeoMeshPaletteSpec.of(id);
    final ordered = orderFourHues(spec.colors);
    return HiqeoMeshPalette(
      topHighlight: ordered[0],
      midLeft: ordered[1],
      bottomLeft: ordered[2],
      centerRight: ordered[3],
      glowColor: spec.glowColor,
      secondaryGlowColor: spec.secondaryGlowColor,
    );
  }

  final Color topHighlight;
  final Color midLeft;
  final Color bottomLeft;
  final Color centerRight;
  final Color glowColor;
  final Color secondaryGlowColor;

  List<Color> get colors => <Color>[
        topHighlight,
        midLeft,
        bottomLeft,
        centerRight,
      ];

  /// Mengurutkan 4 warna sembarang ke peran spasial `[top, midLeft, bottomLeft, centerRight]`.
  static List<Color> orderFourHues(List<Color> raw) {
    assert(raw.length == 4);
    final sorted = List<Color>.of(raw)
      ..sort((a, b) => b.computeLuminance().compareTo(a.computeLuminance()));
    return <Color>[sorted[0], sorted[1], sorted[3], sorted[2]];
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HiqeoMeshPalette &&
          topHighlight == other.topHighlight &&
          midLeft == other.midLeft &&
          bottomLeft == other.bottomLeft &&
          centerRight == other.centerRight &&
          glowColor == other.glowColor &&
          secondaryGlowColor == other.secondaryGlowColor;

  @override
  int get hashCode => Object.hash(
        topHighlight,
        midLeft,
        bottomLeft,
        centerRight,
        glowColor,
        secondaryGlowColor,
      );
}

class _HiqeoMeshSurfaceScope extends InheritedWidget {
  const _HiqeoMeshSurfaceScope({
    required this.spec,
    required super.child,
  });

  final HiqeoResolvedMeshSpec spec;

  static HiqeoResolvedMeshSpec? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<_HiqeoMeshSurfaceScope>()
        ?.spec;
  }

  @override
  bool updateShouldNotify(_HiqeoMeshSurfaceScope oldWidget) =>
      oldWidget.spec != spec;
}

List<BoxShadow> _prismGradientGlowShadows({
  required bool isDark,
  required double intensity,
  required Color glowColor,
  required Color secondaryGlowColor,
}) {
  if (intensity <= 0) return const <BoxShadow>[];
  return <BoxShadow>[
    BoxShadow(
      color: glowColor.withValues(
        alpha: ((isDark ? 0.26 : 0.18) * intensity).clamp(0.0, 0.42),
      ),
      blurRadius: 26,
      spreadRadius: -3,
      offset: const Offset(0, 10),
    ),
    BoxShadow(
      color: secondaryGlowColor.withValues(
        alpha: ((isDark ? 0.14 : 0.10) * intensity).clamp(0.0, 0.28),
      ),
      blurRadius: 15,
      spreadRadius: -5,
      offset: const Offset(0, 4),
    ),
  ];
}

/// Painter mesh luminis multi-titik + *white bloom* + berkas cahaya diagonal:
/// memakai fragment shader GPU sebagai prioritas utama dan fallback `RadialGradient`
/// elips organik tanpa `LinearGradient` datar.
class _PrismMeshGradientPainter extends CustomPainter {
  const _PrismMeshGradientPainter({
    required this.borderRadius,
    required this.colors,
    required this.isBrightSurface,
    this.isDarkTheme = true,
    this.showBorder = true,
    this.shader,
    this.phase,
    this.orderedRoles = false,
  }) : super(repaint: phase);

  final double borderRadius;
  final List<Color> colors;
  final bool isBrightSurface;
  final bool isDarkTheme;
  final bool showBorder;
  final ui.FragmentShader? shader;
  final Animation<double>? phase;
  final bool orderedRoles;

  static const double _twoPi = 2.0 * math.pi;

  static void _drawEllipticalBlob(
    Canvas canvas,
    Size size, {
    required Offset centerFrac,
    required Offset radiusFrac,
    required double angleRad,
    required List<Color> colors,
    required List<double> stops,
  }) {
    final unitCircle = Rect.fromCircle(center: Offset.zero, radius: 1.0);
    canvas.save();
    canvas.translate(size.width * centerFrac.dx, size.height * centerFrac.dy);
    if (angleRad != 0.0) {
      canvas.rotate(angleRad);
    }
    canvas.scale(
      math.max(1.0, size.width * radiusFrac.dx),
      math.max(1.0, size.height * radiusFrac.dy),
    );
    canvas.drawCircle(
      Offset.zero,
      1.0,
      Paint()
        ..shader = RadialGradient(
          colors: colors,
          stops: stops,
        ).createShader(unitCircle),
    );
    canvas.restore();
  }

  static void paintMesh({
    required Canvas canvas,
    required Size size,
    required double borderRadius,
    required List<Color> colors,
    required bool isBrightSurface,
    required bool showBorder,
    required double phaseVal,
    bool isDarkTheme = true,
    bool orderedRoles = false,
    ui.FragmentShader? shader,
  }) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final outerRRect = RRect.fromRectAndRadius(
      rect,
      Radius.circular(borderRadius),
    );
    final roleColors =
        orderedRoles ? colors : HiqeoMeshPalette.orderFourHues(colors);
    final cTop = roleColors[0];
    final cMidLeft = roleColors[1];
    final cBottomLeft = isBrightSurface
        ? HiqeoMeshPaletteSpec.ensureBrightGradientStopContrast(
            roleColors[2],
            minLuminance: 0.24,
          )
        : roleColors[2];
    final cCenterRight = isBrightSurface
        ? HiqeoMeshPaletteSpec.ensureBrightGradientStopContrast(
            roleColors[3],
            minLuminance: 0.30,
          )
        : roleColors[3];

    canvas.save();
    canvas.clipRRect(outerRRect);

    if (shader != null) {
      shader
        ..setFloat(0, size.width)
        ..setFloat(1, size.height)
        ..setFloat(2, phaseVal)
        ..setFloat(3, isBrightSurface ? 1.0 : 0.0)
        ..setFloat(4, cTop.r)
        ..setFloat(5, cTop.g)
        ..setFloat(6, cTop.b)
        ..setFloat(7, cMidLeft.r)
        ..setFloat(8, cMidLeft.g)
        ..setFloat(9, cMidLeft.b)
        ..setFloat(10, cBottomLeft.r)
        ..setFloat(11, cBottomLeft.g)
        ..setFloat(12, cBottomLeft.b)
        ..setFloat(13, cCenterRight.r)
        ..setFloat(14, cCenterRight.g)
        ..setFloat(15, cCenterRight.b);
      canvas.drawRect(rect, Paint()..shader = shader);
    } else {
      final theta = phaseVal * _twoPi;
      final driftX = phaseVal == 0.0 ? 0.0 : 0.032 * math.sin(theta);
      final driftY = phaseVal == 0.0 ? 0.0 : 0.026 * math.cos(theta);

      // Dasar kanvas terang #F7F9FF dibaurkan lembut dengan highlight palet.
      final baseFill = Color.lerp(const Color(0xFFF7F9FF), cTop, 0.32)!;
      canvas.drawRect(rect, Paint()..color = baseFill);

      // 1. Tengah ke kanan-bawah: airy sky / glacier cyan.
      _drawEllipticalBlob(
        canvas,
        size,
        centerFrac: Offset(0.68 + driftX * 0.7, 0.78 + driftY * 0.7),
        radiusFrac: const Offset(0.62, 0.48),
        angleRad: -0.44,
        stops: const <double>[0.0, 0.36, 0.70, 1.0],
        colors: <Color>[
          cCenterRight.withValues(alpha: 0.78),
          cCenterRight.withValues(alpha: 0.46),
          cCenterRight.withValues(alpha: 0.14),
          cCenterRight.withValues(alpha: 0.0),
        ],
      );

      // 2. Tengah-kiri: soft luminous lavender / mid-hue.
      _drawEllipticalBlob(
        canvas,
        size,
        centerFrac: Offset(0.18 - driftX * 0.6, 0.46 - driftY * 0.6),
        radiusFrac: const Offset(0.54, 0.44),
        angleRad: 0.35,
        stops: const <double>[0.0, 0.36, 0.70, 1.0],
        colors: <Color>[
          cMidLeft.withValues(alpha: 0.74),
          cMidLeft.withValues(alpha: 0.42),
          cMidLeft.withValues(alpha: 0.14),
          cMidLeft.withValues(alpha: 0.0),
        ],
      );

      // 3. Kiri-bawah: vibrant cobalt / deep anchor.
      _drawEllipticalBlob(
        canvas,
        size,
        centerFrac: Offset(0.10 + driftX * 0.5, 0.92 + driftY * 0.5),
        radiusFrac: const Offset(0.58, 0.44),
        angleRad: -0.56,
        stops: const <double>[0.0, 0.34, 0.68, 1.0],
        colors: <Color>[
          cBottomLeft.withValues(alpha: 0.84),
          cBottomLeft.withValues(alpha: 0.52),
          cBottomLeft.withValues(alpha: 0.16),
          cBottomLeft.withValues(alpha: 0.0),
        ],
      );

      // 4. Kiri-atas: jembatan tint ringan agar tepi atas tetap ringan.
      final topBridge = Color.lerp(cTop, Colors.white, 0.35)!;
      _drawEllipticalBlob(
        canvas,
        size,
        centerFrac: const Offset(0.24, 0.14),
        radiusFrac: const Offset(0.50, 0.34),
        angleRad: 0.18,
        stops: const <double>[0.0, 0.40, 0.75, 1.0],
        colors: <Color>[
          topBridge.withValues(alpha: 0.42),
          topBridge.withValues(alpha: 0.20),
          topBridge.withValues(alpha: 0.06),
          topBridge.withValues(alpha: 0.0),
        ],
      );

      // 5. Kanan-atas & tepi atas: pure soft white bloom (#FFFFFF).
      _drawEllipticalBlob(
        canvas,
        size,
        centerFrac: const Offset(0.84, 0.12),
        radiusFrac: const Offset(0.68, 0.48),
        angleRad: -0.25,
        stops: const <double>[0.0, 0.38, 0.72, 1.0],
        colors: const <Color>[
          Color(0xF2FFFFFF),
          Color(0xADFFFFFF),
          Color(0x3DFFFFFF),
          Color(0x00FFFFFF),
        ],
      );
      _drawEllipticalBlob(
        canvas,
        size,
        centerFrac: const Offset(0.44, -0.06),
        radiusFrac: const Offset(0.74, 0.40),
        angleRad: 0.0,
        stops: const <double>[0.0, 0.40, 0.75, 1.0],
        colors: const <Color>[
          Color(0xE0FFFFFF),
          Color(0x85FFFFFF),
          Color(0x24FFFFFF),
          Color(0x00FFFFFF),
        ],
      );

      // 6. Sapuan berkas cahaya diagonal (~39 deg) atas-tengah -> kanan-bawah.
      final rayPrismTint = Color.lerp(cCenterRight, Colors.white, 0.76)!;
      _drawEllipticalBlob(
        canvas,
        size,
        centerFrac: const Offset(0.54, 0.44),
        radiusFrac: const Offset(0.15, 0.76),
        angleRad: -0.68,
        stops: const <double>[0.0, 0.35, 0.72, 1.0],
        colors: const <Color>[
          Color(0x4DFFFFFF),
          Color(0x2EFFFFFF),
          Color(0x0FFFFFFF),
          Color(0x00FFFFFF),
        ],
      );
      _drawEllipticalBlob(
        canvas,
        size,
        centerFrac: const Offset(0.72, 0.50),
        radiusFrac: const Offset(0.17, 0.72),
        angleRad: -0.68,
        stops: const <double>[0.0, 0.35, 0.72, 1.0],
        colors: <Color>[
          rayPrismTint.withValues(alpha: 0.24),
          rayPrismTint.withValues(alpha: 0.14),
          rayPrismTint.withValues(alpha: 0.04),
          rayPrismTint.withValues(alpha: 0.0),
        ],
      );
      _drawEllipticalBlob(
        canvas,
        size,
        centerFrac: const Offset(0.36, 0.46),
        radiusFrac: const Offset(0.12, 0.64),
        angleRad: -0.68,
        stops: const <double>[0.0, 0.35, 0.72, 1.0],
        colors: const <Color>[
          Color(0x33FFFFFF),
          Color(0x1AFFFFFF),
          Color(0x08FFFFFF),
          Color(0x00FFFFFF),
        ],
      );
    }

    canvas.restore();

    if (showBorder) {
      final innerGlowRRect = RRect.fromRectAndRadius(
        rect.deflate(1.5),
        Radius.circular((borderRadius - 1.5).clamp(0.0, 999.0)),
      );
      final innerGlowPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDarkTheme
              ? const <Color>[
                  Color(0x66FFFFFF),
                  Color(0x14FFFFFF),
                  Color(0x3DFFFFFF),
                ]
              : const <Color>[
                  Color(0xB3FFFFFF),
                  Color(0x33FFFFFF),
                  Color(0x52FFFFFF),
                ],
        ).createShader(rect);
      canvas.drawRRect(innerGlowRRect, innerGlowPaint);

      final borderRRect = RRect.fromRectAndRadius(
        rect.deflate(0.5),
        Radius.circular((borderRadius - 0.5).clamp(0.0, 999.0)),
      );
      // Hairline border di Alpine Frost menjaga tepi atas putih tetap terpisah dari #EEF2F7.
      final borderPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDarkTheme
              ? const <Color>[
                  Color(0xE6FFFFFF),
                  Color(0x4DFFFFFF),
                  Color(0x99FFFFFF),
                ]
              : const <Color>[
                  Color(0x1F0F172A),
                  Color(0x140F172A),
                  Color(0x240F172A),
                ],
        ).createShader(rect);
      canvas.drawRRect(borderRRect, borderPaint);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    paintMesh(
      canvas: canvas,
      size: size,
      borderRadius: borderRadius,
      colors: colors,
      isBrightSurface: isBrightSurface,
      isDarkTheme: isDarkTheme,
      showBorder: showBorder,
      orderedRoles: orderedRoles,
      shader: shader,
      phaseVal: phase?.value ?? 0.0,
    );
  }

  @override
  bool shouldRepaint(_PrismMeshGradientPainter oldDelegate) =>
      oldDelegate.borderRadius != borderRadius ||
      oldDelegate.isBrightSurface != isBrightSurface ||
      oldDelegate.isDarkTheme != isDarkTheme ||
      oldDelegate.showBorder != showBorder ||
      oldDelegate.orderedRoles != orderedRoles ||
      oldDelegate.shader != shader ||
      oldDelegate.phase != phase ||
      !HiqeoResolvedMeshSpec._colorListsEqual(oldDelegate.colors, colors);
}

class _TransitionMeshGradientPainter extends CustomPainter {
  _TransitionMeshGradientPainter({
    required this.borderRadius,
    required this.fromSpec,
    required this.toSpec,
    required this.transition,
    required this.drift,
    this.isDarkTheme = true,
    this.shader,
  }) : super(repaint: Listenable.merge(<Listenable>[transition, drift]));

  final double borderRadius;
  final HiqeoResolvedMeshSpec fromSpec;
  final HiqeoResolvedMeshSpec toSpec;
  final Animation<double> transition;
  final Animation<double> drift;
  final bool isDarkTheme;
  final ui.FragmentShader? shader;

  @override
  void paint(Canvas canvas, Size size) {
    final t = Curves.easeInOutCubic.transform(transition.value);
    final spec = HiqeoResolvedMeshSpec.lerp(fromSpec, toSpec, t);
    _PrismMeshGradientPainter.paintMesh(
      canvas: canvas,
      size: size,
      borderRadius: borderRadius,
      colors: spec.colors,
      isBrightSurface: spec.isBrightSurface,
      isDarkTheme: isDarkTheme,
      showBorder: true,
      shader: shader,
      phaseVal: drift.value,
    );
  }

  @override
  bool shouldRepaint(_TransitionMeshGradientPainter oldDelegate) =>
      oldDelegate.borderRadius != borderRadius ||
      oldDelegate.fromSpec != fromSpec ||
      oldDelegate.toSpec != toSpec ||
      oldDelegate.transition != transition ||
      oldDelegate.drift != drift ||
      oldDelegate.isDarkTheme != isDarkTheme ||
      oldDelegate.shader != shader;
}

/// Widget latar mesh 4-hue beranimasi organik opsional, terisolasi via [RepaintBoundary]
/// agar tekstur gradien di-cache di GPU tanpa redraw tiap frame saat scroll.
class HiqeoAnimatedGradient extends StatefulWidget {
  const HiqeoAnimatedGradient({
    super.key,
    required this.palette,
    this.borderRadius = 0.0,
    this.showBorder = true,
    this.animate = false,
    this.cycleDuration = const Duration(seconds: 10),
    this.brightnessOverride,
    this.child,
  });

  final HiqeoMeshPaletteId palette;
  final double borderRadius;
  final bool showBorder;
  final bool animate;
  final Duration cycleDuration;
  final Brightness? brightnessOverride;
  final Widget? child;

  @override
  State<HiqeoAnimatedGradient> createState() => _HiqeoAnimatedGradientState();
}

class _HiqeoAnimatedGradientState extends State<HiqeoAnimatedGradient>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller;
  ui.FragmentShader? _shader;
  bool _isAppResumed = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final initialState = WidgetsBinding.instance.lifecycleState;
    if (initialState != null) {
      _isAppResumed = initialState == AppLifecycleState.resumed;
    }
    _controller = AnimationController(
      vsync: this,
      duration: widget.cycleDuration,
    );
    _ensureShaderLoaded();
  }

  void _ensureShaderLoaded() {
    if (_shader != null) return;
    final cached = _HiqeoMeshShaderStore.cachedProgram;
    if (cached != null) {
      _shader = cached.fragmentShader();
      return;
    }
    unawaited(_HiqeoMeshShaderStore.load().then((program) {
      if (!mounted || program == null || _shader != null) return;
      setState(() {
        _shader = program.fragmentShader();
      });
    }));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant HiqeoAnimatedGradient oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cycleDuration != widget.cycleDuration) {
      _controller.duration = widget.cycleDuration;
      if (_controller.isAnimating) {
        _controller.repeat();
      }
    }
    if (oldWidget.animate != widget.animate) {
      _syncTicker();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (resumed == _isAppResumed) return;
    _isAppResumed = resumed;
    _syncTicker();
  }

  void _syncTicker() {
    final disableAnim = MediaQuery.disableAnimationsOf(context);
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    final inTest = !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');
    final shouldRun = widget.animate &&
        !disableAnim &&
        tickerEnabled &&
        _isAppResumed &&
        !inTest;
    if (shouldRun) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else {
      if (_controller.isAnimating) {
        _controller.stop();
      }
      if (!widget.animate || disableAnim) {
        _controller.value = 0.0;
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    _shader?.dispose();
    _shader = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final effectiveBrightness =
        widget.brightnessOverride ?? Theme.of(context).brightness;
    final isDarkTheme = effectiveBrightness == Brightness.dark;
    final resolved =
        HiqeoMeshPaletteSpec.resolveId(widget.palette, effectiveBrightness);

    final background = RepaintBoundary(
      child: CustomPaint(
        isComplex: true,
        willChange: widget.animate,
        painter: _PrismMeshGradientPainter(
          borderRadius: widget.borderRadius,
          colors: resolved.colors,
          isBrightSurface: resolved.isBrightSurface,
          isDarkTheme: isDarkTheme,
          showBorder: widget.showBorder,
          shader: _shader,
          phase: widget.animate ? _controller : null,
        ),
      ),
    );

    if (widget.child == null) {
      return background;
    }

    return Stack(
      fit: StackFit.passthrough,
      children: <Widget>[
        Positioned.fill(child: background),
        widget.child!,
      ],
    );
  }
}

/// Widget latar reusable **luminous mesh / prism light-ray** yang di-cache via
/// [RepaintBoundary] (tanpa animasi frame-by-frame saat scroll).
class HiqeoMeshGradientBackground extends StatefulWidget {
  const HiqeoMeshGradientBackground({
    super.key,
    this.palette = const HiqeoMeshPalette.prismCobalt(),
    this.borderRadius = 26.0,
    this.showBorder = true,
    this.brightnessOverride,
    this.child,
  });

  final HiqeoMeshPalette palette;
  final double borderRadius;
  final bool showBorder;
  final Brightness? brightnessOverride;
  final Widget? child;

  @override
  State<HiqeoMeshGradientBackground> createState() =>
      _HiqeoMeshGradientBackgroundState();
}

class _HiqeoMeshGradientBackgroundState
    extends State<HiqeoMeshGradientBackground> {
  ui.FragmentShader? _shader;

  @override
  void initState() {
    super.initState();
    final cached = _HiqeoMeshShaderStore.cachedProgram;
    if (cached != null) {
      _shader = cached.fragmentShader();
    } else {
      unawaited(_HiqeoMeshShaderStore.load().then((program) {
        if (!mounted || program == null || _shader != null) return;
        setState(() => _shader = program.fragmentShader());
      }));
    }
  }

  @override
  void dispose() {
    _shader?.dispose();
    _shader = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final effectiveBrightness =
        widget.brightnessOverride ?? Theme.of(context).brightness;
    final background = RepaintBoundary(
      child: CustomPaint(
        isComplex: true,
        willChange: false,
        painter: _PrismMeshGradientPainter(
          borderRadius: widget.borderRadius,
          colors: widget.palette.colors,
          isBrightSurface: true,
          isDarkTheme: effectiveBrightness == Brightness.dark,
          showBorder: widget.showBorder,
          orderedRoles: true,
          shader: _shader,
        ),
      ),
    );
    if (widget.child == null) return background;
    return Stack(
      fit: StackFit.passthrough,
      children: <Widget>[
        Positioned.fill(child: background),
        widget.child!,
      ],
    );
  }
}

/// Kartu hero reusable berbasis [HiqeoMeshGradientBackground] dengan kontras
/// teks gelap WCAG AA, outer bloom shadow, dan hairline border di Alpine Frost.
class HiqeoHeroCard extends StatelessWidget {
  const HiqeoHeroCard({
    super.key,
    this.palette = const HiqeoMeshPalette.prismCobalt(),
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.margin,
    this.borderRadius = 26,
    this.glowIntensity = 1.0,
    this.brightnessOverride,
    this.onTap,
    this.semanticLabel,
  });

  final HiqeoMeshPalette palette;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final double glowIntensity;
  final Brightness? brightnessOverride;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final effectiveBrightness =
        brightnessOverride ?? Theme.of(context).brightness;
    final isDark = effectiveBrightness == Brightness.dark;
    final intensity = glowIntensity.clamp(0.0, 1.4);
    final radius = BorderRadius.circular(borderRadius);
    final resolved = HiqeoResolvedMeshSpec(
      colors: palette.colors,
      glowColor: palette.glowColor,
      secondaryGlowColor: palette.secondaryGlowColor,
      foregroundColor: HiqeoMeshPaletteSpec.gradientPrimaryInk,
      secondaryForegroundColor: HiqeoMeshPaletteSpec.gradientSecondaryInk,
      isBrightSurface: true,
    );

    Widget card = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: _prismGradientGlowShadows(
          isDark: isDark,
          intensity: intensity,
          glowColor: palette.glowColor,
          secondaryGlowColor: palette.secondaryGlowColor,
        ),
      ),
      child: HiqeoMeshGradientBackground(
        palette: palette,
        borderRadius: borderRadius,
        showBorder: true,
        brightnessOverride: effectiveBrightness,
        child: _HiqeoMeshSurfaceScope(
          spec: resolved,
          child: DefaultTextStyle.merge(
            style: TextStyle(color: resolved.foregroundColor),
            child: IconTheme.merge(
              data: IconThemeData(color: resolved.foregroundColor),
              child: onTap != null
                  ? ClipRRect(
                      borderRadius: radius,
                      child: Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                          borderRadius: radius,
                          onTap: onTap,
                          child: Padding(padding: padding, child: child),
                        ),
                      ),
                    )
                  : Padding(padding: padding, child: child),
            ),
          ),
        ),
      ),
    );

    if (margin != null) {
      card = Padding(padding: margin!, child: card);
    }
    if (semanticLabel != null) {
      card = Semantics(
        label: semanticLabel,
        button: onTap != null,
        container: true,
        child: card,
      );
    }
    return card;
  }
}

typedef HiqeoMeshGradientCard = HiqeoGradientCard;

/// Kartu mesh 4-hue organik terpusat dengan inversi kecerahan Dark/Light mode,
/// ambient bloom shadow, tepi spekular 1px, dan ink berstandar WCAG AA.
class HiqeoGradientCard extends StatelessWidget {
  const HiqeoGradientCard({
    super.key,
    required this.palette,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.margin,
    this.borderRadius = 26,
    this.glowIntensity = 1.0,
    this.animate = false,
    this.brightnessOverride,
    this.onTap,
    this.semanticLabel,
  });

  final HiqeoMeshPaletteId palette;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final double glowIntensity;
  final bool animate;
  final Brightness? brightnessOverride;
  final VoidCallback? onTap;
  final String? semanticLabel;

  /// Warna tinta utama di atas kartu pada tema aktif atau scope [HiqeoGradientCard].
  static Color foregroundFor(
    BuildContext context, {
    Brightness? brightnessOverride,
  }) {
    final scoped = _HiqeoMeshSurfaceScope.maybeOf(context);
    if (scoped != null) return scoped.foregroundColor;
    return HiqeoMeshPaletteSpec.gradientPrimaryInk;
  }

  /// Warna tinta sekunder di atas kartu pada tema aktif atau scope [HiqeoGradientCard].
  static Color secondaryForegroundFor(
    BuildContext context, {
    Brightness? brightnessOverride,
  }) {
    final scoped = _HiqeoMeshSurfaceScope.maybeOf(context);
    if (scoped != null) return scoped.secondaryForegroundColor;
    return HiqeoMeshPaletteSpec.gradientSecondaryInk;
  }

  static Color chipFillFor(
    BuildContext context, {
    Brightness? brightnessOverride,
  }) {
    final isBright = _HiqeoMeshSurfaceScope.maybeOf(context)?.isBrightSurface ?? true;
    return isBright ? const Color(0x1C0B1020) : const Color(0x24FFFFFF);
  }

  static Color chipBorderFor(
    BuildContext context, {
    Brightness? brightnessOverride,
  }) {
    final isBright = _HiqeoMeshSurfaceScope.maybeOf(context)?.isBrightSurface ?? true;
    return isBright ? const Color(0x300B1020) : const Color(0x3DFFFFFF);
  }

  @override
  Widget build(BuildContext context) {
    final effectiveBrightness =
        brightnessOverride ?? Theme.of(context).brightness;
    final isDark = effectiveBrightness == Brightness.dark;
    final resolved =
        HiqeoMeshPaletteSpec.resolveId(palette, effectiveBrightness);
    final intensity = glowIntensity.clamp(0.0, 1.4);
    final radius = BorderRadius.circular(borderRadius);
    final shadows = _prismGradientGlowShadows(
      isDark: isDark,
      intensity: intensity,
      glowColor: resolved.glowColor,
      secondaryGlowColor: resolved.secondaryGlowColor,
    );

    Widget card = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: shadows,
      ),
      child: HiqeoAnimatedGradient(
        palette: palette,
        borderRadius: borderRadius,
        showBorder: true,
        animate: animate,
        brightnessOverride: effectiveBrightness,
        child: _HiqeoMeshSurfaceScope(
          spec: resolved,
          child: DefaultTextStyle.merge(
            style: TextStyle(color: resolved.foregroundColor),
            child: IconTheme.merge(
              data: IconThemeData(color: resolved.foregroundColor),
              child: onTap != null
                  ? ClipRRect(
                      borderRadius: radius,
                      child: Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                          borderRadius: radius,
                          onTap: onTap,
                          child: Padding(padding: padding, child: child),
                        ),
                      ),
                    )
                  : Padding(padding: padding, child: child),
            ),
          ),
        ),
      ),
    );

    if (margin != null) {
      card = Padding(padding: margin!, child: card);
    }
    if (semanticLabel != null) {
      card = Semantics(
        label: semanticLabel,
        button: onTap != null,
        container: true,
        child: card,
      );
    }
    return card;
  }
}

/// Varian [HiqeoGradientCard] dengan interpolasi warna 4-hue saat [palette]
/// berubah serta animasi aliran mesh organik kontinu yang hemat GPU.
class HiqeoAnimatedGradientCard extends StatefulWidget {
  const HiqeoAnimatedGradientCard({
    super.key,
    required this.palette,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.margin,
    this.borderRadius = 26,
    this.glowIntensity = 1.0,
    this.duration = const Duration(milliseconds: 700),
    this.cycleDuration = const Duration(seconds: 10),
    this.animate = false,
    this.brightnessOverride,
    this.onTap,
    this.semanticLabel,
  });

  final HiqeoMeshPaletteId palette;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final double glowIntensity;
  final Duration duration;
  final Duration cycleDuration;
  final bool animate;
  final Brightness? brightnessOverride;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  State<HiqeoAnimatedGradientCard> createState() =>
      _HiqeoAnimatedGradientCardState();
}

class _HiqeoAnimatedGradientCardState extends State<HiqeoAnimatedGradientCard>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller;
  late final AnimationController _driftController;
  ui.FragmentShader? _shader;
  Brightness? _lastBrightness;
  late HiqeoResolvedMeshSpec _fromSpec;
  late HiqeoResolvedMeshSpec _toSpec;
  bool _isAppResumed = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final initialState = WidgetsBinding.instance.lifecycleState;
    if (initialState != null) {
      _isAppResumed = initialState == AppLifecycleState.resumed;
    }
    final initialBrightness = widget.brightnessOverride ?? Brightness.dark;
    _fromSpec =
        HiqeoMeshPaletteSpec.resolveId(widget.palette, initialBrightness);
    _toSpec = _fromSpec;
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: 1.0,
    );
    _driftController = AnimationController(
      vsync: this,
      duration: widget.cycleDuration,
    );
    _ensureShaderLoaded();
  }

  void _ensureShaderLoaded() {
    if (_shader != null) return;
    final cached = _HiqeoMeshShaderStore.cachedProgram;
    if (cached != null) {
      _shader = cached.fragmentShader();
      return;
    }
    unawaited(_HiqeoMeshShaderStore.load().then((program) {
      if (!mounted || program == null || _shader != null) return;
      setState(() {
        _shader = program.fragmentShader();
      });
    }));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final effectiveBrightness =
        widget.brightnessOverride ?? Theme.of(context).brightness;
    if (_lastBrightness != effectiveBrightness) {
      _lastBrightness = effectiveBrightness;
      final next =
          HiqeoMeshPaletteSpec.resolveId(widget.palette, effectiveBrightness);
      _fromSpec = next;
      _toSpec = next;
      _controller.value = 1.0;
    }
    _syncDriftTicker();
  }

  @override
  void didUpdateWidget(covariant HiqeoAnimatedGradientCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }
    if (oldWidget.cycleDuration != widget.cycleDuration) {
      _driftController.duration = widget.cycleDuration;
      if (_driftController.isAnimating) {
        _driftController.repeat();
      }
    }
    if (oldWidget.animate != widget.animate) {
      _syncDriftTicker();
    }
    final effectiveBrightness =
        widget.brightnessOverride ?? Theme.of(context).brightness;
    if (oldWidget.palette != widget.palette ||
        oldWidget.brightnessOverride != widget.brightnessOverride) {
      final currentT = Curves.easeInOutCubic.transform(_controller.value);
      _fromSpec = HiqeoResolvedMeshSpec.lerp(_fromSpec, _toSpec, currentT);
      _toSpec =
          HiqeoMeshPaletteSpec.resolveId(widget.palette, effectiveBrightness);
      if (MediaQuery.disableAnimationsOf(context)) {
        _controller.value = 1.0;
      } else {
        _controller.forward(from: 0.0);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (resumed == _isAppResumed) return;
    _isAppResumed = resumed;
    _syncDriftTicker();
  }

  void _syncDriftTicker() {
    final disableAnim = MediaQuery.disableAnimationsOf(context);
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    final inTest = !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');
    final shouldRun = widget.animate &&
        !disableAnim &&
        tickerEnabled &&
        _isAppResumed &&
        !inTest;
    if (shouldRun) {
      if (!_driftController.isAnimating) {
        _driftController.repeat();
      }
    } else {
      if (_driftController.isAnimating) {
        _driftController.stop();
      }
      if (!widget.animate || disableAnim) {
        _driftController.value = 0.0;
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _driftController.dispose();
    _controller.dispose();
    _shader?.dispose();
    _shader = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final effectiveBrightness =
        widget.brightnessOverride ?? Theme.of(context).brightness;
    final isDark = effectiveBrightness == Brightness.dark;
    final intensity = widget.glowIntensity.clamp(0.0, 1.4);
    final radius = BorderRadius.circular(widget.borderRadius);

    final innerContent = widget.onTap != null
        ? ClipRRect(
            borderRadius: radius,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: radius,
                onTap: widget.onTap,
                child: Padding(padding: widget.padding, child: widget.child),
              ),
            ),
          )
        : Padding(padding: widget.padding, child: widget.child);

    final backgroundPaint = RepaintBoundary(
      child: CustomPaint(
        isComplex: true,
        willChange: widget.animate,
        painter: _TransitionMeshGradientPainter(
          borderRadius: widget.borderRadius,
          fromSpec: _fromSpec,
          toSpec: _toSpec,
          transition: _controller,
          drift: _driftController,
          isDarkTheme: isDark,
          shader: _shader,
        ),
      ),
    );

    Widget card = AnimatedBuilder(
      animation: _controller,
      child: innerContent,
      builder: (context, child) {
        final t = Curves.easeInOutCubic.transform(_controller.value);
        final spec = HiqeoResolvedMeshSpec.lerp(_fromSpec, _toSpec, t);
        final shadows = _prismGradientGlowShadows(
          isDark: isDark,
          intensity: intensity,
          glowColor: spec.glowColor,
          secondaryGlowColor: spec.secondaryGlowColor,
        );

        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: shadows,
          ),
          child: Stack(
            fit: StackFit.passthrough,
            children: <Widget>[
              Positioned.fill(child: backgroundPaint),
              _HiqeoMeshSurfaceScope(
                spec: spec,
                child: DefaultTextStyle.merge(
                  style: TextStyle(color: spec.foregroundColor),
                  child: IconTheme.merge(
                    data: IconThemeData(color: spec.foregroundColor),
                    child: child!,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );

    if (widget.margin != null) {
      card = Padding(padding: widget.margin!, child: card);
    }
    if (widget.semanticLabel != null) {
      card = Semantics(
        label: widget.semanticLabel,
        button: widget.onTap != null,
        container: true,
        child: card,
      );
    }
    return card;
  }
}
