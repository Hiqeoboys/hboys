import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:geo_utils/geo_utils.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart' as mbx;

import '../../../../core/config/hiqeo_api_config.dart';
import '../../../../core/ui/prism/mountain_terrain_3d_view.dart';
import '../../../history/presentation/widgets/history_route_tile_preview.dart';
import '../../../kartu/application/kartu_map_snapshot_service.dart';
import '../../../kartu/domain/kartu_data.dart';
import '../../domain/track_geojson.dart';

/// Widget Peta 3D DEM Terrain nyata berbasis Mapbox + jejak GPS pengguna.
///
/// Mendukung miring 3D, rotasi 360 derajat, pemilihan Satelit / Topo, pengambilan
/// snapshot untuk ekspor PNG, serta fallback tile satelit geografis miring saat
/// offline (tanpa jatuh ke wireframe generik selama titik GPS tersedia).
class HiqeoRoute3DMapView extends StatefulWidget {
  const HiqeoRoute3DMapView({
    super.key,
    required this.points,
    this.height,
    this.showEndpoints = true,
    this.interactive = true,
    this.showControls = true,
    this.hideMapWatermark = false,
    this.initialSatellite = true,
    this.initialPitchDeg = 58.0,
    this.initialBearingDeg = -25.0,
    this.fallbackMountainSeed = 3145,
    this.routeColor = const Color(0xFF38BDF8),
  });

  final List<KartuGeoPoint> points;
  final double? height;
  final bool showEndpoints;
  final bool interactive;
  final bool showControls;
  final bool hideMapWatermark;
  final bool initialSatellite;
  final double initialPitchDeg;
  final double initialBearingDeg;
  final int fallbackMountainSeed;
  final Color routeColor;

  @override
  State<HiqeoRoute3DMapView> createState() => HiqeoRoute3DMapViewState();
}

class HiqeoRoute3DMapViewState extends State<HiqeoRoute3DMapView> {
  static const String _demSourceId = 'hiqeo-route-3d-dem-src';
  static const String _routeSourceId = 'hiqeo-route-3d-line-src';
  static const String _startSourceId = 'hiqeo-route-3d-start-src';
  static const String _endSourceId = 'hiqeo-route-3d-end-src';
  static const double _watermarkBleedDp = 44.0;

  mbx.MapboxMap? _map;
  late bool _isSatellite;
  bool _styleReady = false;
  bool _layersAdded = false;
  bool _mapFailed = false;

  String get _token => HiqeoApiConfig.mapboxAccessToken.trim();

  bool get _canUseMapbox =>
      !_mapFailed &&
      widget.points.length >= 2 &&
      _token.isNotEmpty &&
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    _isSatellite = widget.initialSatellite;
    if (_token.isNotEmpty) {
      try {
        mbx.MapboxOptions.setAccessToken(_token);
      } catch (_) {}
    }
  }

  @override
  void didUpdateWidget(covariant HiqeoRoute3DMapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.points != widget.points && _styleReady && _map != null) {
      unawaited(_syncRouteDataAndCamera());
    }
    if (oldWidget.hideMapWatermark != widget.hideMapWatermark && _map != null) {
      unawaited(_applyWatermarkSettings(_map!));
    }
  }

  Future<void> _applyWatermarkSettings(mbx.MapboxMap map) async {
    if (widget.hideMapWatermark) {
      await Future.wait<void>(<Future<void>>[
        map.logo
            .updateSettings(mbx.LogoSettings(enabled: false))
            .catchError((Object _) {}),
        map.attribution
            .updateSettings(
              mbx.AttributionSettings(enabled: false, clickable: false),
            )
            .catchError((Object _) {}),
      ]);
    } else {
      await Future.wait<void>(<Future<void>>[
        map.logo
            .updateSettings(mbx.LogoSettings(marginBottom: 8, marginLeft: 8))
            .catchError((Object _) {}),
        map.attribution
            .updateSettings(
              mbx.AttributionSettings(marginBottom: 8, marginLeft: 88),
            )
            .catchError((Object _) {}),
      ]);
    }
  }

  /// Mengambil snapshot langsung dari tampilan Mapbox 3D saat ini untuk ekspor PNG.
  Future<Uint8List?> captureSnapshot() async {
    final map = _map;
    if (map == null || !_styleReady) return null;
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
    try {
      if (widget.hideMapWatermark) {
        await _applyWatermarkSettings(map);
      }
      final bytes = await map.snapshot().timeout(const Duration(seconds: 6));
      if (bytes.isEmpty) return null;
      if (!widget.hideMapWatermark) return bytes;
      return KartuMapSnapshotService.cropBottomMargin(
        bytes,
        cropBottomPx: (_watermarkBleedDp * dpr).round(),
      );
    } catch (_) {
      return null;
    }
  }

  void _onMapCreated(mbx.MapboxMap map) {
    _map = map;
    try {
      mbx.MapboxOptions.setAccessToken(_token);
    } catch (_) {}

    unawaited(
      map.gestures
          .updateSettings(
            mbx.GesturesSettings(
              rotateEnabled: widget.interactive,
              pinchToZoomEnabled: widget.interactive,
              scrollEnabled: widget.interactive,
              pitchEnabled: widget.interactive,
              simultaneousRotateAndPinchToZoomEnabled: widget.interactive,
              doubleTapToZoomInEnabled: widget.interactive,
              quickZoomEnabled: widget.interactive,
            ),
          )
          .catchError((Object _) {}),
    );
    unawaited(
      map.scaleBar
          .updateSettings(mbx.ScaleBarSettings(enabled: false))
          .catchError((Object _) {}),
    );
    unawaited(
      map.compass
          .updateSettings(mbx.CompassSettings(enabled: false))
          .catchError((Object _) {}),
    );
    unawaited(_applyWatermarkSettings(map));
  }

  Future<void> _onStyleLoaded() async {
    final map = _map;
    if (map == null || !mounted || _layersAdded) return;
    _layersAdded = true;
    try {
      await _applyWatermarkSettings(map);
      await _installTerrain(map);
      await _installRouteLayers(map);
      if (!mounted) return;
      setState(() => _styleReady = true);
      await _fitCamera3D(animate: false);
    } catch (_) {
      if (mounted) {
        setState(() => _mapFailed = true);
      }
    }
  }

  Future<void> _installTerrain(mbx.MapboxMap map) async {
    try {
      await map.addSource(
        mbx.RasterDemSource(
          id: _demSourceId,
          url: 'mapbox://mapbox.mapbox-terrain-dem-v1',
          tileSize: 512,
          maxzoom: 14,
        ),
      );
      await map.setStyleTerrain(
        jsonEncode(<String, Object>{
          'source': _demSourceId,
          'exaggeration': 1.55,
        }),
      );
    } catch (_) {
      // Tetap lanjutkan peta 3D pitch + rute walaupun DEM tiles belum terunduh saat offline.
    }
  }

  Future<void> _installRouteLayers(mbx.MapboxMap map) async {
    final latLngs =
        widget.points.map((p) => LatLng(p.lat, p.lon)).toList(growable: false);
    await map.addSource(
      mbx.GeoJsonSource(
        id: _routeSourceId,
        data: latLngsToGeoJsonLine(latLngs),
      ),
    );
    await map.addLayer(
      mbx.LineLayer(
        id: 'hiqeo-route-3d-casing',
        sourceId: _routeSourceId,
        lineColor: const Color(0xCC06101C).toARGB32(),
        lineWidth: 7.0,
        lineCap: mbx.LineCap.ROUND,
        lineJoin: mbx.LineJoin.ROUND,
      ),
    );
    await map.addLayer(
      mbx.LineLayer(
        id: 'hiqeo-route-3d-line',
        sourceId: _routeSourceId,
        lineColor: widget.routeColor.toARGB32(),
        lineWidth: 3.8,
        lineCap: mbx.LineCap.ROUND,
        lineJoin: mbx.LineJoin.ROUND,
      ),
    );

    if (widget.showEndpoints && latLngs.length >= 2) {
      await map.addSource(
        mbx.GeoJsonSource(
          id: _startSourceId,
          data: latLngToGeoJsonPoint(latLngs.first),
        ),
      );
      await map.addSource(
        mbx.GeoJsonSource(
          id: _endSourceId,
          data: latLngToGeoJsonPoint(latLngs.last),
        ),
      );
      await map.addLayer(
        mbx.CircleLayer(
          id: 'hiqeo-route-3d-start',
          sourceId: _startSourceId,
          circleColor: const Color(0xFF22C55E).toARGB32(),
          circleRadius: 5.5,
          circleStrokeColor: Colors.white.toARGB32(),
          circleStrokeWidth: 2.0,
        ),
      );
      await map.addLayer(
        mbx.CircleLayer(
          id: 'hiqeo-route-3d-end',
          sourceId: _endSourceId,
          circleColor: const Color(0xFFF97316).toARGB32(),
          circleRadius: 6.0,
          circleStrokeColor: Colors.white.toARGB32(),
          circleStrokeWidth: 2.0,
        ),
      );
    }
  }

  Future<void> _syncRouteDataAndCamera() async {
    final map = _map;
    if (map == null || widget.points.length < 2) return;
    final latLngs =
        widget.points.map((p) => LatLng(p.lat, p.lon)).toList(growable: false);
    try {
      await map.setStyleSourceProperty(
        _routeSourceId,
        'data',
        latLngsToGeoJsonLine(latLngs),
      );
      if (widget.showEndpoints) {
        await map.setStyleSourceProperty(
          _startSourceId,
          'data',
          latLngToGeoJsonPoint(latLngs.first),
        );
        await map.setStyleSourceProperty(
          _endSourceId,
          'data',
          latLngToGeoJsonPoint(latLngs.last),
        );
      }
      await _fitCamera3D(animate: false);
    } catch (_) {}
  }

  Future<void> _fitCamera3D({required bool animate}) async {
    final map = _map;
    if (map == null || widget.points.length < 2) return;
    var minLat = widget.points.first.lat;
    var maxLat = widget.points.first.lat;
    var minLon = widget.points.first.lon;
    var maxLon = widget.points.first.lon;
    for (final p in widget.points.skip(1)) {
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lon < minLon) minLon = p.lon;
      if (p.lon > maxLon) maxLon = p.lon;
    }
    if ((maxLat - minLat).abs() < 0.001) {
      minLat -= 0.002;
      maxLat += 0.002;
    }
    if ((maxLon - minLon).abs() < 0.001) {
      minLon -= 0.002;
      maxLon += 0.002;
    }

    try {
      final bounds = mbx.CoordinateBounds(
        southwest: mbx.Point(coordinates: mbx.Position(minLon, minLat)),
        northeast: mbx.Point(coordinates: mbx.Position(maxLon, maxLat)),
        infiniteBounds: false,
      );
      final camera = await map.cameraForCoordinateBounds(
        bounds,
        mbx.MbxEdgeInsets(
          top: 32,
          left: 28,
          bottom: widget.hideMapWatermark ? 96 : 32,
          right: 28,
        ),
        widget.initialBearingDeg,
        widget.initialPitchDeg,
        15.8,
        null,
      );
      if (!mounted) return;
      if (animate) {
        await map.flyTo(camera, mbx.MapAnimationOptions(duration: 450));
      } else {
        await map.setCamera(camera);
      }
    } catch (_) {}
  }

  Future<void> _toggleStyle() async {
    final map = _map;
    if (map == null) return;
    final nextSat = !_isSatellite;
    setState(() {
      _isSatellite = nextSat;
      _layersAdded = false;
      _styleReady = false;
    });
    try {
      await map.loadStyleURI(
        nextSat ? mbx.MapboxStyles.SATELLITE_STREETS : mbx.MapboxStyles.OUTDOORS,
      );
    } catch (_) {}
  }

  mbx.CameraViewportState? _initialViewport() {
    if (widget.points.isEmpty) return null;
    var minLat = widget.points.first.lat;
    var maxLat = widget.points.first.lat;
    var minLon = widget.points.first.lon;
    var maxLon = widget.points.first.lon;
    for (final p in widget.points.skip(1)) {
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lon < minLon) minLon = p.lon;
      if (p.lon > maxLon) maxLon = p.lon;
    }
    final centerLat = (minLat + maxLat) * 0.5;
    final centerLon = (minLon + maxLon) * 0.5;
    final spanDeg = math.max((maxLat - minLat).abs(), (maxLon - minLon).abs());
    final double zoom;
    if (spanDeg < 0.002) {
      zoom = 15.0;
    } else {
      zoom = (13.8 - math.log(spanDeg / 0.025) / math.ln2).clamp(10.5, 15.6);
    }
    return mbx.CameraViewportState(
      center: mbx.Point(coordinates: mbx.Position(centerLon, centerLat)),
      zoom: zoom,
      bearing: widget.initialBearingDeg,
      pitch: widget.initialPitchDeg,
    );
  }

  Widget _buildFallbackTerrain() {
    if (widget.points.isNotEmpty) {
      final view = ClipRect(
        child: ColoredBox(
          color: const Color(0xFF0A1220),
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0012)
              ..rotateX(-0.34)
              ..multiply(Matrix4.diagonal3Values(1.22, 1.22, 1.0)),
            child: HistoryRouteTilePreview(
              points: widget.points,
              isSatellite: true,
              showEndpoints: widget.showEndpoints,
            ),
          ),
        ),
      );
      if (widget.height != null) {
        return SizedBox(
          height: widget.height,
          width: double.infinity,
          child: view,
        );
      }
      return view;
    }

    final terrainPts = widget.points.length >= 2
        ? TerrainRoutePoint.fromGeoCoordinates(
            widget.points
                .map(
                  (p) => (lat: p.lat, lng: p.lon, eleMeters: p.altitudeM),
                )
                .toList(growable: false),
          )
        : null;
    final body = MountainTerrain3DView(
      mountainSeed: widget.fallbackMountainSeed,
      recordedRoutePoints: terrainPts,
      height: widget.height ?? 240.0,
      terrainBaseColor: const Color(0xFF1F2A3C),
      terrainPeakColor: const Color(0xFF38BDF8),
      routeColor: widget.routeColor,
      showEndpoints: widget.showEndpoints,
      interactive: widget.interactive,
    );
    if (widget.height != null) return body;
    return LayoutBuilder(
      builder: (context, constraints) {
        final h = constraints.maxHeight.isFinite && constraints.maxHeight > 0
            ? constraints.maxHeight
            : 220.0;
        return MountainTerrain3DView(
          mountainSeed: widget.fallbackMountainSeed,
          recordedRoutePoints: terrainPts,
          height: h,
          terrainBaseColor: const Color(0xFF1F2A3C),
          terrainPeakColor: const Color(0xFF38BDF8),
          routeColor: widget.routeColor,
          showEndpoints: widget.showEndpoints,
          interactive: widget.interactive,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_canUseMapbox) {
      return _buildFallbackTerrain();
    }

    mbx.MapboxOptions.setAccessToken(_token);
    final mapWidget = mbx.MapWidget(
      viewport: _initialViewport(),
      styleUri: _isSatellite
          ? mbx.MapboxStyles.SATELLITE_STREETS
          : mbx.MapboxStyles.OUTDOORS,
      textureView: true,
      gestureRecognizers: widget.interactive
          ? const <Factory<OneSequenceGestureRecognizer>>{
              Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
            }
          : null,
      onMapCreated: _onMapCreated,
      onStyleLoadedListener: (_) => unawaited(_onStyleLoaded()),
      onMapLoadErrorListener: (_) {},
    );
    final Widget mapChild = Stack(
      fit: StackFit.expand,
      children: <Widget>[
        if (widget.hideMapWatermark)
          ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  bottom: -_watermarkBleedDp,
                  child: mapWidget,
                ),
              ],
            ),
          )
        else
          mapWidget,
        if (widget.showControls)
          Positioned(
            right: 10,
            top: 10,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _CompactMapChipButton(
                  icon: LucideIcons.layers,
                  tooltip: _isSatellite ? 'Peta Topo' : 'Peta Satelit',
                  onTap: () => unawaited(_toggleStyle()),
                ),
                const SizedBox(height: 6),
                _CompactMapChipButton(
                  icon: LucideIcons.rotateCcw,
                  tooltip: 'Reset sudut 3D',
                  onTap: () => unawaited(_fitCamera3D(animate: true)),
                ),
              ],
            ),
          ),
      ],
    );

    if (widget.height != null) {
      return SizedBox(
        height: widget.height,
        width: double.infinity,
        child: mapChild,
      );
    }
    return mapChild;
  }
}

class _CompactMapChipButton extends StatelessWidget {
  const _CompactMapChipButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: const Color(0xBD0F172A),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 36,
            height: 36,
            child: Center(
              child: Icon(icon, size: 16, color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}
