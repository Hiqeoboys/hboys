import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geo_utils/geo_utils.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../trails/domain/track_route.dart';
import '../../../tracking/domain/leaderboard_eligibility.dart';
import '../../domain/map_package.dart';
import 'map_liquid_glass.dart';

/// Progres posisi GPS pengguna menuju pos/tujuan berikutnya di jalur.
@immutable
class NextPostProgress {
  const NextPostProgress({
    required this.nextPostName,
    required this.percent,
    required this.fraction,
    this.currentWaypointIndex = 0,
  });

  final String nextPostName;
  final int percent;
  final double fraction;
  final int currentWaypointIndex;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NextPostProgress &&
          other.nextPostName == nextPostName &&
          other.percent == percent &&
          other.currentWaypointIndex == currentWaypointIndex &&
          (other.fraction - fraction).abs() < 1e-4;

  @override
  int get hashCode =>
      Object.hash(nextPostName, percent, currentWaypointIndex, fraction.toStringAsFixed(3));
}

/// Menghitung nama pos tujuan berikutnya serta persentase jarak (0..100%)
/// berdasarkan proyeksi posisi GPS pengguna ke sepanjang poliline [route].
NextPostProgress computeNextPostProgress({
  required TrackRoute? route,
  required LatLng? userPosition,
  required bool isDescentMode,
  List<TrackWaypoint>? ascentWaypoints,
}) {
  final fallbackName = isDescentMode ? 'Basecamp' : 'Puncak';
  if (route == null || route.points.length < 2) {
    return NextPostProgress(
      nextPostName: fallbackName,
      percent: 0,
      fraction: 0.0,
      currentWaypointIndex: 0,
    );
  }

  final pts = route.points;
  final totalDistM = route.totalDistanceM > 0
      ? route.totalDistanceM
      : computeHaversineDistanceM(pts);
  if (totalDistM <= 1.0 || userPosition == null) {
    final firstWptName = _firstOrderedCheckpointName(
      route: route,
      isDescentMode: isDescentMode,
      ascentWaypoints: ascentWaypoints,
      totalDistM: totalDistM,
    );
    return NextPostProgress(
      nextPostName: firstWptName ?? fallbackName,
      percent: 0,
      fraction: 0.0,
      currentWaypointIndex: 0,
    );
  }

  final userDistM = _projectDistanceAlongRouteM(pts, userPosition);
  final checkpoints = _orderedCheckpoints(
    route: route,
    isDescentMode: isDescentMode,
    ascentWaypoints: ascentWaypoints,
    totalDistM: totalDistM,
    fallbackName: fallbackName,
  );

  var prevDistM = 0.0;
  for (var idx = 0; idx < checkpoints.length; idx++) {
    final cp = checkpoints[idx];
    if (cp.distanceM > userDistM + kHikeFinishAutoCompleteRadiusM) {
      final span = cp.distanceM - prevDistM;
      final frac =
          span <= 1.0 ? 1.0 : ((userDistM - prevDistM) / span).clamp(0.0, 1.0);
      return NextPostProgress(
        nextPostName: cp.name,
        percent: (frac * 100).round().clamp(0, 100),
        fraction: frac,
        currentWaypointIndex: idx,
      );
    }
    prevDistM = cp.distanceM;
  }

  final lastCp = checkpoints.last;
  return NextPostProgress(
    nextPostName: lastCp.name,
    percent: 100,
    fraction: 1.0,
    currentWaypointIndex: checkpoints.isEmpty ? 0 : checkpoints.length - 1,
  );
}

String? _firstOrderedCheckpointName({
  required TrackRoute route,
  required bool isDescentMode,
  required List<TrackWaypoint>? ascentWaypoints,
  required double totalDistM,
}) {
  final wpts = (ascentWaypoints != null && ascentWaypoints.isNotEmpty)
      ? ascentWaypoints
      : route.waypoints;
  if (wpts.isEmpty) return null;
  final mapped = <({String name, double distanceM})>[];
  for (final w in wpts) {
    final name = w.name.trim();
    if (name.isEmpty) continue;
    final d = w.distanceFromStartM > 0
        ? (isDescentMode
            ? (totalDistM - w.distanceFromStartM).clamp(0.0, totalDistM)
            : w.distanceFromStartM.clamp(0.0, totalDistM))
        : _projectDistanceAlongRouteM(route.points, LatLng(w.lat, w.lon));
    if (d <= 25.0) continue;
    mapped.add((name: name, distanceM: d));
  }
  if (mapped.isEmpty) return null;
  mapped.sort((a, b) => a.distanceM.compareTo(b.distanceM));
  return mapped.first.name;
}

List<({String name, double distanceM})> _orderedCheckpoints({
  required TrackRoute route,
  required bool isDescentMode,
  required List<TrackWaypoint>? ascentWaypoints,
  required double totalDistM,
  required String fallbackName,
}) {
  final rawWpts = (ascentWaypoints != null && ascentWaypoints.isNotEmpty)
      ? ascentWaypoints
      : route.waypoints;
  final checkpoints = <({String name, double distanceM})>[];
  for (final w in rawWpts) {
    final name = w.name.trim();
    if (name.isEmpty) continue;
    final d = w.distanceFromStartM > 0
        ? (isDescentMode
            ? (totalDistM - w.distanceFromStartM).clamp(0.0, totalDistM)
            : w.distanceFromStartM.clamp(0.0, totalDistM))
        : _projectDistanceAlongRouteM(route.points, LatLng(w.lat, w.lon));
    if (d <= 25.0) continue; // Lewati titik awal pos 0 meter.
    checkpoints.add((name: name, distanceM: d));
  }
  checkpoints.sort((a, b) => a.distanceM.compareTo(b.distanceM));
  if (checkpoints.isEmpty ||
      (totalDistM - checkpoints.last.distanceM) > 120.0) {
    checkpoints.add((name: fallbackName, distanceM: totalDistM));
  }
  return checkpoints;
}

double _projectDistanceAlongRouteM(
  List<TrackRoutePoint> points,
  LatLng user,
) {
  var cumulativeM = 0.0;
  var bestProjectedM = 0.0;
  var bestDistSq = double.infinity;

  for (var i = 0; i < points.length - 1; i++) {
    final a = points[i].position;
    final b = points[i + 1].position;
    final segLen = distanceMeters(a, b);
    final midLatRad = ((a.lat + b.lat) * 0.5) * math.pi / 180.0;
    final cosLat = math.cos(midLatRad).clamp(0.1, 1.0);
    final abx = (b.lon - a.lon) * cosLat;
    final aby = b.lat - a.lat;
    final apx = (user.lon - a.lon) * cosLat;
    final apy = user.lat - a.lat;
    final abLenSq = abx * abx + aby * aby;
    final t = abLenSq < 1e-16
        ? 0.0
        : ((apx * abx + apy * aby) / abLenSq).clamp(0.0, 1.0);
    final projX = abx * t;
    final projY = aby * t;
    final dx = apx - projX;
    final dy = apy - projY;
    final distSq = dx * dx + dy * dy;
    if (distSq < bestDistSq) {
      bestDistSq = distSq;
      bestProjectedM = cumulativeM + segLen * t;
    }
    cumulativeM += segLen;
  }
  return bestProjectedM;
}

/// Kartu bawah mode Pratinjau Peta Jalur (Liquid Glass):
/// Nama gunung, jalur, ELEVASI / JARAK / TANJAKAN, serta tombol Naik & Turun.
class TrailMapBottomPanel extends StatefulWidget {
  const TrailMapBottomPanel({
    super.key,
    this.mountainName = '',
    required this.trails,
    required this.selectedTrail,
    required this.onSelectTrail,
    required this.onStartTracking,
    this.onStartDescent,
    this.showStartTracking = true,
    this.startButtonLabel = 'Naik',
    this.isSelectionOpen = false,
    this.onToggleSelection,
    this.isTrackingLocked = false,
    this.trackingLockNote,
  });

  final String mountainName;
  final List<MapTrail> trails;
  final MapTrail? selectedTrail;
  final ValueChanged<MapTrail> onSelectTrail;
  final VoidCallback onStartTracking;
  final VoidCallback? onStartDescent;
  final bool showStartTracking;
  final String startButtonLabel;
  final bool isSelectionOpen;
  final VoidCallback? onToggleSelection;
  final bool isTrackingLocked;
  final String? trackingLockNote;

  @override
  State<TrailMapBottomPanel> createState() => TrailMapBottomPanelState();
}

class TrailMapBottomPanelState extends State<TrailMapBottomPanel>
    with SingleTickerProviderStateMixin {
  late bool _isOpen;
  late final AnimationController _controller;
  late final Animation<double> _heightAnimation;
  late final Animation<double> _opacityAnimation;

  @override
  void initState() {
    super.initState();
    _isOpen = widget.isSelectionOpen;
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      value: _isOpen ? 1.0 : 0.0,
    );
    _heightAnimation = Tween<double>(begin: 0.0, end: 48.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
    );
    _opacityAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.8, curve: Curves.easeIn),
      ),
    );
  }

  @override
  void didUpdateWidget(TrailMapBottomPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isSelectionOpen != oldWidget.isSelectionOpen &&
        widget.isSelectionOpen != _isOpen) {
      toggleSelection();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void toggleSelection() {
    setState(() {
      _isOpen = !_isOpen;
      if (_isOpen) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    });
    widget.onToggleSelection?.call();
  }

  void closeSelection() {
    if (!_isOpen) return;
    setState(() {
      _isOpen = false;
      _controller.reverse();
    });
    widget.onToggleSelection?.call();
  }

  static String _formatDistanceNumber(double meters) {
    final km = (meters / 1000.0).clamp(0.0, 9999.0);
    return km.toStringAsFixed(1);
  }

  @override
  Widget build(BuildContext context) {
    final hasMultipleTrails = widget.trails.length > 1;
    final trail = widget.selectedTrail;
    final distM = trail?.distanceM ?? trail?.effectiveDistanceM ?? 4400;
    final gainM = (trail?.elevationGainM ?? 778).round();
    final maxElevM = (trail?.maxElevationM ?? 3124).round();
    final title = widget.mountainName.trim().isNotEmpty
        ? widget.mountainName.trim()
        : (trail?.name ?? 'Jalur Gunung');
    final trailSubtitle = trail?.name ?? 'Pilih jalur';

    return MapLiquidGlass(
      borderRadius: 28,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.5,
                        height: 1.1,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    GestureDetector(
                      key: const ValueKey<String>('map-trail-switcher'),
                      behavior: HitTestBehavior.opaque,
                      onTap: hasMultipleTrails ? toggleSelection : null,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              trailSubtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                                color: Colors.white.withValues(alpha: 0.85),
                              ),
                            ),
                          ),
                          if (hasMultipleTrails) ...<Widget>[
                            const SizedBox(width: 4),
                            Icon(
                              _isOpen
                                  ? LucideIcons.chevronUp
                                  : LucideIcons.chevronDown,
                              size: 15,
                              color: Colors.white.withValues(alpha: 0.85),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          if (hasMultipleTrails)
            AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final h = _heightAnimation.value;
                if (h <= 0.0) return const SizedBox.shrink();
                return SizedBox(
                  height: h,
                  child: Opacity(
                    opacity: _opacityAnimation.value,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: widget.trails.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (context, index) {
                          final t = widget.trails[index];
                          final isSelected = t.id == trail?.id;
                          return GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              unawaited(HapticFeedback.selectionClick());
                              widget.onSelectTrail(t);
                            },
                            child: Container(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 12),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(
                                  alpha: isSelected ? 0.28 : 0.12,
                                ),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: Colors.white.withValues(
                                    alpha: isSelected ? 0.65 : 0.24,
                                  ),
                                ),
                              ),
                              child: Text(
                                t.name,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                );
              },
            ),

          const SizedBox(height: 16),

          // Baris 3 kolom: ELEVASI · JARAK · TANJAKAN
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            child: Row(
              key: ValueKey<String>('${trail?.id}_$distM'),
              children: <Widget>[
                Expanded(
                  child: _PreviewMetricCol(
                    label: 'ELEVASI',
                    value: '$maxElevM',
                    unit: 'mdpl',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _PreviewMetricCol(
                    label: 'JARAK',
                    value: _formatDistanceNumber(distM),
                    unit: 'km',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _PreviewMetricCol(
                    label: 'TANJAKAN',
                    value: '$gainM',
                    unit: 'm',
                  ),
                ),
              ],
            ),
          ),

          if (widget.showStartTracking &&
              widget.isTrackingLocked &&
              widget.trackingLockNote != null &&
              widget.trackingLockNote!.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            Container(
              key: const ValueKey<String>('map-tracking-lock-note'),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white.withValues(alpha: 0.30)),
              ),
              child: Row(
                children: <Widget>[
                  const Icon(LucideIcons.lock, size: 15, color: Colors.white),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.trackingLockNote!,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 16),

          // Dua tombol Liquid Glass: Naik & Turun
          Row(
            children: <Widget>[
              Expanded(
                child: MapLiquidGlassPillButton(
                  key: const ValueKey<String>('map-ascent-button'),
                  label: 'Naik',
                  primary: true,
                  enabled:
                      !(widget.showStartTracking && widget.isTrackingLocked),
                  onTap: widget.onStartTracking,
                ),
              ),
              if (widget.onStartDescent != null) ...<Widget>[
                const SizedBox(width: 12),
                Expanded(
                  child: MapLiquidGlassPillButton(
                    key: const ValueKey<String>('map-descent-button'),
                    label: 'Turun',
                    onTap: widget.onStartDescent,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _PreviewMetricCol extends StatelessWidget {
  const _PreviewMetricCol({
    required this.label,
    required this.value,
    required this.unit,
  });

  final String label;
  final String value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            letterSpacing: 1.0,
            color: Colors.white.withValues(alpha: 0.78),
          ),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text.rich(
            TextSpan(
              text: value,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w500,
                color: Colors.white,
                fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
              ),
              children: <InlineSpan>[
                TextSpan(
                  text: ' $unit',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: Colors.white.withValues(alpha: 0.86),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Kartu bawah mode Hiking / Turun Aktif (Liquid Glass):
/// Nama gunung, teks `Next: [Pos Berikutnya]`, persentase progres GPS, bilah
/// progres putih, serta tombol logo Hiqeo di pojok kanan atas menuju Tracking.
class ActiveTrailHudCard extends StatelessWidget {
  const ActiveTrailHudCard({
    super.key,
    required this.mountainName,
    required this.progress,
    required this.onOpenTracking,
  });

  final String mountainName;
  final NextPostProgress progress;
  final VoidCallback onOpenTracking;

  @override
  Widget build(BuildContext context) {
    final pct = progress.percent.clamp(0, 100);
    return MapLiquidGlass(
      borderRadius: 28,
      padding: const EdgeInsets.fromLTRB(20, 18, 18, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      mountainName.trim().isNotEmpty
                          ? mountainName.trim()
                          : 'Pendakian Aktif',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.5,
                        height: 1.1,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'Next: ${progress.nextPostName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: Colors.white.withValues(alpha: 0.88),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Semantics(
                button: true,
                label: 'Buka layar tracking',
                child: GestureDetector(
                  key: const ValueKey<String>('map-go-tracking-button'),
                  behavior: HitTestBehavior.opaque,
                  onTap: onOpenTracking,
                  child: const SizedBox(
                    width: 44,
                    height: 44,
                    child: Center(
                      child: CustomPaint(
                        size: Size(28, 20),
                        painter: _HiqeoPeakLogoPainter(color: Colors.white),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: <Widget>[
              Text(
                '$pct',
                style: const TextStyle(
                  fontSize: 50,
                  fontWeight: FontWeight.w300,
                  height: 1.0,
                  letterSpacing: -1.5,
                  color: Colors.white,
                  fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 2),
              Text(
                '%',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w400,
                  color: Colors.white.withValues(alpha: 0.90),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: Container(
              height: 4,
              color: Colors.white.withValues(alpha: 0.24),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: progress.fraction.clamp(0.0, 1.0),
                  child: Container(color: Colors.white),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HiqeoPeakLogoPainter extends CustomPainter {
  const _HiqeoPeakLogoPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final path = Path()
      ..moveTo(w * 0.06, h * 0.90)
      ..lineTo(w * 0.34, h * 0.16)
      ..lineTo(w * 0.56, h * 0.56)
      ..lineTo(w * 0.72, h * 0.24)
      ..lineTo(w * 0.94, h * 0.90)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _HiqeoPeakLogoPainter oldDelegate) =>
      oldDelegate.color != color;
}
