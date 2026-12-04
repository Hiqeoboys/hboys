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
import 'map_liquid_glass.dart';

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

/// Antrean perintah JS sementara sampai `map.on('style.load')` / `'load'`
/// mengirim sinyal `'ready'` ke Flutter, agar gaya, jalur, waypoint, dan posisi
/// pengguna tidak pernah hilang karena race condition inisialisasi WebView.
class Trail3DCommandQueue {
  bool? _pendingSatelliteStyle;
  Map<String, Object?>? _pendingTrailPayload;
  List<List<double>>? _pendingRecordedTrack;
  bool _hasPendingUserLocation = false;
  TrackPoint? _pendingUserPoint;
  Map<String, Object?>? _pendingGuidancePayload;
  ({String action, TrackPoint? point})? _pendingCameraAction;

  bool get isEmpty =>
      _pendingSatelliteStyle == null &&
      _pendingTrailPayload == null &&
      _pendingRecordedTrack == null &&
      !_hasPendingUserLocation &&
      _pendingGuidancePayload == null &&
      _pendingCameraAction == null;

  void enqueueStyle(bool satellite) {
    _pendingSatelliteStyle = satellite;
  }

  void enqueueTrail(Map<String, Object?> payload) {
    _pendingTrailPayload = payload;
  }

  void enqueueRecordedTrack(List<List<double>> coords) {
    _pendingRecordedTrack = coords;
  }

  void enqueueUserLocation(TrackPoint? point) {
    _hasPendingUserLocation = true;
    _pendingUserPoint = point;
  }

  void enqueueGuidance(Map<String, Object?> payload) {
    _pendingGuidancePayload = payload;
  }

  void enqueueCameraAction(String action, {TrackPoint? point}) {
    _pendingCameraAction = (action: action, point: point);
  }

  void clear() {
    _pendingSatelliteStyle = null;
    _pendingTrailPayload = null;
    _pendingRecordedTrack = null;
    _hasPendingUserLocation = false;
    _pendingUserPoint = null;
    _pendingGuidancePayload = null;
    _pendingCameraAction = null;
  }

  /// Mengambil dan mengosongkan skrip JS tertunda dalam urutan deterministik:
  /// style -> trail + waypoints -> recordedTrack -> userLocation -> guidance -> camera.
  List<String> drainScripts() {
    final scripts = <String>[];
    if (_pendingSatelliteStyle != null) {
      final style = _pendingSatelliteStyle! ? 'satellite' : 'default';
      scripts.add("window.setTrailStyle && window.setTrailStyle('$style');");
    }
    if (_pendingTrailPayload != null) {
      scripts.add(
        'window.updateTrailData && window.updateTrailData(${jsonEncode(_pendingTrailPayload)});',
      );
    }
    if (_pendingRecordedTrack != null) {
      scripts.add(
        'window.updateRecordedTrack && window.updateRecordedTrack(${jsonEncode(_pendingRecordedTrack)});',
      );
    }
    if (_hasPendingUserLocation) {
      final pt = _pendingUserPoint;
      if (pt != null && pt.lat.isFinite && pt.lon.isFinite) {
        scripts.add(
          'window.updateUserLocation && window.updateUserLocation(${pt.lat}, ${pt.lon});',
        );
      } else {
        scripts.add(
          'window.updateUserLocation && window.updateUserLocation(null, null);',
        );
      }
    }
    if (_pendingGuidancePayload != null) {
      scripts.add(
        'window.updateGuidanceOverlay && window.updateGuidanceOverlay(${jsonEncode(_pendingGuidancePayload)});',
      );
    }
    if (_pendingCameraAction != null) {
      final cam = _pendingCameraAction!;
      switch (cam.action) {
        case 'flyToUser':
          final pt = cam.point;
          if (pt != null && pt.lat.isFinite && pt.lon.isFinite) {
            scripts.add('window.flyToUser && window.flyToUser(${pt.lat}, ${pt.lon});');
          } else {
            scripts.add('window.fitTrail && window.fitTrail();');
          }
        case 'fitTrail':
          scripts.add('window.fitTrail && window.fitTrail();');
        case 'resetNorth':
          scripts.add('window.resetNorth && window.resetNorth();');
      }
    }
    clear();
    return scripts;
  }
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

  static const int _maxTrailPoints = 1800;

  static List<List<double>> _sampleSegment(
    List<TrackRoutePoint> pts,
    int maxPoints,
  ) {
    if (pts.isEmpty) return const <List<double>>[];
    if (pts.length <= maxPoints) {
      return pts
          .where((p) => p.lat.isFinite && p.lon.isFinite)
          .map((p) => <double>[p.lon, p.lat])
          .toList(growable: false);
    }
    final step = (pts.length - 1) / (maxPoints - 1);
    final sampled = <List<double>>[];
    for (var i = 0; i < maxPoints - 1; i++) {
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

  static List<List<double>> sampleTrailCoords(TrackRoute? route) {
    final pts = route?.simplifiedPoints ?? const <TrackRoutePoint>[];
    return _sampleSegment(pts, _maxTrailPoints);
  }

  /// Menyusun daftar segmen `[ [lon, lat], ... ]` agar multi-`<trkseg>` dirender
  /// sebagai MultiLineString tanpa garis lompatan lurus antarsegmen.
  static List<List<List<double>>> sampleTrailSegments(TrackRoute? route) {
    if (route == null) return const <List<List<double>>>[];
    final rawSegs = route.simplifiedSegments.isNotEmpty
        ? route.simplifiedSegments
        : route.segments;
    final nonEmpty = rawSegs.where((s) => s.length >= 2).toList(growable: false);
    if (nonEmpty.isEmpty) {
      final flat = sampleTrailCoords(route);
      return flat.length >= 2 ? <List<List<double>>>[flat] : const [];
    }
    final totalPts = nonEmpty.fold<int>(0, (sum, s) => sum + s.length);
    return <List<List<double>>>[
      for (final seg in nonEmpty)
        _sampleSegment(
          seg,
          totalPts <= _maxTrailPoints
              ? seg.length
              : math.max(2, (_maxTrailPoints * seg.length / totalPts).round()),
        ),
    ].where((s) => s.length >= 2).toList(growable: false);
  }

  static ({
    String basecampName,
    String summitName,
    List<Map<String, Object?>> waypoints,
  }) extractWaypointDisplay(TrackRoute? route) {
    if (route == null || route.waypoints.isEmpty) {
      return (
        basecampName: 'Basecamp',
        summitName: 'Puncak',
        waypoints: const <Map<String, Object?>>[],
      );
    }
    final startPos = route.startPoint?.position;
    final endPos = route.endPoint?.position;
    String basecampName = 'Basecamp';
    String summitName = 'Puncak';
    final intermediate = <Map<String, Object?>>[];

    for (final w in route.waypoints) {
      final name = w.name.trim();
      if (!w.lat.isFinite || !w.lon.isFinite || name.isEmpty) continue;
      if (startPos != null && distanceMeters(w.position, startPos) < 45) {
        if (basecampName == 'Basecamp') {
          basecampName = name;
        }
        continue;
      }
      if (endPos != null && distanceMeters(w.position, endPos) < 45) {
        if (summitName == 'Puncak') {
          summitName = name;
        }
        continue;
      }
      intermediate.add(<String, Object?>{
        'name': name,
        'lat': w.lat,
        'lon': w.lon,
      });
    }

    return (
      basecampName: basecampName,
      summitName: summitName,
      waypoints: intermediate,
    );
  }

  static List<double>? _pointCoord(TrackRoutePoint? pt) {
    if (pt == null || !pt.lat.isFinite || !pt.lon.isFinite) return null;
    return <double>[pt.lon, pt.lat];
  }

  static List<double>? _userCoord(TrackPoint? pt) {
    if (pt == null || !pt.lat.isFinite || !pt.lon.isFinite) return null;
    return <double>[pt.lon, pt.lat];
  }

  static List<List<double>> serializeTrackCoords(List<TrackPoint> points) {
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

  static Map<String, Object?> buildTrailUpdatePayload(
    TrackRoute? route, {
    bool fitBounds = false,
  }) {
    final wpData = extractWaypointDisplay(route);
    final segments = sampleTrailSegments(route);
    return <String, Object?>{
      'trailCoords': segments.length > 1 ? segments : sampleTrailCoords(route),
      'basecamp': _pointCoord(route?.startPoint),
      'summit': _pointCoord(route?.endPoint),
      'basecampName': wpData.basecampName,
      'summitName': wpData.summitName,
      'waypoints': wpData.waypoints,
      'fitBounds': fitBounds,
    };
  }

  static Map<String, Object?> buildInitConfigPayload({
    required bool isDark,
    required bool isSatellite,
    required double initialBearingDeg,
    double? initialCenterLat,
    double? initialCenterLon,
    double? initialZoom,
    TrackRoute? route,
    List<TrackPoint> recordedTrack = const <TrackPoint>[],
    TrackPoint? userPoint,
  }) {
    final initialCenter = (initialCenterLat != null &&
            initialCenterLon != null &&
            initialCenterLat.isFinite &&
            initialCenterLon.isFinite)
        ? <double>[initialCenterLon, initialCenterLat]
        : null;
    final trailPayload = buildTrailUpdatePayload(route, fitBounds: false);
    return <String, Object?>{
      'theme': isDark ? 'dark' : 'light',
      'isSatellite': isSatellite,
      'initialBearing': initialBearingDeg.isFinite ? initialBearingDeg : 0.0,
      if (initialCenter != null) 'initialCenter': initialCenter,
      if (initialZoom != null && initialZoom.isFinite)
        'initialZoom': initialZoom,
      'trailCoords': trailPayload['trailCoords'],
      'basecamp': trailPayload['basecamp'],
      'summit': trailPayload['summit'],
      'basecampName': trailPayload['basecampName'],
      'summitName': trailPayload['summitName'],
      'waypoints': trailPayload['waypoints'],
      'recordedTrack': serializeTrackCoords(recordedTrack),
      'userLocation': _userCoord(userPoint),
    };
  }

  static Map<String, Object?> buildGuidancePayload(
    GuidanceState state,
    TrackPoint? userPoint,
  ) {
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

    return <String, Object?>{
      'guidePath': guidePath,
      'straightPath': straightPath,
      'target': target,
    };
  }

  @override
  State<TrailMapLibre3DView> createState() => _TrailMapLibre3DViewState();
}

class _TrailMapLibre3DViewState extends State<TrailMapLibre3DView> {
  WebViewController? _webController;
  bool _pageLoaded = false;
  bool _htmlReady = false;
  bool _initialConfigSent = false;
  bool _pushingInitialConfig = false;
  bool _mapReady = false;
  bool _lastIsDark = true;
  bool? _lastRequestedSatellite;
  bool _destroyed = false;
  Timer? _loadingFallbackTimer;
  Trail3DCameraState? _lastCamera;
  final Trail3DCommandQueue _commandQueue = Trail3DCommandQueue();

  bool get _canRunWebView =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS) &&
      WebViewPlatform.instance != null;

  @override
  void initState() {
    super.initState();
    widget.controller._state = this;
    _lastRequestedSatellite = widget.isSatellite;
    if (_canRunWebView) {
      _initWebView();
      _loadingFallbackTimer = Timer(const Duration(seconds: 6), () {
        if (mounted && !_destroyed && !_mapReady) {
          setState(() => _mapReady = true);
        }
      });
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
        if (_initialConfigSent) {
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
    if (!_canRunWebView || _destroyed) return;
    if (widget.isSatellite != oldWidget.isSatellite) {
      unawaited(_setStyle(widget.isSatellite));
    }
    if (widget.route != oldWidget.route) {
      unawaited(_updateTrail(widget.route, fitBounds: false));
    }
    if (widget.recordedTrack != oldWidget.recordedTrack) {
      unawaited(_updateRecordedTrack(widget.recordedTrack));
    }
    if (widget.userPoint != oldWidget.userPoint) {
      unawaited(_updateUserLocation(widget.userPoint));
    }
    if (widget.guidanceState != oldWidget.guidanceState) {
      unawaited(
        _updateGuidance(
          widget.guidanceState ??
              const GuidanceUnavailable(GuidanceUnavailableReason.noRoute),
          widget.userPoint,
        ),
      );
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
          onNavigationRequest: (NavigationRequest request) {
            final url = request.url.trim();
            final isAllowedLocal = url == 'about:blank' ||
                url.startsWith('file:///android_asset/') ||
                (url.startsWith('file://') &&
                    url.endsWith('/assets/maplibre/trail_3d_map.html'));
            return isAllowedLocal
                ? NavigationDecision.navigate
                : NavigationDecision.prevent;
          },
          onPageFinished: (_) {
            _pageLoaded = true;
            if (!mounted || _destroyed) return;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && !_destroyed) {
                unawaited(_maybePushInitialConfig());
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
        case 'htmlLoaded':
          _htmlReady = true;
          unawaited(_maybePushInitialConfig());
        case 'ready':
          _loadingFallbackTimer?.cancel();
          _loadingFallbackTimer = null;
          final wasReady = _mapReady;
          _mapReady = true;
          unawaited(_flushCommandQueueAndResize());
          if (!wasReady && mounted) {
            setState(() {});
          }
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

  Future<void> _maybePushInitialConfig() async {
    final ctrl = _webController;
    if (_destroyed ||
        _initialConfigSent ||
        _pushingInitialConfig ||
        ctrl == null ||
        (!_htmlReady && !_pageLoaded)) {
      return;
    }
    _pushingInitialConfig = true;
    try {
      final probe = await ctrl.runJavaScriptReturningResult(
        "typeof window.initTrail3DMap === 'function'",
      );
      final fnReady = probe == true || probe.toString() == 'true';
      if (!fnReady || _destroyed || _initialConfigSent) return;

      _initialConfigSent = true;
      final config = TrailMapLibre3DView.buildInitConfigPayload(
        isDark: _lastIsDark,
        isSatellite: _lastRequestedSatellite ?? widget.isSatellite,
        initialBearingDeg: widget.initialBearingDeg,
        initialCenterLat: widget.initialCenterLat,
        initialCenterLon: widget.initialCenterLon,
        initialZoom: widget.initialZoom,
        route: widget.route,
        recordedTrack: widget.recordedTrack,
        userPoint: widget.userPoint,
      );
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
    } catch (_) {
      // Abaikan error sesaat sebelum DOM WebView selesai parsing.
    } finally {
      _pushingInitialConfig = false;
    }
  }

  Future<void> _flushCommandQueueAndResize() async {
    if (_destroyed || !_mapReady) return;
    final scripts = _commandQueue.drainScripts();
    for (final script in scripts) {
      if (_destroyed) return;
      await _safeRunJs(script);
    }
    if (!_destroyed) {
      await _safeRunJs('window.resizeTrailMap && window.resizeTrailMap();');
    }
  }

  Future<void> _setStyle(bool satellite) async {
    if (_destroyed) return;
    if (_lastRequestedSatellite == satellite && _mapReady) return;
    _lastRequestedSatellite = satellite;
    if (!_mapReady) {
      _commandQueue.enqueueStyle(satellite);
      return;
    }
    final style = satellite ? 'satellite' : 'default';
    await _safeRunJs("window.setTrailStyle && window.setTrailStyle('$style');");
  }

  Future<void> _updateTrail(TrackRoute? route, {bool fitBounds = false}) async {
    if (_destroyed) return;
    final payload = TrailMapLibre3DView.buildTrailUpdatePayload(
      route,
      fitBounds: fitBounds,
    );
    if (!_mapReady) {
      _commandQueue.enqueueTrail(payload);
      return;
    }
    await _safeRunJs(
      'window.updateTrailData && window.updateTrailData(${jsonEncode(payload)});',
    );
  }

  Future<void> _updateUserLocation(TrackPoint? pt) async {
    if (_destroyed) return;
    if (!_mapReady) {
      _commandQueue.enqueueUserLocation(pt);
      return;
    }
    if (pt == null || !pt.lat.isFinite || !pt.lon.isFinite) {
      await _safeRunJs(
        'window.updateUserLocation && window.updateUserLocation(null, null);',
      );
      return;
    }
    await _safeRunJs(
      'window.updateUserLocation && window.updateUserLocation(${pt.lat}, ${pt.lon});',
    );
  }

  Future<void> _updateRecordedTrack(List<TrackPoint> points) async {
    if (_destroyed) return;
    final coords = TrailMapLibre3DView.serializeTrackCoords(points);
    if (!_mapReady) {
      _commandQueue.enqueueRecordedTrack(coords);
      return;
    }
    await _safeRunJs(
      'window.updateRecordedTrack && window.updateRecordedTrack(${jsonEncode(coords)});',
    );
  }

  Future<void> _updateGuidance(GuidanceState state, TrackPoint? userPoint) async {
    if (_destroyed) return;
    final payload = TrailMapLibre3DView.buildGuidancePayload(state, userPoint);
    if (!_mapReady) {
      _commandQueue.enqueueGuidance(payload);
      return;
    }
    await _safeRunJs(
      'window.updateGuidanceOverlay && window.updateGuidanceOverlay(${jsonEncode(payload)});',
    );
  }

  Future<void> _flyToUser(TrackPoint? pt) async {
    if (_destroyed) return;
    if (!_mapReady) {
      _commandQueue.enqueueCameraAction('flyToUser', point: pt);
      return;
    }
    if (pt == null || !pt.lat.isFinite || !pt.lon.isFinite) {
      await _fitTrail();
      return;
    }
    await _safeRunJs(
      'window.flyToUser && window.flyToUser(${pt.lat}, ${pt.lon});',
    );
  }

  Future<void> _fitTrail() async {
    if (_destroyed) return;
    if (!_mapReady) {
      _commandQueue.enqueueCameraAction('fitTrail');
      return;
    }
    await _safeRunJs('window.fitTrail && window.fitTrail();');
  }

  Future<void> _resetNorth() async {
    if (_destroyed) return;
    if (!_mapReady) {
      _commandQueue.enqueueCameraAction('resetNorth');
      return;
    }
    await _safeRunJs('window.resetNorth && window.resetNorth();');
  }

  Future<Trail3DCameraState?> _readCameraState() async {
    final ctrl = _webController;
    if (ctrl != null && !_destroyed && _initialConfigSent) {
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
    _loadingFallbackTimer?.cancel();
    _loadingFallbackTimer = null;
    _commandQueue.clear();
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
    _loadingFallbackTimer?.cancel();
    _loadingFallbackTimer = null;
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
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          webWidget,
          if (!_mapReady)
            Positioned(
              top: MediaQuery.paddingOf(context).top + 70,
              left: 16,
              right: 16,
              child: const IgnorePointer(
                child: Center(
                  child: MapLiquidGlass(
                    key: ValueKey<String>('map-3d-loading-indicator'),
                    borderRadius: 999,
                    padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        ),
                        SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'Memuat peta 3D...',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
