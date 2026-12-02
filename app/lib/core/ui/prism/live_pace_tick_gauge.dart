import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Pengukur 25 garis vertikal presisi yang bergerak dinamis mengikuti
/// [valueListenable] (pace / kecepatan vertikal) tanpa `setState` per frame.
class LivePaceTickGauge extends StatefulWidget {
  const LivePaceTickGauge({
    super.key,
    required this.valueListenable,
    this.minValue = 0.0,
    this.maxValue = 1.0,
    this.height = 36.0,
    this.activeColor,
    this.inactiveColor,
    this.semanticLabel,
  });

  static const int tickCount = 25;

  /// Indeks garis vertikal terakhir yang aktif/terwarna untuk [normalizedValue].
  static int lastActiveTickIndex(double normalizedValue) {
    final norm = normalizedValue.clamp(0.0, 1.0);
    final focusIdx = norm * (tickCount - 1);
    return (focusIdx + 0.5).floor().clamp(0, tickCount - 1);
  }

  /// Posisi horizontal X dari tengah garis ke-[tickIndex] pada lebar [width].
  static double tickCenterX({
    required int tickIndex,
    required double width,
  }) {
    if (width <= 4.0 || tickCount <= 1) return width / 2.0;
    final clamped = tickIndex.clamp(0, tickCount - 1);
    final stepX = (width - 4.0) / (tickCount - 1);
    return 2.0 + clamped * stepX;
  }

  /// Posisi horizontal X tepat di bawah bar aktif terakhir pada lebar [width].
  static double activeIndicatorCenterX({
    required double normalizedValue,
    required double width,
  }) =>
      tickCenterX(
        tickIndex: lastActiveTickIndex(normalizedValue),
        width: width,
      );

  final ValueListenable<double> valueListenable;
  final double minValue;
  final double maxValue;
  final double height;
  final Color? activeColor;
  final Color? inactiveColor;
  final String? semanticLabel;

  @override
  State<LivePaceTickGauge> createState() => _LivePaceTickGaugeState();
}

class _LivePaceTickGaugeState extends State<LivePaceTickGauge>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _phaseController;
  late Listenable _merged;
  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _phaseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
    _merged = Listenable.merge(<Listenable>[
      _phaseController,
      widget.valueListenable,
    ]);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimationState();
  }

  @override
  void didUpdateWidget(covariant LivePaceTickGauge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.valueListenable != widget.valueListenable) {
      _merged = Listenable.merge(<Listenable>[
        _phaseController,
        widget.valueListenable,
      ]);
    }
    _syncAnimationState();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    _syncAnimationState();
  }

  void _syncAnimationState() {
    final shouldAnimate = mounted &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context) &&
        _lifecycleState == AppLifecycleState.resumed;
    if (shouldAnimate) {
      if (!_phaseController.isAnimating) {
        _phaseController.repeat();
      }
    } else if (_phaseController.isAnimating) {
      _phaseController.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _phaseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = widget.activeColor ?? scheme.primary;
    final inactive =
        widget.inactiveColor ?? scheme.onSurface.withValues(alpha: 0.24);

    Widget gauge = RepaintBoundary(
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: CustomPaint(
          painter: _LivePaceTickGaugePainter(
            repaint: _merged,
            phase: _phaseController,
            valueListenable: widget.valueListenable,
            minValue: widget.minValue,
            maxValue: widget.maxValue,
            activeColor: active,
            inactiveColor: inactive,
          ),
        ),
      ),
    );

    if (widget.semanticLabel != null) {
      gauge = Semantics(
        label: widget.semanticLabel,
        container: true,
        child: gauge,
      );
    }
    return gauge;
  }
}

class _LivePaceTickGaugePainter extends CustomPainter {
  _LivePaceTickGaugePainter({
    required super.repaint,
    required this.phase,
    required this.valueListenable,
    required this.minValue,
    required this.maxValue,
    required this.activeColor,
    required this.inactiveColor,
  });

  final Animation<double> phase;
  final ValueListenable<double> valueListenable;
  final double minValue;
  final double maxValue;
  final Color activeColor;
  final Color inactiveColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final span = (maxValue - minValue).abs() < 1e-6 ? 1.0 : (maxValue - minValue);
    final normalized =
        ((valueListenable.value - minValue) / span).clamp(0.0, 1.0);
    final phaseRad = phase.value * 2.0 * math.pi;

    const count = LivePaceTickGauge.tickCount;
    final stepX = count <= 1 ? 0.0 : (size.width - 4.0) / (count - 1);
    final baseY = size.height - 2.0;
    final minBarH = size.height * 0.24;
    final maxBarH = size.height * 0.92;
    final focusIdx = normalized * (count - 1);

    final activePaint = Paint()
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..color = activeColor;
    final inactivePaint = Paint()
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..color = inactiveColor;

    for (var i = 0; i < count; i++) {
      final x = 2.0 + i * stepX;
      final dist = (i - focusIdx).abs();
      final peakInfluence = math.exp(-(dist * dist) / 7.5);
      final ripple = 0.5 +
          0.5 * math.sin(phaseRad - i * 0.45 + normalized * math.pi * 2.0);
      final energy = (0.18 + peakInfluence * (0.55 + 0.27 * ripple) *
              (0.25 + 0.75 * normalized))
          .clamp(0.0, 1.0);
      final barHeight = minBarH + (maxBarH - minBarH) * energy;
      final yTop = baseY - barHeight;
      final isHighlighted = i <= focusIdx + 0.5;
      canvas.drawLine(
        Offset(x, baseY),
        Offset(x, yTop),
        isHighlighted ? activePaint : inactivePaint,
      );
    }
  }

  @override
  bool shouldRepaint(_LivePaceTickGaugePainter oldDelegate) =>
      oldDelegate.minValue != minValue ||
      oldDelegate.maxValue != maxValue ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.inactiveColor != inactiveColor;
}
