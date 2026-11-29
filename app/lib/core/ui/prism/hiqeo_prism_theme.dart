import 'dart:collection';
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
  HiqeoPrismTheme lerp(covariant ThemeExtension<HiqeoPrismTheme>? other, double t) {
    if (other is! HiqeoPrismTheme) return this;
    return HiqeoPrismTheme(
      brightness: t < 0.5 ? brightness : other.brightness,
      canvasColor: Color.lerp(canvasColor, other.canvasColor, t)!,
      microDotColor: Color.lerp(microDotColor, other.microDotColor, t)!,
      cardSurface: Color.lerp(cardSurface, other.cardSurface, t)!,
      cardSpecularTop: Color.lerp(cardSpecularTop, other.cardSpecularTop, t)!,
      cardBorderSubtle: Color.lerp(cardBorderSubtle, other.cardBorderSubtle, t)!,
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
              Color(0xFFDFB98C),
              Color(0xFFC97E98),
              Color(0xFF3E5094),
              Color(0xFF152958),
              Color(0xFF0A1124),
            ],
            stops: <double>[0.0, 0.24, 0.52, 0.78, 1.0],
            meshBlooms: <HiqeoMeshBloom>[
              HiqeoMeshBloom(
                center: Alignment(-0.68, -0.88),
                radius: 0.95,
                color: Color(0xB8F0DF9E),
              ),
              HiqeoMeshBloom(
                center: Alignment(0.75, -0.72),
                radius: 0.90,
                color: Color(0x99E58B9D),
              ),
              HiqeoMeshBloom(
                center: Alignment(0.0, 0.48),
                radius: 1.05,
                color: Color(0x660B1838),
              ),
            ],
            glowColor: Color(0xFF5B63A8),
            secondaryGlowColor: Color(0xFFD68D92),
            scrimOpacity: 0.08,
          ),
        HiqeoGradientPreset.glacialPine => const HiqeoGradientSpec(
            begin: Alignment(-0.2, -1.0),
            end: Alignment(0.2, 1.0),
            colors: <Color>[
              Color(0xFF47B3BE),
              Color(0xFF288D82),
              Color(0xFF15694B),
              Color(0xFF185037),
            ],
            stops: <double>[0.0, 0.36, 0.72, 1.0],
            meshBlooms: <HiqeoMeshBloom>[
              HiqeoMeshBloom(
                center: Alignment(-0.25, -0.95),
                radius: 1.05,
                color: Color(0x8C7EDCE3),
              ),
              HiqeoMeshBloom(
                center: Alignment(0.0, 0.68),
                radius: 0.88,
                color: Color(0x88167A45),
              ),
              HiqeoMeshBloom(
                center: Alignment(0.76, 0.95),
                radius: 0.72,
                color: Color(0x78A8D96C),
              ),
            ],
            glowColor: Color(0xFF24967E),
            secondaryGlowColor: Color(0xFF79C98E),
            scrimOpacity: 0.10,
          ),
        HiqeoGradientPreset.mistSlate => const HiqeoGradientSpec(
            begin: Alignment(-0.6, -1.0),
            end: Alignment(0.6, 1.0),
            colors: <Color>[
              Color(0xFF1C2E42),
              Color(0xFF131D2D),
              Color(0xFF0A0F1A),
            ],
            stops: <double>[0.0, 0.45, 1.0],
            meshBlooms: <HiqeoMeshBloom>[
              HiqeoMeshBloom(
                center: Alignment(0.68, -0.78),
                radius: 0.95,
                color: Color(0xA674A8C4),
              ),
              HiqeoMeshBloom(
                center: Alignment(0.78, 0.80),
                radius: 0.82,
                color: Color(0x7AB56B45),
              ),
            ],
            glowColor: Color(0xFF3A6482),
            secondaryGlowColor: Color(0xFF9C6146),
            scrimOpacity: 0.06,
          ),
        HiqeoGradientPreset.frostedTaupe => const HiqeoGradientSpec(
            begin: Alignment(0.75, -0.95),
            end: Alignment(-0.65, 1.0),
            colors: <Color>[
              Color(0xFFC49E96),
              Color(0xFF8C6370),
              Color(0xFF5A445D),
              Color(0xFF3A2F42),
            ],
            stops: <double>[0.0, 0.42, 0.78, 1.0],
            meshBlooms: <HiqeoMeshBloom>[
              HiqeoMeshBloom(
                center: Alignment(0.65, -0.82),
                radius: 0.92,
                color: Color(0x8CE3C8BE),
              ),
              HiqeoMeshBloom(
                center: Alignment(0.70, 0.72),
                radius: 0.85,
                color: Color(0x66A8685C),
              ),
            ],
            glowColor: Color(0xFF966B78),
            secondaryGlowColor: Color(0xFFCE9E92),
            scrimOpacity: 0.14,
          ),
        HiqeoGradientPreset.sosCrimson => const HiqeoGradientSpec(
            begin: Alignment(0.0, -1.0),
            end: Alignment(0.0, 1.0),
            colors: <Color>[
              Color(0xFFD9647E),
              Color(0xFFBC2644),
              Color(0xFF7D132B),
              Color(0xFF470B1A),
            ],
            stops: <double>[0.0, 0.36, 0.74, 1.0],
            meshBlooms: <HiqeoMeshBloom>[
              HiqeoMeshBloom(
                center: Alignment(-0.25, -0.90),
                radius: 0.88,
                color: Color(0x80F0A4BA),
              ),
              HiqeoMeshBloom(
                center: Alignment(0.0, 0.35),
                radius: 0.85,
                color: Color(0x88E8384F),
              ),
            ],
            glowColor: Color(0xFFD63252),
            secondaryGlowColor: Color(0xFFE86A7E),
            scrimOpacity: 0.08,
          ),
        HiqeoGradientPreset.rain => const HiqeoGradientSpec(
            begin: Alignment(-0.35, -1.0),
            end: Alignment(0.35, 1.0),
            colors: <Color>[
              Color(0xFF1F3864),
              Color(0xFF182A4F),
              Color(0xFF0C152B),
            ],
            stops: <double>[0.0, 0.5, 1.0],
            meshBlooms: <HiqeoMeshBloom>[
              HiqeoMeshBloom(
                center: Alignment(0.65, -0.85),
                radius: 0.95,
                color: Color(0x885CA4D8),
              ),
              HiqeoMeshBloom(
                center: Alignment(-0.70, 0.80),
                radius: 0.85,
                color: Color(0x55295C7E),
              ),
            ],
            glowColor: Color(0xFF35639E),
            secondaryGlowColor: Color(0xFF5CA4D8),
            scrimOpacity: 0.06,
          ),
        HiqeoGradientPreset.fog => const HiqeoGradientSpec(
            begin: Alignment(-0.35, -1.0),
            end: Alignment(0.35, 1.0),
            colors: <Color>[
              Color(0xFF53728F),
              Color(0xFF3E5770),
              Color(0xFF28394C),
            ],
            stops: <double>[0.0, 0.5, 1.0],
            meshBlooms: <HiqeoMeshBloom>[
              HiqeoMeshBloom(
                center: Alignment(-0.55, -0.85),
                radius: 0.95,
                color: Color(0x809CC3DE),
              ),
              HiqeoMeshBloom(
                center: Alignment(0.75, 0.80),
                radius: 0.85,
                color: Color(0x55C4B5A5),
              ),
            ],
            glowColor: Color(0xFF5C7F9E),
            secondaryGlowColor: Color(0xFF9CC3DE),
            scrimOpacity: 0.10,
          ),
        HiqeoGradientPreset.sunny => const HiqeoGradientSpec(
            begin: Alignment(-0.35, -1.0),
            end: Alignment(0.35, 1.0),
            colors: <Color>[
              Color(0xFFD98448),
              Color(0xFFC45B3F),
              Color(0xFF7B2B36),
            ],
            stops: <double>[0.0, 0.48, 1.0],
            meshBlooms: <HiqeoMeshBloom>[
              HiqeoMeshBloom(
                center: Alignment(-0.60, -0.85),
                radius: 0.92,
                color: Color(0x99F5C97B),
              ),
              HiqeoMeshBloom(
                center: Alignment(0.70, 0.80),
                radius: 0.88,
                color: Color(0x66D14D6A),
              ),
            ],
            glowColor: Color(0xFFDB7A46),
            secondaryGlowColor: Color(0xFFF5B971),
            scrimOpacity: 0.14,
          ),
        HiqeoGradientPreset.icefjordBright => const HiqeoGradientSpec(
            begin: Alignment(-0.85, -1.0),
            end: Alignment(0.85, 1.0),
            colors: <Color>[
              Color(0xFFE8F6FF),
              Color(0xFF93D5FA),
              Color(0xFFB4B8F8),
            ],
            stops: <double>[0.0, 0.52, 1.0],
            meshBlooms: <HiqeoMeshBloom>[
              HiqeoMeshBloom(
                center: Alignment(-0.72, -0.82),
                radius: 0.95,
                color: Color(0x88FFF4E0),
              ),
              HiqeoMeshBloom(
                center: Alignment(0.75, 0.78),
                radius: 0.90,
                color: Color(0x70A5B4FC),
              ),
            ],
            glowColor: Color(0xFF7CC4FA),
            secondaryGlowColor: Color(0xFFB4B8F8),
            scrimOpacity: 0.0,
            foregroundColor: Color(0xFF0B1324),
            isBrightSurface: true,
          ),
        HiqeoGradientPreset.sunlitApricotSand => const HiqeoGradientSpec(
            begin: Alignment(-0.85, -1.0),
            end: Alignment(0.85, 1.0),
            colors: <Color>[
              Color(0xFFFFF2D6),
              Color(0xFFF6B885),
              Color(0xFFE89EB0),
            ],
            stops: <double>[0.0, 0.52, 1.0],
            meshBlooms: <HiqeoMeshBloom>[
              HiqeoMeshBloom(
                center: Alignment(-0.68, -0.85),
                radius: 0.95,
                color: Color(0x94FFFDF2),
              ),
              HiqeoMeshBloom(
                center: Alignment(0.78, 0.76),
                radius: 0.90,
                color: Color(0x6CE88FA8),
              ),
            ],
            glowColor: Color(0xFFF5A978),
            secondaryGlowColor: Color(0xFFE89EB0),
            scrimOpacity: 0.0,
            foregroundColor: Color(0xFF1F120C),
            isBrightSurface: true,
          ),
        HiqeoGradientPreset.celadonMistBright => const HiqeoGradientSpec(
            begin: Alignment(-0.85, -1.0),
            end: Alignment(0.85, 1.0),
            colors: <Color>[
              Color(0xFFE2FDF5),
              Color(0xFF6EE7C8),
              Color(0xFF7CC4F8),
            ],
            stops: <double>[0.0, 0.52, 1.0],
            meshBlooms: <HiqeoMeshBloom>[
              HiqeoMeshBloom(
                center: Alignment(-0.70, -0.84),
                radius: 0.94,
                color: Color(0x8CF0FFF9),
              ),
              HiqeoMeshBloom(
                center: Alignment(0.76, 0.76),
                radius: 0.90,
                color: Color(0x6E60BDF8),
              ),
            ],
            glowColor: Color(0xFF4CDDBB),
            secondaryGlowColor: Color(0xFF7CC4F8),
            scrimOpacity: 0.0,
            foregroundColor: Color(0xFF071F1B),
            isBrightSurface: true,
          ),
        HiqeoGradientPreset.abyssalFjordDark => const HiqeoGradientSpec(
            begin: Alignment(-0.80, -1.0),
            end: Alignment(0.85, 1.0),
            colors: <Color>[
              Color(0xFF3B6E8C),
              Color(0xFF162944),
              Color(0xFF1F1836),
            ],
            stops: <double>[0.0, 0.54, 1.0],
            meshBlooms: <HiqeoMeshBloom>[
              HiqeoMeshBloom(
                center: Alignment(-0.68, -0.82),
                radius: 0.95,
                color: Color(0x786EC6E6),
              ),
              HiqeoMeshBloom(
                center: Alignment(0.76, 0.78),
                radius: 0.90,
                color: Color(0x664C3A8A),
              ),
            ],
            glowColor: Color(0xFF2E5E7E),
            secondaryGlowColor: Color(0xFF51418C),
            scrimOpacity: 0.08,
            foregroundColor: Color(0xFFF8FAFC),
          ),
        HiqeoGradientPreset.roastedBronzeObsidian => const HiqeoGradientSpec(
            begin: Alignment(-0.80, -1.0),
            end: Alignment(0.85, 1.0),
            colors: <Color>[
              Color(0xFF9A5B47),
              Color(0xFF38222B),
              Color(0xFF141522),
            ],
            stops: <double>[0.0, 0.52, 1.0],
            meshBlooms: <HiqeoMeshBloom>[
              HiqeoMeshBloom(
                center: Alignment(-0.68, -0.82),
                radius: 0.94,
                color: Color(0x78E59A6F),
              ),
              HiqeoMeshBloom(
                center: Alignment(0.74, 0.76),
                radius: 0.88,
                color: Color(0x5E5B2D48),
              ),
            ],
            glowColor: Color(0xFF8C4E3C),
            secondaryGlowColor: Color(0xFF562C42),
            scrimOpacity: 0.08,
            foregroundColor: Color(0xFFF8FAFC),
          ),
        HiqeoGradientPreset.midnightSpruceDark => const HiqeoGradientSpec(
            begin: Alignment(-0.80, -1.0),
            end: Alignment(0.85, 1.0),
            colors: <Color>[
              Color(0xFF2D7D74),
              Color(0xFF113A3B),
              Color(0xFF0D1B2A),
            ],
            stops: <double>[0.0, 0.52, 1.0],
            meshBlooms: <HiqeoMeshBloom>[
              HiqeoMeshBloom(
                center: Alignment(-0.68, -0.82),
                radius: 0.94,
                color: Color(0x755CD4B5),
              ),
              HiqeoMeshBloom(
                center: Alignment(0.76, 0.78),
                radius: 0.88,
                color: Color(0x611D4E6E),
              ),
            ],
            glowColor: Color(0xFF24756B),
            secondaryGlowColor: Color(0xFF1C4E6B),
            scrimOpacity: 0.08,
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

/// Painter gradien mesh multi-lapis yang ringan (tanpa saveLayer / BackdropFilter).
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
  });

  final double borderRadius;
  final Alignment begin;
  final Alignment end;
  final List<Color> colors;
  final List<double>? stops;
  final List<HiqeoMeshBloom> meshBlooms;
  final double scrimOpacity;
  final bool isBrightSurface;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final outerRRect = RRect.fromRectAndRadius(
      rect,
      Radius.circular(borderRadius),
    );

    canvas.save();
    canvas.clipRRect(outerRRect);

    final basePaint = Paint()
      ..shader = LinearGradient(
        begin: begin,
        end: end,
        colors: colors,
        stops: stops,
      ).createShader(rect);
    canvas.drawRect(rect, basePaint);

    for (final bloom in meshBlooms) {
      if (bloom.color.a <= 0) continue;
      final bloomPaint = Paint()
        ..shader = RadialGradient(
          center: bloom.center,
          radius: bloom.radius,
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
          stops: const <double>[0.0, 0.42, 1.0],
          colors: <Color>[
            Colors.transparent,
            Colors.black.withValues(alpha: scrimOpacity * 0.45),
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
          Colors.white.withValues(alpha: isBrightSurface ? 0.22 : 0.12),
          Colors.white.withValues(alpha: 0.0),
        ],
      ).createShader(rect);
    canvas.drawRect(rect, sheenPaint);

    canvas.restore();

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
      !_listsEqual(oldDelegate.colors, colors) ||
      !_listsEqual(oldDelegate.stops, stops) ||
      !_listsEqual(oldDelegate.meshBlooms, meshBlooms);
}

/// Kartu gradien squircle dengan scrim keterbacaan WCAG AA dan efek pendar
/// cahaya halus (blooming glow) sewarna tanpa [BackdropFilter] per frame.
class HiqeoGradientCard extends StatelessWidget {
  const HiqeoGradientCard({
    super.key,
    required this.preset,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.margin,
    this.borderRadius = 26,
    this.glowIntensity = 1.0,
    this.onTap,
    this.semanticLabel,
  });

  final HiqeoGradientPreset preset;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final double glowIntensity;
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
      child: CustomPaint(
        painter: _PrismMeshGradientPainter(
          borderRadius: borderRadius,
          begin: spec.begin,
          end: spec.end,
          colors: spec.colors,
          stops: spec.stops,
          meshBlooms: spec.meshBlooms,
          scrimOpacity: spec.scrimOpacity,
          isBrightSurface: spec.isBrightSurface,
        ),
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

/// Varian [HiqeoGradientCard] dengan interpolasi warna gradien, pendar glow,
/// dan scrim keterbacaan secara halus setiap pergantian [preset].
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
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  State<HiqeoAnimatedGradientCard> createState() =>
      _HiqeoAnimatedGradientCardState();
}

class _HiqeoAnimatedGradientCardState extends State<HiqeoAnimatedGradientCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late _NormalizedGradientSpec _fromSpec;
  late _NormalizedGradientSpec _toSpec;

  @override
  void initState() {
    super.initState();
    _fromSpec = _NormalizedGradientSpec.fromPreset(widget.preset);
    _toSpec = _fromSpec;
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: 1.0,
    );
  }

  @override
  void didUpdateWidget(covariant HiqeoAnimatedGradientCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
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
  void dispose() {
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

    Widget card = RepaintBoundary(
      child: AnimatedBuilder(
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
              ),
              child: DefaultTextStyle.merge(
                style: TextStyle(color: spec.foregroundColor),
                child: IconTheme.merge(
                  data: IconThemeData(color: spec.foregroundColor),
                  child: child!,
                ),
              ),
            ),
          );
        },
      ),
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
    if (spec.colors.length >= 5 &&
        spec.stops != null &&
        spec.stops!.length >= 5) {
      colors = spec.colors.sublist(0, 5);
      stops = spec.stops!.sublist(0, 5);
    } else {
      stops = const <double>[0.0, 0.25, 0.5, 0.75, 1.0];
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
        for (var i = 0; i < 5; i++) Color.lerp(a.colors[i], b.colors[i], t)!,
      ],
      stops: <double>[
        for (var i = 0; i < 5; i++) ui.lerpDouble(a.stops[i], b.stops[i], t)!,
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
}
