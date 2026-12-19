import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../domain/kartu_data.dart';
import '../../domain/share_card_config.dart';

/// Memotong jendela siluet puncak/kontur transparan di tengah blok matte (`ref_11`)
/// memakai `Path.combine(PathOperation.difference, ...)` agar foto/video latar
/// terlihat presisi tanpa menggeser koordinat pikselnya.
class PeakWindowCutoutClipper extends CustomClipper<Path> {
  const PeakWindowCutoutClipper({
    required this.apertureRect,
    required this.buckets,
  });

  final Rect apertureRect;
  final List<double> buckets;

  @override
  Path getClip(Size size) {
    final outer = Path()..addRect(Offset.zero & size);
    if (apertureRect.width <= 4 || apertureRect.height <= 4) return outer;

    final left = apertureRect.left;
    final right = apertureRect.right;
    final top = apertureRect.top;
    final bottom = apertureRect.bottom;
    final w = apertureRect.width;
    final h = apertureRect.height;

    final hasVariance = buckets.length >= 4 &&
        (buckets.reduce(math.max) - buckets.reduce(math.min)) > 0.12;

    final hole = Path();
    if (hasVariance) {
      final count = buckets.length;
      // Garis puncak poligonal tajam mengikuti profil elevasi aktual.
      hole.moveTo(left, bottom - h * 0.14);
      for (var i = 0; i < count; i++) {
        final fx = i / (count - 1);
        final norm = buckets[i].clamp(0.10, 1.0);
        // Punggungan puncak di zona atas jendela.
        final py = top + h * (0.72 - norm * 0.66);
        hole.lineTo(left + fx * w, py);
      }
      // Tepi bawah bergelombang poligonal tajam terinspirasi siluet ref_11.
      hole
        ..lineTo(right, bottom - h * 0.12)
        ..lineTo(left + w * 0.72, bottom - h * 0.04)
        ..lineTo(left + w * 0.48, bottom - h * 0.16)
        ..lineTo(left + w * 0.24, bottom - h * 0.02)
        ..close();
    } else {
      // Siluet poligonal 3 puncak bersegi tajam untuk lintasan datar.
      hole
        ..moveTo(left, bottom - h * 0.14)
        ..lineTo(left + w * 0.16, top + h * 0.44)
        ..lineTo(left + w * 0.26, top + h * 0.56)
        ..lineTo(left + w * 0.44, top + h * 0.14)
        ..lineTo(left + w * 0.58, top + h * 0.40)
        ..lineTo(left + w * 0.74, top + h * 0.06)
        ..lineTo(left + w * 0.90, top + h * 0.48)
        ..lineTo(right, bottom - h * 0.14)
        ..lineTo(left + w * 0.72, bottom - h * 0.03)
        ..lineTo(left + w * 0.46, bottom - h * 0.16)
        ..lineTo(left + w * 0.22, bottom - h * 0.02)
        ..close();
    }

    return Path.combine(PathOperation.difference, outer, hole);
  }

  @override
  bool shouldReclip(PeakWindowCutoutClipper oldClipper) =>
      oldClipper.apertureRect != apertureRect || oldClipper.buckets != buckets;
}

/// Grafik area elevasi berdasar datar 0 derajat untuk `Smoked Telemetry Panel` (`ref_12`).
class SmokedElevationAreaPainter extends CustomPainter {
  const SmokedElevationAreaPainter({
    required this.buckets,
    required this.strokeColor,
    required this.fillColor,
  });

  final List<double> buckets;
  final Color strokeColor;
  final Color fillColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || buckets.length < 2) return;
    final pts = <Offset>[
      for (var i = 0; i < buckets.length; i++)
        Offset(
          (i / (buckets.length - 1)) * size.width,
          size.height * (1.0 - buckets[i].clamp(0.10, 0.96) * 0.84) - 2,
        ),
    ];

    final area = Path()
      ..moveTo(0, size.height)
      ..lineTo(pts.first.dx, pts.first.dy);
    final line = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      area.lineTo(pts[i].dx, pts[i].dy);
      line.lineTo(pts[i].dx, pts[i].dy);
    }
    area
      ..lineTo(size.width, size.height)
      ..close();

    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            fillColor.withValues(alpha: 0.36),
            fillColor.withValues(alpha: 0.04),
          ],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.7
        ..strokeJoin = StrokeJoin.miter
        ..color = strokeColor,
    );
  }

  @override
  bool shouldRepaint(SmokedElevationAreaPainter oldDelegate) =>
      oldDelegate.buckets != buckets ||
      oldDelegate.strokeColor != strokeColor ||
      oldDelegate.fillColor != fillColor;
}

/// Kurva garis pace tajam tanpa isi untuk `Smoked Telemetry Panel` (`ref_12`).
class SmokedPaceLinePainter extends CustomPainter {
  const SmokedPaceLinePainter({
    required this.buckets,
    required this.strokeColor,
  });

  final List<double> buckets;
  final Color strokeColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || buckets.length < 2) return;
    // Turunkan variasi gradien dari profil elevasi agar responsif terhadap data nyata.
    final paceSeries = <double>[];
    for (var i = 0; i < buckets.length; i++) {
      final slope = i == 0 ? 0.0 : (buckets[i] - buckets[i - 1]);
      final rhythm = (0.58 - slope * 0.95).clamp(0.14, 0.92);
      paceSeries.add(rhythm);
    }

    final line = Path();
    for (var i = 0; i < paceSeries.length; i++) {
      final x = (i / (paceSeries.length - 1)) * size.width;
      final y = size.height * (1.0 - paceSeries[i] * 0.82) - 2;
      if (i == 0) {
        line.moveTo(x, y);
      } else {
        line.lineTo(x, y);
      }
    }

    canvas.drawLine(
      Offset(0, size.height * 0.5),
      Offset(size.width, size.height * 0.5),
      Paint()
        ..color = strokeColor.withValues(alpha: 0.16)
        ..strokeWidth = 0.8,
    );
    canvas.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.7
        ..strokeJoin = StrokeJoin.miter
        ..color = strokeColor,
    );
  }

  @override
  bool shouldRepaint(SmokedPaceLinePainter oldDelegate) =>
      oldDelegate.buckets != buckets || oldDelegate.strokeColor != strokeColor;
}

/// Rute gradasi kecepatan/elevasi + kotak milestone km tajam 0 derajat (`ref_13`).
class PaceGradientRoutePainter extends CustomPainter {
  const PaceGradientRoutePainter({
    required this.route,
    required this.buckets,
    required this.accentColor,
    required this.textColor,
    required this.distanceLabel,
    required this.timeLabel,
    required this.totalKm,
    this.showMilestones = true,
  });

  final List<Offset> route;
  final List<double> buckets;
  final Color accentColor;
  final Color textColor;
  final String distanceLabel;
  final String timeLabel;
  final double totalKm;
  final bool showMilestones;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    // Grid koordinat tipis non-peta jalan agar kanvas gelap terasa teknis.
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.06)
      ..strokeWidth = 0.8;
    const step = 36.0;
    for (var x = step; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (var y = step; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final safeRoute = route.length >= 2
        ? route
        : const <Offset>[
            Offset(0.15, 0.80),
            Offset(0.32, 0.58),
            Offset(0.54, 0.44),
            Offset(0.76, 0.28),
            Offset(0.86, 0.20),
          ];

    final pad = math.min(size.width, size.height) * 0.16;
    final pts = KartuData.fitRouteToRect(safeRoute, size, padding: pad);
    if (pts.length < 2) return;

    final strokeW = (math.min(size.width, size.height) * 0.032).clamp(3.5, 9.0);
    const midColor = Color(0xFFFFEB3B);
    const slowColor = Color(0xFFFF6D00);

    // Bayangan gelap dasar agar garis neon selalu tajam.
    final fullPath = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      fullPath.lineTo(pts[i].dx, pts[i].dy);
    }
    canvas.drawPath(
      fullPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW + 3.0
        ..strokeCap = StrokeCap.square
        ..strokeJoin = StrokeJoin.miter
        ..color = Colors.black.withValues(alpha: 0.45),
    );

    // Gambar tiap segmen dengan gradasi kecepatan/tanjakan nyata.
    for (var i = 0; i < pts.length - 1; i++) {
      final frac = i / math.max(1, pts.length - 2);
      final bIdx = (frac * math.max(0, buckets.length - 1))
          .round()
          .clamp(0, math.max(0, buckets.length - 1))
          .toInt();
      final intensity = buckets.isEmpty ? frac : buckets[bIdx];
      final segColor = intensity < 0.5
          ? Color.lerp(accentColor, midColor, intensity * 2)!
          : Color.lerp(midColor, slowColor, (intensity - 0.5) * 2)!;
      canvas.drawLine(
        pts[i],
        pts[i + 1],
        Paint()
          ..color = segColor
          ..strokeWidth = strokeW
          ..strokeCap = StrokeCap.square,
      );
    }

    // Node kotak tajam 0 derajat di titik mulai & selesai.
    final nodeSize = (strokeW * 1.15).clamp(6.0, 11.0);
    canvas.drawRect(
      Rect.fromCenter(center: pts.first, width: nodeSize, height: nodeSize),
      Paint()..color = accentColor,
    );
    canvas.drawRect(
      Rect.fromCenter(center: pts.last, width: nodeSize + 2, height: nodeSize + 2),
      Paint()..color = Colors.white,
    );
    canvas.drawRect(
      Rect.fromCenter(
        center: pts.last,
        width: nodeSize * 0.5,
        height: nodeSize * 0.5,
      ),
      Paint()..color = slowColor,
    );

    if (!showMilestones || size.width < 150) return;

    // Milestone km kotak tajam 0 derajat dengan collision culling.
    final milestoneCount = totalKm.floor().clamp(2, 5);
    final placedRects = <Rect>[];
    for (var m = 1; m <= milestoneCount; m++) {
      final frac = (m / (milestoneCount + 1)).clamp(0.12, 0.88);
      final posF = frac * (pts.length - 1);
      final segIdx = posF.floor().clamp(0, pts.length - 2);
      final segT = (posF - segIdx).clamp(0.0, 1.0);
      final anchor = Offset.lerp(pts[segIdx], pts[segIdx + 1], segT)!;
      final chipRect = Rect.fromCenter(
        center: Offset(anchor.dx, anchor.dy - 14),
        width: 18,
        height: 15,
      );
      final collides = placedRects.any((r) => r.inflate(4).overlaps(chipRect));
      if (collides) continue;
      placedRects.add(chipRect);

      canvas.drawLine(
        anchor,
        Offset(anchor.dx, chipRect.bottom),
        Paint()
          ..color = Colors.black
          ..strokeWidth = 1.4,
      );
      canvas.drawRect(chipRect, Paint()..color = const Color(0xFF060709));
      canvas.drawRect(
        chipRect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0
          ..color = Colors.white.withValues(alpha: 0.45),
      );
      final tp = TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: '$m',
          style: TextStyle(
            fontFamily: 'PlusJakartaSans',
            fontSize: 8.5,
            fontWeight: FontWeight.w800,
            color: textColor,
          ),
        ),
      )..layout();
      tp.paint(
        canvas,
        Offset(
          chipRect.center.dx - tp.width / 2,
          chipRect.center.dy - tp.height / 2,
        ),
      );
    }

    // Kotak selesai 2 baris tajam 0 derajat dekat titik akhir.
    final finishTp = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        children: <InlineSpan>[
          TextSpan(
            text: '$distanceLabel\n',
            style: TextStyle(
              fontFamily: 'PlusJakartaSans',
              fontSize: (size.width * 0.032).clamp(8.5, 12.0),
              fontWeight: FontWeight.w800,
              height: 1.1,
              color: textColor,
            ),
          ),
          TextSpan(
            text: timeLabel,
            style: TextStyle(
              fontFamily: 'PlusJakartaSans',
              fontSize: (size.width * 0.028).clamp(8.0, 10.5),
              fontWeight: FontWeight.w600,
              height: 1.15,
              color: accentColor,
            ),
          ),
        ],
      ),
    )..layout();

    final boxW = finishTp.width + 12;
    final boxH = finishTp.height + 8;
    final bx = (pts.last.dx - boxW / 2)
        .clamp(8.0, math.max(8.0, size.width - boxW - 8.0))
        .toDouble();
    final by = (pts.last.dy - boxH - 12)
        .clamp(8.0, math.max(8.0, size.height - boxH - 8.0))
        .toDouble();
    final finishRect = Rect.fromLTWH(bx, by, boxW, boxH);
    canvas.drawRect(finishRect, Paint()..color = const Color(0xEB050608));
    canvas.drawRect(
      finishRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = accentColor.withValues(alpha: 0.78),
    );
    finishTp.paint(canvas, Offset(finishRect.left + 6, finishRect.top + 4));
  }

  @override
  bool shouldRepaint(PaceGradientRoutePainter oldDelegate) =>
      oldDelegate.route != route ||
      oldDelegate.buckets != buckets ||
      oldDelegate.accentColor != accentColor ||
      oldDelegate.textColor != textColor ||
      oldDelegate.distanceLabel != distanceLabel ||
      oldDelegate.timeLabel != timeLabel;
}

/// Grafik ganda: area elevasi bergaris scanline + gelombang pace gradasi +
/// garis grid vertikal putus-putus (`ref_13`).
class DualScanlineWavePainter extends CustomPainter {
  const DualScanlineWavePainter({
    required this.buckets,
    required this.accentColor,
  });

  final List<double> buckets;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || buckets.length < 2) return;

    // 1. Garis grid vertikal putus-putus merata.
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.24)
      ..strokeWidth = 0.9;
    const cols = 6;
    for (var c = 1; c < cols; c++) {
      final x = size.width * (c / cols);
      for (var y = 4.0; y < size.height - 2.0; y += 6.0) {
        canvas.drawLine(Offset(x, y), Offset(x, math.min(y + 2.5, size.height)), gridPaint);
      }
    }

    // 2. Area elevasi scanline biru baja.
    final elePath = Path()..moveTo(0, size.height);
    for (var i = 0; i < buckets.length; i++) {
      final x = (i / (buckets.length - 1)) * size.width;
      final y = size.height * (0.92 - buckets[i].clamp(0.10, 1.0) * 0.56);
      elePath.lineTo(x, y);
    }
    elePath
      ..lineTo(size.width, size.height)
      ..close();

    canvas.save();
    canvas.clipPath(elePath);
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF1A3A5C).withValues(alpha: 0.55),
    );
    final scanPaint = Paint()
      ..color = const Color(0xFF2D6CA2).withValues(alpha: 0.72)
      ..strokeWidth = 1.0;
    for (var y = 0.0; y < size.height; y += 3.0) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), scanPaint);
    }
    canvas.restore();

    // 3. Kurva gelombang pace bergradasi vertikal di depan.
    final wavePts = <Offset>[];
    for (var i = 0; i < buckets.length; i++) {
      final slope = i == 0 ? 0.0 : (buckets[i] - buckets[i - 1]);
      final rhythm = (0.56 - slope * 0.85).clamp(0.12, 0.90);
      wavePts.add(
        Offset(
          (i / (buckets.length - 1)) * size.width,
          size.height * (0.90 - rhythm * 0.78),
        ),
      );
    }

    final wavePath = Path()..moveTo(wavePts.first.dx, wavePts.first.dy);
    for (var i = 0; i < wavePts.length - 1; i++) {
      final mid = Offset(
        (wavePts[i].dx + wavePts[i + 1].dx) / 2,
        (wavePts[i].dy + wavePts[i + 1].dy) / 2,
      );
      wavePath.quadraticBezierTo(wavePts[i].dx, wavePts[i].dy, mid.dx, mid.dy);
    }
    wavePath.lineTo(wavePts.last.dx, wavePts.last.dy);

    canvas.drawPath(
      wavePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.square
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            accentColor,
            const Color(0xFFFFEB3B),
            const Color(0xFFFF6D00),
          ],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(DualScanlineWavePainter oldDelegate) =>
      oldDelegate.buckets != buckets || oldDelegate.accentColor != accentColor;
}

/// Garis vektor perjalanan ber-node kotak tajam 0 derajat & label samping (`ref_14`).
class WaypointJourneyLinePainter extends CustomPainter {
  const WaypointJourneyLinePainter({
    required this.route,
    required this.lineColor,
    required this.textColor,
    required this.waypoints,
    required this.isLandscape,
    this.showLabels = true,
  });

  final List<Offset> route;
  final Color lineColor;
  final Color textColor;
  final List<({double fraction, String label})> waypoints;
  final bool isLandscape;
  final bool showLabels;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final safeRoute = route.length >= 2
        ? route
        : const <Offset>[
            Offset(0.46, 0.08),
            Offset(0.62, 0.28),
            Offset(0.72, 0.52),
            Offset(0.64, 0.78),
            Offset(0.28, 0.90),
          ];

    final padX = size.width * (isLandscape ? 0.08 : 0.18);
    final padY = size.height * (isLandscape ? 0.20 : 0.08);
    final fitSize = Size(
      math.max(16.0, size.width - padX * 2),
      math.max(16.0, size.height - padY * 2),
    );
    final rawPts = KartuData.fitRouteToRect(safeRoute, fitSize, padding: 4);
    final pts = <Offset>[
      for (final p in rawPts) Offset(p.dx + padX, p.dy + padY),
    ];
    if (pts.length < 2) return;

    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].dx, pts[i].dy);
    }

    canvas.drawPath(
      path.shift(const Offset(0, 1.5)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.8
        ..strokeJoin = StrokeJoin.miter
        ..color = Colors.black.withValues(alpha: 0.36),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeJoin = StrokeJoin.miter
        ..color = lineColor,
    );

    final fontSize = (math.min(size.width, size.height) * 0.036).clamp(8.0, 12.5);
    final placedLabels = <Rect>[];

    for (final wp in waypoints) {
      final idx = (wp.fraction.clamp(0.0, 1.0) * (pts.length - 1))
          .round()
          .clamp(0, pts.length - 1);
      final pt = pts[idx];

      // Node kotak tajam 0 derajat (bingkai luar + inti solid).
      canvas.drawRect(
        Rect.fromCenter(center: pt, width: 8.5, height: 8.5),
        Paint()..color = Colors.black.withValues(alpha: 0.50),
      );
      canvas.drawRect(
        Rect.fromCenter(center: pt, width: 7.0, height: 7.0),
        Paint()..color = lineColor,
      );

      if (!showLabels || size.width < 150) continue;

      final placeLeft = pt.dx > size.width * 0.52;
      final tp = TextPainter(
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '...',
        text: TextSpan(
          text: wp.label,
          style: TextStyle(
            fontFamily: 'PlusJakartaSans',
            fontSize: fontSize,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.3,
            color: textColor,
            shadows: readableTextShadows(textColor),
          ),
        ),
      )..layout(maxWidth: size.width * 0.42);

      const tickGap = 10.0;
      final dx = placeLeft
          ? (pt.dx - tickGap - tp.width).clamp(6.0, size.width - tp.width - 6.0)
          : (pt.dx + tickGap).clamp(6.0, size.width - tp.width - 6.0);
      final dy = (pt.dy - tp.height / 2).clamp(4.0, size.height - tp.height - 4.0);
      final rect = Rect.fromLTWH(dx, dy, tp.width, tp.height);
      if (placedLabels.any((r) => r.inflate(3).overlaps(rect))) continue;
      placedLabels.add(rect);

      // Tick penghubung tipis menuju label.
      canvas.drawLine(
        Offset(placeLeft ? pt.dx - 4.5 : pt.dx + 4.5, pt.dy),
        Offset(placeLeft ? rect.right + 3 : rect.left - 3, pt.dy),
        Paint()
          ..color = lineColor.withValues(alpha: 0.72)
          ..strokeWidth = 1.0,
      );
      tp.paint(canvas, Offset(dx, dy));
    }
  }

  @override
  bool shouldRepaint(WaypointJourneyLinePainter oldDelegate) =>
      oldDelegate.route != route ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.textColor != textColor ||
      oldDelegate.waypoints != waypoints ||
      oldDelegate.isLandscape != isLandscape;
}

/// Pola garis pendek horizontal repetitif bergaya bata (0 derajat) untuk `ref_15`.
class KineticDashGridPainter extends CustomPainter {
  const KineticDashGridPainter({
    required this.dashColor,
    required this.route,
    required this.outlineColor,
  });

  final Color dashColor;
  final List<Offset>? route;
  final Color outlineColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final dashW = (math.min(size.width, size.height) * 0.044).clamp(8.0, 16.0);
    final dashH = (dashW * 0.20).clamp(1.8, 3.2);
    final pitchX = dashW * 1.48;
    final pitchY = dashH * 3.6;

    final dashPaint = Paint()..color = dashColor;
    var row = 0;
    for (var y = pitchY * 0.3; y < size.height; y += pitchY) {
      final offsetX = (row % 2 == 1) ? pitchX * 0.5 : 0.0;
      for (var x = -pitchX + offsetX; x < size.width + pitchX; x += pitchX) {
        canvas.drawRect(Rect.fromLTWH(x, y, dashW, dashH), dashPaint);
      }
      row++;
    }

    // Aksen kinetik garis outline tipis (rute GPX atau slash diagonal presisi).
    final outlinePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (math.min(size.width, size.height) * 0.008).clamp(1.5, 2.8)
      ..strokeJoin = StrokeJoin.miter
      ..color = outlineColor.withValues(alpha: 0.86);

    final pts = route;
    if (pts != null && pts.length >= 2) {
      final box = Size(size.width * 0.72, size.height * 0.44);
      final fitted = KartuData.fitRouteToRect(pts, box, padding: 6);
      final dx = (size.width - box.width) / 2;
      final dy = (size.height - box.height) / 2;
      final path = Path()..moveTo(fitted.first.dx + dx, fitted.first.dy + dy);
      for (var i = 1; i < fitted.length; i++) {
        path.lineTo(fitted[i].dx + dx, fitted[i].dy + dy);
      }
      canvas.drawPath(path, outlinePaint);
    } else {
      final slash = Path()
        ..moveTo(size.width * 0.14, size.height * 0.62)
        ..lineTo(size.width * 0.86, size.height * 0.36)
        ..lineTo(size.width * 0.80, size.height * 0.44)
        ..lineTo(size.width * 0.18, size.height * 0.68)
        ..close();
      canvas.drawPath(slash, outlinePaint);
    }
  }

  @override
  bool shouldRepaint(KineticDashGridPainter oldDelegate) =>
      oldDelegate.dashColor != dashColor ||
      oldDelegate.route != route ||
      oldDelegate.outlineColor != outlineColor;
}

/// Garis siluet rute vektor tajam 0 derajat (tanpa lingkaran) untuk `ref_16`, `ref_19`, `ref_20`.
class SharpRouteSilhouettePainter extends CustomPainter {
  const SharpRouteSilhouettePainter({
    required this.route,
    required this.strokeColor,
    this.markerColor,
    this.strokeScale = 1.0,
    this.showCoordGrid = false,
  });

  final List<Offset> route;
  final Color strokeColor;
  final Color? markerColor;
  final double strokeScale;
  final bool showCoordGrid;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    if (showCoordGrid) {
      final gridPaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.08)
        ..strokeWidth = 0.8;
      for (var i = 1; i <= 3; i++) {
        canvas.drawLine(
          Offset(size.width * i / 4, 0),
          Offset(size.width * i / 4, size.height),
          gridPaint,
        );
      }
      for (var i = 1; i <= 5; i++) {
        canvas.drawLine(
          Offset(0, size.height * i / 6),
          Offset(size.width, size.height * i / 6),
          gridPaint,
        );
      }
    }

    final safeRoute = route.length >= 2
        ? route
        : const <Offset>[
            Offset(0.18, 0.82),
            Offset(0.36, 0.56),
            Offset(0.60, 0.42),
            Offset(0.82, 0.18),
          ];

    final pts = KartuData.fitRouteToRect(
      safeRoute,
      size,
      padding: math.min(size.width, size.height) * 0.12,
    );
    if (pts.length < 2) return;

    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].dx, pts[i].dy);
    }

    final strokeW =
        (math.min(size.width, size.height) * 0.042 * strokeScale).clamp(2.2, 5.5);
    canvas.drawPath(
      path.shift(const Offset(0, 1.5)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW + 1.8
        ..strokeCap = StrokeCap.square
        ..strokeJoin = StrokeJoin.miter
        ..color = Colors.black.withValues(alpha: 0.34),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW
        ..strokeCap = StrokeCap.square
        ..strokeJoin = StrokeJoin.miter
        ..color = strokeColor,
    );

    final node = (strokeW * 1.45).clamp(4.5, 8.5);
    canvas.drawRect(
      Rect.fromCenter(center: pts.first, width: node, height: node),
      Paint()..color = markerColor ?? Colors.white,
    );
    canvas.drawRect(
      Rect.fromCenter(center: pts.last, width: node, height: node),
      Paint()..color = strokeColor,
    );
  }

  @override
  bool shouldRepaint(SharpRouteSilhouettePainter oldDelegate) =>
      oldDelegate.route != route ||
      oldDelegate.strokeColor != strokeColor ||
      oldDelegate.markerColor != markerColor ||
      oldDelegate.strokeScale != strokeScale ||
      oldDelegate.showCoordGrid != showCoordGrid;
}

/// Garis titik-titik kotak tajam 0 derajat untuk `Route & Dotted Receipt` (`ref_19`).
class DottedLeaderPainter extends CustomPainter {
  const DottedLeaderPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 4) return;
    final paint = Paint()..color = color;
    const dotSize = 1.6;
    const step = 4.6;
    final y = size.height - dotSize - 1.5;
    for (var x = 2.0; x < size.width - dotSize; x += step) {
      canvas.drawRect(Rect.fromLTWH(x, y, dotSize, dotSize), paint);
    }
  }

  @override
  bool shouldRepaint(DottedLeaderPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Grafik area elevasi HUD kokpit dengan garis bantu horizontal (`ref_20`).
class CockpitElevationAreaPainter extends CustomPainter {
  const CockpitElevationAreaPainter({
    required this.buckets,
    required this.accentColor,
    required this.gridColor,
  });

  final List<double> buckets;
  final Color accentColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || buckets.length < 2) return;

    final gridPaint = Paint()
      ..color = gridColor.withValues(alpha: 0.16)
      ..strokeWidth = 0.75;
    for (var i = 1; i <= 2; i++) {
      final y = size.height * (i / 3.0);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final pts = <Offset>[
      for (var i = 0; i < buckets.length; i++)
        Offset(
          (i / (buckets.length - 1)) * size.width,
          size.height * (0.92 - buckets[i].clamp(0.10, 1.0) * 0.78),
        ),
    ];

    final area = Path()
      ..moveTo(0, size.height)
      ..lineTo(pts.first.dx, pts.first.dy);
    final line = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      area.lineTo(pts[i].dx, pts[i].dy);
      line.lineTo(pts[i].dx, pts[i].dy);
    }
    area
      ..lineTo(size.width, size.height)
      ..close();

    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            accentColor.withValues(alpha: 0.56),
            accentColor.withValues(alpha: 0.04),
          ],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeJoin = StrokeJoin.miter
        ..color = accentColor,
    );
  }

  @override
  bool shouldRepaint(CockpitElevationAreaPainter oldDelegate) =>
      oldDelegate.buckets != buckets ||
      oldDelegate.accentColor != accentColor ||
      oldDelegate.gridColor != gridColor;
}
