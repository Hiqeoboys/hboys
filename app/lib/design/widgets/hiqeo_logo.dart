import 'package:flutter/material.dart';

/// Logo adaptif Hiqeo dengan rasio terkunci 1:1 dan pairing kontras tema.
class HiqeoLogo extends StatelessWidget {
  const HiqeoLogo({
    super.key,
    this.size = 24,
    this.brightnessOverride,
    this.semanticLabel,
  });

  static const String lightAssetPath = 'assets/brand/logo_light_transparent.webp';
  static const String darkAssetPath = 'assets/brand/logo_dark_transparent.webp';

  final double size;
  final Brightness? brightnessOverride;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final brightness = brightnessOverride ?? Theme.of(context).brightness;
    final assetPath =
        brightness == Brightness.dark ? lightAssetPath : darkAssetPath;
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
    final cachePx = (size * dpr).round().clamp(48, 512);

    final image = SizedBox.square(
      dimension: size,
      child: Image.asset(
        assetPath,
        width: size,
        height: size,
        cacheWidth: cachePx,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        gaplessPlayback: true,
        excludeFromSemantics: semanticLabel == null,
      ),
    );

    if (semanticLabel == null) return image;
    return Semantics(label: semanticLabel, image: true, child: image);
  }
}
