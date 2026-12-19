import 'package:flutter/material.dart';

import '../../../../core/brand/app_brand.dart';
import '../../domain/share_card_config.dart';

enum ShareCardBrandVariant {
  lockup,
  emblem,
  wordmark,
  pillMonogram,
}

/// Elemen logo dan tipografi resmi Hiqeo yang patuh pada [PresetBrandingPolicy]
/// dan [ShareCardAccountTier].
class ShareCardBrandMark extends StatelessWidget {
  const ShareCardBrandMark({
    super.key,
    required this.policy,
    required this.accountTier,
    required this.color,
    this.variant = ShareCardBrandVariant.lockup,
    this.scale = 1.0,
    this.shadows,
  });

  static const String lightWebpAsset = 'assets/brand/logo_light_transparent.webp';
  static const String darkWebpAsset = 'assets/brand/logo_dark_transparent.webp';

  final PresetBrandingPolicy policy;
  final ShareCardAccountTier accountTier;
  final Color color;
  final ShareCardBrandVariant variant;
  final double scale;
  final List<Shadow>? shadows;

  bool get visible => policy.shouldShowBranding(accountTier);

  @override
  Widget build(BuildContext context) {
    if (!visible) return const SizedBox.shrink();

    final isLightInk = color.computeLuminance() > 0.42;
    final assetPath = isLightInk ? lightWebpAsset : darkWebpAsset;
    final markSize = (15.0 * scale).clamp(11.0, 28.0);

    return KeyedSubtree(
      key: const ValueKey<String>('share-card-brand-mark'),
      child: switch (variant) {
        ShareCardBrandVariant.lockup => Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _BrandGlyph(
                assetPath: assetPath,
                size: markSize,
                fallbackColor: color,
              ),
              SizedBox(width: (5.0 * scale).clamp(3.0, 8.0)),
              Text(
                AppBrand.lockup,
                style: TextStyle(
                  fontFamily: 'PlusJakartaSans',
                  fontSize: (10.5 * scale).clamp(8.5, 16.0),
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.6,
                  color: color,
                  shadows: shadows,
                ),
              ),
            ],
          ),
        ShareCardBrandVariant.emblem => Container(
            width: (26.0 * scale).clamp(18.0, 38.0),
            height: (26.0 * scale).clamp(18.0, 38.0),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.zero,
              border: Border.all(
                color: color.withValues(alpha: 0.90),
                width: (1.4 * scale).clamp(1.0, 2.0),
              ),
            ),
            alignment: Alignment.center,
            padding: EdgeInsets.all((4.0 * scale).clamp(2.5, 6.0)),
            child: _BrandGlyph(
              assetPath: assetPath,
              size: (15.0 * scale).clamp(10.0, 24.0),
              fallbackColor: color,
            ),
          ),
        ShareCardBrandVariant.wordmark => Text(
            AppBrand.lockup,
            style: TextStyle(
              fontFamily: 'PlusJakartaSans',
              fontSize: (12.5 * scale).clamp(9.5, 20.0),
              fontWeight: FontWeight.w800,
              letterSpacing: 2.8,
              color: color,
              shadows: shadows,
            ),
          ),
        ShareCardBrandVariant.pillMonogram => Container(
            padding: EdgeInsets.symmetric(
              horizontal: (8.0 * scale).clamp(6.0, 12.0),
              vertical: (3.0 * scale).clamp(2.0, 5.0),
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.zero,
              border: Border.all(
                color: color.withValues(alpha: 0.92),
                width: (1.4 * scale).clamp(1.0, 2.0),
              ),
            ),
            child: Text(
              AppBrand.lockup,
              style: TextStyle(
                fontFamily: 'PlusJakartaSans',
                fontSize: (9.5 * scale).clamp(8.0, 14.0),
                fontWeight: FontWeight.w800,
                letterSpacing: 1.4,
                height: 1.1,
                color: color,
                shadows: shadows,
              ),
            ),
          ),
      },
    );
  }
}

class _BrandGlyph extends StatelessWidget {
  const _BrandGlyph({
    required this.assetPath,
    required this.size,
    required this.fallbackColor,
  });

  final String assetPath;
  final double size;
  final Color fallbackColor;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: Image.asset(
        assetPath,
        width: size,
        height: size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        gaplessPlayback: true,
        excludeFromSemantics: true,
        errorBuilder: (_, __, ___) => CustomPaint(
          painter: _HiqeoFallbackMarkPainter(color: fallbackColor),
        ),
      ),
    );
  }
}

class _HiqeoFallbackMarkPainter extends CustomPainter {
  const _HiqeoFallbackMarkPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = (size.width * 0.13).clamp(1.2, 2.6)
      ..strokeJoin = StrokeJoin.miter
      ..strokeCap = StrokeCap.square;

    final path = Path()
      ..moveTo(size.width * 0.10, size.height * 0.82)
      ..lineTo(size.width * 0.44, size.height * 0.22)
      ..lineTo(size.width * 0.64, size.height * 0.56)
      ..lineTo(size.width * 0.76, size.height * 0.38)
      ..lineTo(size.width * 0.92, size.height * 0.82);

    canvas.drawPath(path, stroke);
  }

  @override
  bool shouldRepaint(_HiqeoFallbackMarkPainter oldDelegate) =>
      oldDelegate.color != color;
}
