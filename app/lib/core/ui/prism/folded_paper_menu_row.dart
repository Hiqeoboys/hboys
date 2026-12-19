import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'hiqeo_prism_theme.dart';

/// Baris menu bergaya kertas terlipat 3D bergantian kiri-kanan untuk Profil Hiqeo 2.0.
///
/// Saat diketuk, lipatan kartu melurus (tanpa sudut 3D dan bayangan lipatan)
/// bersamaan dengan teks di sampingnya memudar (~320 ms), lalu memanggil
/// [onNavigate] dan memulihkan posisi terlipat saat kembali.
class FoldedPaperMenuRow extends StatefulWidget {
  const FoldedPaperMenuRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.icon,
    required this.palette,
    this.customColors,
    this.customGlowColor,
    this.cardOnLeft = true,
    required this.onNavigate,
    this.cardKey,
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final HiqeoMeshPaletteId palette;
  final List<Color>? customColors;
  final Color? customGlowColor;
  final bool cardOnLeft;
  final Future<void> Function() onNavigate;
  final Key? cardKey;

  @override
  State<FoldedPaperMenuRow> createState() => _FoldedPaperMenuRowState();
}

class _FoldedPaperMenuRowState extends State<FoldedPaperMenuRow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _textOpacity;
  bool _navigating = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    );
    _textOpacity = Tween<double>(begin: 1.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.88, curve: Curves.easeOutCubic),
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _handleTap() async {
    if (_navigating) return;
    _navigating = true;
    unawaited(HapticFeedback.selectionClick());
    try {
      final disableAnim = MediaQuery.disableAnimationsOf(context);
      if (disableAnim) {
        _controller.value = 1.0;
      } else {
        await _controller.forward();
      }
      if (!mounted) return;
      await widget.onNavigate();
      if (mounted) {
        if (MediaQuery.disableAnimationsOf(context)) {
          _controller.value = 0.0;
        } else {
          await _controller.reverse();
        }
      }
    } finally {
      _navigating = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;
    final spec = HiqeoMeshPaletteSpec.resolveId(widget.palette, brightness);
    final colors = (widget.customColors != null && widget.customColors!.length >= 2)
        ? widget.customColors!
        : spec.colors;
    final glowColor = widget.customGlowColor ?? spec.glowColor;
    final iconColor = spec.foregroundColor;
    final semantic = (widget.subtitle != null && widget.subtitle!.isNotEmpty)
        ? '${widget.title}. ${widget.subtitle}'
        : widget.title;

    return Semantics(
      button: true,
      label: semantic,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => unawaited(_handleTap()),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final t = Curves.easeOutCubic.transform(_controller.value);
                final foldFactor = (1.0 - t).clamp(0.0, 1.0);

                final foldedCard = _FoldedPaperCard(
                  key: widget.cardKey,
                  icon: widget.icon,
                  iconColor: iconColor,
                  colors: colors,
                  glowColor: glowColor,
                  isBrightSurface: spec.isBrightSurface,
                  foldFactor: foldFactor,
                  isDark: isDark,
                );

                final labelColumn = Expanded(
                  child: FadeTransition(
                    opacity: _textOpacity,
                    child: Padding(
                      padding: EdgeInsets.only(
                        left: widget.cardOnLeft ? 18 : 4,
                        right: widget.cardOnLeft ? 4 : 18,
                      ),
                      child: Column(
                        crossAxisAlignment: widget.cardOnLeft
                            ? CrossAxisAlignment.start
                            : CrossAxisAlignment.end,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            widget.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: widget.cardOnLeft
                                ? TextAlign.left
                                : TextAlign.right,
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.25,
                              color: prism.textPrimary,
                            ),
                          ),
                          if (widget.subtitle != null &&
                              widget.subtitle!.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 3),
                            Text(
                              widget.subtitle!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: widget.cardOnLeft
                                  ? TextAlign.left
                                  : TextAlign.right,
                              style: TextStyle(
                                fontSize: 13,
                                color: prism.textSecondary,
                                height: 1.3,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                );

                return Row(
                  children: widget.cardOnLeft
                      ? <Widget>[foldedCard, labelColumn]
                      : <Widget>[labelColumn, foldedCard],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _FoldedPaperCard extends StatelessWidget {
  const _FoldedPaperCard({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.colors,
    required this.glowColor,
    required this.isBrightSurface,
    required this.foldFactor,
    required this.isDark,
  });

  final IconData icon;
  final Color iconColor;
  final List<Color> colors;
  final Color glowColor;
  final bool isBrightSurface;
  final double foldFactor;
  final bool isDark;

  static const double _width = 152.0;
  static const double _height = 92.0;
  static const double _halfWidth = _width / 2;
  static const double _maxAngle = 0.24;

  @override
  Widget build(BuildContext context) {
    final angle = _maxAngle * foldFactor;
    final radius = BorderRadius.circular(20);
    final shadowAlphaA = isDark ? 0.42 : 0.28;
    final shadowAlphaB = isDark ? 0.24 : 0.16;

    return SizedBox(
      width: _width,
      height: _height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: glowColor.withValues(alpha: shadowAlphaA),
              blurRadius: 24,
              spreadRadius: -3,
              offset: const Offset(0, 10),
            ),
            BoxShadow(
              color: glowColor.withValues(alpha: shadowAlphaB),
              blurRadius: 12,
              spreadRadius: -4,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Transform(
                  alignment: Alignment.centerRight,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.0022)
                    ..rotateY(angle),
                  child: _CardHalf(
                    isLeft: true,
                    width: _halfWidth,
                    height: _height,
                    colors: colors,
                    isBrightSurface: isBrightSurface,
                    creaseAlpha: 0.16 * foldFactor,
                  ),
                ),
                Transform(
                  alignment: Alignment.centerLeft,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.0022)
                    ..rotateY(-angle),
                  child: _CardHalf(
                    isLeft: false,
                    width: _halfWidth,
                    height: _height,
                    colors: colors,
                    isBrightSurface: isBrightSurface,
                    creaseAlpha: 0.08 * foldFactor,
                  ),
                ),
              ],
            ),
            if (foldFactor > 0.02)
              Positioned(
                top: 8,
                bottom: 8,
                child: Container(
                  width: 1.4,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        Colors.black.withValues(alpha: 0.0),
                        Colors.black.withValues(alpha: 0.22 * foldFactor),
                        Colors.black.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                ),
              ),
            Icon(
              icon,
              size: 24,
              color: iconColor,
            ),
          ],
        ),
      ),
    );
  }
}

class _CardHalf extends StatelessWidget {
  const _CardHalf({
    required this.isLeft,
    required this.width,
    required this.height,
    required this.colors,
    required this.isBrightSurface,
    required this.creaseAlpha,
  });

  final bool isLeft;
  final double width;
  final double height;
  final List<Color> colors;
  final bool isBrightSurface;
  final double creaseAlpha;

  HiqeoMeshPalette _resolveMeshPalette() {
    final normalized = colors.length >= 4
        ? colors.sublist(0, 4)
        : <Color>[
            colors.first,
            colors.length > 1 ? colors[1] : colors.first,
            colors.last,
            Color.lerp(colors.first, colors.last, 0.5)!,
          ];
    final ordered = HiqeoMeshPalette.orderFourHues(normalized);
    return HiqeoMeshPalette(
      topHighlight: ordered[0],
      midLeft: ordered[1],
      bottomLeft: ordered[2],
      centerRight: ordered[3],
      glowColor: ordered[2],
      secondaryGlowColor: ordered[3],
    );
  }

  @override
  Widget build(BuildContext context) {
    final radius = isLeft
        ? const BorderRadius.only(
            topLeft: Radius.circular(20),
            bottomLeft: Radius.circular(20),
          )
        : const BorderRadius.only(
            topRight: Radius.circular(20),
            bottomRight: Radius.circular(20),
          );
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ClipRRect(
      borderRadius: radius,
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            ClipRect(
              child: Align(
                alignment:
                    isLeft ? Alignment.centerLeft : Alignment.centerRight,
                widthFactor: 0.5,
                child: SizedBox(
                  width: width * 2,
                  height: height,
                  child: HiqeoMeshGradientBackground(
                    palette: _resolveMeshPalette(),
                    borderRadius: 20,
                    showBorder: false,
                  ),
                ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: radius,
                border: Border.all(
                  color: isDark
                      ? const Color(0x99FFFFFF)
                      : const Color(0x1F0F172A),
                  width: 1.0,
                ),
                gradient: LinearGradient(
                  begin: isLeft ? Alignment.centerLeft : Alignment.centerRight,
                  end: isLeft ? Alignment.centerRight : Alignment.centerLeft,
                  colors: isBrightSurface
                      ? <Color>[
                          Colors.white.withValues(alpha: 0.14),
                          Colors.black.withValues(alpha: creaseAlpha * 0.45),
                        ]
                      : <Color>[
                          Colors.black.withValues(alpha: 0.10),
                          Colors.black.withValues(alpha: 0.14 + creaseAlpha),
                        ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
