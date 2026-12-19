import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../domain/kartu_data.dart';
import '../../domain/share_card_config.dart';

/// Jejak rute vektor bersih + cincin kontur topo halus memudar radial
/// untuk preset `Route Silhouette` (ref_03) dan `Alpine Polaroid`.
class ShareCardRouteSilhouettePainter extends CustomPainter {
  const ShareCardRouteSilhouettePainter({
    required this.route,
    required this.strokeColor,
    this.accentColor,
    this.showTopoGrid = true,
    this.showEndpoints = true,
  });

  final List<Offset> route;
  final Color strokeColor;
  final Color? accentColor;
  final bool showTopoGrid;
  final bool showEndpoints;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    if (showTopoGrid) {
      final center = Offset(size.width * 0.52, size.height * 0.50);
      final maxR = math.min(size.width, size.height) * 0.52;
      for (var i = 1; i <= 3; i++) {
        final r = maxR * (i / 3.0);
        final alpha = (0.20 - i * 0.045).clamp(0.05, 0.20);
        canvas.drawOval(
          Rect.fromCenter(center: center, width: r * 2.1, height: r * 1.55),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.85
            ..color = strokeColor.withValues(alpha: alpha),
        );
      }
    }

    if (route.length < 2) return;
    final pts = KartuData.fitRouteToRect(
      route,
      size,
      padding: math.min(size.width, size.height) * 0.12,
    );
    if (pts.length < 2) return;

    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].dx, pts[i].dy);
    }

    final strokeW = (math.min(size.width, size.height) * 0.042).clamp(2.2, 5.2);
    // Bayangan tipis agar garis putih/terang tetap terbaca di atas latar terang.
    canvas.drawPath(
      path.shift(const Offset(0, 1.5)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW + 2.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.black.withValues(alpha: 0.30),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = strokeColor,
    );

    if (showEndpoints) {
      final dotR = (strokeW * 0.85).clamp(2.6, 5.0);
      canvas.drawCircle(pts.first, dotR, Paint()..color = strokeColor);
      canvas.drawCircle(
        pts.last,
        dotR + 1.2,
        Paint()..color = accentColor ?? strokeColor,
      );
      canvas.drawCircle(
        pts.last,
        dotR * 0.45,
        Paint()..color = readableInkOn(accentColor ?? strokeColor),
      );
    }
  }

  @override
  bool shouldRepaint(ShareCardRouteSilhouettePainter oldDelegate) =>
      oldDelegate.route != route ||
      oldDelegate.strokeColor != strokeColor ||
      oldDelegate.accentColor != accentColor ||
      oldDelegate.showTopoGrid != showTopoGrid ||
      oldDelegate.showEndpoints != showEndpoints;
}

/// Strip 1 `Modular Deck` (ref_04): bilah rentang 2-segmen (gradien tinta + blok aksen).
class ModularRangeBarPainter extends CustomPainter {
  const ModularRangeBarPainter({
    required this.ratio,
    required this.inkColor,
    required this.accentColor,
  });

  final double ratio;
  final Color inkColor;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final barH = (size.height * 0.62).clamp(10.0, 26.0);
    final top = (size.height - barH) / 2;
    final radius = Radius.circular(barH * 0.28);
    final split = ratio.clamp(0.22, 0.78);
    final gap = (size.width * 0.03).clamp(3.0, 6.0);
    final leftW = math.max(8.0, size.width * split - gap / 2);
    final rightX = leftW + gap;
    final rightW = math.max(8.0, size.width - rightX);

    final leftRect = Rect.fromLTWH(0, top, leftW, barH);
    canvas.drawRRect(
      RRect.fromRectAndRadius(leftRect, radius),
      Paint()
        ..shader = LinearGradient(
          colors: <Color>[
            inkColor,
            inkColor.withValues(alpha: 0.42),
          ],
        ).createShader(leftRect),
    );

    final rightRect = Rect.fromLTWH(rightX, top, rightW, barH);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rightRect, radius),
      Paint()..color = accentColor,
    );
  }

  @override
  bool shouldRepaint(ModularRangeBarPainter oldDelegate) =>
      oldDelegate.ratio != ratio ||
      oldDelegate.inkColor != inkColor ||
      oldDelegate.accentColor != accentColor;
}

/// Strip 2 `Modular Deck` (ref_04): sektor dial radial dengan tick dan jarum presisi.
class ModularCompassDialPainter extends CustomPainter {
  const ModularCompassDialPainter({
    required this.progress,
    required this.inkColor,
    required this.accentColor,
  });

  final double progress;
  final Color inkColor;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);

    final center = Offset(size.width * 1.02, size.height * 0.50);
    final radius = math.min(size.height * 0.86, size.width * 0.62);

    canvas.drawCircle(center, radius, Paint()..color = accentColor);

    final tickPaint = Paint()
      ..color = readableInkOn(accentColor).withValues(alpha: 0.82)
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;

    const tickCount = 15;
    for (var i = 0; i < tickCount; i++) {
      final frac = i / (tickCount - 1);
      final angle = math.pi * (0.64 + frac * 0.72);
      final major = i % 3 == 0;
      final innerR = radius * (major ? 0.66 : 0.78);
      final outerR = radius * 0.94;
      canvas.drawLine(
        Offset(
          center.dx + math.cos(angle) * innerR,
          center.dy + math.sin(angle) * innerR,
        ),
        Offset(
          center.dx + math.cos(angle) * outerR,
          center.dy + math.sin(angle) * outerR,
        ),
        tickPaint..strokeWidth = major ? 1.5 : 1.0,
      );
    }

    // Jarum penunjuk horizontal dari sisi kiri menuju tepi dial.
    final needleY = size.height * (0.30 + progress.clamp(0.0, 1.0) * 0.40);
    canvas.drawLine(
      Offset(0, needleY),
      Offset(center.dx - radius * 0.76, needleY),
      Paint()
        ..color = inkColor
        ..strokeWidth = 1.4,
    );
    canvas.drawCircle(
      Offset(center.dx - radius * 0.76, needleY),
      2.6,
      Paint()..color = inkColor,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(ModularCompassDialPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.inkColor != inkColor ||
      oldDelegate.accentColor != accentColor;
}

/// Strip 3 `Modular Deck` (ref_04): busur ukur melengkung tebal dengan titik penanda.
class ModularArcGaugePainter extends CustomPainter {
  const ModularArcGaugePainter({
    required this.progress,
    required this.inkColor,
    required this.accentColor,
  });

  final double progress;
  final Color inkColor;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final strokeW = (size.height * 0.22).clamp(5.0, 11.0);
    final arcRect = Rect.fromLTWH(
      strokeW * 0.6,
      strokeW * 0.6,
      math.max(8.0, size.width - strokeW * 1.2),
      math.max(8.0, size.height * 1.75),
    );
    const startAngle = math.pi * 1.12;
    const totalSweep = math.pi * 0.76;

    // Track aksen dasar.
    canvas.drawArc(
      arcRect,
      startAngle,
      totalSweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW
        ..strokeCap = StrokeCap.round
        ..color = accentColor,
    );

    // Rentang aktif dengan tinta kontras.
    final activeSweep = totalSweep * progress.clamp(0.12, 0.94);
    canvas.drawArc(
      arcRect,
      startAngle + totalSweep * 0.06,
      activeSweep * 0.88,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW * 0.82
        ..strokeCap = StrokeCap.round
        ..color = inkColor,
    );

    // Titik knob pada posisi aktif.
    final knobAngle = startAngle + totalSweep * progress.clamp(0.10, 0.90);
    final rx = arcRect.width / 2;
    final ry = arcRect.height / 2;
    final knob = Offset(
      arcRect.center.dx + math.cos(knobAngle) * rx,
      arcRect.center.dy + math.sin(knobAngle) * ry,
    );
    canvas.drawCircle(knob, strokeW * 0.34, Paint()..color = accentColor);
    canvas.drawCircle(
      knob,
      strokeW * 0.16,
      Paint()..color = readableInkOn(accentColor),
    );
  }

  @override
  bool shouldRepaint(ModularArcGaugePainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.inkColor != inkColor ||
      oldDelegate.accentColor != accentColor;
}

/// Strip 4 `Modular Deck` (ref_04): 19 batang kapsul vertikal berdasar data profil nyata.
class ModularCapsuleMeterPainter extends CustomPainter {
  const ModularCapsuleMeterPainter({
    required this.buckets,
    required this.inkColor,
    required this.accentColor,
  });

  final List<double> buckets;
  final Color inkColor;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || buckets.isEmpty) return;
    final count = buckets.length;
    final step = size.width / count;
    final barW = (step * 0.56).clamp(2.0, 7.0);
    final radius = Radius.circular(barW / 2);

    var peakIdx = 0;
    for (var i = 1; i < count; i++) {
      if (buckets[i] > buckets[peakIdx]) peakIdx = i;
    }

    for (var i = 0; i < count; i++) {
      final h = (size.height * (0.28 + buckets[i].clamp(0.0, 1.0) * 0.72))
          .clamp(6.0, size.height);
      final left = i * step + (step - barW) / 2;
      final top = size.height - h;
      final isPeak = i == peakIdx;
      final isActive = buckets[i] >= 0.36;
      final color = isPeak
          ? accentColor
          : (isActive ? inkColor : inkColor.withValues(alpha: 0.30));
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(left, top, barW, h), radius),
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(ModularCapsuleMeterPainter oldDelegate) =>
      oldDelegate.buckets != buckets ||
      oldDelegate.inkColor != inkColor ||
      oldDelegate.accentColor != accentColor;
}

/// Grafik area elevasi penuh tepi bawah + penanda segitiga puncak (`ref_08`).
class ElevationAreaProfilePainter extends CustomPainter {
  const ElevationAreaProfilePainter({
    required this.profile,
    required this.accentColor,
    required this.textColor,
    required this.startAltLabel,
    required this.peakAltLabel,
    this.showMarkers = true,
  });

  final List<KartuProfilePoint>? profile;
  final Color accentColor;
  final Color textColor;
  final String startAltLabel;
  final String peakAltLabel;
  final bool showMarkers;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final pts = profile;
    final List<Offset> ridgePoints;
    int peakIdx = 0;

    final topPad = showMarkers ? math.min(size.height * 0.34, 30.0) : 6.0;
    final chartH = math.max(8.0, size.height - topPad);

    if (pts != null && pts.length >= 2) {
      var minEle = pts.first.altitudeM;
      var maxEle = pts.first.altitudeM;
      for (var i = 0; i < pts.length; i++) {
        final a = pts[i].altitudeM;
        if (a < minEle) minEle = a;
        if (a > maxEle) {
          maxEle = a;
          peakIdx = i;
        }
      }
      final span = math.max(1.0, maxEle - minEle);
      ridgePoints = <Offset>[
        for (final p in pts)
          Offset(
            p.fraction.clamp(0.0, 1.0) * size.width,
            topPad + chartH * (1.0 - ((p.altitudeM - minEle) / span) * 0.84 - 0.08),
          ),
      ];
    } else {
      ridgePoints = <Offset>[
        Offset(0, size.height * 0.72),
        Offset(size.width * 0.35, size.height * 0.68),
        Offset(size.width * 0.68, size.height * 0.62),
        Offset(size.width, size.height * 0.66),
      ];
      peakIdx = 2;
    }

    final fillPath = Path()
      ..moveTo(0, size.height)
      ..lineTo(ridgePoints.first.dx, ridgePoints.first.dy);
    final strokePath = Path()
      ..moveTo(ridgePoints.first.dx, ridgePoints.first.dy);
    for (var i = 1; i < ridgePoints.length; i++) {
      fillPath.lineTo(ridgePoints[i].dx, ridgePoints[i].dy);
      strokePath.lineTo(ridgePoints[i].dx, ridgePoints[i].dy);
    }
    fillPath
      ..lineTo(size.width, size.height)
      ..close();

    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            accentColor.withValues(alpha: 0.86),
            accentColor.withValues(alpha: 0.36),
          ],
        ).createShader(Rect.fromLTWH(0, topPad, size.width, chartH)),
    );

    canvas.drawPath(
      strokePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeJoin = StrokeJoin.miter
        ..color = accentColor,
    );

    if (!showMarkers || size.width < 140) return;

    final peak = ridgePoints[peakIdx.clamp(0, ridgePoints.length - 1)];
    final start = ridgePoints.first;
    final labelSize = (size.width * 0.026).clamp(7.5, 10.5);

    _drawTriangleMarker(
      canvas,
      tip: Offset(peak.dx, math.max(12.0, peak.dy - 4.0)),
      title: 'PUNCAK',
      value: peakAltLabel,
      alignLeft: peak.dx > size.width * 0.58,
      fontSize: labelSize,
      canvasWidth: size.width,
    );

    if ((peak.dx - start.dx).abs() > size.width * 0.28) {
      _drawTriangleMarker(
        canvas,
        tip: Offset(math.max(12.0, start.dx + 10.0), math.max(14.0, start.dy - 4.0)),
        title: 'MULAI',
        value: startAltLabel,
        alignLeft: false,
        fontSize: labelSize,
        canvasWidth: size.width,
      );
    }
  }

  void _drawTriangleMarker(
    Canvas canvas, {
    required Offset tip,
    required String title,
    required String value,
    required bool alignLeft,
    required double fontSize,
    required double canvasWidth,
  }) {
    const triW = 7.0;
    const triH = 6.0;
    final tri = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(tip.dx - triW / 2, tip.dy - triH)
      ..lineTo(tip.dx + triW / 2, tip.dy - triH)
      ..close();
    canvas.drawPath(tri, Paint()..color = accentColor);

    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      maxLines: 2,
      textAlign: alignLeft ? TextAlign.right : TextAlign.left,
      text: TextSpan(
        children: <InlineSpan>[
          TextSpan(
            text: '$title\n',
            style: TextStyle(
              fontFamily: 'PlusJakartaSans',
              fontSize: fontSize,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.7,
              height: 1.1,
              color: textColor,
              shadows: readableTextShadows(textColor),
            ),
          ),
          TextSpan(
            text: value,
            style: TextStyle(
              fontFamily: 'PlusJakartaSans',
              fontSize: fontSize * 0.92,
              fontWeight: FontWeight.w600,
              height: 1.15,
              color: textColor.withValues(alpha: 0.80),
              shadows: readableTextShadows(textColor),
            ),
          ),
        ],
      ),
    )..layout(maxWidth: canvasWidth * 0.36);

    final dx = alignLeft
        ? (tip.dx - triW - 4 - painter.width).clamp(6.0, canvasWidth - painter.width - 6.0)
        : (tip.dx + triW + 4).clamp(6.0, canvasWidth - painter.width - 6.0);
    final dy = (tip.dy - painter.height * 0.72).clamp(2.0, double.infinity);
    painter.paint(canvas, Offset(dx, dy));
  }

  @override
  bool shouldRepaint(ElevationAreaProfilePainter oldDelegate) =>
      oldDelegate.profile != profile ||
      oldDelegate.accentColor != accentColor ||
      oldDelegate.textColor != textColor ||
      oldDelegate.startAltLabel != startAltLabel ||
      oldDelegate.peakAltLabel != peakAltLabel ||
      oldDelegate.showMarkers != showMarkers;
}

/// Grafik batang vertikal tipis + celah udara + garis tren tajam bergerigi (`ref_10`).
class SpikyTrendGraphPainter extends CustomPainter {
  const SpikyTrendGraphPainter({
    required this.buckets,
    required this.accentColor,
    required this.textColor,
    required this.activeCapLabel,
    required this.compactHorizontalTicks,
  });

  final List<double> buckets;
  final Color accentColor;
  final Color textColor;
  final String activeCapLabel;
  final bool compactHorizontalTicks;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || buckets.length < 2) return;
    final count = buckets.length;
    final tickBandH = compactHorizontalTicks ? 16.0 : 28.0;
    final topReserve = 24.0;
    final baselineY = math.max(topReserve + 16.0, size.height - tickBandH);
    final maxStemH = math.max(12.0, baselineY - topReserve);
    final airGap = (size.height * 0.045).clamp(4.0, 7.0);

    var peakIdx = count - 1;
    var bestVal = -1.0;
    for (var i = 0; i < count; i++) {
      if (buckets[i] >= bestVal) {
        bestVal = buckets[i];
        peakIdx = i;
      }
    }

    final xs = <double>[];
    final stemTops = <double>[];
    final trendPts = <Offset>[];

    for (var i = 0; i < count; i++) {
      final x = count == 1
          ? size.width / 2
          : (i / (count - 1)) * (size.width - 12.0) + 6.0;
      final norm = buckets[i].clamp(0.10, 1.0);
      final stemH = maxStemH * norm;
      final stemTopY = baselineY - stemH;
      final isHighlighted = i == count - 1;

      xs.add(x);
      stemTops.add(stemTopY);
      trendPts.add(Offset(x, math.max(4.0, stemTopY - airGap)));

      canvas.drawLine(
        Offset(x, baselineY),
        Offset(x, stemTopY),
        Paint()
          ..color = textColor.withValues(alpha: isHighlighted ? 0.96 : 0.68)
          ..strokeWidth = isHighlighted ? 2.1 : 1.4
          ..strokeCap = StrokeCap.butt,
      );
    }

    // Garis tren tajam tidak dihaluskan persis di atas ujung batang.
    final trendPath = Path()..moveTo(trendPts.first.dx, trendPts.first.dy);
    for (var i = 1; i < trendPts.length; i++) {
      trendPath.lineTo(trendPts[i].dx, trendPts[i].dy);
    }
    canvas.drawPath(
      trendPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeJoin = StrokeJoin.miter
        ..color = accentColor,
    );

    // Label vertikal -90 derajat pada batang aktif terakhir.
    if (size.width >= 150 && activeCapLabel.isNotEmpty) {
      final capPainter = TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: activeCapLabel,
          style: TextStyle(
            fontFamily: 'PlusJakartaSans',
            fontSize: (size.width * 0.038).clamp(8.5, 12.5),
            fontWeight: FontWeight.w800,
            letterSpacing: 0.6,
            color: textColor,
            shadows: readableTextShadows(textColor),
          ),
        ),
      )..layout();

      final lastX = xs.last;
      final capBottomY = math.max(capPainter.width + 4.0, trendPts.last.dy - 6.0);
      canvas.save();
      canvas.translate(lastX - capPainter.height / 2, capBottomY);
      canvas.rotate(-math.pi / 2);
      capPainter.paint(canvas, Offset.zero);
      canvas.restore();
    }

    // Label sumbu X segmen (`S01`..`S12`).
    final tickFontSize = (size.width * 0.030).clamp(7.0, 10.5);
    for (var i = 0; i < count; i++) {
      if (size.width < 150 && i % 2 == 1 && i != count - 1) continue;
      final isHighlighted = i == count - 1 || i == peakIdx;
      final label = 'S${(i + 1).toString().padLeft(2, '0')}';
      final tp = TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: label,
          style: TextStyle(
            fontFamily: 'PlusJakartaSans',
            fontSize: tickFontSize,
            fontWeight: isHighlighted ? FontWeight.w700 : FontWeight.w400,
            letterSpacing: 0.4,
            color: textColor.withValues(alpha: isHighlighted ? 0.96 : 0.56),
          ),
        ),
      )..layout();

      if (compactHorizontalTicks) {
        tp.paint(
          canvas,
          Offset(xs[i] - tp.width / 2, baselineY + 4.0),
        );
      } else {
        canvas.save();
        canvas.translate(xs[i] - tp.height / 2, baselineY + tp.width + 6.0);
        canvas.rotate(-math.pi / 2);
        tp.paint(canvas, Offset.zero);
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(SpikyTrendGraphPainter oldDelegate) =>
      oldDelegate.buckets != buckets ||
      oldDelegate.accentColor != accentColor ||
      oldDelegate.textColor != textColor ||
      oldDelegate.activeCapLabel != activeCapLabel ||
      oldDelegate.compactHorizontalTicks != compactHorizontalTicks;
}
