import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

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

/// Permukaan kartu telemetri yang aman dipakai di dalam daftar gulir (ListView/GridView)
/// tanpa [BackdropFilter], memakai permukaan semi-transparan dan tepi spekular prism 1px.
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
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final Color? backgroundColor;
  final Color? borderColor;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final fill = backgroundColor ?? prism.cardSurface;
    final radius = BorderRadius.circular(borderRadius);

    Widget content = CustomPaint(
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

/// Pasangan palet 4-hue cerah (Mode Gelap / Obsidian) dan 4-hue permata gelap
/// (Mode Terang / Alpine Frost) dengan inversi ink otomatis berstandar WCAG AA.
@immutable
class HiqeoMeshPaletteSpec {
  const HiqeoMeshPaletteSpec({
    required this.darkModeColors,
    required this.lightModeColors,
    required this.darkModeGlowColor,
    required this.darkModeSecondaryGlowColor,
    required this.lightModeGlowColor,
    required this.lightModeSecondaryGlowColor,
  });

  static const Color darkModePrimaryInk = Color(0xFF0B1020);
  static const Color darkModeSecondaryInk = Color(0xFF1E293B);
  static const Color lightModePrimaryInk = Color(0xFFF8FAFC);
  static const Color lightModeSecondaryInk = Color(0xFFCBD5E1);

  final List<Color> darkModeColors;
  final List<Color> lightModeColors;
  final Color darkModeGlowColor;
  final Color darkModeSecondaryGlowColor;
  final Color lightModeGlowColor;
  final Color lightModeSecondaryGlowColor;

  HiqeoResolvedMeshSpec resolve(Brightness brightness) {
    if (brightness == Brightness.dark) {
      return HiqeoResolvedMeshSpec(
        colors: darkModeColors,
        glowColor: darkModeGlowColor,
        secondaryGlowColor: darkModeSecondaryGlowColor,
        foregroundColor: darkModePrimaryInk,
        secondaryForegroundColor: darkModeSecondaryInk,
        isBrightSurface: true,
      );
    }
    return HiqeoResolvedMeshSpec(
      colors: lightModeColors,
      glowColor: lightModeGlowColor,
      secondaryGlowColor: lightModeSecondaryGlowColor,
      foregroundColor: lightModePrimaryInk,
      secondaryForegroundColor: lightModeSecondaryInk,
      isBrightSurface: false,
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
            darkModeColors: <Color>[
              Color(0xFFFFB703),
              Color(0xFFFFE45E),
              Color(0xFFF3E8CE),
              Color(0xFF7EB8DC),
            ],
            lightModeColors: <Color>[
              Color(0xFF241405),
              Color(0xFF7C2D12),
              Color(0xFFB45309),
              Color(0xFF1E3A5F),
            ],
            darkModeGlowColor: Color(0xFFFFB703),
            darkModeSecondaryGlowColor: Color(0xFF7EB8DC),
            lightModeGlowColor: Color(0xFFB45309),
            lightModeSecondaryGlowColor: Color(0xFF1E3A5F),
          ),
        // 2. Beranda - Hiking Terakhir (Mint Glacier)
        HiqeoMeshPaletteId.mintGlacier => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFE6FFF7),
              Color(0xFF6EE7B7),
              Color(0xFF2DD4BF),
              Color(0xFF38BDF8),
            ],
            lightModeColors: <Color>[
              Color(0xFF041F1E),
              Color(0xFF065F46),
              Color(0xFF0F766E),
              Color(0xFF0C4A6E),
            ],
            darkModeGlowColor: Color(0xFF2DD4BF),
            darkModeSecondaryGlowColor: Color(0xFF38BDF8),
            lightModeGlowColor: Color(0xFF0F766E),
            lightModeSecondaryGlowColor: Color(0xFF0C4A6E),
          ),
        // 3. Beranda - Cuaca Rute: Cerah (Alpine Sky)
        HiqeoMeshPaletteId.alpineSky => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFF87CEFA),
              Color(0xFFF4EDE4),
              Color(0xFF60A5FA),
              Color(0xFF2563EB),
            ],
            lightModeColors: <Color>[
              Color(0xFF07142B),
              Color(0xFF1E3A8A),
              Color(0xFF0369A1),
              Color(0xFF334155),
            ],
            darkModeGlowColor: Color(0xFF60A5FA),
            darkModeSecondaryGlowColor: Color(0xFF2563EB),
            lightModeGlowColor: Color(0xFF1E3A8A),
            lightModeSecondaryGlowColor: Color(0xFF0369A1),
          ),
        // 4. Beranda - Cuaca Rute: Berawan (Alpine Cloud Mist)
        HiqeoMeshPaletteId.alpineCloudMist => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFF0F7FF),
              Color(0xFFCBD5E1),
              Color(0xFF93C5FD),
              Color(0xFF818CF8),
            ],
            lightModeColors: <Color>[
              Color(0xFF0B1324),
              Color(0xFF1E293B),
              Color(0xFF1D4ED8),
              Color(0xFF3730A3),
            ],
            darkModeGlowColor: Color(0xFF93C5FD),
            darkModeSecondaryGlowColor: Color(0xFF818CF8),
            lightModeGlowColor: Color(0xFF1D4ED8),
            lightModeSecondaryGlowColor: Color(0xFF3730A3),
          ),
        // 5. Beranda - Cuaca Rute: Hujan (Alpine Monsoon)
        HiqeoMeshPaletteId.alpineMonsoon => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFE0F7FF),
              Color(0xFF7DD3FC),
              Color(0xFF60A5FA),
              Color(0xFF3B82F6),
            ],
            lightModeColors: <Color>[
              Color(0xFF061326),
              Color(0xFF0C4A6E),
              Color(0xFF1E3A8A),
              Color(0xFF312E81),
            ],
            darkModeGlowColor: Color(0xFF3B82F6),
            darkModeSecondaryGlowColor: Color(0xFF7DD3FC),
            lightModeGlowColor: Color(0xFF0C4A6E),
            lightModeSecondaryGlowColor: Color(0xFF1E3A8A),
          ),
        // 6. Profil - Pendakian (Iris Silk)
        HiqeoMeshPaletteId.irisSilk => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFF8FAFF),
              Color(0xFFD4B3FF),
              Color(0xFF5C6CFF),
              Color(0xFF85D8FF),
            ],
            lightModeColors: <Color>[
              Color(0xFF120E29),
              Color(0xFF312E81),
              Color(0xFF5B21B6),
              Color(0xFF1D4ED8),
            ],
            darkModeGlowColor: Color(0xFF5C6CFF),
            darkModeSecondaryGlowColor: Color(0xFFD4B3FF),
            lightModeGlowColor: Color(0xFF5B21B6),
            lightModeSecondaryGlowColor: Color(0xFF1D4ED8),
          ),
        // 7. Profil - Km Jarak (Peach Sunrise)
        HiqeoMeshPaletteId.peachSunrise => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFFFF4E6),
              Color(0xFFFFCC80),
              Color(0xFFFF8A65),
              Color(0xFFF48FB1),
            ],
            lightModeColors: <Color>[
              Color(0xFF29100B),
              Color(0xFF9A3412),
              Color(0xFF9F1239),
              Color(0xFF4C1D95),
            ],
            darkModeGlowColor: Color(0xFFFF8A65),
            darkModeSecondaryGlowColor: Color(0xFFF48FB1),
            lightModeGlowColor: Color(0xFF9A3412),
            lightModeSecondaryGlowColor: Color(0xFF9F1239),
          ),
        // 8. Profil - Maks mdpl (Aurora Orchid)
        HiqeoMeshPaletteId.auroraOrchid => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFF00D4FF),
              Color(0xFFC2D9FF),
              Color(0xFFD99BFF),
              Color(0xFF7C3AED),
            ],
            lightModeColors: <Color>[
              Color(0xFF09192F),
              Color(0xFF0E7490),
              Color(0xFF6D28D9),
              Color(0xFF3B0764),
            ],
            darkModeGlowColor: Color(0xFF00D4FF),
            darkModeSecondaryGlowColor: Color(0xFF7C3AED),
            lightModeGlowColor: Color(0xFF6D28D9),
            lightModeSecondaryGlowColor: Color(0xFF0E7490),
          ),
        // 9. Detail Gunung - Hero Elevasi Puncak (Alpenglow Rose)
        HiqeoMeshPaletteId.alpenglowRose => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFFFF1F2),
              Color(0xFFFDA4AF),
              Color(0xFFC084FC),
              Color(0xFF60A5FA),
            ],
            lightModeColors: <Color>[
              Color(0xFF230A18),
              Color(0xFF881337),
              Color(0xFF6B21A8),
              Color(0xFF1E3A8A),
            ],
            darkModeGlowColor: Color(0xFFC084FC),
            darkModeSecondaryGlowColor: Color(0xFFFDA4AF),
            lightModeGlowColor: Color(0xFF881337),
            lightModeSecondaryGlowColor: Color(0xFF6B21A8),
          ),
        // 10. Cuaca Rute - Hero Suhu Puncak (Cobalt Mist)
        HiqeoMeshPaletteId.cobaltMist => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFE0F2FE),
              Color(0xFF7DD3FC),
              Color(0xFF818CF8),
              Color(0xFF34D399),
            ],
            lightModeColors: <Color>[
              Color(0xFF061A2B),
              Color(0xFF075985),
              Color(0xFF3730A3),
              Color(0xFF065F46),
            ],
            darkModeGlowColor: Color(0xFF7DD3FC),
            darkModeSecondaryGlowColor: Color(0xFF818CF8),
            lightModeGlowColor: Color(0xFF075985),
            lightModeSecondaryGlowColor: Color(0xFF3730A3),
          ),
        // 11. Estimasi - Hero Total Pulang-Pergi (Twilight Citrus)
        HiqeoMeshPaletteId.twilightCitrus => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFFEF9C3),
              Color(0xFFFDE047),
              Color(0xFFFB923C),
              Color(0xFFE879F9),
            ],
            lightModeColors: <Color>[
              Color(0xFF1F1206),
              Color(0xFF92400E),
              Color(0xFF86198F),
              Color(0xFF312E81),
            ],
            darkModeGlowColor: Color(0xFFFB923C),
            darkModeSecondaryGlowColor: Color(0xFFE879F9),
            lightModeGlowColor: Color(0xFF92400E),
            lightModeSecondaryGlowColor: Color(0xFF86198F),
          ),
        // 12. Profil Pendaki Lain - Gunung Didaki (Glacier Sapphire)
        HiqeoMeshPaletteId.glacierSapphire => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFECFEFF),
              Color(0xFF67E8F9),
              Color(0xFF60A5FA),
              Color(0xFFA5B4FC),
            ],
            lightModeColors: <Color>[
              Color(0xFF051626),
              Color(0xFF0E7490),
              Color(0xFF1D4ED8),
              Color(0xFF312E81),
            ],
            darkModeGlowColor: Color(0xFF67E8F9),
            darkModeSecondaryGlowColor: Color(0xFFA5B4FC),
            lightModeGlowColor: Color(0xFF0E7490),
            lightModeSecondaryGlowColor: Color(0xFF1D4ED8),
          ),
        // 13. Profil Pendaki Lain - Total Jarak (Coral Blossom)
        HiqeoMeshPaletteId.coralBlossom => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFFFF7ED),
              Color(0xFFFDBA74),
              Color(0xFFFB7185),
              Color(0xFFF472B6),
            ],
            lightModeColors: <Color>[
              Color(0xFF2B0D0E),
              Color(0xFF9A3412),
              Color(0xFF9F1239),
              Color(0xFF701A75),
            ],
            darkModeGlowColor: Color(0xFFFB7185),
            darkModeSecondaryGlowColor: Color(0xFFFDBA74),
            lightModeGlowColor: Color(0xFF9F1239),
            lightModeSecondaryGlowColor: Color(0xFF9A3412),
          ),
        // 14. Profil Pendaki Lain - Total Waktu (Emerald Breeze)
        HiqeoMeshPaletteId.emeraldBreeze => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFECFDF5),
              Color(0xFF86EFAC),
              Color(0xFF2DD4BF),
              Color(0xFF60A5FA),
            ],
            lightModeColors: <Color>[
              Color(0xFF031D15),
              Color(0xFF047857),
              Color(0xFF0F766E),
              Color(0xFF1E3A8A),
            ],
            darkModeGlowColor: Color(0xFF2DD4BF),
            darkModeSecondaryGlowColor: Color(0xFF86EFAC),
            lightModeGlowColor: Color(0xFF047857),
            lightModeSecondaryGlowColor: Color(0xFF0F766E),
          ),
        // 15. Analitik Lanjutan - Hero Ringkasan (Veridian Lagoon)
        HiqeoMeshPaletteId.veridianLagoon => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFF0FDFA),
              Color(0xFF5EEAD4),
              Color(0xFF38BDF8),
              Color(0xFFA78BFA),
            ],
            lightModeColors: <Color>[
              Color(0xFF041E1D),
              Color(0xFF0D6E6E),
              Color(0xFF0369A1),
              Color(0xFF3730A3),
            ],
            darkModeGlowColor: Color(0xFF5EEAD4),
            darkModeSecondaryGlowColor: Color(0xFFA78BFA),
            lightModeGlowColor: Color(0xFF0D6E6E),
            lightModeSecondaryGlowColor: Color(0xFF0369A1),
          ),
        // 16. Detail Riwayat - Hero Hiking (Amber Meadow)
        HiqeoMeshPaletteId.amberMeadow => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFFFFBEB),
              Color(0xFFFCD34D),
              Color(0xFFA3E635),
              Color(0xFF38BDF8),
            ],
            lightModeColors: <Color>[
              Color(0xFF1E1705),
              Color(0xFF854D0E),
              Color(0xFF3F6212),
              Color(0xFF0C4A6E),
            ],
            darkModeGlowColor: Color(0xFFFCD34D),
            darkModeSecondaryGlowColor: Color(0xFFA3E635),
            lightModeGlowColor: Color(0xFF854D0E),
            lightModeSecondaryGlowColor: Color(0xFF3F6212),
          ),
        // 17. Detail Riwayat - Hero Jogging (Lime Fjord)
        HiqeoMeshPaletteId.limeFjord => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFF7FEE7),
              Color(0xFFBEF264),
              Color(0xFF34D399),
              Color(0xFF22D3EE),
            ],
            lightModeColors: <Color>[
              Color(0xFF0A1F0A),
              Color(0xFF3F6212),
              Color(0xFF065F46),
              Color(0xFF155E75),
            ],
            darkModeGlowColor: Color(0xFF34D399),
            darkModeSecondaryGlowColor: Color(0xFF22D3EE),
            lightModeGlowColor: Color(0xFF065F46),
            lightModeSecondaryGlowColor: Color(0xFF155E75),
          ),
        // 18. Pilih Mode Lacak - Kartu Hiking (Apricot Ridge)
        HiqeoMeshPaletteId.apricotRidge => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFFFF5EB),
              Color(0xFFFDBA74),
              Color(0xFFFBBF24),
              Color(0xFFC084FC),
            ],
            lightModeColors: <Color>[
              Color(0xFF261108),
              Color(0xFF9A3412),
              Color(0xFF854D0E),
              Color(0xFF581C87),
            ],
            darkModeGlowColor: Color(0xFFFBBF24),
            darkModeSecondaryGlowColor: Color(0xFFC084FC),
            lightModeGlowColor: Color(0xFF9A3412),
            lightModeSecondaryGlowColor: Color(0xFF581C87),
          ),
        // 19. Pilih Mode Lacak - Kartu Jogging (Aqua Sprint)
        HiqeoMeshPaletteId.aquaSprint => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFE0FCFF),
              Color(0xFF22D3EE),
              Color(0xFF34D399),
              Color(0xFF60A5FA),
            ],
            lightModeColors: <Color>[
              Color(0xFF041C24),
              Color(0xFF0E7490),
              Color(0xFF047857),
              Color(0xFF1E40AF),
            ],
            darkModeGlowColor: Color(0xFF22D3EE),
            darkModeSecondaryGlowColor: Color(0xFF34D399),
            lightModeGlowColor: Color(0xFF0E7490),
            lightModeSecondaryGlowColor: Color(0xFF047857),
          ),
        // 20. Lacak Aktif - Timer Hiking (Rosewood Summit)
        HiqeoMeshPaletteId.rosewoodSummit => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFFDF2F8),
              Color(0xFFF9A8D4),
              Color(0xFFFBBF24),
              Color(0xFF818CF8),
            ],
            lightModeColors: <Color>[
              Color(0xFF24091B),
              Color(0xFF9D174D),
              Color(0xFF9A3412),
              Color(0xFF312E81),
            ],
            darkModeGlowColor: Color(0xFFF9A8D4),
            darkModeSecondaryGlowColor: Color(0xFF818CF8),
            lightModeGlowColor: Color(0xFF9D174D),
            lightModeSecondaryGlowColor: Color(0xFF312E81),
          ),
        // 21. Lacak Aktif - Timer Jogging (Jade Pulse)
        HiqeoMeshPaletteId.jadePulse => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFE6FFFA),
              Color(0xFF4ADE80),
              Color(0xFF2DD4BF),
              Color(0xFF38BDF8),
            ],
            lightModeColors: <Color>[
              Color(0xFF041E17),
              Color(0xFF166534),
              Color(0xFF0F766E),
              Color(0xFF0369A1),
            ],
            darkModeGlowColor: Color(0xFF4ADE80),
            darkModeSecondaryGlowColor: Color(0xFF2DD4BF),
            lightModeGlowColor: Color(0xFF166534),
            lightModeSecondaryGlowColor: Color(0xFF0F766E),
          ),
        // 22. Siap Naik - Kartu Gunung & Jalur Terpilih (Periwinkle Crest)
        HiqeoMeshPaletteId.periwinkleCrest => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFEEF2FF),
              Color(0xFFA5B4FC),
              Color(0xFF67E8F9),
              Color(0xFFF9A8D4),
            ],
            lightModeColors: <Color>[
              Color(0xFF111030),
              Color(0xFF4338CA),
              Color(0xFF0E7490),
              Color(0xFF831843),
            ],
            darkModeGlowColor: Color(0xFFA5B4FC),
            darkModeSecondaryGlowColor: Color(0xFF67E8F9),
            lightModeGlowColor: Color(0xFF4338CA),
            lightModeSecondaryGlowColor: Color(0xFF0E7490),
          ),
        // 23. SOS Darurat - Hero SOS (Crimson Beacon)
        HiqeoMeshPaletteId.crimsonBeacon => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFFFF1F2),
              Color(0xFFFCA5A5),
              Color(0xFFFB7185),
              Color(0xFFFDBA74),
            ],
            lightModeColors: <Color>[
              Color(0xFF2E050C),
              Color(0xFF9F1239),
              Color(0xFF991B1B),
              Color(0xFF7C2D12),
            ],
            darkModeGlowColor: Color(0xFFFB7185),
            darkModeSecondaryGlowColor: Color(0xFFFCA5A5),
            lightModeGlowColor: Color(0xFF9F1239),
            lightModeSecondaryGlowColor: Color(0xFF991B1B),
          ),
        // 24. Rekap Tahunan - Hero Rekap (Solstice Gold)
        HiqeoMeshPaletteId.solsticeGold => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFFFFBEB),
              Color(0xFFFDE68A),
              Color(0xFFFB7185),
              Color(0xFFA78BFA),
            ],
            lightModeColors: <Color>[
              Color(0xFF1C1006),
              Color(0xFF92400E),
              Color(0xFF9F1239),
              Color(0xFF4C1D95),
            ],
            darkModeGlowColor: Color(0xFFFDE68A),
            darkModeSecondaryGlowColor: Color(0xFFFB7185),
            lightModeGlowColor: Color(0xFF92400E),
            lightModeSecondaryGlowColor: Color(0xFF9F1239),
          ),
        // 25. Paywall Hiqeo Plus - Paket Starter (Plus Starter Amber)
        HiqeoMeshPaletteId.plusStarterAmber => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFFEFCE8),
              Color(0xFFFDE047),
              Color(0xFFFDBA74),
              Color(0xFFFCA5A5),
            ],
            lightModeColors: <Color>[
              Color(0xFF241404),
              Color(0xFF854D0E),
              Color(0xFF9A3412),
              Color(0xFF881337),
            ],
            darkModeGlowColor: Color(0xFFFDBA74),
            darkModeSecondaryGlowColor: Color(0xFFFDE047),
            lightModeGlowColor: Color(0xFF9A3412),
            lightModeSecondaryGlowColor: Color(0xFF881337),
          ),
        // 26. Paywall Hiqeo Plus - Paket Pelajar (Plus Student Teal)
        HiqeoMeshPaletteId.plusStudentTeal => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFECFEFF),
              Color(0xFF5EEAD4),
              Color(0xFF34D399),
              Color(0xFF93C5FD),
            ],
            lightModeColors: <Color>[
              Color(0xFF041B24),
              Color(0xFF0F766E),
              Color(0xFF065F46),
              Color(0xFF1D4ED8),
            ],
            darkModeGlowColor: Color(0xFF5EEAD4),
            darkModeSecondaryGlowColor: Color(0xFF93C5FD),
            lightModeGlowColor: Color(0xFF0F766E),
            lightModeSecondaryGlowColor: Color(0xFF1D4ED8),
          ),
        // 27. Paywall Hiqeo Plus - Paket Tahunan (Plus Annual Violet)
        HiqeoMeshPaletteId.plusAnnualViolet => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFF5F3FF),
              Color(0xFFC4B5FD),
              Color(0xFFF0ABFC),
              Color(0xFF93C5FD),
            ],
            lightModeColors: <Color>[
              Color(0xFF13092B),
              Color(0xFF5B21B6),
              Color(0xFF86198F),
              Color(0xFF1E40AF),
            ],
            darkModeGlowColor: Color(0xFFC4B5FD),
            darkModeSecondaryGlowColor: Color(0xFFF0ABFC),
            lightModeGlowColor: Color(0xFF5B21B6),
            lightModeSecondaryGlowColor: Color(0xFF86198F),
          ),
        // 28. Paywall Hiqeo Plus - Paket Ultima / Founding (Plus Ultima Champagne)
        HiqeoMeshPaletteId.plusUltimaChampagne => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFFFFDF2),
              Color(0xFFFDE68A),
              Color(0xFFFBBF24),
              Color(0xFFF472B6),
            ],
            lightModeColors: <Color>[
              Color(0xFF211505),
              Color(0xFF92400E),
              Color(0xFF854D0E),
              Color(0xFF831843),
            ],
            darkModeGlowColor: Color(0xFFFBBF24),
            darkModeSecondaryGlowColor: Color(0xFFF472B6),
            lightModeGlowColor: Color(0xFF92400E),
            lightModeSecondaryGlowColor: Color(0xFF831843),
          ),
        // 29. Kelola Langganan - Active (Sub Active Emerald)
        HiqeoMeshPaletteId.subActiveEmerald => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFECFDF5),
              Color(0xFF6EE7B7),
              Color(0xFFA3E635),
              Color(0xFF67E8F9),
            ],
            lightModeColors: <Color>[
              Color(0xFF031A12),
              Color(0xFF065F46),
              Color(0xFF3F6212),
              Color(0xFF155E75),
            ],
            darkModeGlowColor: Color(0xFF6EE7B7),
            darkModeSecondaryGlowColor: Color(0xFF67E8F9),
            lightModeGlowColor: Color(0xFF065F46),
            lightModeSecondaryGlowColor: Color(0xFF155E75),
          ),
        // 30. Kelola Langganan - Masa Tenggang (Sub Grace Ochre)
        HiqeoMeshPaletteId.subGraceOchre => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFFFFBEB),
              Color(0xFFFDE047),
              Color(0xFFFB923C),
              Color(0xFFFDA4AF),
            ],
            lightModeColors: <Color>[
              Color(0xFF241405),
              Color(0xFF92400E),
              Color(0xFF9A3412),
              Color(0xFF9F1239),
            ],
            darkModeGlowColor: Color(0xFFFB923C),
            darkModeSecondaryGlowColor: Color(0xFFFDE047),
            lightModeGlowColor: Color(0xFF9A3412),
            lightModeSecondaryGlowColor: Color(0xFF9F1239),
          ),
        // 31. Kelola Langganan - Berakhir (Sub Expired Plum)
        HiqeoMeshPaletteId.subExpiredPlum => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFFDF4FF),
              Color(0xFFF0ABFC),
              Color(0xFFFDA4AF),
              Color(0xFFC4B5FD),
            ],
            lightModeColors: <Color>[
              Color(0xFF220A26),
              Color(0xFF86198F),
              Color(0xFF881337),
              Color(0xFF4C1D95),
            ],
            darkModeGlowColor: Color(0xFFF0ABFC),
            darkModeSecondaryGlowColor: Color(0xFFC4B5FD),
            lightModeGlowColor: Color(0xFF86198F),
            lightModeSecondaryGlowColor: Color(0xFF4C1D95),
          ),
        // 32. Kelola Langganan - Gratis (Sub Free Slate)
        HiqeoMeshPaletteId.subFreeSlate => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFF1F5F9),
              Color(0xFFBAE6FD),
              Color(0xFFC7D2FE),
              Color(0xFF99F6E4),
            ],
            lightModeColors: <Color>[
              Color(0xFF0F172A),
              Color(0xFF1E3A5F),
              Color(0xFF312E81),
              Color(0xFF115E59),
            ],
            darkModeGlowColor: Color(0xFFBAE6FD),
            darkModeSecondaryGlowColor: Color(0xFFC7D2FE),
            lightModeGlowColor: Color(0xFF1E3A5F),
            lightModeSecondaryGlowColor: Color(0xFF312E81),
          ),
        // 33. Kartu Bagikan - Alpenglow Dot
        HiqeoMeshPaletteId.kartuAlpenglowDot => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFFFF5F5),
              Color(0xFFFDBA74),
              Color(0xFFF472B6),
              Color(0xFFA78BFA),
            ],
            lightModeColors: <Color>[
              Color(0xFF240E18),
              Color(0xFF9A3412),
              Color(0xFF831843),
              Color(0xFF312E81),
            ],
            darkModeGlowColor: Color(0xFFF472B6),
            darkModeSecondaryGlowColor: Color(0xFFA78BFA),
            lightModeGlowColor: Color(0xFF831843),
            lightModeSecondaryGlowColor: Color(0xFF312E81),
          ),
        // 34. Kartu Bagikan - Editorial Poster
        HiqeoMeshPaletteId.kartuEditorialPoster => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFFAF5FF),
              Color(0xFFE9D5FF),
              Color(0xFFF9A8D4),
              Color(0xFF93C5FD),
            ],
            lightModeColors: <Color>[
              Color(0xFF1A0B2E),
              Color(0xFF6B21A8),
              Color(0xFF9D174D),
              Color(0xFF1E3A8A),
            ],
            darkModeGlowColor: Color(0xFFE9D5FF),
            darkModeSecondaryGlowColor: Color(0xFF93C5FD),
            lightModeGlowColor: Color(0xFF6B21A8),
            lightModeSecondaryGlowColor: Color(0xFF9D174D),
          ),
        // 35. Kartu Bagikan - Prism Glass HUD
        HiqeoMeshPaletteId.kartuPrismGlassHud => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFF0F9FF),
              Color(0xFF7DD3FC),
              Color(0xFF5EEAD4),
              Color(0xFFC4B5FD),
            ],
            lightModeColors: <Color>[
              Color(0xFF081A2E),
              Color(0xFF0369A1),
              Color(0xFF0F766E),
              Color(0xFF4C1D95),
            ],
            darkModeGlowColor: Color(0xFF7DD3FC),
            darkModeSecondaryGlowColor: Color(0xFF5EEAD4),
            lightModeGlowColor: Color(0xFF0369A1),
            lightModeSecondaryGlowColor: Color(0xFF0F766E),
          ),
        // 36. Kartu Bagikan - Alpine Polaroid
        HiqeoMeshPaletteId.kartuAlpinePolaroid => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFFFFDF0),
              Color(0xFFFDE68A),
              Color(0xFFA7F3D0),
              Color(0xFF93C5FD),
            ],
            lightModeColors: <Color>[
              Color(0xFF1C1606),
              Color(0xFF854D0E),
              Color(0xFF065F46),
              Color(0xFF1E40AF),
            ],
            darkModeGlowColor: Color(0xFFFDE68A),
            darkModeSecondaryGlowColor: Color(0xFFA7F3D0),
            lightModeGlowColor: Color(0xFF854D0E),
            lightModeSecondaryGlowColor: Color(0xFF065F46),
          ),
        // 37. Kartu Bagikan - Split Telemetry
        HiqeoMeshPaletteId.kartuSplitTelemetry => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFF0FDF4),
              Color(0xFF86EFAC),
              Color(0xFF67E8F9),
              Color(0xFFFDBA74),
            ],
            lightModeColors: <Color>[
              Color(0xFF061E14),
              Color(0xFF166534),
              Color(0xFF155E75),
              Color(0xFF9A3412),
            ],
            darkModeGlowColor: Color(0xFF86EFAC),
            darkModeSecondaryGlowColor: Color(0xFF67E8F9),
            lightModeGlowColor: Color(0xFF166534),
            lightModeSecondaryGlowColor: Color(0xFF155E75),
          ),
        // 38. Kartu Bagikan - Radial Dial
        HiqeoMeshPaletteId.kartuRadialDial => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFEEF6FF),
              Color(0xFF93C5FD),
              Color(0xFFA5B4FC),
              Color(0xFF5EEAD4),
            ],
            lightModeColors: <Color>[
              Color(0xFF0A1529),
              Color(0xFF1D4ED8),
              Color(0xFF3730A3),
              Color(0xFF115E59),
            ],
            darkModeGlowColor: Color(0xFF93C5FD),
            darkModeSecondaryGlowColor: Color(0xFF5EEAD4),
            lightModeGlowColor: Color(0xFF1D4ED8),
            lightModeSecondaryGlowColor: Color(0xFF3730A3),
          ),
        // 39. Kartu Bagikan - Clear Story Stamp
        HiqeoMeshPaletteId.kartuClearStoryStamp => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFECFDF5),
              Color(0xFF6EE7B7),
              Color(0xFF38BDF8),
              Color(0xFFC4B5FD),
            ],
            lightModeColors: <Color>[
              Color(0xFF041B19),
              Color(0xFF065F46),
              Color(0xFF075985),
              Color(0xFF4C1D95),
            ],
            darkModeGlowColor: Color(0xFF6EE7B7),
            darkModeSecondaryGlowColor: Color(0xFF38BDF8),
            lightModeGlowColor: Color(0xFF065F46),
            lightModeSecondaryGlowColor: Color(0xFF075985),
          ),
        // 40. Kartu Bagikan - Obsidian Topo
        HiqeoMeshPaletteId.kartuObsidianTopo => const HiqeoMeshPaletteSpec(
            darkModeColors: <Color>[
              Color(0xFFEBF8FF),
              Color(0xFF67E8F9),
              Color(0xFF818CF8),
              Color(0xFFF0ABFC),
            ],
            lightModeColors: <Color>[
              Color(0xFF071124),
              Color(0xFF155E75),
              Color(0xFF3730A3),
              Color(0xFF701A75),
            ],
            darkModeGlowColor: Color(0xFF67E8F9),
            darkModeSecondaryGlowColor: Color(0xFFF0ABFC),
            lightModeGlowColor: Color(0xFF155E75),
            lightModeSecondaryGlowColor: Color(0xFF3730A3),
          ),
      };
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

/// Painter mesh 4-hue organik: memakai fragment shader GPU sebagai prioritas utama
/// dan fallback 4 radial light fields ringan bila shader belum tersedia.
class _PrismMeshGradientPainter extends CustomPainter {
  const _PrismMeshGradientPainter({
    required this.borderRadius,
    required this.colors,
    required this.isBrightSurface,
    this.showBorder = true,
    this.shader,
    this.phase,
  }) : super(repaint: phase);

  final double borderRadius;
  final List<Color> colors;
  final bool isBrightSurface;
  final bool showBorder;
  final ui.FragmentShader? shader;
  final Animation<double>? phase;

  static const double _twoPi = 2.0 * math.pi;

  static void paintMesh({
    required Canvas canvas,
    required Size size,
    required double borderRadius,
    required List<Color> colors,
    required bool isBrightSurface,
    required bool showBorder,
    required double phaseVal,
    ui.FragmentShader? shader,
  }) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final outerRRect = RRect.fromRectAndRadius(
      rect,
      Radius.circular(borderRadius),
    );
    final c0 = colors[0];
    final c1 = colors[1];
    final c2 = colors[2];
    final c3 = colors[3];

    canvas.save();
    canvas.clipRRect(outerRRect);

    if (shader != null) {
      shader
        ..setFloat(0, size.width)
        ..setFloat(1, size.height)
        ..setFloat(2, phaseVal)
        ..setFloat(3, isBrightSurface ? 1.0 : 0.0)
        ..setFloat(4, c0.r)
        ..setFloat(5, c0.g)
        ..setFloat(6, c0.b)
        ..setFloat(7, c1.r)
        ..setFloat(8, c1.g)
        ..setFloat(9, c1.b)
        ..setFloat(10, c2.r)
        ..setFloat(11, c2.g)
        ..setFloat(12, c2.b)
        ..setFloat(13, c3.r)
        ..setFloat(14, c3.g)
        ..setFloat(15, c3.b);
      canvas.drawRect(rect, Paint()..shader = shader);
    } else {
      // Fallback CustomPainter organik dengan 4 radial light fields bergeser periodik.
      final theta = phaseVal * _twoPi;
      canvas.drawRect(rect, Paint()..color = c0);

      final centers = <Alignment>[
        Alignment(
          -0.52 + 0.24 * math.sin(theta + 0.30),
          -0.44 + 0.22 * math.cos(theta + 0.50),
        ),
        Alignment(
          -0.10 + 0.26 * math.cos(theta + 1.40),
          0.12 + 0.24 * math.sin(theta + 1.10),
        ),
        Alignment(
          0.68 + 0.20 * math.sin(theta + 2.60),
          -0.52 + 0.24 * math.cos(theta + 2.20),
        ),
        Alignment(
          0.52 + 0.24 * math.cos(theta + 4.10),
          0.68 + 0.20 * math.sin(theta + 3.70),
        ),
      ];
      final radii = <double>[1.05, 1.12, 0.98, 1.02];
      final hues = <Color>[c0, c1, c2, c3];
      for (var i = 0; i < 4; i++) {
        final hue = hues[i];
        canvas.drawRect(
          rect,
          Paint()
            ..shader = RadialGradient(
              center: centers[i],
              radius: radii[i],
              colors: <Color>[
                hue.withValues(alpha: isBrightSurface ? 0.86 : 0.92),
                hue.withValues(alpha: isBrightSurface ? 0.42 : 0.46),
                hue.withValues(alpha: 0.0),
              ],
              stops: const <double>[0.0, 0.52, 1.0],
            ).createShader(rect),
        );
      }

      // Silk sheen & WCAG AA contrast veil matching the GLSL fragment shader.
      if (isBrightSurface) {
        canvas.drawRect(
          rect,
          Paint()
            ..shader = RadialGradient(
              center: const Alignment(-0.35, -0.25),
              radius: 1.15,
              colors: <Color>[
                Colors.white.withValues(alpha: 0.28),
                Colors.white.withValues(alpha: 0.14),
                Colors.white.withValues(alpha: 0.08),
              ],
              stops: const <double>[0.0, 0.55, 1.0],
            ).createShader(rect),
        );
      } else {
        canvas.drawRect(
          rect,
          Paint()..color = const Color(0x38050811),
        );
        canvas.drawRect(
          rect,
          Paint()
            ..shader = LinearGradient(
              begin: const Alignment(-0.95, -0.95),
              end: const Alignment(0.35, 0.35),
              stops: const <double>[0.0, 0.55],
              colors: <Color>[
                Colors.white.withValues(alpha: 0.07),
                Colors.white.withValues(alpha: 0.0),
              ],
            ).createShader(rect),
        );
      }
    }

    canvas.restore();

    if (showBorder) {
      final borderRRect = RRect.fromRectAndRadius(
        rect.deflate(0.5),
        Radius.circular((borderRadius - 0.5).clamp(0.0, 999.0)),
      );
      final borderPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isBrightSurface
              ? const <Color>[
                  Color(0xE6FFFFFF),
                  Color(0x4DFFFFFF),
                  Color(0x99FFFFFF),
                ]
              : const <Color>[
                  Color(0x70FFFFFF),
                  Color(0x1FFFFFFF),
                  Color(0x3DFFFFFF),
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
      showBorder: showBorder,
      shader: shader,
      phaseVal: phase?.value ?? 0.0,
    );
  }

  @override
  bool shouldRepaint(_PrismMeshGradientPainter oldDelegate) =>
      oldDelegate.borderRadius != borderRadius ||
      oldDelegate.isBrightSurface != isBrightSurface ||
      oldDelegate.showBorder != showBorder ||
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
    this.shader,
  }) : super(repaint: Listenable.merge(<Listenable>[transition, drift]));

  final double borderRadius;
  final HiqeoResolvedMeshSpec fromSpec;
  final HiqeoResolvedMeshSpec toSpec;
  final Animation<double> transition;
  final Animation<double> drift;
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
      oldDelegate.shader != shader;
}

/// Widget latar mesh 4-hue beranimasi organik (siklus ~10 detik seamless),
/// terisolasi via [RepaintBoundary], hemat GPU/baterai, otomatis berhenti saat
/// background/off-screen via [TickerMode], dan menghormati Reduce Motion.
class HiqeoAnimatedGradient extends StatefulWidget {
  const HiqeoAnimatedGradient({
    super.key,
    required this.palette,
    this.borderRadius = 0.0,
    this.showBorder = true,
    this.animate = true,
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
    final shouldRun =
        widget.animate && !disableAnim && tickerEnabled && _isAppResumed;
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
    final resolved =
        HiqeoMeshPaletteSpec.resolveId(widget.palette, effectiveBrightness);

    final background = RepaintBoundary(
      child: CustomPaint(
        painter: _PrismMeshGradientPainter(
          borderRadius: widget.borderRadius,
          colors: resolved.colors,
          isBrightSurface: resolved.isBrightSurface,
          showBorder: widget.showBorder,
          shader: _shader,
          phase: _controller,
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
    this.animate = true,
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
    if (brightnessOverride != null) {
      return brightnessOverride == Brightness.dark
          ? HiqeoMeshPaletteSpec.darkModePrimaryInk
          : HiqeoMeshPaletteSpec.lightModePrimaryInk;
    }
    final scoped = _HiqeoMeshSurfaceScope.maybeOf(context);
    if (scoped != null) return scoped.foregroundColor;
    return Theme.of(context).brightness == Brightness.dark
        ? HiqeoMeshPaletteSpec.darkModePrimaryInk
        : HiqeoMeshPaletteSpec.lightModePrimaryInk;
  }

  /// Warna tinta sekunder di atas kartu pada tema aktif atau scope [HiqeoGradientCard].
  static Color secondaryForegroundFor(
    BuildContext context, {
    Brightness? brightnessOverride,
  }) {
    if (brightnessOverride != null) {
      return brightnessOverride == Brightness.dark
          ? HiqeoMeshPaletteSpec.darkModeSecondaryInk
          : HiqeoMeshPaletteSpec.lightModeSecondaryInk;
    }
    final scoped = _HiqeoMeshSurfaceScope.maybeOf(context);
    if (scoped != null) return scoped.secondaryForegroundColor;
    return Theme.of(context).brightness == Brightness.dark
        ? HiqeoMeshPaletteSpec.darkModeSecondaryInk
        : HiqeoMeshPaletteSpec.lightModeSecondaryInk;
  }

  static Color chipFillFor(
    BuildContext context, {
    Brightness? brightnessOverride,
  }) {
    final isBright = brightnessOverride != null
        ? brightnessOverride == Brightness.dark
        : (_HiqeoMeshSurfaceScope.maybeOf(context)?.isBrightSurface ??
            (Theme.of(context).brightness == Brightness.dark));
    return isBright ? const Color(0x1C0B1020) : const Color(0x24FFFFFF);
  }

  static Color chipBorderFor(
    BuildContext context, {
    Brightness? brightnessOverride,
  }) {
    final isBright = brightnessOverride != null
        ? brightnessOverride == Brightness.dark
        : (_HiqeoMeshSurfaceScope.maybeOf(context)?.isBrightSurface ??
            (Theme.of(context).brightness == Brightness.dark));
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
    this.animate = true,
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
    final shouldRun =
        widget.animate && !disableAnim && tickerEnabled && _isAppResumed;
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
        painter: _TransitionMeshGradientPainter(
          borderRadius: widget.borderRadius,
          fromSpec: _fromSpec,
          toSpec: _toSpec,
          transition: _controller,
          drift: _driftController,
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
