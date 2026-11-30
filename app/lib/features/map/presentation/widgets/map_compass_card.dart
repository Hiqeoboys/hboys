import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:geo_utils/geo_utils.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design/app_theme.dart';
import '../../../../design/tokens.dart';
import '../../../compass/domain/compass_calibration.dart';
import '../../../tracking/domain/track_point.dart';
import 'map_liquid_glass.dart';

/// Menormalkan sudut arah kompas ke rentang `[0, 360)`.
double normalizeCompassHeading(double degrees) {
  final wrapped = degrees % 360.0;
  return wrapped < 0 ? wrapped + 360.0 : wrapped;
}

/// Menghitung selisih sudut terpendek (`(-180, 180]`) dari [fromDeg] ke [toDeg]
/// agar jarum kompas tidak pernah berputar balik 359° saat melewati Utara.
double shortestHeadingDelta(double fromDeg, double toDeg) {
  return ((toDeg - fromDeg + 540.0) % 360.0) - 180.0;
}

const List<String> _shortCardinalsId = <String>[
  'U',
  'TL',
  'T',
  'TG',
  'S',
  'BD',
  'B',
  'BL',
];

const List<String> _fullCardinalsId = <String>[
  'Utara',
  'Timur Laut',
  'Timur',
  'Tenggara',
  'Selatan',
  'Barat Daya',
  'Barat',
  'Barat Laut',
];

int _cardinalOctantIndex(double headingDeg) {
  final normalized = normalizeCompassHeading(headingDeg);
  return ((normalized + 22.5) ~/ 45.0) % 8;
}

/// Mengembalikan singkatan 8 arah mata angin Indonesia (`U, TL, T, TG, S, BD, B, BL`).
String indonesianCardinalShort(double headingDeg) =>
    _shortCardinalsId[_cardinalOctantIndex(headingDeg)];

/// Mengembalikan nama lengkap 8 arah mata angin Indonesia (`Utara`, `Timur Laut`, dst.).
String indonesianCardinalFull(double headingDeg) =>
    _fullCardinalsId[_cardinalOctantIndex(headingDeg)];

/// Kartu kompas interaktif menggunakan sensor magnetometer perangkat.
class MapCompassCard extends StatefulWidget {
  const MapCompassCard({
    super.key,
    required this.onClose,
    this.compassEvents,
    this.userPoint,
    this.destinationPoint,
    this.destinationLabel,
  });

  final VoidCallback onClose;
  final Stream<CompassEvent>? compassEvents;
  final TrackPoint? userPoint;
  final LatLng? destinationPoint;
  final String? destinationLabel;

  @override
  State<MapCompassCard> createState() => _MapCompassCardState();
}

class _MapCompassCardState extends State<MapCompassCard> {
  static const HiqeoColors _dark = HiqeoColors.dark;
  static const double _smoothingAlpha = 0.25;
  static const Duration _hardwareThrottle = Duration(milliseconds: 120);

  StreamSubscription<CompassEvent>? _sub;
  double? _headingDeg;
  double _unwrappedHeadingDeg = 0.0;
  double? _accuracyDeg;
  bool _hasReading = false;
  bool _sensorUnavailable = false;
  DateTime? _lastEmitAt;
  double? _lastEmittedHeading;

  @override
  void initState() {
    super.initState();
    _subscribeCompass();
  }

  @override
  void didUpdateWidget(covariant MapCompassCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.compassEvents != widget.compassEvents) {
      unawaited(_sub?.cancel());
      _sub = null;
      _hasReading = false;
      _headingDeg = null;
      _accuracyDeg = null;
      _sensorUnavailable = false;
      _subscribeCompass();
    }
  }

  void _subscribeCompass() {
    final Stream<CompassEvent>? stream;
    try {
      stream = widget.compassEvents ?? FlutterCompass.events;
    } catch (_) {
      setState(() => _sensorUnavailable = true);
      return;
    }

    if (stream == null) {
      setState(() => _sensorUnavailable = true);
      return;
    }

    _sub = stream.listen(
      (event) {
        if (!mounted) return;
        final raw = event.heading;
        if (raw == null || !raw.isFinite) return;

        final normalized = normalizeCompassHeading(raw);
        if (!_hasReading) {
          _unwrappedHeadingDeg = normalized;
        } else {
          final currentWrapped = normalizeCompassHeading(_unwrappedHeadingDeg);
          final delta = shortestHeadingDelta(currentWrapped, normalized);
          _unwrappedHeadingDeg += delta * _smoothingAlpha;
        }

        final nextHeading = normalizeCompassHeading(_unwrappedHeadingDeg);
        final now = DateTime.now();
        final throttleHardware = widget.compassEvents == null;
        if (throttleHardware && _hasReading && _lastEmitAt != null) {
          final elapsed = now.difference(_lastEmitAt!);
          final deltaFromEmitted = _lastEmittedHeading == null
              ? 360.0
              : shortestHeadingDelta(_lastEmittedHeading!, nextHeading).abs();
          final accChanged = _accuracyDeg != event.accuracy;
          if (!accChanged &&
              elapsed < _hardwareThrottle &&
              deltaFromEmitted < 2.0) {
            return;
          }
          if (!accChanged &&
              deltaFromEmitted < 2.0 &&
              elapsed < const Duration(milliseconds: 500)) {
            return;
          }
        }
        _lastEmitAt = now;
        _lastEmittedHeading = nextHeading;

        setState(() {
          _hasReading = true;
          _sensorUnavailable = false;
          _headingDeg = nextHeading;
          _accuracyDeg = event.accuracy;
        });
      },
      onError: (_) {
        if (!mounted) return;
        setState(() => _sensorUnavailable = true);
      },
      cancelOnError: false,
    );
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    _sub = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final displayDeg =
        _headingDeg == null ? null : (_headingDeg!.round() % 360);
    final cardinalShort =
        _headingDeg == null ? null : indonesianCardinalShort(_headingDeg!);
    final cardinalFull =
        _headingDeg == null ? null : indonesianCardinalFull(_headingDeg!);
    final calibration =
        _accuracyDeg == null ? null : compassAccuracyQuality(_accuracyDeg!);

    double? targetBearingDeg;
    double? targetDistanceM;
    final userPt = widget.userPoint;
    final destPt = widget.destinationPoint;
    if (userPt != null && destPt != null) {
      targetBearingDeg = bearingDegrees(userPt.position, destPt);
      targetDistanceM = distanceMeters(userPt.position, destPt);
    }

    return Theme(
      data: hiqeoDarkTheme,
      child: MapLiquidGlass(
        borderRadius: 24,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Icon(
                  LucideIcons.compass,
                  color: Colors.white,
                  size: 18,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Kompas',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
                if (displayDeg != null && cardinalShort != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Text(
                      '$displayDeg° $cardinalShort',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                const SizedBox(width: 4),
                Semantics(
                  button: true,
                  label: 'Tutup kompas',
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: IconButton(
                      key: const ValueKey<String>('map-compass-close-button'),
                      onPressed: widget.onClose,
                      tooltip: 'Tutup kompas',
                      icon: const Icon(
                        LucideIcons.x,
                        size: 20,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_sensorUnavailable)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  children: <Widget>[
                    Icon(
                      LucideIcons.triangleAlert,
                      color: _dark.warningText,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Sensor kompas tidak tersedia atau tidak aktif di perangkat ini.',
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.white.withValues(alpha: 0.85),
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else if (!_hasReading)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Row(
                  children: <Widget>[
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: _dark.primary,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Membaca sensor kompas...',
                        style: TextStyle(
                          fontSize: 13.5,
                          color: _dark.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  RepaintBoundary(
                    child: SizedBox(
                      width: 124,
                      height: 124,
                      child: CustomPaint(
                        painter: _CompassDialPainter(
                          headingRad: _unwrappedHeadingDeg * math.pi / 180.0,
                          targetBearingDeg: targetBearingDeg,
                          primaryColor: _dark.primary,
                          northColor: _dark.warning,
                          surfaceColor: _dark.surface,
                          textPrimary: _dark.textPrimary,
                          textSecondary: _dark.textSecondary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Semantics(
                          container: true,
                          label:
                              'Arah kompas $displayDeg derajat, menghadap $cardinalFull',
                          child: ExcludeSemantics(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.baseline,
                                  textBaseline: TextBaseline.alphabetic,
                                  children: <Widget>[
                                    Text(
                                      '$displayDeg°',
                                      key: const ValueKey<String>(
                                        'map-compass-degree-text',
                                      ),
                                      style: TextStyle(
                                        fontSize: 32,
                                        fontWeight: FontWeight.w800,
                                        color: _dark.textPrimary,
                                        height: 1.05,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      cardinalShort!,
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w700,
                                        color: _dark.warningText,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Menghadap $cardinalFull',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w500,
                                    color: _dark.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (targetBearingDeg != null && targetDistanceM != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: _DestinationGuidanceBadge(
                              label: widget.destinationLabel ?? 'Tujuan',
                              bearingDeg: targetBearingDeg,
                              distanceM: targetDistanceM,
                              headingDeg: _headingDeg!,
                              colors: _dark,
                            ),
                          ),
                        if (calibration == CompassAccuracyQuality.low ||
                            calibration == CompassAccuracyQuality.unknown)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              'Gerakkan ponsel membentuk angka 8 untuk kalibrasi kompas.',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: _dark.warningText,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _DestinationGuidanceBadge extends StatelessWidget {
  const _DestinationGuidanceBadge({
    required this.label,
    required this.bearingDeg,
    required this.distanceM,
    required this.headingDeg,
    required this.colors,
  });

  final String label;
  final double bearingDeg;
  final double distanceM;
  final double headingDeg;
  final HiqeoColors colors;

  String _formatDistance(double meters) {
    if (meters >= 1000) {
      return '${(meters / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
    }
    return '${meters.round()} m';
  }

  @override
  Widget build(BuildContext context) {
    final targetDeg = bearingDeg.round() % 360;
    final targetCardinal = indonesianCardinalShort(bearingDeg);
    final relRad =
        shortestHeadingDelta(headingDeg, bearingDeg) * math.pi / 180.0;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colors.primary.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Transform.rotate(
            angle: relRad,
            child: Icon(
              LucideIcons.navigation2,
              size: 16,
              color: colors.primary,
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              '$label $targetDeg° $targetCardinal · ${_formatDistance(distanceM)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompassDialPainter extends CustomPainter {
  const _CompassDialPainter({
    required this.headingRad,
    required this.targetBearingDeg,
    required this.primaryColor,
    required this.northColor,
    required this.surfaceColor,
    required this.textPrimary,
    required this.textSecondary,
  });

  final double headingRad;
  final double? targetBearingDeg;
  final Color primaryColor;
  final Color northColor;
  final Color surfaceColor;
  final Color textPrimary;
  final Color textSecondary;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 4;

    // Latar piringan kompas
    final bgPaint = Paint()
      ..color = surfaceColor.withValues(alpha: 0.72)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, radius, bgPaint);

    final ringPaint = Paint()
      ..color = textSecondary.withValues(alpha: 0.25)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawCircle(center, radius, ringPaint);

    // Penanda arah hadap atas (lubber mark tetap di puncak dial)
    final lubberPaint = Paint()
      ..color = textPrimary
      ..style = PaintingStyle.fill;
    final lubberPath = Path()
      ..moveTo(center.dx, center.dy - radius - 4)
      ..lineTo(center.dx - 4.5, center.dy - radius + 3)
      ..lineTo(center.dx + 4.5, center.dy - radius + 3)
      ..close();
    canvas.drawPath(lubberPath, lubberPaint);

    // Piringan kompas yang berputar berlawanan heading sehingga Utara nyata tetap akurat.
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-headingRad);

    final minorTickPaint = Paint()
      ..color = textSecondary.withValues(alpha: 0.35)
      ..strokeWidth = 1.0;
    final majorTickPaint = Paint()
      ..color = textPrimary.withValues(alpha: 0.75)
      ..strokeWidth = 1.8;

    for (var deg = 0; deg < 360; deg += 15) {
      final rad = (deg - 90) * math.pi / 180.0;
      final isMajor = deg % 45 == 0;
      final outer = radius - 3;
      final inner = isMajor ? radius - 11 : radius - 7;
      canvas.drawLine(
        Offset(math.cos(rad) * inner, math.sin(rad) * inner),
        Offset(math.cos(rad) * outer, math.sin(rad) * outer),
        isMajor ? majorTickPaint : minorTickPaint,
      );
    }

    const labels = <(int, String)>[
      (0, 'U'),
      (90, 'T'),
      (180, 'S'),
      (270, 'B'),
    ];
    for (final (deg, label) in labels) {
      final rad = (deg - 90) * math.pi / 180.0;
      final pos = Offset(
        math.cos(rad) * (radius - 21),
        math.sin(rad) * (radius - 21),
      );
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: deg == 0 ? northColor : textSecondary,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, pos - Offset(tp.width / 2, tp.height / 2));
    }

    // Jarum Utara (merah) & Selatan (abu-abu lembut)
    final northNeedle = Path()
      ..moveTo(0, -(radius - 30))
      ..lineTo(-5.5, 0)
      ..lineTo(5.5, 0)
      ..close();
    canvas.drawPath(northNeedle, Paint()..color = northColor);

    final southNeedle = Path()
      ..moveTo(0, radius - 30)
      ..lineTo(-5.5, 0)
      ..lineTo(5.5, 0)
      ..close();
    canvas.drawPath(
      southNeedle,
      Paint()..color = textSecondary.withValues(alpha: 0.45),
    );

    // Penanda tujuan/puncak di ring terluar bila sedang aktif hiking/turun
    if (targetBearingDeg != null) {
      final tRad = (targetBearingDeg! - 90) * math.pi / 180.0;
      final dotCenter = Offset(
        math.cos(tRad) * (radius - 4),
        math.sin(tRad) * (radius - 4),
      );
      canvas.drawCircle(dotCenter, 4.5, Paint()..color = primaryColor);
      canvas.drawCircle(
        dotCenter,
        4.5,
        Paint()
          ..color = textPrimary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
    }

    canvas.restore();

    // Titik poros tengah
    canvas.drawCircle(center, 4, Paint()..color = textPrimary);
  }

  @override
  bool shouldRepaint(covariant _CompassDialPainter oldDelegate) =>
      oldDelegate.headingRad != headingRad ||
      oldDelegate.targetBearingDeg != targetBearingDeg ||
      oldDelegate.primaryColor != primaryColor;
}
