import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../../infrastructure/network/hiqeo_http_overrides.dart';
import '../../../kartu/domain/kartu_data.dart';

/// Pure-Flutter, non-WebGL map preview widget for History Detail & Kartu.
///
/// Renders cached Esri World Topo or World Imagery (satellite) tiles matching
/// the session's bounding box with a vector `CustomPainter` GPS route line
/// (Start & Finish points), falling back cleanly when offline. Zero WebGL/WebView
/// usage eliminates frame flicker.
class HistoryRouteTilePreview extends StatefulWidget {
  const HistoryRouteTilePreview({
    super.key,
    required this.points,
    this.isJogging = false,
    this.isSatellite = false,
    this.showEndpoints = true,
    this.activePoint,
    this.activeProgress,
    this.highlightStartIndex,
    this.highlightEndIndex,
    this.onOfflineChanged,
  });

  final List<KartuGeoPoint> points;
  final bool isJogging;
  final bool isSatellite;
  final bool showEndpoints;
  final KartuGeoPoint? activePoint;
  final double? activeProgress;
  final int? highlightStartIndex;
  final int? highlightEndIndex;
  final ValueChanged<bool>? onOfflineChanged;

  @override
  State<HistoryRouteTilePreview> createState() =>
      _HistoryRouteTilePreviewState();
}

class _HistoryRouteTilePreviewState extends State<HistoryRouteTilePreview> {
  final Map<String, Uint8List?> _tiles = <String, Uint8List?>{};
  bool _reportedOffline = false;
  int _loadEpoch = 0;

  List<KartuGeoPoint> get _validPoints {
    final out = <KartuGeoPoint>[];
    for (final p in widget.points) {
      if (!p.lat.isFinite || !p.lon.isFinite) continue;
      if (p.lat.abs() > 85.05 || p.lon.abs() > 180.0) continue;
      if (p.lat == 0.0 && p.lon == 0.0) continue;
      out.add(p);
    }
    return out;
  }

  @override
  void didUpdateWidget(covariant HistoryRouteTilePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.points != widget.points ||
        oldWidget.isSatellite != widget.isSatellite) {
      _loadEpoch++;
      _tiles.clear();
      _reportedOffline = false;
    }
  }

  void _ensureTilesLoaded(_MercatorViewport vp) {
    final epoch = _loadEpoch;
    final needed = vp.tiles;
    for (final tile in needed) {
      final key = tile.cacheKey;
      if (_tiles.containsKey(key)) continue;
      final mem = _PreviewTileCache.instance.getMemory(key);
      if (mem != null) {
        _tiles[key] = mem;
        if (_reportedOffline) {
          _reportedOffline = false;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) widget.onOfflineChanged?.call(false);
          });
        }
        continue;
      }
      _tiles[key] = null; // Mark requested to avoid duplicate fetches.
      unawaited(() async {
        final bytes = await _PreviewTileCache.instance.fetchTile(tile);
        if (!mounted || epoch != _loadEpoch) return;
        if (bytes != null) {
          setState(() {
            _tiles[key] = bytes;
          });
          if (_reportedOffline) {
            _reportedOffline = false;
            widget.onOfflineChanged?.call(false);
          }
        } else {
          final hasAnyTile = _tiles.values.any((b) => b != null);
          if (!hasAnyTile && !_reportedOffline) {
            _reportedOffline = true;
            widget.onOfflineChanged?.call(true);
          }
        }
      }());
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = HiqeoPrismTheme.of(context).isDark;
    final pts = _validPoints;
    final bgColor =
        isDark ? const Color(0xFF0E1624) : const Color(0xFFE8EEF5);

    return ColoredBox(
      color: bgColor,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth.isFinite && constraints.maxWidth > 0
              ? constraints.maxWidth
              : 320.0;
          final height =
              constraints.maxHeight.isFinite && constraints.maxHeight > 0
                  ? constraints.maxHeight
                  : 235.0;
          final viewport = _MercatorViewport.fit(
            points: pts,
            width: width,
            height: height,
            isSatellite: widget.isSatellite,
          );
          _ensureTilesLoaded(viewport);

          final tileWidgets = <Widget>[];
          for (final tile in viewport.tiles) {
            final bytes = _tiles[tile.cacheKey];
            if (bytes == null) continue;
            final left = tile.x * 256.0 - viewport.originX;
            final top = tile.y * 256.0 - viewport.originY;
            tileWidgets.add(
              Positioned(
                left: left,
                top: top,
                width: 256.0,
                height: 256.0,
                child: Image.memory(
                  bytes,
                  width: 256,
                  height: 256,
                  cacheWidth: 256,
                  fit: BoxFit.fill,
                  gaplessPlayback: true,
                ),
              ),
            );
          }

          Widget tileLayer = Stack(
            clipBehavior: Clip.hardEdge,
            children: <Widget>[
              Positioned.fill(
                child: CustomPaint(
                  painter: _TopoGridFallbackPainter(isDark: isDark),
                ),
              ),
              ...tileWidgets,
            ],
          );

          if ((isDark || widget.isSatellite) && tileWidgets.isNotEmpty) {
            tileLayer = ColorFiltered(
              colorFilter: ColorFilter.mode(
                widget.isSatellite
                    ? const Color(0x3606101C)
                    : const Color(0x4509101E),
                BlendMode.darken,
              ),
              child: tileLayer,
            );
          }

          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              tileLayer,
              RepaintBoundary(
                child: CustomPaint(
                  painter: _HistoryRouteOverlayPainter(
                    viewport: viewport,
                    points: pts,
                    isJogging: widget.isJogging,
                    isSatellite: widget.isSatellite,
                    showEndpoints: widget.showEndpoints,
                    activePoint: widget.activePoint,
                    activeProgress: widget.activeProgress,
                    highlightStartIndex: widget.highlightStartIndex,
                    highlightEndIndex: widget.highlightEndIndex,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _TileCoord {
  const _TileCoord(this.z, this.x, this.y, {this.isSatellite = false});

  final int z;
  final int x;
  final int y;
  final bool isSatellite;

  String get cacheKey => '${isSatellite ? 'sat' : 'topo'}_${z}_${x}_$y';

  String get url => isSatellite
      ? 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/$z/$y/$x'
      : 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Topo_Map/MapServer/tile/$z/$y/$x';
}

class _MercatorViewport {
  const _MercatorViewport({
    required this.zoom,
    required this.originX,
    required this.originY,
    required this.tiles,
  });

  final int zoom;
  final double originX;
  final double originY;
  final List<_TileCoord> tiles;

  static double _worldX(double lon, int z) =>
      ((lon + 180.0) / 360.0) * (1 << z) * 256.0;

  static double _worldY(double lat, int z) {
    final sinLat = math.sin(lat * math.pi / 180.0).clamp(-0.9999, 0.9999);
    final n = 1 << z;
    return (0.5 - math.log((1.0 + sinLat) / (1.0 - sinLat)) / (4.0 * math.pi)) *
        n *
        256.0;
  }

  Offset project(KartuGeoPoint pt) => Offset(
        _worldX(pt.lon, zoom) - originX,
        _worldY(pt.lat, zoom) - originY,
      );

  factory _MercatorViewport.fit({
    required List<KartuGeoPoint> points,
    required double width,
    required double height,
    bool isSatellite = false,
  }) {
    if (points.isEmpty) {
      return _forCenter(
        lat: -7.540,
        lon: 110.445,
        zoom: 13,
        width: width,
        height: height,
        isSatellite: isSatellite,
      );
    }

    var minLat = points.first.lat;
    var maxLat = points.first.lat;
    var minLon = points.first.lon;
    var maxLon = points.first.lon;
    for (final p in points) {
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lon < minLon) minLon = p.lon;
      if (p.lon > maxLon) maxLon = p.lon;
    }

    final centerLat = (minLat + maxLat) * 0.5;
    final centerLon = (minLon + maxLon) * 0.5;
    if (points.length < 2 ||
        ((maxLat - minLat).abs() < 1e-5 && (maxLon - minLon).abs() < 1e-5)) {
      return _forCenter(
        lat: centerLat,
        lon: centerLon,
        zoom: 15,
        width: width,
        height: height,
        isSatellite: isSatellite,
      );
    }

    final availW = math.max(60.0, width * 0.72);
    final availH = math.max(60.0, height * 0.72);
    var bestZoom = 11;
    for (var z = 16; z >= 10; z--) {
      final dx = (_worldX(maxLon, z) - _worldX(minLon, z)).abs();
      final dy = (_worldY(minLat, z) - _worldY(maxLat, z)).abs();
      if (dx <= availW && dy <= availH) {
        bestZoom = z;
        break;
      }
    }

    return _forCenter(
      lat: centerLat,
      lon: centerLon,
      zoom: bestZoom,
      width: width,
      height: height,
      isSatellite: isSatellite,
    );
  }

  static _MercatorViewport _forCenter({
    required double lat,
    required double lon,
    required int zoom,
    required double width,
    required double height,
    bool isSatellite = false,
  }) {
    final cx = _worldX(lon, zoom);
    final cy = _worldY(lat, zoom);
    final originX = cx - width * 0.5;
    final originY = cy - height * 0.5;
    final maxTileIndex = (1 << zoom) - 1;
    final minTx = math.max(0, (originX / 256.0).floor());
    final maxTx = math.min(maxTileIndex, ((originX + width) / 256.0).floor());
    final minTy = math.max(0, (originY / 256.0).floor());
    final maxTy = math.min(maxTileIndex, ((originY + height) / 256.0).floor());

    final list = <_TileCoord>[];
    for (var ty = minTy; ty <= maxTy; ty++) {
      for (var tx = minTx; tx <= maxTx; tx++) {
        list.add(_TileCoord(zoom, tx, ty, isSatellite: isSatellite));
      }
    }
    return _MercatorViewport(
      zoom: zoom,
      originX: originX,
      originY: originY,
      tiles: list,
    );
  }
}

class _TopoGridFallbackPainter extends CustomPainter {
  const _TopoGridFallbackPainter({required this.isDark});

  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = isDark
          ? const Color(0x18CBD5E1)
          : const Color(0x160F172A);

    const step = 28.0;
    for (var x = step * 0.5; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), linePaint);
    }
    for (var y = step * 0.5; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), linePaint);
    }
  }

  @override
  bool shouldRepaint(_TopoGridFallbackPainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}

class _HistoryRouteOverlayPainter extends CustomPainter {
  const _HistoryRouteOverlayPainter({
    required this.viewport,
    required this.points,
    required this.isJogging,
    this.isSatellite = false,
    this.showEndpoints = true,
    this.activePoint,
    this.activeProgress,
    this.highlightStartIndex,
    this.highlightEndIndex,
  });

  final _MercatorViewport viewport;
  final List<KartuGeoPoint> points;
  final bool isJogging;
  final bool isSatellite;
  final bool showEndpoints;
  final KartuGeoPoint? activePoint;
  final double? activeProgress;
  final int? highlightStartIndex;
  final int? highlightEndIndex;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;

    final projected = <Offset>[
      for (final pt in points) viewport.project(pt),
    ];
    final path = Path()..moveTo(projected.first.dx, projected.first.dy);
    for (var i = 1; i < projected.length; i++) {
      path.lineTo(projected[i].dx, projected[i].dy);
    }

    final coreColor = isSatellite
        ? const Color(0xFF38BDF8)
        : (isJogging ? const Color(0xFF10B981) : const Color(0xFFF97316));
    final glowColor = isSatellite
        ? const Color(0xFF7DD3FC)
        : (isJogging ? const Color(0xFF34D399) : const Color(0xFFFB923C));
    final endColor =
        isJogging ? const Color(0xFF38BDF8) : const Color(0xFFF97316);

    final progress = activeProgress?.clamp(0.0, 1.0);
    final hasActivePlayback = progress != null && points.length >= 2;
    final hasSegmentHighlight = highlightStartIndex != null &&
        highlightEndIndex != null &&
        projected.length >= 2 &&
        highlightEndIndex! > highlightStartIndex!;
    final hlStart = hasSegmentHighlight
        ? highlightStartIndex!.clamp(0, projected.length - 2)
        : 0;
    final hlEnd = hasSegmentHighlight
        ? highlightEndIndex!.clamp(hlStart + 1, projected.length - 1)
        : projected.length - 1;

    if (points.length >= 2) {
      if (!hasSegmentHighlight) {
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = 8.4
            ..color = glowColor.withValues(
              alpha: hasActivePlayback ? 0.14 : 0.28,
            ),
        );
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = hasSegmentHighlight ? 4.4 : 6.2
          ..color = hasSegmentHighlight
              ? const Color(0x66090E1A)
              : const Color(0xB3090E1A),
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = hasSegmentHighlight ? 2.4 : 3.8
          ..color = hasSegmentHighlight
              ? const Color(0xFF94A3B8).withValues(alpha: 0.45)
              : (hasActivePlayback
                  ? coreColor.withValues(alpha: 0.35)
                  : coreColor),
      );

      if (hasSegmentHighlight) {
        final segPath = Path()
          ..moveTo(projected[hlStart].dx, projected[hlStart].dy);
        for (var i = hlStart + 1; i <= hlEnd; i++) {
          segPath.lineTo(projected[i].dx, projected[i].dy);
        }
        canvas.drawPath(
          segPath,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = 8.4
            ..color = glowColor.withValues(alpha: 0.32),
        );
        canvas.drawPath(
          segPath,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = 4.2
            ..color = coreColor,
        );
      }

      if (hasActivePlayback && progress > 0.0) {
        final rangeStart = hasSegmentHighlight ? hlStart : 0;
        final rangeCount = (hasSegmentHighlight ? hlEnd : projected.length - 1) -
            rangeStart;
        final scaled = rangeStart + progress * rangeCount;
        final lastIdx = scaled.floor().clamp(rangeStart, rangeStart + rangeCount);
        final frac = (scaled - lastIdx).clamp(0.0, 1.0);
        final activePath = Path()
          ..moveTo(projected[rangeStart].dx, projected[rangeStart].dy);
        for (var i = rangeStart + 1; i <= lastIdx; i++) {
          activePath.lineTo(projected[i].dx, projected[i].dy);
        }
        if (lastIdx < rangeStart + rangeCount && frac > 0.0) {
          final interp = Offset.lerp(
            projected[lastIdx],
            projected[lastIdx + 1],
            frac,
          )!;
          activePath.lineTo(interp.dx, interp.dy);
        }
        canvas.drawPath(
          activePath,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = 4.4
            ..color = coreColor,
        );
      }
    }

    void drawStartSquare(Offset pos) {
      final rect = Rect.fromCenter(center: pos, width: 9.0, height: 9.0);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect.inflate(1.5), const Radius.circular(2.5)),
        Paint()..color = const Color(0x99090E1A),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(2.0)),
        Paint()..color = Colors.white,
      );
    }

    void drawMarker(Offset pos, Color fill) {
      canvas.drawCircle(
        pos,
        6.8,
        Paint()..color = const Color(0x99090E1A),
      );
      canvas.drawCircle(
        pos,
        5.5,
        Paint()..color = Colors.white,
      );
      canvas.drawCircle(
        pos,
        3.8,
        Paint()..color = fill,
      );
    }

    if (hasSegmentHighlight) {
      drawStartSquare(projected[hlStart]);
      drawMarker(projected[hlEnd], const Color(0xFF090E1A));
    } else if (showEndpoints || points.length == 1) {
      drawStartSquare(projected.first);
      if (points.length >= 2) {
        drawMarker(projected.last, endColor);
      }
    }

    if (activePoint != null) {
      final pos = viewport.project(activePoint!);
      canvas.drawCircle(
        pos,
        13.0,
        Paint()..color = coreColor.withValues(alpha: 0.28),
      );
      canvas.drawCircle(
        pos,
        7.5,
        Paint()..color = Colors.white,
      );
      canvas.drawCircle(
        pos,
        4.6,
        Paint()..color = coreColor,
      );
    }
  }

  @override
  bool shouldRepaint(_HistoryRouteOverlayPainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.isJogging != isJogging ||
      oldDelegate.isSatellite != isSatellite ||
      oldDelegate.showEndpoints != showEndpoints ||
      oldDelegate.activePoint != activePoint ||
      oldDelegate.activeProgress != activeProgress ||
      oldDelegate.highlightStartIndex != highlightStartIndex ||
      oldDelegate.highlightEndIndex != highlightEndIndex ||
      oldDelegate.viewport.zoom != viewport.zoom ||
      oldDelegate.viewport.originX != viewport.originX ||
      oldDelegate.viewport.originY != viewport.originY;
}

class _PreviewTileCache {
  _PreviewTileCache._();

  static final _PreviewTileCache instance = _PreviewTileCache._();
  static const int _maxMemoryTiles = 48;

  final LinkedHashMap<String, Uint8List> _mem =
      LinkedHashMap<String, Uint8List>();
  final Map<String, Future<Uint8List?>> _inFlight =
      <String, Future<Uint8List?>>{};
  Directory? _cacheDir;

  Uint8List? getMemory(String key) => _mem[key];

  Future<Directory?> _dir() async {
    if (_cacheDir != null) return _cacheDir;
    try {
      final tmp = await getTemporaryDirectory();
      final d = Directory('${tmp.path}/hiqeo_preview_tiles');
      if (!await d.exists()) {
        await d.create(recursive: true);
      }
      _cacheDir = d;
      return d;
    } catch (_) {
      return null;
    }
  }

  void _putMem(String key, Uint8List bytes) {
    _mem.remove(key);
    _mem[key] = bytes;
    while (_mem.length > _maxMemoryTiles) {
      _mem.remove(_mem.keys.first);
    }
  }

  Future<Uint8List?> fetchTile(_TileCoord coord) {
    final key = coord.cacheKey;
    final mem = _mem[key];
    if (mem != null) return Future<Uint8List?>.value(mem);
    final pending = _inFlight[key];
    if (pending != null) return pending;

    final future = _resolveDiskOrNetwork(coord).whenComplete(() {
      _inFlight.remove(key);
    });
    _inFlight[key] = future;
    return future;
  }

  Future<Uint8List?> _resolveDiskOrNetwork(_TileCoord coord) async {
    final key = coord.cacheKey;
    final dir = await _dir();
    if (dir != null) {
      final file = File('${dir.path}/$key.png');
      try {
        if (await file.exists()) {
          final bytes = await file.readAsBytes();
          if (bytes.isNotEmpty) {
            _putMem(key, bytes);
            return bytes;
          }
        }
      } catch (_) {}
    }

    try {
      final resp = await http
          .get(
            Uri.parse(coord.url),
            headers: const <String, String>{
              'User-Agent': HiqeoHttpOverrides.userAgent,
            },
          )
          .timeout(const Duration(seconds: 5));
      if (resp.statusCode == 200 && resp.bodyBytes.isNotEmpty) {
        final bytes = resp.bodyBytes;
        _putMem(key, bytes);
        if (dir != null) {
          unawaited(
            Future<void>(() async {
              try {
                await File('${dir.path}/$key.png').writeAsBytes(bytes);
              } catch (_) {}
            }),
          );
        }
        return bytes;
      }
    } catch (_) {}
    return null;
  }
}
