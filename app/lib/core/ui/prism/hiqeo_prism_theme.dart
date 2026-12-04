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

/// 14 preset kartu gradien Prism (5 alpin + 3 cuaca + 6 statistik profil dinamis).
enum HiqeoGradientPreset {
  alpenglowDawn,
  glacialPine,
  mistSlate,
  frostedTaupe,
  sosCrimson,
  rain,
  fog,
  sunny,
  icefjordBright,
  sunlitApricotSand,
  celadonMistBright,
  abyssalFjordDark,
  roastedBronzeObsidian,
  midnightSpruceDark,
}

@immutable
class HiqeoMeshBloom {
  const HiqeoMeshBloom({
    required this.center,
    required this.radius,
    required this.color,
  });

  final Alignment center;
  final double radius;
  final Color color;

  static HiqeoMeshBloom lerp(HiqeoMeshBloom a, HiqeoMeshBloom b, double t) {
    return HiqeoMeshBloom(
      center: Alignment.lerp(a.center, b.center, t) ?? b.center,
      radius: ui.lerpDouble(a.radius, b.radius, t) ?? b.radius,
      color: Color.lerp(a.color, b.color, t) ?? b.color,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HiqeoMeshBloom &&
          center == other.center &&
          radius == other.radius &&
          color == other.color;

  @override
  int get hashCode => Object.hash(center, radius, color);
}

@immutable
class HiqeoGradientSpec {
  const HiqeoGradientSpec({
    required this.colors,
    required this.glowColor,
    required this.scrimOpacity,
    this.stops,
    this.begin = const Alignment(-0.35, -1.0),
    this.end = const Alignment(0.35, 1.0),
    this.secondaryGlowColor,
    this.meshBlooms = const <HiqeoMeshBloom>[],
    this.foregroundColor = HiqeoGradientCard.foregroundColor,
    this.isBrightSurface = false,
  });

  final List<Color> colors;
  final Color glowColor;
  final double scrimOpacity;
  final List<double>? stops;
  final Alignment begin;
  final Alignment end;
  final Color? secondaryGlowColor;
  final List<HiqeoMeshBloom> meshBlooms;
  final Color foregroundColor;
  final bool isBrightSurface;

  static HiqeoGradientSpec of(HiqeoGradientPreset preset) => switch (preset) {
        HiqeoGradientPreset.alpenglowDawn => const HiqeoGradientSpec(
            begin: Alignment(-0.35, -1.0),
            end: Alignment(0.35, 1.0),
            colors: <Color>[
              Color(0xFF984F24),
              Color(0xFF8E3A5E),
              Color(0xFF384587),
              Color(0xFF101B3B),
            ],
            stops: <double>[0.0, 0.34, 0.68, 1.0],
            meshBlooms: <HiqeoMeshBloom>[
              HiqeoMeshBloom(
                center: Alignment(-0.68, -0.82),
                radius: 0.92,
                color: Color(0x4CB86B3A),
              ),
              HiqeoMeshBloom(
                center: Alignment(0.74, -0.58),
                radius: 0.88,
                color: Color(0x47A34873),
              ),
              HiqeoMeshBloom(
                center: Alignment(0.0, 0.54),
                radius: 1.02,
                color: Color(0x52101B3B),
              ),
            ],
            glowColor: Color(0xFF4B4F94),
            secondaryGlowColor: Color(0xFFA34B5E),
            scrimOpacity: 0.14,
          ),
        HiqeoGradientPreset.glacialPine => const HiqeoGradientSpec(
            begin: Alignment(-0.25, -1.0),
            end: Alignment(0.25, 1.0),
            colors: <Color>[
              Color(0xFF176E78),
              Color(0xFF166858),
              Color(0xFF14553F),
              Color(0xFF0C3328),
            ],
            stops: <double>[0.0, 0.34, 0.68, 1.0],
            meshBlooms: <HiqeoMeshBloom>[
              HiqeoMeshBloom(
                center: Alignment(-0.30, -0.88),
                radius: 0.98,
                color: Color(0x47288E99),
              ),
              HiqeoMeshBloom(
                center: Alignment(0.10, 0.56),
                radius: 0.90,
                color: Color(0x471B7A54),
              ),
              HiqeoMeshBloom(
                center: Alignment(0.74, 0.86),
                radius: 0.78,
                color: Color(0x3D2D8A5E),
              ),
            ],
            glowColor: Color(0xFF19786C),
            secondaryGlowColor: Color(0xFF288D72),
            scrimOpacity: 0.14,
          ),
        HiqeoGradientPreset.mistSlate => const HiqeoGradientSpec(
            begin: Alignment(-0.6, -1.0),
            end: Alignment(0.6, 1.0),
            colors: <Color>[
              Color(0xFF2C5570),
              Color(0xFF243B5C),
              Color(0xFF262A4D),
              Color(0xFF0E1524),
            ],
            stops: <double>[0.0, 0.34, 0.68, 1.0],
            meshBlooms: <HiqeoMeshBloom>[
              HiqeoMeshBloom(
                center: Alignment(0.66, -0.76),
                radius: 0.94,
                color: Color(0x4F3D7396),
              ),
              HiqeoMeshBloom(
                center: Alignment(-0.52, 0.72),
                radius: 0.86,
                color: Color(0x45443C75),
              ),
            ],
            glowColor: Color(0xFF335E7A),
            secondaryGlowColor: Color(0xFF474C7D),
            scrimOpacity: 0.12,
          ),
        HiqeoGradientPreset.frostedTaupe => const HiqeoGradientSpec(
            begin: Alignment(0.75, -0.95),
            end: Alignment(-0.65, 1.0),
            colors: <Color>[
              Color(0xFF7F4F48),
              Color(0xFF6C4256),
              Color(0xFF463552),
              Color(0xFF221D2E),
            ],
            stops: <double>[0.0, 0.34, 0.68, 1.0],
            meshBlooms: <HiqeoMeshBloom>[
              HiqeoMeshBloom(
                center: Alignment(0.64, -0.80),
                radius: 0.92,
                color: Color(0x4A996159),
              ),
              HiqeoMeshBloom(
                center: Alignment(-0.60, 0.68),
                radius: 0.86,
                color: Color(0x425C3E6B),
              ),
            ],
            glowColor: Color(0xFF754A54),
            secondaryGlowColor: Color(0xFF8C5A52),
            scrimOpacity: 0.14,
          ),
        HiqeoGradientPreset.sosCrimson => const HiqeoGradientSpec(
            begin: Alignment(0.0, -1.0),
            end: Alignment(0.0, 1.0),
            colors: <Color>[
              Color(0xFFB82946),
              Color(0xFF9B1B36),
              Color(0xFF6B1028),
              Color(0xFF380816),
            ],
            stops: <double>[0.0, 0.34, 0.68, 1.0],
            meshBlooms: <HiqeoMeshBloom>[
              HiqeoMeshBloom(
                center: Alignment(-0.30, -0.86),
                radius: 0.88,
                color: Color(0x4CD43757),
              ),
              HiqeoMeshBloom(
                center: Alignment(0.32, 0.42),
                radius: 0.86,
                color: Color(0x478A1530),
              ),
            ],
            glowColor: Color(0xFFB82946),
            secondaryGlowColor: Color(0xFF9B1B36),
            scrimOpacity: 0.12,
          ),
        HiqeoGradientPreset.rain => const HiqeoGradientSpec(
            begin: Alignment(-0.35, -1.0),
            end: Alignment(0.35, 1.0),
            colors: <Color>[
              Color(0xFF1E5278),
              Color(0xFF1D3B6E),
              Color(0xFF212858),
              Color(0xFF0C142B),
            ],
            stops: <double>[0.0, 0.34, 0.68, 1.0],
            meshBlooms: <HiqeoMeshBloom>[
              HiqeoMeshBloom(
                center: Alignment(0.65, -0.82),
                radius: 0.94,
                color: Color(0x4F2D74A3),
              ),
              HiqeoMeshBloom(
                center: Alignment(-0.68, 0.78),
                radius: 0.85,
                color: Color(0x452A3E7A),
              ),
            ],
            glowColor: Color(0xFF285888),
            secondaryGlowColor: Color(0xFF355C8C),
            scrimOpacity: 0.12,
          ),
        HiqeoGradientPreset.fog => const HiqeoGradientSpec(
            begin: Alignment(-0.35, -1.0),
            end: Alignment(0.35, 1.0),
            colors: <Color>[
              Color(0xFF385E6B),
              Color(0xFF354D6B),
              Color(0xFF383F5C),
              Color(0xFF1E2838),
            ],
            stops: <double>[0.0, 0.34, 0.68, 1.0],
            meshBlooms: <HiqeoMeshBloom>[
              HiqeoMeshBloom(
                center: Alignment(-0.55, -0.84),
                radius: 0.95,
                color: Color(0x4A4A7787),
              ),
              HiqeoMeshBloom(
                center: Alignment(0.72, 0.76),
                radius: 0.85,
                color: Color(0x42474F73),
              ),
            ],
            glowColor: Color(0xFF42657D),
            secondaryGlowColor: Color(0xFF4E6885),
            scrimOpacity: 0.14,
          ),
        HiqeoGradientPreset.sunny => const HiqeoGradientSpec(
            begin: Alignment(-0.35, -1.0),
            end: Alignment(0.35, 1.0),
            colors: <Color>[
              Color(0xFF9E4F16),
              Color(0xFF9B3B28),
              Color(0xFF7A243A),
              Color(0xFF3D1528),
            ],
            stops: <double>[0.0, 0.34, 0.68, 1.0],
            meshBlooms: <HiqeoMeshBloom>[
              HiqeoMeshBloom(
                center: Alignment(-0.60, -0.82),
                radius: 0.92,
                color: Color(0x4CB86323),
              ),
              HiqeoMeshBloom(
                center: Alignment(0.68, 0.74),
                radius: 0.88,
                color: Color(0x458E2D45),
              ),
            ],
            glowColor: Color(0xFFA85422),
            secondaryGlowColor: Color(0xFF963844),
            scrimOpacity: 0.14,
          ),
        HiqeoGradientPreset.icefjordBright => const HiqeoGradientSpec(
            begin: Alignment(-0.85, -1.0),
            end: Alignment(0.85, 1.0),
            colors: <Color>[
              Color(0xFFEAF7FF),
              Color(0xFF9EE6EA),
              Color(0xFF9AC8FA),
              Color(0xFFC4B8FB),
            ],
            stops: <double>[0.0, 0.34, 0.68, 1.0],
            meshBlooms: <HiqeoMeshBloom>[
              HiqeoMeshBloom(
                center: Alignment(-0.72, -0.82),
                radius: 0.95,
                color: Color(0x78FFF6E5),
              ),
              HiqeoMeshBloom(
                center: Alignment(0.75, 0.78),
                radius: 0.90,
                color: Color(0x6BAEB8FC),
              ),
            ],
            glowColor: Color(0xFF7CC4FA),
            secondaryGlowColor: Color(0xFFC4B8FB),
            scrimOpacity: 0.0,
            foregroundColor: Color(0xFF0B1324),
            isBrightSurface: true,
          ),
        HiqeoGradientPreset.sunlitApricotSand => const HiqeoGradientSpec(
            begin: Alignment(-0.85, -1.0),
            end: Alignment(0.85, 1.0),
            colors: <Color>[
              Color(0xFFFFF4DC),
              Color(0xFFFAD08A),
              Color(0xFFF6AF86),
              Color(0xFFEEA3B8),
            ],
            stops: <double>[0.0, 0.34, 0.68, 1.0],
            meshBlooms: <HiqeoMeshBloom>[
              HiqeoMeshBloom(
                center: Alignment(-0.68, -0.85),
                radius: 0.95,
                color: Color(0x7CFFFDF2),
              ),
              HiqeoMeshBloom(
                center: Alignment(0.78, 0.76),
                radius: 0.90,
                color: Color(0x68EEA3B8),
              ),
            ],
            glowColor: Color(0xFFF5B27D),
            secondaryGlowColor: Color(0xFFEEA3B8),
            scrimOpacity: 0.0,
            foregroundColor: Color(0xFF1F120C),
            isBrightSurface: true,
          ),
        HiqeoGradientPreset.celadonMistBright => const HiqeoGradientSpec(
            begin: Alignment(-0.85, -1.0),
            end: Alignment(0.85, 1.0),
            colors: <Color>[
              Color(0xFFE4FDF4),
              Color(0xFF8AEBC6),
              Color(0xFF73DCE4),
              Color(0xFF9CC8FA),
            ],
            stops: <double>[0.0, 0.34, 0.68, 1.0],
            meshBlooms: <HiqeoMeshBloom>[
              HiqeoMeshBloom(
                center: Alignment(-0.70, -0.84),
                radius: 0.94,
                color: Color(0x7CF0FFF9),
              ),
              HiqeoMeshBloom(
                center: Alignment(0.76, 0.76),
                radius: 0.90,
                color: Color(0x6B82CFF9),
              ),
            ],
            glowColor: Color(0xFF56DEB8),
            secondaryGlowColor: Color(0xFF9CC8FA),
            scrimOpacity: 0.0,
            foregroundColor: Color(0xFF071F1B),
            isBrightSurface: true,
          ),
        HiqeoGradientPreset.abyssalFjordDark => const HiqeoGradientSpec(
            begin: Alignment(-0.80, -1.0),
            end: Alignment(0.85, 1.0),
            colors: <Color>[
              Color(0xFF1E5C73),
              Color(0xFF1B3C63),
              Color(0xFF212554),
              Color(0xFF16122E),
            ],
            stops: <double>[0.0, 0.34, 0.68, 1.0],
            meshBlooms: <HiqeoMeshBloom>[
              HiqeoMeshBloom(
                center: Alignment(-0.68, -0.82),
                radius: 0.95,
                color: Color(0x4D2C7A96),
              ),
              HiqeoMeshBloom(
                center: Alignment(0.76, 0.78),
                radius: 0.90,
                color: Color(0x47383273),
              ),
            ],
            glowColor: Color(0xFF265C7A),
            secondaryGlowColor: Color(0xFF3E3578),
            scrimOpacity: 0.12,
            foregroundColor: Color(0xFFF8FAFC),
          ),
        HiqeoGradientPreset.roastedBronzeObsidian => const HiqeoGradientSpec(
            begin: Alignment(-0.80, -1.0),
            end: Alignment(0.85, 1.0),
            colors: <Color>[
              Color(0xFF87492E),
              Color(0xFF6E323C),
              Color(0xFF3E233B),
              Color(0xFF161424),
            ],
            stops: <double>[0.0, 0.34, 0.68, 1.0],
            meshBlooms: <HiqeoMeshBloom>[
              HiqeoMeshBloom(
                center: Alignment(-0.68, -0.82),
                radius: 0.94,
                color: Color(0x4CA65B3A),
              ),
              HiqeoMeshBloom(
                center: Alignment(0.74, 0.76),
                radius: 0.88,
                color: Color(0x47592B48),
              ),
            ],
            glowColor: Color(0xFF87492E),
            secondaryGlowColor: Color(0xFF6E323C),
            scrimOpacity: 0.12,
            foregroundColor: Color(0xFFF8FAFC),
          ),
        HiqeoGradientPreset.midnightSpruceDark => const HiqeoGradientSpec(
            begin: Alignment(-0.80, -1.0),
            end: Alignment(0.85, 1.0),
            colors: <Color>[
              Color(0xFF18665E),
              Color(0xFF124B4A),
              Color(0xFF113248),
              Color(0xFF0C192A),
            ],
            stops: <double>[0.0, 0.34, 0.68, 1.0],
            meshBlooms: <HiqeoMeshBloom>[
              HiqeoMeshBloom(
                center: Alignment(-0.68, -0.82),
                radius: 0.94,
                color: Color(0x4A26877C),
              ),
              HiqeoMeshBloom(
                center: Alignment(0.76, 0.78),
                radius: 0.88,
                color: Color(0x451D4E6E),
              ),
            ],
            glowColor: Color(0xFF1E6E64),
            secondaryGlowColor: Color(0xFF194B69),
            scrimOpacity: 0.12,
            foregroundColor: Color(0xFFF8FAFC),
          ),
      };
}

List<BoxShadow> _prismGradientGlowShadows({
  required bool isDark,
  required double intensity,
  required Color glowColor,
  required Color? secondaryGlowColor,
}) {
  if (intensity <= 0) return const <BoxShadow>[];
  return <BoxShadow>[
    BoxShadow(
      color: glowColor.withValues(
        alpha: ((isDark ? 0.30 : 0.20) * intensity).clamp(0.0, 0.50),
      ),
      blurRadius: 32,
      spreadRadius: -4,
      offset: const Offset(0, 14),
    ),
    BoxShadow(
      color: (secondaryGlowColor ?? glowColor).withValues(
        alpha: ((isDark ? 0.16 : 0.11) * intensity).clamp(0.0, 0.35),
      ),
      blurRadius: 16,
      spreadRadius: -6,
      offset: const Offset(0, 5),
    ),
    if (!isDark)
      const BoxShadow(
        color: Color(0x100F172A),
        blurRadius: 8,
        spreadRadius: -2,
        offset: Offset(0, 3),
      ),
  ];
}

/// Painter gradien 4-hue multi-lapis yang ringan (tanpa saveLayer / BackdropFilter).
class _PrismMeshGradientPainter extends CustomPainter {
  const _PrismMeshGradientPainter({
    required this.borderRadius,
    required this.begin,
    required this.end,
    required this.colors,
    this.stops,
    required this.meshBlooms,
    required this.scrimOpacity,
    this.isBrightSurface = false,
    this.showBorder = true,
    this.phase,
  }) : super(repaint: phase);

  final double borderRadius;
  final Alignment begin;
  final Alignment end;
  final List<Color> colors;
  final List<double>? stops;
  final List<HiqeoMeshBloom> meshBlooms;
  final double scrimOpacity;
  final bool isBrightSurface;
  final bool showBorder;
  final Animation<double>? phase;

  static const double _twoPi = 2.0 * math.pi;

  static void paintMesh({
    required Canvas canvas,
    required Size size,
    required double borderRadius,
    required Alignment begin,
    required Alignment end,
    required List<Color> colors,
    required List<double>? stops,
    required List<HiqeoMeshBloom> meshBlooms,
    required double scrimOpacity,
    required bool isBrightSurface,
    required bool showBorder,
    required double phaseVal,
  }) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final outerRRect = RRect.fromRectAndRadius(
      rect,
      Radius.circular(borderRadius),
    );

    final theta = phaseVal * _twoPi;
    final driftX = 0.15 * math.sin(theta);
    final driftY = 0.10 * math.cos(theta);
    final animatedBegin = Alignment(
      (begin.x + driftX).clamp(-1.0, 1.0),
      (begin.y + driftY).clamp(-1.0, 1.0),
    );
    final animatedEnd = Alignment(
      (end.x - driftX).clamp(-1.0, 1.0),
      (end.y - driftY).clamp(-1.0, 1.0),
    );

    final List<double>? animatedStops;
    if (stops != null && stops.length == 4) {
      final s1 = (stops[1] + 0.045 * math.sin(theta + 1.1)).clamp(0.14, 0.56);
      final s2 =
          (stops[2] + 0.045 * math.cos(theta + 2.4)).clamp(s1 + 0.14, 0.88);
      animatedStops = <double>[stops[0], s1, s2, stops[3]];
    } else {
      animatedStops = stops;
    }

    canvas.save();
    canvas.clipRRect(outerRRect);

    final basePaint = Paint()
      ..shader = LinearGradient(
        begin: animatedBegin,
        end: animatedEnd,
        colors: colors,
        stops: animatedStops,
      ).createShader(rect);
    canvas.drawRect(rect, basePaint);

    for (var i = 0; i < meshBlooms.length; i++) {
      final bloom = meshBlooms[i];
      if (bloom.color.a <= 0) continue;
      final bx =
          (bloom.center.x + 0.22 * math.sin(theta + i * 2.1)).clamp(-1.0, 1.0);
      final by =
          (bloom.center.y + 0.18 * math.cos(theta + i * 1.7)).clamp(-1.0, 1.0);
      final bRadius =
          math.max(0.25, bloom.radius + 0.06 * math.sin(theta + i * 1.3));
      final bloomPaint = Paint()
        ..shader = RadialGradient(
          center: Alignment(bx, by),
          radius: bRadius,
          colors: <Color>[
            bloom.color,
            bloom.color.withValues(alpha: 0.0),
          ],
          stops: const <double>[0.0, 1.0],
        ).createShader(rect);
      canvas.drawRect(rect, bloomPaint);
    }

    if (scrimOpacity > 0) {
      final scrimPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const <double>[0.0, 0.45, 1.0],
          colors: <Color>[
            Colors.black.withValues(alpha: scrimOpacity * 0.28),
            Colors.black.withValues(alpha: scrimOpacity * 0.55),
            Colors.black.withValues(alpha: scrimOpacity),
          ],
        ).createShader(rect);
      canvas.drawRect(rect, scrimPaint);
    }

    final sheenPaint = Paint()
      ..shader = LinearGradient(
        begin: const Alignment(-0.95, -0.95),
        end: const Alignment(0.35, 0.35),
        stops: const <double>[0.0, 0.55],
        colors: <Color>[
          Colors.white.withValues(alpha: isBrightSurface ? 0.18 : 0.07),
          Colors.white.withValues(alpha: 0.0),
        ],
      ).createShader(rect);
    canvas.drawRect(rect, sheenPaint);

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
                  Color(0xCCFFFFFF),
                  Color(0x40FFFFFF),
                  Color(0x88FFFFFF),
                ]
              : const <Color>[
                  Color(0x66FFFFFF),
                  Color(0x18FFFFFF),
                  Color(0x33FFFFFF),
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
      begin: begin,
      end: end,
      colors: colors,
      stops: stops,
      meshBlooms: meshBlooms,
      scrimOpacity: scrimOpacity,
      isBrightSurface: isBrightSurface,
      showBorder: showBorder,
      phaseVal: phase?.value ?? 0.0,
    );
  }

  static bool _listsEqual<T>(List<T>? a, List<T>? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  bool shouldRepaint(_PrismMeshGradientPainter oldDelegate) =>
      oldDelegate.borderRadius != borderRadius ||
      oldDelegate.begin != begin ||
      oldDelegate.end != end ||
      oldDelegate.scrimOpacity != scrimOpacity ||
      oldDelegate.isBrightSurface != isBrightSurface ||
      oldDelegate.showBorder != showBorder ||
      oldDelegate.phase != phase ||
      !_listsEqual(oldDelegate.colors, colors) ||
      !_listsEqual(oldDelegate.stops, stops) ||
      !_listsEqual(oldDelegate.meshBlooms, meshBlooms);
}

/// Painter gradien 4-hue dengan interpolasi pergantian preset + drift kontinu
/// tanpa membangun ulang widget anak setiap frame.
class _TransitionMeshGradientPainter extends CustomPainter {
  _TransitionMeshGradientPainter({
    required this.borderRadius,
    required this.fromSpec,
    required this.toSpec,
    required this.transition,
    required this.drift,
  }) : super(repaint: Listenable.merge(<Listenable>[transition, drift]));

  final double borderRadius;
  final _NormalizedGradientSpec fromSpec;
  final _NormalizedGradientSpec toSpec;
  final Animation<double> transition;
  final Animation<double> drift;

  @override
  void paint(Canvas canvas, Size size) {
    final t = Curves.easeInOutCubic.transform(transition.value);
    final spec = _NormalizedGradientSpec.lerp(fromSpec, toSpec, t);
    _PrismMeshGradientPainter.paintMesh(
      canvas: canvas,
      size: size,
      borderRadius: borderRadius,
      begin: spec.begin,
      end: spec.end,
      colors: spec.colors,
      stops: spec.stops,
      meshBlooms: spec.meshBlooms,
      scrimOpacity: spec.scrimOpacity,
      isBrightSurface: spec.isBrightSurface,
      showBorder: true,
      phaseVal: drift.value,
    );
  }

  @override
  bool shouldRepaint(_TransitionMeshGradientPainter oldDelegate) =>
      oldDelegate.borderRadius != borderRadius ||
      oldDelegate.fromSpec != fromSpec ||
      oldDelegate.toSpec != toSpec ||
      oldDelegate.transition != transition ||
      oldDelegate.drift != drift;
}

/// Widget latar gradien 4-hue beranimasi organik (siklus ~8,5 detik seamless),
/// terisolasi via [RepaintBoundary], hemat GPU/baterai, otomatis berhenti saat
/// background/off-screen via [TickerMode], dan menghormati Reduce Motion.
class HiqeoAnimatedGradient extends StatefulWidget {
  const HiqeoAnimatedGradient({
    super.key,
    required this.preset,
    this.borderRadius = 0.0,
    this.showBorder = true,
    this.animate = true,
    this.cycleDuration = const Duration(milliseconds: 8500),
    this.child,
  });

  final HiqeoGradientPreset preset;
  final double borderRadius;
  final bool showBorder;
  final bool animate;
  final Duration cycleDuration;
  final Widget? child;

  @override
  State<HiqeoAnimatedGradient> createState() => _HiqeoAnimatedGradientState();
}

class _HiqeoAnimatedGradientState extends State<HiqeoAnimatedGradient>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller;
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
    final shouldRun = widget.animate && !disableAnim && _isAppResumed;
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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spec = HiqeoGradientSpec.of(widget.preset);
    final background = RepaintBoundary(
      child: CustomPaint(
        painter: _PrismMeshGradientPainter(
          borderRadius: widget.borderRadius,
          begin: spec.begin,
          end: spec.end,
          colors: spec.colors,
          stops: spec.stops,
          meshBlooms: spec.meshBlooms,
          scrimOpacity: spec.scrimOpacity,
          isBrightSurface: spec.isBrightSurface,
          showBorder: widget.showBorder,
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

/// Kartu gradien squircle 4-hue beranimasi organik terpusat dengan scrim
/// keterbacaan WCAG AA dan pendar cahaya sewarna tanpa [BackdropFilter].
class HiqeoGradientCard extends StatelessWidget {
  const HiqeoGradientCard({
    super.key,
    required this.preset,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.margin,
    this.borderRadius = 26,
    this.glowIntensity = 1.0,
    this.animate = true,
    this.onTap,
    this.semanticLabel,
  });

  final HiqeoGradientPreset preset;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final double glowIntensity;
  final bool animate;
  final VoidCallback? onTap;
  final String? semanticLabel;

  /// Warna teks utama di atas seluruh preset kartu gradien (WCAG AA terkalibrasi).
  static const Color foregroundColor = Color(0xFFF8FAFC);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final spec = HiqeoGradientSpec.of(preset);
    final intensity = glowIntensity.clamp(0.0, 1.4);
    final radius = BorderRadius.circular(borderRadius);
    final shadows = _prismGradientGlowShadows(
      isDark: isDark,
      intensity: intensity,
      glowColor: spec.glowColor,
      secondaryGlowColor: spec.secondaryGlowColor,
    );

    Widget card = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: shadows,
      ),
      child: HiqeoAnimatedGradient(
        preset: preset,
        borderRadius: borderRadius,
        showBorder: true,
        animate: animate,
        child: DefaultTextStyle.merge(
          style: TextStyle(color: spec.foregroundColor),
          child: IconTheme.merge(
            data: IconThemeData(color: spec.foregroundColor),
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

/// Varian [HiqeoGradientCard] dengan interpolasi warna 4-hue saat [preset]
/// berubah serta animasi aliran gradien kontinu yang hemat GPU.
class HiqeoAnimatedGradientCard extends StatefulWidget {
  const HiqeoAnimatedGradientCard({
    super.key,
    required this.preset,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.margin,
    this.borderRadius = 26,
    this.glowIntensity = 1.0,
    this.duration = const Duration(milliseconds: 700),
    this.cycleDuration = const Duration(milliseconds: 8500),
    this.animate = true,
    this.onTap,
    this.semanticLabel,
  });

  final HiqeoGradientPreset preset;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final double glowIntensity;
  final Duration duration;
  final Duration cycleDuration;
  final bool animate;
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
  late _NormalizedGradientSpec _fromSpec;
  late _NormalizedGradientSpec _toSpec;
  bool _isAppResumed = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final initialState = WidgetsBinding.instance.lifecycleState;
    if (initialState != null) {
      _isAppResumed = initialState == AppLifecycleState.resumed;
    }
    _fromSpec = _NormalizedGradientSpec.fromPreset(widget.preset);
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
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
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
    if (oldWidget.preset != widget.preset) {
      final currentT = Curves.easeInOutCubic.transform(_controller.value);
      _fromSpec = _NormalizedGradientSpec.lerp(_fromSpec, _toSpec, currentT);
      _toSpec = _NormalizedGradientSpec.fromPreset(widget.preset);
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
    final shouldRun = widget.animate && !disableAnim && _isAppResumed;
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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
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
        ),
      ),
    );

    Widget card = AnimatedBuilder(
      animation: _controller,
      child: innerContent,
      builder: (context, child) {
        final t = Curves.easeInOutCubic.transform(_controller.value);
        final spec = _NormalizedGradientSpec.lerp(_fromSpec, _toSpec, t);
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
              DefaultTextStyle.merge(
                style: TextStyle(color: spec.foregroundColor),
                child: IconTheme.merge(
                  data: IconThemeData(color: spec.foregroundColor),
                  child: child!,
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

@immutable
class _NormalizedGradientSpec {
  const _NormalizedGradientSpec({
    required this.begin,
    required this.end,
    required this.colors,
    required this.stops,
    required this.meshBlooms,
    required this.glowColor,
    required this.secondaryGlowColor,
    required this.scrimOpacity,
    required this.foregroundColor,
    required this.isBrightSurface,
  });

  final Alignment begin;
  final Alignment end;
  final List<Color> colors;
  final List<double> stops;
  final List<HiqeoMeshBloom> meshBlooms;
  final Color glowColor;
  final Color secondaryGlowColor;
  final double scrimOpacity;
  final Color foregroundColor;
  final bool isBrightSurface;

  static const HiqeoMeshBloom _emptyBloom = HiqeoMeshBloom(
    center: Alignment.center,
    radius: 0.85,
    color: Color(0x00000000),
  );

  static Color _sampleAt(
    List<Color> colors,
    List<double>? rawStops,
    double t,
  ) {
    if (colors.length == 1) return colors.first;
    final stops = rawStops != null && rawStops.length == colors.length
        ? rawStops
        : List<double>.generate(
            colors.length,
            (i) => i / (colors.length - 1),
          );
    if (t <= stops.first) return colors.first;
    if (t >= stops.last) return colors.last;
    for (var i = 0; i < stops.length - 1; i++) {
      final s0 = stops[i];
      final s1 = stops[i + 1];
      if (t <= s1) {
        final span = s1 - s0;
        final localT = span <= 0.0001 ? 0.0 : ((t - s0) / span).clamp(0.0, 1.0);
        return Color.lerp(colors[i], colors[i + 1], localT)!;
      }
    }
    return colors.last;
  }

  static _NormalizedGradientSpec fromPreset(HiqeoGradientPreset preset) {
    final spec = HiqeoGradientSpec.of(preset);
    final List<Color> colors;
    final List<double> stops;
    if (spec.colors.length >= 4 &&
        spec.stops != null &&
        spec.stops!.length >= 4) {
      colors = spec.colors.sublist(0, 4);
      stops = spec.stops!.sublist(0, 4);
    } else {
      stops = const <double>[0.0, 0.34, 0.68, 1.0];
      colors = <Color>[
        for (final t in stops) _sampleAt(spec.colors, spec.stops, t),
      ];
    }

    final blooms = <HiqeoMeshBloom>[
      for (var i = 0; i < 3; i++)
        i < spec.meshBlooms.length ? spec.meshBlooms[i] : _emptyBloom,
    ];

    return _NormalizedGradientSpec(
      begin: spec.begin,
      end: spec.end,
      colors: colors,
      stops: stops,
      meshBlooms: blooms,
      glowColor: spec.glowColor,
      secondaryGlowColor: spec.secondaryGlowColor ?? spec.glowColor,
      scrimOpacity: spec.scrimOpacity,
      foregroundColor: spec.foregroundColor,
      isBrightSurface: spec.isBrightSurface,
    );
  }

  static _NormalizedGradientSpec lerp(
    _NormalizedGradientSpec a,
    _NormalizedGradientSpec b,
    double t,
  ) {
    return _NormalizedGradientSpec(
      begin: Alignment.lerp(a.begin, b.begin, t) ?? b.begin,
      end: Alignment.lerp(a.end, b.end, t) ?? b.end,
      colors: <Color>[
        for (var i = 0; i < 4; i++) Color.lerp(a.colors[i], b.colors[i], t)!,
      ],
      stops: <double>[
        for (var i = 0; i < 4; i++) ui.lerpDouble(a.stops[i], b.stops[i], t)!,
      ],
      meshBlooms: <HiqeoMeshBloom>[
        for (var i = 0; i < 3; i++)
          HiqeoMeshBloom.lerp(a.meshBlooms[i], b.meshBlooms[i], t),
      ],
      glowColor: Color.lerp(a.glowColor, b.glowColor, t)!,
      secondaryGlowColor:
          Color.lerp(a.secondaryGlowColor, b.secondaryGlowColor, t)!,
      scrimOpacity: ui.lerpDouble(a.scrimOpacity, b.scrimOpacity, t)!,
      foregroundColor: Color.lerp(a.foregroundColor, b.foregroundColor, t)!,
      isBrightSurface: t < 0.5 ? a.isBrightSurface : b.isBrightSurface,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _NormalizedGradientSpec &&
          begin == other.begin &&
          end == other.end &&
          glowColor == other.glowColor &&
          secondaryGlowColor == other.secondaryGlowColor &&
          scrimOpacity == other.scrimOpacity &&
          foregroundColor == other.foregroundColor &&
          isBrightSurface == other.isBrightSurface &&
          _PrismMeshGradientPainter._listsEqual(colors, other.colors) &&
          _PrismMeshGradientPainter._listsEqual(stops, other.stops) &&
          _PrismMeshGradientPainter._listsEqual(meshBlooms, other.meshBlooms);

  @override
  int get hashCode => Object.hash(
        begin,
        end,
        glowColor,
        secondaryGlowColor,
        scrimOpacity,
        foregroundColor,
        isBrightSurface,
      );
}
