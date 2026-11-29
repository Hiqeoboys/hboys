import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

/// Titik rute pendakian yang dipetakan di atas relief 3D gunung.
/// [u] dan [v] berada dalam rentang ternormalisasi 0.0..1.0 pada kisi medan.
@immutable
class TerrainRoutePoint {
  const TerrainRoutePoint({
    required this.u,
    required this.v,
    this.elevationNormalized,
  });

  final double u;
  final double v;
  final double? elevationNormalized;

  /// Mengubah koordinat GPS (lat, lng, eleMeters) menjadi titik relief ternormalisasi.
  static List<TerrainRoutePoint> fromGeoCoordinates(
    List<({double lat, double lng, double? eleMeters})> points,
  ) {
    if (points.isEmpty) return const <TerrainRoutePoint>[];
    var minLat = points.first.lat;
    var maxLat = points.first.lat;
    var minLng = points.first.lng;
    var maxLng = points.first.lng;
    var minEle = double.infinity;
    var maxEle = double.negativeInfinity;

    for (final p in points) {
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lng < minLng) minLng = p.lng;
      if (p.lng > maxLng) maxLng = p.lng;
      final ele = p.eleMeters;
      if (ele != null) {
        if (ele < minEle) minEle = ele;
        if (ele > maxEle) maxEle = ele;
      }
    }

    final spanLat = (maxLat - minLat).abs() < 1e-6 ? 1e-4 : (maxLat - minLat);
    final spanLng = (maxLng - minLng).abs() < 1e-6 ? 1e-4 : (maxLng - minLng);
    final hasEleRange =
        minEle.isFinite && maxEle.isFinite && (maxEle - minEle) > 1.0;

    return points.map((p) {
      final u = 0.14 + 0.72 * ((p.lng - minLng) / spanLng).clamp(0.0, 1.0);
      final v =
          0.14 + 0.72 * (1.0 - ((p.lat - minLat) / spanLat).clamp(0.0, 1.0));
      final eleNorm = (hasEleRange && p.eleMeters != null)
          ? ((p.eleMeters! - minEle) / (maxEle - minEle)).clamp(0.0, 1.0)
          : null;
      return TerrainRoutePoint(u: u, v: v, elevationNormalized: eleNorm);
    }).toList(growable: false);
  }
}

/// Perender medan elevasi gunung 3D 100% offline dengan `CustomPainter` murni
/// (kisi vertex ringan 16x16, rotasi sentuh 360 derajat, serta jejak rute).
class MountainTerrain3DView extends StatefulWidget {
  const MountainTerrain3DView({
    super.key,
    this.elevationGrid16x16,
    this.recordedRoutePoints,
    this.mountainSeed = 3145,
    this.height = 220.0,
    this.initialYawRadians = 0.55,
    this.initialPitchRadians = 0.58,
    this.terrainBaseColor,
    this.terrainPeakColor,
    this.routeColor,
    this.showEndpoints = true,
    this.interactive = true,
    this.semanticLabel,
  });

  static const int gridSize = 16;
  static const int vertexCount = gridSize * gridSize;

  final List<double>? elevationGrid16x16;
  final List<TerrainRoutePoint>? recordedRoutePoints;
  final int mountainSeed;
  final double height;
  final double initialYawRadians;
  final double initialPitchRadians;
  final Color? terrainBaseColor;
  final Color? terrainPeakColor;
  final Color? routeColor;
  final bool showEndpoints;
  final bool interactive;
  final String? semanticLabel;

  /// Membangun kisi heightmap 16x16 dari ketinggian rute nyata [routePoints]
  /// dengan interpolasi inverse-distance weighting (tanpa kerucut generik).
  static List<double>? buildHeightmapFromRoute(
    List<TerrainRoutePoint>? routePoints,
  ) {
    if (routePoints == null || routePoints.length < 2) return null;
    final eleSamples = routePoints
        .where(
          (p) =>
              p.elevationNormalized != null && p.elevationNormalized!.isFinite,
        )
        .toList(growable: false);
    if (eleSamples.length < 2) return null;

    final grid = List<double>.filled(vertexCount, 0.0, growable: false);
    for (var r = 0; r < gridSize; r++) {
      final v = r / (gridSize - 1);
      for (var c = 0; c < gridSize; c++) {
        final u = c / (gridSize - 1);
        var weightedSum = 0.0;
        var weightTotal = 0.0;
        var nearestDistSq = double.infinity;

        for (final s in eleSamples) {
          final du = u - s.u;
          final dv = v - s.v;
          final d2 = du * du + dv * dv;
          if (d2 < nearestDistSq) nearestDistSq = d2;
          final w = 1.0 / (d2 + 0.008);
          weightedSum += w * s.elevationNormalized!.clamp(0.0, 1.0);
          weightTotal += w;
        }

        final idwEle = weightTotal > 0 ? weightedSum / weightTotal : 0.0;
        final decay = math.exp(-nearestDistSq * 2.2).clamp(0.28, 1.0);
        grid[r * gridSize + c] = (idwEle * decay).clamp(0.04, 1.0);
      }
    }
    return grid;
  }

  @override
  State<MountainTerrain3DView> createState() => _MountainTerrain3DViewState();
}

class _MountainTerrain3DViewState extends State<MountainTerrain3DView> {
  late final ValueNotifier<Offset> _rotationNotifier;
  late Float32List _heightmap;
  late _TerrainProjectionCache _projectionCache;

  @override
  void initState() {
    super.initState();
    _rotationNotifier = ValueNotifier<Offset>(
      Offset(widget.initialYawRadians, widget.initialPitchRadians),
    );
    _heightmap = _buildHeightmap(
      widget.elevationGrid16x16,
      widget.mountainSeed,
      widget.recordedRoutePoints,
    );
    _projectionCache = _TerrainProjectionCache();
  }

  @override
  void didUpdateWidget(covariant MountainTerrain3DView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.elevationGrid16x16 != widget.elevationGrid16x16 ||
        oldWidget.mountainSeed != widget.mountainSeed ||
        oldWidget.recordedRoutePoints != widget.recordedRoutePoints) {
      _heightmap = _buildHeightmap(
        widget.elevationGrid16x16,
        widget.mountainSeed,
        widget.recordedRoutePoints,
      );
    }
  }

  @override
  void dispose() {
    _rotationNotifier.dispose();
    super.dispose();
  }

  static Float32List _buildHeightmap(
    List<double>? supplied,
    int seed,
    List<TerrainRoutePoint>? routePoints,
  ) {
    const n = MountainTerrain3DView.gridSize;
    final map = Float32List(n * n);
    final effective =
        supplied ?? MountainTerrain3DView.buildHeightmapFromRoute(routePoints);
    if (effective != null && effective.length >= n * n) {
      for (var i = 0; i < n * n; i++) {
        map[i] = effective[i].clamp(0.0, 1.0);
      }
      return map;
    }

    // Fallback deterministik hanya jika titik rute sama sekali belum punya data elevasi.
    final angleSeed = (seed % 360) * math.pi / 180.0;
    for (var r = 0; r < n; r++) {
      final ny = (r / (n - 1)) * 2.0 - 1.0;
      for (var c = 0; c < n; c++) {
        final nx = (c / (n - 1)) * 2.0 - 1.0;
        final dist = math.sqrt(nx * nx + ny * ny);
        final primaryPeak = math.exp(-dist * dist * 2.35);
        final ridgeA = 0.22 *
            math.exp(-math.pow(
                    nx * math.cos(angleSeed) - ny * math.sin(angleSeed), 2) *
                8.0) *
            (1.0 - dist * 0.55).clamp(0.0, 1.0);
        final subPeak = 0.30 *
            math.exp(
                -((nx - 0.36) * (nx - 0.36) + (ny + 0.28) * (ny + 0.28)) * 7.0);
        final micro =
            0.05 * math.sin(nx * 5.2 + angleSeed) * math.cos(ny * 4.8);
        final falloff = (1.0 - dist * 0.68).clamp(0.05, 1.0);
        map[r * n + c] =
            ((primaryPeak * 0.72 + ridgeA + subPeak + micro) * falloff)
                .clamp(0.0, 1.0);
      }
    }
    return map;
  }

  void _onPanUpdate(DragUpdateDetails details) {
    final curr = _rotationNotifier.value;
    final nextYaw = (curr.dx + details.delta.dx * 0.012) % (2.0 * math.pi);
    final nextPitch = (curr.dy + details.delta.dy * 0.006).clamp(0.28, 1.05);
    _rotationNotifier.value = Offset(nextYaw, nextPitch);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseColor = widget.terrainBaseColor ??
        (isDark ? const Color(0xFF1A2636) : const Color(0xFF64748B));
    final peakColor = widget.terrainPeakColor ??
        (isDark ? const Color(0xFF38BDF8) : const Color(0xFF0F766E));
    final routeColor = widget.routeColor ?? const Color(0xFFF59E0B);

    final paintChild = RepaintBoundary(
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: CustomPaint(
          painter: _MountainTerrain3DPainter(
            rotationNotifier: _rotationNotifier,
            heightmap: _heightmap,
            cache: _projectionCache,
            recordedRoutePoints: widget.recordedRoutePoints,
            baseColor: baseColor,
            peakColor: peakColor,
            routeColor: routeColor,
            wireColor: scheme.onSurface.withValues(alpha: isDark ? 0.16 : 0.14),
            showEndpoints: widget.showEndpoints,
            isDark: isDark,
          ),
        ),
      ),
    );

    return Semantics(
      label: widget.semanticLabel ??
          'Pratinjau elevasi gunung 3D, geser untuk memutar 360 derajat',
      container: true,
      child: widget.interactive
          ? GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanUpdate: _onPanUpdate,
              child: paintChild,
            )
          : paintChild,
    );
  }
}

class _TerrainProjectionCache {
  final Float32List projX = Float32List(MountainTerrain3DView.vertexCount);
  final Float32List projY = Float32List(MountainTerrain3DView.vertexCount);
  final Float32List projZ = Float32List(MountainTerrain3DView.vertexCount);

  static const int cellCount = (MountainTerrain3DView.gridSize - 1) *
      (MountainTerrain3DView.gridSize - 1);
  final Int32List quadIndices =
      Int32List.fromList(List<int>.generate(cellCount, (i) => i));
  final Float32List quadDepth = Float32List(cellCount);
}

class _MountainTerrain3DPainter extends CustomPainter {
  _MountainTerrain3DPainter({
    required this.rotationNotifier,
    required this.heightmap,
    required this.cache,
    required this.recordedRoutePoints,
    required this.baseColor,
    required this.peakColor,
    required this.routeColor,
    required this.wireColor,
    required this.showEndpoints,
    required this.isDark,
  }) : super(repaint: rotationNotifier);

  final ValueNotifier<Offset> rotationNotifier;
  final Float32List heightmap;
  final _TerrainProjectionCache cache;
  final List<TerrainRoutePoint>? recordedRoutePoints;
  final Color baseColor;
  final Color peakColor;
  final Color routeColor;
  final Color wireColor;
  final bool showEndpoints;
  final bool isDark;

  final Path _quadPath = Path();
  final Path _routePath = Path();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    const n = MountainTerrain3DView.gridSize;
    final yaw = rotationNotifier.value.dx;
    final pitch = rotationNotifier.value.dy;

    final cosY = math.cos(yaw);
    final sinY = math.sin(yaw);
    final cosP = math.cos(pitch);
    final sinP = math.sin(pitch);

    final scale = math.min(size.width, size.height) * 0.72;
    final cx = size.width * 0.5;
    final cy = size.height * 0.60;
    const terrainScale = 1.65;
    const heightScale = 0.78;
    const cameraDistance = 3.2;

    for (var r = 0; r < n; r++) {
      final worldZ = ((r / (n - 1)) - 0.5) * terrainScale;
      for (var c = 0; c < n; c++) {
        final idx = r * n + c;
        final worldX = ((c / (n - 1)) - 0.5) * terrainScale;
        final worldY = heightmap[idx] * heightScale;

        final rx = worldX * cosY - worldZ * sinY;
        final rz = worldX * sinY + worldZ * cosY;
        final ry = worldY * cosP - rz * sinP;
        final depth = worldY * sinP + rz * cosP;

        final factor = scale / (cameraDistance - depth * 0.45);
        cache.projX[idx] = cx + rx * factor;
        cache.projY[idx] = cy - ry * factor;
        cache.projZ[idx] = depth;
      }
    }

    const cellsPerSide = n - 1;
    const cellCount = cellsPerSide * cellsPerSide;
    for (var qr = 0; qr < cellsPerSide; qr++) {
      for (var qc = 0; qc < cellsPerSide; qc++) {
        final cellIdx = qr * cellsPerSide + qc;
        final i0 = qr * n + qc;
        final i1 = i0 + 1;
        final i2 = i0 + n;
        final i3 = i2 + 1;
        cache.quadDepth[cellIdx] = (cache.projZ[i0] +
                cache.projZ[i1] +
                cache.projZ[i2] +
                cache.projZ[i3]) *
            0.25;
      }
    }

    // Insertion sort sangat cepat karena urutan kedalaman hampir terurut tiap frame.
    final indices = cache.quadIndices;
    final depths = cache.quadDepth;
    for (var i = 1; i < cellCount; i++) {
      final key = indices[i];
      final keyDepth = depths[key];
      var j = i - 1;
      while (j >= 0 && depths[indices[j]] > keyDepth) {
        indices[j + 1] = indices[j];
        j--;
      }
      indices[j + 1] = key;
    }

    final fillPaint = Paint()..style = PaintingStyle.fill;
    final wirePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.75
      ..color = wireColor;

    for (var k = 0; k < cellCount; k++) {
      final cellIdx = indices[k];
      final qr = cellIdx ~/ cellsPerSide;
      final qc = cellIdx % cellsPerSide;
      final i0 = qr * n + qc;
      final i1 = i0 + 1;
      final i2 = i0 + n + 1;
      final i3 = i0 + n;

      final avgElev =
          (heightmap[i0] + heightmap[i1] + heightmap[i2] + heightmap[i3]) *
              0.25;

      _quadPath.reset();
      _quadPath.moveTo(cache.projX[i0], cache.projY[i0]);
      _quadPath.lineTo(cache.projX[i1], cache.projY[i1]);
      _quadPath.lineTo(cache.projX[i2], cache.projY[i2]);
      _quadPath.lineTo(cache.projX[i3], cache.projY[i3]);
      _quadPath.close();

      fillPaint.color = Color.lerp(baseColor, peakColor, avgElev)!.withValues(
        alpha: isDark ? 0.86 : 0.82,
      );
      canvas.drawPath(_quadPath, fillPaint);
      canvas.drawPath(_quadPath, wirePaint);
    }

    _paintRouteOverlay(
      canvas: canvas,
      cosY: cosY,
      sinY: sinY,
      cosP: cosP,
      sinP: sinP,
      scale: scale,
      cx: cx,
      cy: cy,
      terrainScale: terrainScale,
      heightScale: heightScale,
      cameraDistance: cameraDistance,
    );
  }

  void _paintRouteOverlay({
    required Canvas canvas,
    required double cosY,
    required double sinY,
    required double cosP,
    required double sinP,
    required double scale,
    required double cx,
    required double cy,
    required double terrainScale,
    required double heightScale,
    required double cameraDistance,
  }) {
    final pts = recordedRoutePoints;
    if (pts == null || pts.length < 2) return;
    const n = MountainTerrain3DView.gridSize;
    _routePath.reset();
    Offset? firstPt;
    Offset? lastPt;

    for (var i = 0; i < pts.length; i++) {
      final p = pts[i];
      final u = p.u.clamp(0.0, 1.0);
      final v = p.v.clamp(0.0, 1.0);
      final sampledElev = _sampleBilinear(u, v, n);
      final elev = p.elevationNormalized != null
          ? (sampledElev * 0.65 + p.elevationNormalized! * 0.35)
          : sampledElev;

      final worldX = (u - 0.5) * terrainScale;
      final worldZ = (v - 0.5) * terrainScale;
      final worldY = elev * heightScale + 0.04;

      final rx = worldX * cosY - worldZ * sinY;
      final rz = worldX * sinY + worldZ * cosY;
      final ry = worldY * cosP - rz * sinP;
      final depth = worldY * sinP + rz * cosP;

      final factor = scale / (cameraDistance - depth * 0.45);
      final sx = cx + rx * factor;
      final sy = cy - ry * factor;
      final offset = Offset(sx, sy);

      if (i == 0) {
        _routePath.moveTo(sx, sy);
        firstPt = offset;
      } else {
        _routePath.lineTo(sx, sy);
      }
      lastPt = offset;
    }

    canvas.drawPath(
      _routePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = routeColor.withValues(alpha: 0.30),
    );
    canvas.drawPath(
      _routePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = routeColor,
    );

    if (showEndpoints && firstPt != null) {
      canvas.drawCircle(firstPt, 4.0, Paint()..color = const Color(0xFFF8FAFC));
      canvas.drawCircle(firstPt, 2.4, Paint()..color = const Color(0xFF10B981));
    }
    if (showEndpoints && lastPt != null) {
      canvas.drawCircle(lastPt, 4.5, Paint()..color = const Color(0xFFF8FAFC));
      canvas.drawCircle(lastPt, 2.8, Paint()..color = routeColor);
    }
  }

  double _sampleBilinear(double u, double v, int n) {
    final fx = u * (n - 1);
    final fy = v * (n - 1);
    final x0 = fx.floor().clamp(0, n - 2);
    final y0 = fy.floor().clamp(0, n - 2);
    final tx = fx - x0;
    final ty = fy - y0;
    final e00 = heightmap[y0 * n + x0];
    final e10 = heightmap[y0 * n + x0 + 1];
    final e01 = heightmap[(y0 + 1) * n + x0];
    final e11 = heightmap[(y0 + 1) * n + x0 + 1];
    final top = e00 + (e10 - e00) * tx;
    final bottom = e01 + (e11 - e01) * tx;
    return top + (bottom - top) * ty;
  }

  @override
  bool shouldRepaint(_MountainTerrain3DPainter oldDelegate) =>
      oldDelegate.heightmap != heightmap ||
      oldDelegate.recordedRoutePoints != recordedRoutePoints ||
      oldDelegate.baseColor != baseColor ||
      oldDelegate.peakColor != peakColor ||
      oldDelegate.routeColor != routeColor ||
      oldDelegate.showEndpoints != showEndpoints ||
      oldDelegate.isDark != isDark;
}
