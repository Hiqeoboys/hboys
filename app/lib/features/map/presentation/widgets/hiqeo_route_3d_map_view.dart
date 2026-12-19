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
import '../../../../infrastructure/map/mapbox_style_cleaner.dart';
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
    this.initial3D = true,
    this.allow3D = true,
    this.keepAlive = false,
    this.show2D3DToggle = false,
    this.showStyleLabelToggle = false,
    this.showResetButton = true,
    this.isJogging = false,
    this.activePoint,
    this.activeProgress,
    this.highlightStartIndex,
    this.highlightEndIndex,
    this.onFullscreenTap,
    this.onStyleChanged,
    this.on3DChanged,
    this.onOfflineChanged,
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
  final bool initial3D;
  final bool allow3D;
  final bool keepAlive;
  final bool show2D3DToggle;
  final bool showStyleLabelToggle;
  final bool showResetButton;
  final bool isJogging;
  final KartuGeoPoint? activePoint;
  final double? activeProgress;
  final int? highlightStartIndex;
  final int? highlightEndIndex;
  final VoidCallback? onFullscreenTap;
  final ValueChanged<bool>? onStyleChanged;
  final ValueChanged<bool>? on3DChanged;
  final ValueChanged<bool>? onOfflineChanged;
  final double initialPitchDeg;
  final double initialBearingDeg;
  final int fallbackMountainSeed;
  final Color routeColor;

  @override
  State<HiqeoRoute3DMapView> createState() => HiqeoRoute3DMapViewState();
}

class HiqeoRoute3DMapViewState extends State<HiqeoRoute3DMapView>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => widget.keepAlive;

  static const String _demSourceId = 'hiqeo-route-3d-dem-src';
  static const String _routeSourceId = 'hiqeo-route-3d-line-src';
  static const String _highlightSourceId = 'hiqeo-route-3d-hl-src';
  static const String _startSourceId = 'hiqeo-route-3d-start-src';
  static const String _endSourceId = 'hiqeo-route-3d-end-src';
  static const String _cursorSourceId = 'hiqeo-route-3d-cursor-src';
  static const double _watermarkBleedDp = 44.0;

  mbx.MapboxMap? _map;
  late bool _isSatellite;
  late bool _is3D;
  bool _styleReady = false;
  bool _layersAdded = false;
  bool _mapFailed = false;

  bool get isSatellite => _isSatellite;
  bool get is3D => _is3D;

  double get _effectivePitchDeg =>
      (widget.allow3D && _is3D) ? widget.initialPitchDeg : 0.0;
  double get _effectiveBearingDeg =>
      (widget.allow3D && _is3D) ? widget.initialBearingDeg : 0.0;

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
    _is3D = widget.allow3D && widget.initial3D;
    if (_token.isNotEmpty) {
      try {
        mbx.MapboxOptions.setAccessToken(_token);
      } catch (_) {}
    }
  }

  @override
  void didUpdateWidget(covariant HiqeoRoute3DMapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.keepAlive != widget.keepAlive) {
      updateKeepAlive();
    }
    if (!widget.allow3D && _is3D) {
      _is3D = false;
      final map = _map;
      if (map != null) {
        unawaited(_applyGestureAndPitchLock(map));
        unawaited(map.removeStyleTerrain().catchError((Object _) {}));
        unawaited(_fitCamera3D(animate: false));
      }
    }
    if (oldWidget.initialSatellite != widget.initialSatellite &&
        _isSatellite != widget.initialSatellite) {
      unawaited(
        _applyStyleSwitch(widget.initialSatellite, notifyParent: false),
      );
    }
    if (oldWidget.points != widget.points && _styleReady && _map != null) {
      unawaited(_syncRouteDataAndCamera());
    }
    if ((oldWidget.highlightStartIndex != widget.highlightStartIndex ||
            oldWidget.highlightEndIndex != widget.highlightEndIndex) &&
        _styleReady &&
        _map != null) {
      unawaited(_syncHighlightSegment());
    }
    if (oldWidget.activePoint != widget.activePoint &&
        _styleReady &&
        _map != null) {
      unawaited(_syncCursorPoint());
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

  Future<void> _applyGestureAndPitchLock(mbx.MapboxMap map) async {
    final allowPitch = widget.interactive && widget.allow3D && _is3D;
    await Future.wait<void>(<Future<void>>[
      map.gestures
          .updateSettings(
            mbx.GesturesSettings(
              rotateEnabled: widget.interactive,
              pinchToZoomEnabled: widget.interactive,
              scrollEnabled: widget.interactive,
              pitchEnabled: allowPitch,
              simultaneousRotateAndPinchToZoomEnabled: widget.interactive,
              doubleTapToZoomInEnabled: widget.interactive,
              quickZoomEnabled: widget.interactive,
            ),
          )
          .catchError((Object _) {}),
      if (!widget.allow3D)
        map
            .setBounds(mbx.CameraBoundsOptions(minPitch: 0.0, maxPitch: 0.0))
            .catchError((Object _) {}),
    ]);
  }

  void _onMapCreated(mbx.MapboxMap map) {
    _map = map;
    try {
      mbx.MapboxOptions.setAccessToken(_token);
    } catch (_) {}

    unawaited(_applyGestureAndPitchLock(map));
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
    unawaited(_checkAlreadyLoadedStyle(map));
  }

  Future<void> _checkAlreadyLoadedStyle(mbx.MapboxMap map) async {
    try {
      final loaded = await map.isStyleLoaded();
      if (loaded && mounted && _map == map && !_layersAdded) {
        await _onStyleLoaded();
      }
    } catch (_) {}
  }

  Future<void> _onStyleLoaded() async {
    final map = _map;
    if (map == null || !mounted || _layersAdded) return;
    _layersAdded = true;
    try {
      await _applyWatermarkSettings(map);
      await _applyGestureAndPitchLock(map);
      await hideMapboxDefaultPoiAndLabelLayers(map);
      if (widget.allow3D && _is3D) {
        await _installTerrain(map);
      } else {
        await map.removeStyleTerrain().catchError((Object _) {});
      }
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

  bool get _hasHighlightRange =>
      widget.highlightStartIndex != null &&
      widget.highlightEndIndex != null &&
      widget.points.length >= 2 &&
      widget.highlightEndIndex! > widget.highlightStartIndex!;

  String _highlightGeoJson() {
    if (!_hasHighlightRange) {
      return '{"type":"FeatureCollection","features":[]}';
    }
    final start = widget.highlightStartIndex!.clamp(0, widget.points.length - 2);
    final end = widget.highlightEndIndex!.clamp(start + 1, widget.points.length - 1);
    final slice = widget.points
        .sublist(start, end + 1)
        .map((p) => LatLng(p.lat, p.lon))
        .toList(growable: false);
    return latLngsToGeoJsonLine(slice);
  }

  Future<void> _installRouteLayers(mbx.MapboxMap map) async {
    final latLngs =
        widget.points.map((p) => LatLng(p.lat, p.lon)).toList(growable: false);
    final hasHl = _hasHighlightRange;
    await map.addSource(
      mbx.GeoJsonSource(
        id: _routeSourceId,
        data: latLngsToGeoJsonLine(latLngs),
      ),
    );
    await map.addSource(
      mbx.GeoJsonSource(
        id: _highlightSourceId,
        data: _highlightGeoJson(),
      ),
    );
    await map.addLayer(
      mbx.LineLayer(
        id: 'hiqeo-route-3d-casing',
        sourceId: _routeSourceId,
        lineColor: const Color(0xCC06101C).toARGB32(),
        lineWidth: 7.0,
        lineOpacity: hasHl ? 0.35 : 1.0,
        lineCap: mbx.LineCap.ROUND,
        lineJoin: mbx.LineJoin.ROUND,
      ),
    );
    await map.addLayer(
      mbx.LineLayer(
        id: 'hiqeo-route-3d-line',
        sourceId: _routeSourceId,
        lineColor: hasHl
            ? const Color(0xFF94A3B8).toARGB32()
            : widget.routeColor.toARGB32(),
        lineWidth: hasHl ? 2.6 : 3.8,
        lineOpacity: hasHl ? 0.45 : 1.0,
        lineCap: mbx.LineCap.ROUND,
        lineJoin: mbx.LineJoin.ROUND,
      ),
    );
    await map.addLayer(
      mbx.LineLayer(
        id: 'hiqeo-route-3d-highlight-line',
        sourceId: _highlightSourceId,
        lineColor: widget.routeColor.toARGB32(),
        lineWidth: 4.4,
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

    await map.addSource(
      mbx.GeoJsonSource(
        id: _cursorSourceId,
        data: _cursorGeoJson(widget.activePoint),
      ),
    );
    await map.addLayer(
      mbx.CircleLayer(
        id: 'hiqeo-route-3d-cursor-halo',
        sourceId: _cursorSourceId,
        circleColor: widget.routeColor.withValues(alpha: 0.28).toARGB32(),
        circleRadius: 13.0,
      ),
    );
    await map.addLayer(
      mbx.CircleLayer(
        id: 'hiqeo-route-3d-cursor-core',
        sourceId: _cursorSourceId,
        circleColor: widget.routeColor.toARGB32(),
        circleRadius: 6.5,
        circleStrokeColor: Colors.white.toARGB32(),
        circleStrokeWidth: 2.5,
      ),
    );
  }

  String _cursorGeoJson(KartuGeoPoint? pt) {
    if (pt == null) {
      return '{"type":"FeatureCollection","features":[]}';
    }
    return latLngToGeoJsonPoint(LatLng(pt.lat, pt.lon));
  }

  Future<void> _syncCursorPoint() async {
    final map = _map;
    if (map == null || !_styleReady) return;
    try {
      await map.setStyleSourceProperty(
        _cursorSourceId,
        'data',
        _cursorGeoJson(widget.activePoint),
      );
    } catch (_) {}
  }

  Future<void> _syncHighlightSegment() async {
    final map = _map;
    if (map == null || !_styleReady) return;
    final hasHl = _hasHighlightRange;
    try {
      await map.setStyleSourceProperty(
        _highlightSourceId,
        'data',
        _highlightGeoJson(),
      );
      await map.setStyleLayerProperty(
        'hiqeo-route-3d-casing',
        'line-opacity',
        hasHl ? 0.35 : 1.0,
      );
      await map.setStyleLayerProperty(
        'hiqeo-route-3d-line',
        'line-opacity',
        hasHl ? 0.45 : 1.0,
      );
      await map.setStyleLayerProperty(
        'hiqeo-route-3d-line',
        'line-width',
        hasHl ? 2.6 : 3.8,
      );
      final hex = hasHl
          ? '#94A3B8'
          : '#${(widget.routeColor.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
      await map.setStyleLayerProperty(
        'hiqeo-route-3d-line',
        'line-color',
        hex,
      );
    } catch (_) {}
  }

  Future<void> setSatellite(bool satellite) async {
    if (_isSatellite == satellite) return;
    await _applyStyleSwitch(satellite, notifyParent: true);
  }

  Future<void> set3DMode(bool enable3D) async {
    if (!widget.allow3D) return;
    if (_is3D == enable3D) return;
    setState(() => _is3D = enable3D);
    widget.on3DChanged?.call(enable3D);
    final map = _map;
    if (map != null && _styleReady) {
      await _applyGestureAndPitchLock(map);
      if (enable3D) {
        await _installTerrain(map);
      } else {
        await map.removeStyleTerrain().catchError((Object _) {});
      }
    }
    await _fitCamera3D(animate: true);
  }

  Future<void> resetCamera() => _fitCamera3D(animate: true);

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
        _effectiveBearingDeg,
        _effectivePitchDeg,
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

  Future<void> _applyStyleSwitch(
    bool nextSat, {
    required bool notifyParent,
  }) async {
    setState(() {
      _isSatellite = nextSat;
      if (_map != null) {
        _layersAdded = false;
        _styleReady = false;
      }
    });
    if (notifyParent) {
      widget.onStyleChanged?.call(nextSat);
    }
    final map = _map;
    if (map == null) return;
    try {
      await map.loadStyleURI(
        nextSat ? mbx.MapboxStyles.SATELLITE_STREETS : mbx.MapboxStyles.OUTDOORS,
      );
    } catch (_) {}
  }

  Future<void> _toggleStyle() =>
      _applyStyleSwitch(!_isSatellite, notifyParent: true);

  Future<void> _toggle3D() => set3DMode(!_is3D);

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
      bearing: _effectiveBearingDeg,
      pitch: _effectivePitchDeg,
    );
  }

  Widget _buildOverlayControls() {
    return Stack(
      children: <Widget>[
        if (widget.showControls)
          Positioned(
            right: 10,
            top: 10,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                if (widget.showStyleLabelToggle)
                  _MapPillToggleButton(
                    key: const ValueKey<String>('mapbox-style-toggle'),
                    icon: LucideIcons.layers,
                    label: _isSatellite ? 'Satelit' : 'Default',
                    tooltip: _isSatellite
                        ? 'Beralih ke peta default'
                        : 'Beralih ke peta satelit',
                    onTap: () => unawaited(_toggleStyle()),
                  )
                else
                  _CompactMapChipButton(
                    key: const ValueKey<String>('mapbox-style-toggle'),
                    icon: LucideIcons.layers,
                    tooltip: _isSatellite ? 'Peta Default' : 'Peta Satelit',
                    onTap: () => unawaited(_toggleStyle()),
                  ),
                if (widget.allow3D && widget.show2D3DToggle) ...<Widget>[
                  const SizedBox(height: 6),
                  _MapPillToggleButton(
                    key: const ValueKey<String>('mapbox-2d3d-toggle'),
                    icon: _is3D ? LucideIcons.box : LucideIcons.map,
                    label: _is3D ? '3D' : '2D',
                    tooltip: _is3D ? 'Beralih ke tampilan 2D' : 'Beralih ke 3D',
                    onTap: () => unawaited(_toggle3D()),
                  ),
                ],
                if (widget.showResetButton && !widget.showStyleLabelToggle) ...<Widget>[
                  const SizedBox(height: 6),
                  _CompactMapChipButton(
                    icon: LucideIcons.rotateCcw,
                    tooltip: 'Reset sudut peta',
                    onTap: () => unawaited(_fitCamera3D(animate: true)),
                  ),
                ],
              ],
            ),
          ),
        if (widget.onFullscreenTap != null)
          Positioned(
            right: 10,
            bottom: 10,
            child: _MapPillToggleButton(
              key: const ValueKey<String>('mapbox-fullscreen-btn'),
              icon: LucideIcons.maximize2,
              label: 'Layar penuh',
              tooltip: 'Buka peta layar penuh',
              onTap: widget.onFullscreenTap!,
            ),
          ),
      ],
    );
  }

  Widget _buildFallbackTerrain() {
    Widget content;
    if (widget.points.isNotEmpty) {
      final preview = HistoryRouteTilePreview(
        points: widget.points,
        isJogging: widget.isJogging,
        isSatellite: _isSatellite,
        showEndpoints: widget.showEndpoints,
        activePoint: widget.activePoint,
        activeProgress: widget.activeProgress,
        highlightStartIndex: widget.highlightStartIndex,
        highlightEndIndex: widget.highlightEndIndex,
        onOfflineChanged: widget.onOfflineChanged,
      );
      content = ClipRect(
        child: ColoredBox(
          color: const Color(0xFF0A1220),
          child: _is3D
              ? Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.0012)
                    ..rotateX(-0.32)
                    ..multiply(Matrix4.diagonal3Values(1.20, 1.20, 1.0)),
                  child: preview,
                )
              : preview,
        ),
      );
    } else {
      final body = MountainTerrain3DView(
        mountainSeed: widget.fallbackMountainSeed,
        recordedRoutePoints: null,
        height: widget.height ?? 240.0,
        terrainBaseColor: const Color(0xFF1F2A3C),
        terrainPeakColor: const Color(0xFF38BDF8),
        routeColor: widget.routeColor,
        showEndpoints: widget.showEndpoints,
        interactive: widget.interactive,
      );
      content = widget.height != null
          ? body
          : LayoutBuilder(
              builder: (context, constraints) {
                final h =
                    constraints.maxHeight.isFinite && constraints.maxHeight > 0
                        ? constraints.maxHeight
                        : 220.0;
                return MountainTerrain3DView(
                  mountainSeed: widget.fallbackMountainSeed,
                  recordedRoutePoints: null,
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

    final stacked = (widget.showControls || widget.onFullscreenTap != null)
        ? Stack(
            fit: StackFit.expand,
            children: <Widget>[
              content,
              _buildOverlayControls(),
            ],
          )
        : content;

    if (widget.height != null) {
      return SizedBox(
        height: widget.height,
        width: double.infinity,
        child: stacked,
      );
    }
    return stacked;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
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
        if (widget.showControls || widget.onFullscreenTap != null)
          _buildOverlayControls(),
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

class _MapPillToggleButton extends StatelessWidget {
  const _MapPillToggleButton({
    super.key,
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: const Color(0xCC0F172A),
        shape: StadiumBorder(
          side: BorderSide(color: Colors.white.withValues(alpha: 0.20)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 38, minWidth: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(icon, size: 14, color: Colors.white),
                  const SizedBox(width: 5),
                  Text(
                    label,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CompactMapChipButton extends StatelessWidget {
  const _CompactMapChipButton({
    super.key,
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
        color: const Color(0xCC0F172A),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Center(
              child: Icon(icon, size: 16, color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}
