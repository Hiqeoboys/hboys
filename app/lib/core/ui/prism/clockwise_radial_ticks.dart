import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Cincin 42 garis detik presisi searah jarum jam dimulai dari jam 12 (-pi/2),
/// memanjang proporsional mengikuti [progress] atau [progressListenable].
class ClockwiseRadialTicks extends StatefulWidget {
  const ClockwiseRadialTicks({
    super.key,
    this.progress = 0.0,
    this.progressListenable,
    this.size = 132.0,
    this.activeColor,
    this.inactiveColor,
    this.strokeWidth = 2.0,
    this.baseTickLength = 8.0,
    this.maxAdditionalLength = 10.0,
    this.centerChild,
    this.semanticLabel,
  });

  static const int tickCount = 42;

  final double progress;
  final ValueListenable<double>? progressListenable;
  final double size;
  final Color? activeColor;
  final Color? inactiveColor;
  final double strokeWidth;
  final double baseTickLength;
  final double maxAdditionalLength;
  final Widget? centerChild;
  final String? semanticLabel;

  @override
  State<ClockwiseRadialTicks> createState() => _ClockwiseRadialTicksState();
}

class _ClockwiseRadialTicksState extends State<ClockwiseRadialTicks> {
  late ValueNotifier<double> _fallbackNotifier;

  ValueListenable<double> get _effectiveListenable =>
      widget.progressListenable ?? _fallbackNotifier;

  @override
  void initState() {
    super.initState();
    _fallbackNotifier = ValueNotifier<double>(widget.progress.clamp(0.0, 1.0));
  }

  @override
  void didUpdateWidget(covariant ClockwiseRadialTicks oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.progressListenable == null &&
        oldWidget.progress != widget.progress) {
      _fallbackNotifier.value = widget.progress.clamp(0.0, 1.0);
    }
  }

  @override
  void dispose() {
    _fallbackNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = widget.activeColor ?? scheme.primary;
    final inactive =
        widget.inactiveColor ?? scheme.onSurface.withValues(alpha: 0.22);

    Widget content = SizedBox(
      width: widget.size,
      height: widget.size,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          RepaintBoundary(
            child: CustomPaint(
              size: Size.square(widget.size),
              painter: _ClockwiseRadialTicksPainter(
                progressListenable: _effectiveListenable,
                activeColor: active,
                inactiveColor: inactive,
                strokeWidth: widget.strokeWidth,
                baseTickLength: widget.baseTickLength,
                maxAdditionalLength: widget.maxAdditionalLength,
              ),
            ),
          ),
          if (widget.centerChild != null) widget.centerChild!,
        ],
      ),
    );

    if (widget.semanticLabel != null) {
      content = Semantics(
        label: widget.semanticLabel,
        container: true,
        child: content,
      );
    }
    return content;
  }
}

class _ClockwiseRadialTicksPainter extends CustomPainter {
  _ClockwiseRadialTicksPainter({
    required this.progressListenable,
    required this.activeColor,
    required this.inactiveColor,
    required this.strokeWidth,
    required this.baseTickLength,
    required this.maxAdditionalLength,
  }) : super(repaint: progressListenable);

  final ValueListenable<double> progressListenable;
  final Color activeColor;
  final Color inactiveColor;
  final double strokeWidth;
  final double baseTickLength;
  final double maxAdditionalLength;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final center = Offset(size.width / 2, size.height / 2);
    final outerRadius = math.min(size.width, size.height) / 2 - 1.5;
    final baseInnerRadius = math.max(8.0, outerRadius - baseTickLength);
    final progress = progressListenable.value.clamp(0.0, 1.0);
    final exactActiveTicks = progress * ClockwiseRadialTicks.tickCount;

    final activePaint = Paint()
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..color = activeColor;
    final inactivePaint = Paint()
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..color = inactiveColor;

    for (var i = 0; i < ClockwiseRadialTicks.tickCount; i++) {
      // Mulai tepat dari arah jam 12 (-pi/2) lalu berputar searah jarum jam.
      final angle = -math.pi / 2 +
          (i / ClockwiseRadialTicks.tickCount) * 2.0 * math.pi;
      final dx = math.cos(angle);
      final dy = math.sin(angle);

      final coverage = (exactActiveTicks - i).clamp(0.0, 1.0);
      final extension = coverage > 0.0
          ? maxAdditionalLength * (0.25 + 0.75 * progress) * coverage
          : 0.0;
      final rIn = math.max(4.0, baseInnerRadius - extension);
      final start = Offset(center.dx + dx * rIn, center.dy + dy * rIn);
      final end =
          Offset(center.dx + dx * outerRadius, center.dy + dy * outerRadius);

      if (coverage <= 0.0) {
        canvas.drawLine(start, end, inactivePaint);
      } else if (coverage >= 1.0) {
        canvas.drawLine(start, end, activePaint);
      } else {
        final partialPaint = Paint()
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round
          ..color = Color.lerp(inactiveColor, activeColor, coverage)!;
        canvas.drawLine(start, end, partialPaint);
      }
    }
  }

  @override
  bool shouldRepaint(_ClockwiseRadialTicksPainter oldDelegate) =>
      oldDelegate.progressListenable != progressListenable ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.inactiveColor != inactiveColor ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.baseTickLength != baseTickLength ||
      oldDelegate.maxAdditionalLength != maxAdditionalLength;
}
