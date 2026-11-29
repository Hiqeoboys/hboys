import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../../design/motion/visual_effect_policy.dart';

/// Wadah Liquid Glass khusus elemen mengambang statis di atas peta jalur
/// (`BackdropFilter` blur + tint gelap transparan + tepi spekular putih 1px).
class MapLiquidGlass extends StatelessWidget {
  const MapLiquidGlass({
    super.key,
    required this.child,
    this.borderRadius = 26.0,
    this.padding = EdgeInsets.zero,
    this.shape = BoxShape.rectangle,
    this.highlighted = false,
  });

  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final BoxShape shape;
  final bool highlighted;

  static const Color tintBlur = Color(0x88141C1A);
  static const Color tintFallback = Color(0xC8141C1A);
  static const Color rimColor = Color(0x5CFFFFFF);
  static const Color rimHighlightColor = Color(0xC8FFFFFF);

  @override
  Widget build(BuildContext context) {
    final policyBlur = VisualEffectPolicyScope.of(context).glassBlur;
    final isCircle = shape == BoxShape.circle;
    final radius = isCircle ? null : BorderRadius.circular(borderRadius);
    final fill = policyBlur ? tintBlur : tintFallback;
    final border = highlighted ? rimHighlightColor : rimColor;

    final Widget body = DecoratedBox(
      decoration: BoxDecoration(
        shape: shape,
        borderRadius: radius,
        color: fill,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Colors.white.withValues(alpha: highlighted ? 0.22 : 0.14),
            Colors.white.withValues(alpha: 0.02),
          ],
        ),
        border: Border.all(color: border, width: highlighted ? 1.3 : 1.0),
      ),
      child: Padding(
        padding: padding,
        child: DefaultTextStyle.merge(
          style: const TextStyle(color: Colors.white),
          child: IconTheme.merge(
            data: const IconThemeData(color: Colors.white),
            child: child,
          ),
        ),
      ),
    );

    final Widget filtered = policyBlur
        ? BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
            child: body,
          )
        : body;

    return DecoratedBox(
      decoration: BoxDecoration(
        shape: shape,
        borderRadius: radius,
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x47000000),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: isCircle
          ? ClipOval(clipBehavior: Clip.antiAlias, child: filtered)
          : ClipRRect(
              borderRadius: BorderRadius.circular(borderRadius),
              clipBehavior: Clip.antiAlias,
              child: filtered,
            ),
    );
  }
}

/// Tombol bulat Liquid Glass 48x48 dp (lingkaran visual 44x44 dp) di atas peta.
class MapLiquidGlassCircleButton extends StatelessWidget {
  const MapLiquidGlassCircleButton({
    super.key,
    required this.semanticLabel,
    this.icon,
    this.label,
    this.child,
    this.onTap,
    this.active = false,
  }) : assert(icon != null || label != null || child != null);

  final String semanticLabel;
  final IconData? icon;
  final String? label;
  final Widget? child;
  final VoidCallback? onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final content = child ??
        (label != null
            ? Text(
                label!,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  letterSpacing: 0.2,
                ),
              )
            : Icon(icon, size: 20, color: Colors.white));

    return Semantics(
      button: true,
      enabled: enabled,
      selected: active,
      label: semanticLabel,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.45,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: SizedBox(
                width: 44,
                height: 44,
                child: MapLiquidGlass(
                  shape: BoxShape.circle,
                  highlighted: active,
                  child: Center(child: content),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Tombol pill transparan Liquid Glass putih untuk aksi `Naik` & `Turun`.
class MapLiquidGlassPillButton extends StatelessWidget {
  const MapLiquidGlassPillButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.primary = false,
    this.enabled = true,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool primary;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final activeTap = enabled ? onTap : null;
    return Semantics(
      button: true,
      enabled: enabled && activeTap != null,
      label: label,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.52,
        child: Material(
          color: Colors.white.withValues(alpha: primary ? 0.24 : 0.16),
          shape: StadiumBorder(
            side: BorderSide(
              color: Colors.white.withValues(alpha: primary ? 0.56 : 0.42),
              width: 1.0,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: activeTap,
            child: SizedBox(
              height: 48,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    if (icon != null) ...<Widget>[
                      Icon(icon, size: 17, color: Colors.white),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          letterSpacing: 0.1,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
