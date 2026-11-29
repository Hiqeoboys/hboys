import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:geo_utils/geo_utils.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../../core/ui/prism/mountain_terrain_3d_view.dart';
import '../../../tracking/domain/track_point.dart';
import '../../../trails/domain/guidance_state.dart';
import '../../../trails/domain/track_route.dart';

/// Snapshot kamera 3D MapLibre yang valid sebelum menutup mode 3D.
@immutable
class Trail3DCameraState {
  const Trail3DCameraState({
    required this.lat,
    required this.lng,
    required this.zoom,
    this.bearing = 0.0,
  });

  final double lat;
  final double lng;
  final double zoom;
  final double bearing;
}

/// Controller for synchronizing MapPage HUD buttons and live tracking data
/// into the active MapLibre GL JS + AWS Terrarium 3D terrain instance.
class TrailMapLibre3DController {
  _TrailMapLibre3DViewState? _state;

  Future<void> setStyle({required bool satellite}) =>
      _state?._setStyle(satellite) ?? Future<void>.value();

  Future<void> updateTrail(TrackRoute? route, {bool fitBounds = false}) =>
      _state?._updateTrail(route, fitBounds: fitBounds) ?? Future<void>.value();

  Future<void> updateUserLocation(TrackPoint? point) =>
      _state?._updateUserLocation(point) ?? Future<void>.value();

  Future<void> updateRecordedTrack(List<TrackPoint> points) =>
      _state?._updateRecordedTrack(points) ?? Future<void>.value();

  Future<void> updateGuidance(GuidanceState state, TrackPoint? userPoint) =>
      _state?._updateGuidance(state, userPoint) ?? Future<void>.value();

  Future<void> flyToUser(TrackPoint? point) =>
      _state?._flyToUser(point) ?? Future<void>.value();

  Future<void> fitTrail() => _state?._fitTrail() ?? Future<void>.value();

  Future<void> resetNorth() => _state?._resetNorth() ?? Future<void>.value();

  Future<Trail3DCameraState?> readCameraState() =>
      _state?._readCameraState() ?? Future<Trail3DCameraState?>.value(null);

  Future<void> destroyMap() => _state?._destroyMap() ?? Future<void>.value();
}

/// Real 3D mountain terrain view powered by MapLibre GL JS v4+ and AWS Terrarium
/// raster-dem tiles (`exaggeration: 1.6`, hillshade, sky, GPX markers, live GPS).
class TrailMapLibre3DView extends StatefulWidget {
  const TrailMapLibre3DView({
    super.key,
    required this.controller,
    required this.route,
    required this.recordedTrack,
    required this.userPoint,
    required this.isSatellite,
    required this.initialBearingDeg,
    this.initialCenterLat,
    this.initialCenterLon,
    this.initialZoom,
    this.guidanceState,
    this.fallbackMountainSeed = 3145,
    this.onBearingChanged,
    this.onUserPan,
    this.onOfflineChanged,
  });

  final TrailMapLibre3DController controller;
  final TrackRoute? route;
  final List<TrackPoint> recordedTrack;
  final TrackPoint? userPoint;
  final bool isSatellite;
  final double initialBearingDeg;
  final double? initialCenterLat;
  final double? initialCenterLon;
  final double? initialZoom;
  final GuidanceState? guidanceState;
  final int fallbackMountainSeed;
  final ValueChanged<double>? onBearingChanged;
  final VoidCallback? onUserPan;
  final ValueChanged<bool>? onOfflineChanged;

  @override
  State<TrailMapLibre3DView> createState() => _TrailMapLibre3DViewState();
}

class _TrailMapLibre3DViewState extends State<TrailMapLibre3DView> {
  static const int _maxTrailPoints = 1800;

  WebViewController? _webController;
  bool _pageLoaded = false;
  bool _mapInitialized = false;
  bool _lastIsDark = true;
  bool _destroyed = false;
  Trail3DCameraState? _lastCamera;

  bool get _canRunWebView =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS) &&
      WebViewPlatform.instance != null;

  @override
  void initState() {
    super.initState();
    widget.controller._state = this;
    if (_canRunWebView) {
      _initWebView();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isDark = HiqeoPrismTheme.of(context).isDark;
    if (isDark != _lastIsDark) {
      _lastIsDark = isDark;
      final ctrl = _webController;
      if (ctrl != null) {
        unawaited(
          ctrl.setBackgroundColor(
            isDark ? const Color(0xFF0E1624) : const Color(0xFFE8EEF5),
          ),
        );
        if (_pageLoaded && _mapInitialized) {
          unawaited(
            _safeRunJs(
              "window.setTheme && window.setTheme('${isDark ? 'dark' : 'light'}');",
            ),
          );
        }
      }
    }
  }

  @override
  void didUpdateWidget(covariant TrailMapLibre3DView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      if (oldWidget.controller._state == this) {
        oldWidget.controller._state = null;
      }
      widget.controller._state = this;
    }
  }

  void _initWebView() {
    final ctrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0E1624))
      ..addJavaScriptChannel(
        'HiqeoTrail3DBridge',
        onMessageReceived: _handleBridgeMessage,
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            _pageLoaded = true;
            if (!mounted || _destroyed) return;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && !_destroyed) {
                unawaited(_pushInitialConfig());
              }
            });
          },
        ),
      );
    _webController = ctrl;
    unawaited(ctrl.loadFlutterAsset('assets/maplibre/trail_3d_map.html'));
  }

  static Trail3DCameraState? _parseCameraMap(Object? decoded) {
    if (decoded is! Map) return null;
    final lat = (decoded['lat'] as num?)?.toDouble();
    final lng = (decoded['lng'] as num?)?.toDouble();
    final zoom = (decoded['zoom'] as num?)?.toDouble();
    final bearing = (decoded['bearing'] as num?)?.toDouble() ?? 0.0;
    if (lat == null || lng == null || !lat.isFinite || !lng.isFinite) {
      return null;
    }
    if (lat.abs() > 90.0 || lng.abs() > 180.0) return null;
    if (lat == 0.0 && lng == 0.0) return null;
    final safeZoom =
        (zoom != null && zoom.isFinite) ? zoom.clamp(4.0, 18.0).toDouble() : 13.4;
    final safeBearing = bearing.isFinite ? bearing : 0.0;
    return Trail3DCameraState(
      lat: lat,
      lng: lng,
      zoom: safeZoom,
      bearing: safeBearing,
    );
  }

  void _handleBridgeMessage(JavaScriptMessage msg) {
    if (!mounted || _destroyed) return;
    try {
      final decoded = jsonDecode(msg.message);
      if (decoded is! Map) return;
      switch (decoded['type']?.toString()) {
        case 'bearing':
          final raw = decoded['value'];
          if (raw is num && raw.isFinite) {
            widget.onBearingChanged?.call(raw.toDouble());
          }
        case 'camera':
          final parsed = _parseCameraMap(decoded);
          if (parsed != null) {
            _lastCamera = parsed;
          }
        case 'offline':
          widget.onOfflineChanged?.call(decoded['value'] == true);
        case 'userPan':
          widget.onUserPan?.call();
      }
    } catch (_) {}
  }

  List<List<double>> _sampleTrailCoords(TrackRoute? route) {
    final pts = route?.simplifiedPoints ?? const <TrackRoutePoint>[];
    if (pts.isEmpty) return const <List<double>>[];
    if (pts.length <= _maxTrailPoints) {
      return pts
          .where((p) => p.lat.isFinite && p.lon.isFinite)
          .map((p) => <double>[p.lon, p.lat])
          .toList(growable: false);
    }
    final step = (pts.length - 1) / (_maxTrailPoints - 1);
    final sampled = <List<double>>[];
    for (var i = 0; i < _maxTrailPoints - 1; i++) {
      final p = pts[(i * step).round()];
      if (p.lat.isFinite && p.lon.isFinite) {
        sampled.add(<double>[p.lon, p.lat]);
      }
    }
    final last = pts.last;
    if (last.lat.isFinite && last.lon.isFinite) {
      sampled.add(<double>[last.lon, last.lat]);
    }
    return sampled;
  }

  List<Map<String, Object?>> _serializeWaypoints(TrackRoute? route) {
    if (route == null || route.waypoints.isEmpty) {
      return const <Map<String, Object?>>[];
    }
    final startPos = route.startPoint?.position;
    final endPos = route.endPoint?.position;
    return route.waypoints
        .where((w) {
          if (!w.lat.isFinite || !w.lon.isFinite || w.name.trim().isEmpty) {
            return false;
          }
          if (startPos != null && distanceMeters(w.position, startPos) < 45) {
            return false;
          }
          if (endPos != null && distanceMeters(w.position, endPos) < 45) {
            return false;
          }
          return true;
        })
        .map(
          (w) => <String, Object?>{
            'name': w.name.trim(),
            'lat': w.lat,
            'lon': w.lon,
          },
        )
        .toList(growable: false);
  }

  List<double>? _pointCoord(TrackRoutePoint? pt) {
    if (pt == null || !pt.lat.isFinite || !pt.lon.isFinite) return null;
    return <double>[pt.lon, pt.lat];
  }

  List<double>? _userCoord(TrackPoint? pt) {
    if (pt == null || !pt.lat.isFinite || !pt.lon.isFinite) return null;
    return <double>[pt.lon, pt.lat];
  }

  List<List<double>> _trackCoords(List<TrackPoint> points) {
    if (points.length < 2) return const <List<double>>[];
    final step = math.max(1, points.length ~/ 600);
    final out = <List<double>>[];
    for (var i = 0; i < points.length; i += step) {
      final p = points[i];
      if (p.lat.isFinite && p.lon.isFinite) {
        out.add(<double>[p.lon, p.lat]);
      }
    }
    final last = points.last;
    if (last.lat.isFinite && last.lon.isFinite) {
      out.add(<double>[last.lon, last.lat]);
    }
    return out;
  }

  Future<void> _pushInitialConfig() async {
    if (_destroyed || !_pageLoaded || _mapInitialized || _webController == null) {
      return;
    }
    _mapInitialized = true;
    final route = widget.route;
    final initialCenter = (widget.initialCenterLat != null &&
            widget.initialCenterLon != null &&
            widget.initialCenterLat!.isFinite &&
            widget.initialCenterLon!.isFinite)
        ? <double>[widget.initialCenterLon!, widget.initialCenterLat!]
        : null;

    final config = <String, Object?>{
      'theme': _lastIsDark ? 'dark' : 'light',
      'isSatellite': widget.isSatellite,
      'initialBearing': widget.initialBearingDeg,
      if (initialCenter != null) 'initialCenter': initialCenter,
      if (widget.initialZoom != null && widget.initialZoom!.isFinite)
        'initialZoom': widget.initialZoom,
      'trailCoords': _sampleTrailCoords(route),
      'basecamp': _pointCoord(route?.startPoint),
      'summit': _pointCoord(route?.endPoint),
      'waypoints': _serializeWaypoints(route),
      'recordedTrack': _trackCoords(widget.recordedTrack),
      'userLocation': _userCoord(widget.userPoint),
    };
    await _safeRunJs(
      'window.initTrail3DMap && window.initTrail3DMap(${jsonEncode(config)});',
    );
    if (widget.guidanceState != null) {
      unawaited(_updateGuidance(widget.guidanceState!, widget.userPoint));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_destroyed && mounted) {
        unawaited(_safeRunJs('window.resizeTrailMap && window.resizeTrailMap();'));
      }
    });
  }

  Future<void> _setStyle(bool satellite) async {
    if (_destroyed || !_mapInitialized) return;
    final style = satellite ? 'satellite' : 'default';
    await _safeRunJs("window.setTrailStyle && window.setTrailStyle('$style');");
  }

  Future<void> _updateTrail(TrackRoute? route, {bool fitBounds = false}) async {
    if (_destroyed || !_mapInitialized) return;
    final payload = jsonEncode(<String, Object?>{
      'trailCoords': _sampleTrailCoords(route),
      'basecamp': _pointCoord(route?.startPoint),
      'summit': _pointCoord(route?.endPoint),
      'waypoints': _serializeWaypoints(route),
      'fitBounds': fitBounds,
    });
    await _safeRunJs(
      'window.updateTrailData && window.updateTrailData($payload);',
    );
  }

  Future<void> _updateUserLocation(TrackPoint? pt) async {
    if (_destroyed || !_mapInitialized) return;
    if (pt == null || !pt.lat.isFinite || !pt.lon.isFinite) {
      await _safeRunJs('window.updateUserLocation && window.updateUserLocation(null, null);');
      return;
    }
    await _safeRunJs(
      'window.updateUserLocation && window.updateUserLocation(${pt.lat}, ${pt.lon});',
    );
  }

  Future<void> _updateRecordedTrack(List<TrackPoint> points) async {
    if (_destroyed || !_mapInitialized) return;
    final payload = jsonEncode(_trackCoords(points));
    await _safeRunJs(
      'window.updateRecordedTrack && window.updateRecordedTrack($payload);',
    );
  }

  Future<void> _updateGuidance(GuidanceState state, TrackPoint? userPoint) async {
    if (_destroyed || !_mapInitialized) return;
    List<List<double>> guidePath = const <List<double>>[];
    List<List<double>> straightPath = const <List<double>>[];
    List<double>? target;

    if (state is GuidanceFollowingTrail) {
      guidePath = state.guidePath
          .map((p) => <double>[p.lon, p.lat])
          .toList(growable: false);
      target = <double>[state.targetPoint.lon, state.targetPoint.lat];
    } else if (state is GuidanceStraightLine) {
      straightPath = <List<double>>[
        if (userPoint != null) <double>[userPoint.lon, userPoint.lat],
        <double>[state.targetPoint.lon, state.targetPoint.lat],
      ];
      target = <double>[state.targetPoint.lon, state.targetPoint.lat];
    }

    final payload = jsonEncode(<String, Object?>{
      'guidePath': guidePath,
      'straightPath': straightPath,
      'target': target,
    });
    await _safeRunJs(
      'window.updateGuidanceOverlay && window.updateGuidanceOverlay($payload);',
    );
  }

  Future<void> _flyToUser(TrackPoint? pt) async {
    if (_destroyed || !_mapInitialized) return;
    if (pt == null || !pt.lat.isFinite || !pt.lon.isFinite) {
      await _fitTrail();
      return;
    }
    await _safeRunJs(
      'window.flyToUser && window.flyToUser(${pt.lat}, ${pt.lon});',
    );
  }

  Future<void> _fitTrail() async {
    if (_destroyed || !_mapInitialized) return;
    await _safeRunJs('window.fitTrail && window.fitTrail();');
  }

  Future<void> _resetNorth() async {
    if (_destroyed || !_mapInitialized) return;
    await _safeRunJs('window.resetNorth && window.resetNorth();');
  }

  Future<Trail3DCameraState?> _readCameraState() async {
    final ctrl = _webController;
    if (ctrl != null && !_destroyed && _mapInitialized) {
      try {
        final rawResult = await ctrl
            .runJavaScriptReturningResult(
              'JSON.stringify(window.getTrailCameraState ? window.getTrailCameraState() : null)',
            )
            .timeout(const Duration(milliseconds: 500));
        Object? decoded = rawResult;
        if (decoded is String) {
          final trimmed = decoded.trim();
          if (trimmed.isNotEmpty && trimmed != 'null') {
            decoded = jsonDecode(trimmed);
            if (decoded is String) {
              final inner = decoded.trim();
              decoded = (inner.isEmpty || inner == 'null') ? null : jsonDecode(inner);
            }
          } else {
            decoded = null;
          }
        }
        final parsed = _parseCameraMap(decoded);
        if (parsed != null) {
          _lastCamera = parsed;
          return parsed;
        }
      } catch (_) {}
    }
    return _lastCamera;
  }

  Future<void> _destroyMap() async {
    if (_destroyed) return;
    _destroyed = true;
    final ctrl = _webController;
    _webController = null;
    if (ctrl == null) return;
    try {
      await ctrl.runJavaScript(
        'window.destroyTrailMap && window.destroyTrailMap();',
      );
    } catch (_) {}
    try {
      await ctrl.loadHtmlString(
        '<!DOCTYPE html><html><body style="margin:0;background:#080B12"></body></html>',
      );
    } catch (_) {}
  }

  Future<void> _safeRunJs(String script) async {
    final ctrl = _webController;
    if (ctrl == null || _destroyed) return;
    try {
      await ctrl.runJavaScript(script);
    } catch (_) {}
  }

  @override
  void dispose() {
    if (widget.controller._state == this) {
      widget.controller._state = null;
    }
    unawaited(_destroyMap());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_canRunWebView || _webController == null) {
      final pts = widget.route?.points ?? const <TrackRoutePoint>[];
      final step = math.max(1, pts.length ~/ 60);
      final sampled = <({double lat, double lng, double? eleMeters})>[];
      for (var i = 0; i < pts.length; i += step) {
        final p = pts[i];
        sampled.add((lat: p.lat, lng: p.lon, eleMeters: p.ele));
      }
      final routePts = TerrainRoutePoint.fromGeoCoordinates(sampled);
      return DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[Color(0xFF0A101B), Color(0xFF141D2D)],
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 74, 20, 220),
            child: Center(
              child: MountainTerrain3DView(
                mountainSeed: widget.fallbackMountainSeed,
                recordedRoutePoints: routePts.length >= 2 ? routePts : null,
                height: 280,
                terrainBaseColor: const Color(0xFF1E293B),
                terrainPeakColor: const Color(0xFF2DD4BF),
                routeColor: const Color(0xFFF59E0B),
              ),
            ),
          ),
        ),
      );
    }

    final isDark = HiqeoPrismTheme.of(context).isDark;
    final recognizers = <Factory<OneSequenceGestureRecognizer>>{
      Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer()),
    };

    final Widget webWidget;
    if (defaultTargetPlatform == TargetPlatform.android &&
        _webController!.platform is AndroidWebViewController) {
      webWidget = WebViewWidget.fromPlatformCreationParams(
        params: AndroidWebViewWidgetCreationParams(
          controller: _webController!.platform,
          displayWithHybridComposition: true,
          gestureRecognizers: recognizers,
        ),
      );
    } else {
      webWidget = WebViewWidget(
        controller: _webController!,
        gestureRecognizers: recognizers,
      );
    }

    return ColoredBox(
      color: isDark ? const Color(0xFF0E1624) : const Color(0xFFE8EEF5),
      child: webWidget,
    );
  }
}
