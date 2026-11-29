import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Gelombang heliks ganda kontinu di atas garis dasar horizontal dengan warna
/// mengikuti kartu Moving Time. Berhenti otomatis saat widget/app tidak terlihat.
class DoubleHelixWave extends StatefulWidget {
  const DoubleHelixWave({
    super.key,
    required this.color,
    this.secondaryColor,
    this.baselineColor,
    this.height = 38.0,
    this.strokeWidth = 2.0,
    this.cycles = 2.2,
    this.showCenterMarker = true,
    this.semanticLabel,
  });

  final Color color;
  final Color? secondaryColor;
  final Color? baselineColor;
  final double height;
  final double strokeWidth;
  final double cycles;
  final bool showCenterMarker;
  final String? semanticLabel;

  @override
  State<DoubleHelixWave> createState() => _DoubleHelixWaveState();
}

class _DoubleHelixWaveState extends State<DoubleHelixWave>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller;
  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    _syncTicker();
  }

  void _syncTicker() {
    final active = mounted &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context) &&
        _lifecycleState == AppLifecycleState.resumed;
    if (active) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else if (_controller.isAnimating) {
      _controller.stop();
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
    final baseLine =
        widget.baselineColor ?? widget.color.withValues(alpha: 0.28);

    Widget wave = RepaintBoundary(
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: CustomPaint(
          painter: _DoubleHelixWavePainter(
            progress: _controller,
            color: widget.color,
            secondaryColor: widget.secondaryColor,
            baselineColor: baseLine,
            strokeWidth: widget.strokeWidth,
            cycles: widget.cycles,
            showCenterMarker: widget.showCenterMarker,
          ),
        ),
      ),
    );

    if (widget.semanticLabel != null) {
      wave = Semantics(
        label: widget.semanticLabel,
        container: true,
        child: wave,
      );
    }
    return wave;
  }
}

class _DoubleHelixWavePainter extends CustomPainter {
  _DoubleHelixWavePainter({
    required this.progress,
    required this.color,
    required this.secondaryColor,
    required this.baselineColor,
    required this.strokeWidth,
    required this.cycles,
    required this.showCenterMarker,
  }) : super(repaint: progress);

  final Animation<double> progress;
  final Color color;
  final Color? secondaryColor;
  final Color baselineColor;
  final double strokeWidth;
  final double cycles;
  final bool showCenterMarker;

  final Path _strandA = Path();
  final Path _strandB = Path();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final midY = size.height * 0.5;
    final amp = math.max(4.0, (size.height - strokeWidth * 2.5) * 0.42);
    final phase = progress.value * 2.0 * math.pi;
    const samples = 44;

    canvas.drawLine(
      Offset(0, midY),
      Offset(size.width, midY),
      Paint()
        ..color = baselineColor
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round,
    );

    _strandA.reset();
    _strandB.reset();

    for (var i = 0; i <= samples; i++) {
      final frac = i / samples;
      final x = frac * size.width;
      final theta = frac * cycles * 2.0 * math.pi - phase;
      final envelope = math.sin(frac * math.pi);
      final scaledAmp = amp * (0.35 + 0.65 * envelope);
      final yA = midY + math.sin(theta) * scaledAmp;
      final yB = midY + math.sin(theta + math.pi) * scaledAmp;

      if (i == 0) {
        _strandA.moveTo(x, yA);
        _strandB.moveTo(x, yB);
      } else {
        _strandA.lineTo(x, yA);
        _strandB.lineTo(x, yB);
      }
    }

    final strandBColor = secondaryColor != null
        ? secondaryColor!.withValues(alpha: 0.78)
        : color.withValues(alpha: 0.48);

    canvas.drawPath(
      _strandB,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth * 0.9
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = strandBColor,
    );
    canvas.drawPath(
      _strandA,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );

    if (showCenterMarker) {
      final cx = size.width * 0.5;
      final markerTop = midY - 3.5;
      final marker = Path()
        ..moveTo(cx - 3.6, markerTop)
        ..lineTo(cx + 3.6, markerTop)
        ..lineTo(cx, markerTop + 4.4)
        ..close();
      canvas.drawPath(marker, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_DoubleHelixWavePainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.secondaryColor != secondaryColor ||
      oldDelegate.baselineColor != baselineColor ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.cycles != cycles ||
      oldDelegate.showCenterMarker != showCenterMarker;
}
