import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'hiqeo_prism_theme.dart';

/// Ekspresi layar LED 19x14 karakter pendamping Piko.
enum PikoExpression {
  idle,
  read,
  shy,
  cross,
  load,
  heart,
  curious,
}

/// Karakter pendamping Piko reusable di ekosistem Hiqeo Prism.
/// Mendukung mode animasi terkendali eksternal maupun mode mandiri ringan (mis. dialog).
class PikoCompanion extends StatefulWidget {
  const PikoCompanion({
    super.key,
    this.expression,
    this.staticExpression = PikoExpression.idle,
    this.gazeOffset,
    this.idleAnimation,
    this.loadAnimation,
    this.peekAnimation,
    this.shakeAnimation,
    this.hopAnimation,
    this.prism,
    this.width = 170,
    this.height = 126,
  });

  final ValueNotifier<PikoExpression>? expression;
  final PikoExpression staticExpression;
  final ValueNotifier<Offset>? gazeOffset;
  final Animation<double>? idleAnimation;
  final Animation<double>? loadAnimation;
  final Animation<double>? peekAnimation;
  final Animation<double>? shakeAnimation;
  final Animation<double>? hopAnimation;
  final HiqeoPrismTheme? prism;
  final double width;
  final double height;

  @override
  State<PikoCompanion> createState() => _PikoCompanionState();
}

class _PikoCompanionState extends State<PikoCompanion>
    with SingleTickerProviderStateMixin {
  AnimationController? _ownedIdleController;
  ValueNotifier<PikoExpression>? _ownedExpression;
  ValueNotifier<Offset>? _ownedGaze;

  ValueNotifier<PikoExpression> get _effectiveExpression =>
      widget.expression ??
      (_ownedExpression ??=
          ValueNotifier<PikoExpression>(widget.staticExpression));

  ValueNotifier<Offset> get _effectiveGaze =>
      widget.gazeOffset ?? (_ownedGaze ??= ValueNotifier<Offset>(Offset.zero));

  Animation<double> get _effectiveIdle =>
      widget.idleAnimation ??
      (_ownedIdleController ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 3400),
      )..repeat());

  @override
  void didUpdateWidget(PikoCompanion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.expression == null &&
        _ownedExpression != null &&
        oldWidget.staticExpression != widget.staticExpression) {
      _ownedExpression!.value = widget.staticExpression;
    }
  }

  @override
  void dispose() {
    _ownedIdleController?.dispose();
    _ownedExpression?.dispose();
    _ownedGaze?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final resolvedPrism = widget.prism ?? HiqeoPrismTheme.of(context);
    final exp = _effectiveExpression;
    final gaze = _effectiveGaze;
    final idle = _effectiveIdle;
    final load = widget.loadAnimation ?? const AlwaysStoppedAnimation<double>(0);
    final peek = widget.peekAnimation ?? const AlwaysStoppedAnimation<double>(0);
    final shake = widget.shakeAnimation ?? const AlwaysStoppedAnimation<double>(0);
    final hop = widget.hopAnimation ?? const AlwaysStoppedAnimation<double>(0);

    final merged = Listenable.merge(<Listenable>[
      exp,
      gaze,
      idle,
      load,
      peek,
      shake,
      hop,
    ]);

    return Semantics(
      label: 'Karakter pendamping Piko',
      container: true,
      child: RepaintBoundary(
        child: SizedBox(
          key: const ValueKey<String>('piko-companion-canvas'),
          width: widget.width,
          height: widget.height,
          child: CustomPaint(
            painter: _PikoPainter(
              repaint: merged,
              expression: exp,
              gazeOffset: gaze,
              idleAnimation: idle,
              loadAnimation: load,
              peekAnimation: peek,
              shakeAnimation: shake,
              hopAnimation: hop,
              prism: resolvedPrism,
            ),
          ),
        ),
      ),
    );
  }
}

/// Painter karakter Piko (headband sage-teal alpen, antena kristal berlian,
/// ear-pod radio jejak, 2 tangan di tepi kartu, serta matriks LED 19x14).
class _PikoPainter extends CustomPainter {
  _PikoPainter({
    required super.repaint,
    required this.expression,
    required this.gazeOffset,
    required this.idleAnimation,
    required this.loadAnimation,
    required this.peekAnimation,
    required this.shakeAnimation,
    required this.hopAnimation,
    required this.prism,
  });

  final ValueNotifier<PikoExpression> expression;
  final ValueNotifier<Offset> gazeOffset;
  final Animation<double> idleAnimation;
  final Animation<double> loadAnimation;
  final Animation<double> peekAnimation;
  final Animation<double> shakeAnimation;
  final Animation<double> hopAnimation;
  final HiqeoPrismTheme prism;

  static const int ledCols = 19;
  static const int ledRows = 14;

  @override
  void paint(Canvas canvas, Size size) {
    final exp = expression.value;
    final gaze = gazeOffset.value;
    final idlePhase = idleAnimation.value * 2.0 * math.pi;

    var offsetX = 0.0;
    var offsetY = math.sin(idlePhase) * 1.4;
    if (exp == PikoExpression.cross && shakeAnimation.value > 0) {
      final st = shakeAnimation.value;
      offsetX = math.sin(st * math.pi * 6) * 7.5 * (1.0 - st);
    }
    if (exp == PikoExpression.heart && hopAnimation.value > 0) {
      final ht = hopAnimation.value;
      offsetY -= math.sin(ht * math.pi * 2).abs() * 9.0;
    }

    canvas.save();
    final scale = math.min(size.width / 170.0, size.height / 126.0);
    canvas.translate(size.width * 0.5 + offsetX * scale, offsetY * scale);
    canvas.scale(scale, scale);

    final Color statusLightColor;
    if (exp == PikoExpression.cross) {
      statusLightColor = const Color(0xFFEF4444);
    } else if (exp == PikoExpression.heart) {
      statusLightColor = const Color(0xFF22C55E);
    } else if (exp == PikoExpression.curious) {
      statusLightColor = const Color(0xFFF59E0B);
    } else {
      statusLightColor = const Color(0xFF2DD4BF);
    }

    // 1. Batang antena & kristal berlian di atas kepala
    final stemPaint = Paint()
      ..color = prism.isDark ? const Color(0xFF64748B) : const Color(0xFF475569)
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(0, 14), const Offset(0, 26), stemPaint);

    final diamondPath = Path()
      ..moveTo(0, 2)
      ..lineTo(7, 9)
      ..lineTo(0, 16)
      ..lineTo(-7, 9)
      ..close();
    canvas.drawCircle(
      const Offset(0, 9),
      11,
      Paint()..color = statusLightColor.withValues(alpha: 0.25),
    );
    canvas.drawPath(diamondPath, Paint()..color = statusLightColor);
    canvas.drawPath(
      diamondPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = Colors.white.withValues(alpha: 0.65),
    );

    // 2. Ear-pod radio jejak kiri & kanan
    final earPodFill =
        prism.isDark ? const Color(0xFF283244) : const Color(0xFF334155);
    final leftEar = RRect.fromRectAndRadius(
      const Rect.fromLTRB(-57, 48, -46, 80),
      const Radius.circular(6),
    );
    final rightEar = RRect.fromRectAndRadius(
      const Rect.fromLTRB(46, 48, 57, 80),
      const Radius.circular(6),
    );
    canvas.drawRRect(leftEar, Paint()..color = earPodFill);
    canvas.drawRRect(rightEar, Paint()..color = earPodFill);
    canvas.drawCircle(
      const Offset(-51.5, 64),
      2.6,
      Paint()..color = statusLightColor,
    );
    canvas.drawCircle(
      const Offset(51.5, 64),
      2.6,
      Paint()..color = statusLightColor,
    );

    // 3. Cangkang kepala Piko & headband sage-teal alpen
    final bodyRRect = RRect.fromRectAndRadius(
      const Rect.fromLTRB(-49, 25, 49, 108),
      const Radius.circular(26),
    );
    canvas.drawRRect(
      bodyRRect,
      Paint()
        ..color = prism.isDark
            ? const Color(0xFF1F2737)
            : const Color(0xFFF8FAFC),
    );
    canvas.drawRRect(
      bodyRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = prism.isDark
            ? const Color(0xFF3B475E)
            : const Color(0xFFCBD5E1),
    );

    canvas.save();
    canvas.clipRRect(bodyRRect);
    canvas.drawRect(
      const Rect.fromLTRB(-52, 24, 52, 39),
      Paint()..color = const Color(0xFF1E6B60),
    );
    canvas.drawLine(
      const Offset(-50, 38),
      const Offset(50, 38),
      Paint()
        ..color = const Color(0xFF5EEAD4).withValues(alpha: 0.72)
        ..strokeWidth = 1.6,
    );
    canvas.restore();

    // 4. Layar matriks LED 19x14
    const screenRect = Rect.fromLTRB(-39, 44, 39, 98);
    final screenRRect =
        RRect.fromRectAndRadius(screenRect, const Radius.circular(14));
    canvas.drawRRect(
      screenRRect,
      Paint()..color = const Color(0xFF0A0F18),
    );
    canvas.drawRRect(
      screenRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = const Color(0xFF1E293B),
    );

    _paintLedMatrix(canvas, screenRect, exp, gaze, idleAnimation.value);

    // 5. Dua tangan Piko
    _paintHands(canvas, exp, peekAnimation.value);

    canvas.restore();
  }

  void _paintLedMatrix(
    Canvas canvas,
    Rect screenRect,
    PikoExpression exp,
    Offset gaze,
    double idleT,
  ) {
    final inner = screenRect.deflate(5.0);
    final stepX = inner.width / (ledCols - 1);
    final stepY = inner.height / (ledRows - 1);
    final dotR = math.min(stepX, stepY) * 0.34;

    final dimDot = Paint()..color = const Color(0x16FFFFFF);
    final cyanLed = Paint()..color = const Color(0xFF5EEAD4);
    final redLed = Paint()..color = const Color(0xFFF87171);
    final amberLed = Paint()..color = const Color(0xFFFCD34D);
    final heartLed = Paint()..color = const Color(0xFFFB7185);
    final blushLed =
        Paint()..color = const Color(0xFFF472B6).withValues(alpha: 0.85);

    for (var r = 0; r < ledRows; r++) {
      final y = inner.top + r * stepY;
      for (var c = 0; c < ledCols; c++) {
        canvas.drawCircle(Offset(inner.left + c * stepX, y), dotR, dimDot);
      }
    }

    void led(int r, int c, Paint paint) {
      if (r < 0 || r >= ledRows || c < 0 || c >= ledCols) return;
      canvas.drawCircle(
        Offset(inner.left + c * stepX, inner.top + r * stepY),
        dotR * 1.06,
        paint,
      );
    }

    if (exp == PikoExpression.cross) {
      for (final cx in const <int>[4, 14]) {
        for (var d = -2; d <= 2; d++) {
          led(6 + d, cx + d, redLed);
          led(6 + d, cx - d, redLed);
        }
      }
      return;
    }

    if (exp == PikoExpression.load) {
      final idx = (loadAnimation.value * 8).floor() % 8;
      const ring = <(int, int)>[
        (4, 9),
        (5, 11),
        (7, 12),
        (9, 11),
        (10, 9),
        (9, 7),
        (7, 6),
        (5, 7),
      ];
      for (var i = 0; i < ring.length; i++) {
        final dist = (idx - i + ring.length) % ring.length;
        final alpha = dist == 0
            ? 1.0
            : (dist == 1 ? 0.6 : (dist == 2 ? 0.3 : 0.12));
        final p = Paint()
          ..color = const Color(0xFF5EEAD4).withValues(alpha: alpha);
        led(ring[i].$1, ring[i].$2, p);
      }
      return;
    }

    if (exp == PikoExpression.heart) {
      const heartPattern = <(int, int)>[
        (-2, -1),
        (-2, 1),
        (-1, -2),
        (-1, -1),
        (-1, 0),
        (-1, 1),
        (-1, 2),
        (0, -2),
        (0, -1),
        (0, 0),
        (0, 1),
        (0, 2),
        (1, -1),
        (1, 0),
        (1, 1),
        (2, 0),
      ];
      for (final cx in const <int>[4, 14]) {
        for (final p in heartPattern) {
          led(6 + p.$1, cx + p.$2, heartLed);
        }
      }
      for (final blushCol in const <int>[1, 2, 16, 17]) {
        led(10, blushCol, blushLed);
        led(11, blushCol, blushLed);
      }
      return;
    }

    if (exp == PikoExpression.curious) {
      // Mata kiri penasaran + alis kanan naik halus + tanda bintang kuning kecil
      for (var dr = -2; dr <= 1; dr++) {
        for (var dc = -1; dc <= 1; dc++) {
          led(6 + dr, 5 + dc, cyanLed);
          led(6 + dr, 13 + dc, cyanLed);
        }
      }
      led(2, 12, amberLed);
      led(2, 13, amberLed);
      led(3, 14, amberLed);
      led(10, 9, cyanLed);
      led(11, 8, cyanLed);
      led(11, 10, cyanLed);
      return;
    }

    final shiftX = (gaze.dx * 2.1).round().clamp(-2, 2);
    final shiftY = (gaze.dy * 1.4).round().clamp(-1, 1);
    final isBlink = exp == PikoExpression.idle && idleT > 0.94;

    if (exp == PikoExpression.shy) {
      if (peekAnimation.value > 0.35) {
        for (var dr = -1; dr <= 1; dr++) {
          for (var dc = -1; dc <= 1; dc++) {
            led(6 + dr, 14 + dc, cyanLed);
          }
        }
      }
      return;
    }

    for (final cx in const <int>[5, 13]) {
      final col = cx + shiftX;
      final row = 6 + shiftY;
      if (isBlink) {
        led(row, col - 1, cyanLed);
        led(row, col, cyanLed);
        led(row, col + 1, cyanLed);
      } else {
        for (var dr = -2; dr <= 1; dr++) {
          for (var dc = -1; dc <= 1; dc++) {
            led(row + dr, col + dc, cyanLed);
          }
        }
      }
    }
  }

  void _paintHands(Canvas canvas, PikoExpression exp, double peekAmount) {
    final handFill =
        prism.isDark ? const Color(0xFF2B3548) : const Color(0xFFFFFFFF);
    final handStroke =
        prism.isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1);
    const padFill = Color(0xFF1E6B60);

    final isShy = exp == PikoExpression.shy;
    final leftCenter = isShy ? const Offset(-19, 66) : const Offset(-38, 108);
    final rightCenter = isShy
        ? Offset(19, 66 + peekAmount * 22.0)
        : const Offset(38, 108);

    void drawHand(Offset c, double radiusX, double radiusY) {
      final rrect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: c, width: radiusX * 2, height: radiusY * 2),
        const Radius.circular(11),
      );
      canvas.drawRRect(rrect, Paint()..color = handFill);
      canvas.drawRRect(
        rrect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = handStroke,
      );
      canvas.drawCircle(c, 3.6, Paint()..color = padFill);
    }

    drawHand(leftCenter, isShy ? 16 : 14, isShy ? 14 : 10);
    drawHand(rightCenter, isShy ? 16 : 14, isShy ? 14 : 10);
  }

  @override
  bool shouldRepaint(_PikoPainter oldDelegate) =>
      oldDelegate.prism != prism;
}
