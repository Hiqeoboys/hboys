import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../kartu/domain/kartu_data.dart';
import '../../../map/presentation/widgets/hiqeo_route_3d_map_view.dart';

/// Controller for commanding a mounted [HistoryMapLibreView] instance.
class HistoryMapLibreController {
  _HistoryMapLibreViewState? _state;

  Future<void> setSatellite(bool satellite) =>
      _state?._setSatellite(satellite) ?? Future<void>.value();

  Future<void> replay() => _state?._replay() ?? Future<void>.value();

  Future<void> destroyMap() => _state?._destroyMap() ?? Future<void>.value();
}

/// Fullscreen pure-2D MapLibre GL JS map embedded via WebView (Default Topo / Satellite).
///
/// Uses Android Hybrid Composition with opaque WebView surface and defers WebGL
/// initialization until the enclosing [ModalRoute] transition settles to
/// eliminate WebGL surface flickering on low-spec phones.
class HistoryMapLibreView extends StatefulWidget {
  const HistoryMapLibreView({
    super.key,
    required this.points,
    this.isJogging = false,
    this.initialSatellite = false,
    this.interactive = true,
    this.autoPlayReplay = false,
    this.fallbackMountainSeed = 3145,
    this.controller,
    this.onProgressChanged,
    this.onOfflineChanged,
    this.onBasemapChanged,
    this.onReady,
  });

  final List<KartuGeoPoint> points;
  final bool isJogging;
  final bool initialSatellite;
  final bool interactive;
  final bool autoPlayReplay;
  final int fallbackMountainSeed;
  final HistoryMapLibreController? controller;
  final void Function(double progress, bool isPlaying)? onProgressChanged;
  final ValueChanged<bool>? onOfflineChanged;
  final ValueChanged<bool>? onBasemapChanged;
  final VoidCallback? onReady;

  @override
  State<HistoryMapLibreView> createState() => _HistoryMapLibreViewState();
}

class _HistoryMapLibreViewState extends State<HistoryMapLibreView> {
  static const int _maxJsRoutePoints = 2200;

  WebViewController? _webController;
  bool _pageLoaded = false;
  bool _routeSettled = false;
  bool _mapInitialized = false;
  bool _lastIsDark = true;
  bool _destroyed = false;

  Animation<double>? _routeAnim;
  Timer? _settleFallbackTimer;

  bool get _canRunWebView =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS) &&
      WebViewPlatform.instance != null;

  @override
  void initState() {
    super.initState();
    widget.controller?._state = this;
    if (_canRunWebView) {
      _initWebView();
    } else if (widget.autoPlayReplay) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        widget.onReady?.call();
        widget.onProgressChanged?.call(1.0, false);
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
        if (_pageLoaded && _mapInitialized) {
          unawaited(
            _safeRunJs(
              "window.setTheme && window.setTheme('${isDark ? 'dark' : 'light'}');",
            ),
          );
        }
      }
    }

    if (_canRunWebView && !_routeSettled) {
      final anim = ModalRoute.of(context)?.animation;
      if (anim != _routeAnim) {
        _routeAnim?.removeStatusListener(_onRouteAnimStatus);
        _routeAnim = anim;
        if (anim == null || anim.status == AnimationStatus.completed) {
          _scheduleSettle(const Duration(milliseconds: 250));
        } else {
          anim.addStatusListener(_onRouteAnimStatus);
          // Safety net in case animation completes off-schedule.
          _scheduleSettle(const Duration(milliseconds: 420));
        }
      } else if (anim == null) {
        _scheduleSettle(const Duration(milliseconds: 250));
      }
    }
  }

  void _onRouteAnimStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _markRouteSettled();
    }
  }

  void _scheduleSettle(Duration delay) {
    if (_routeSettled) return;
    _settleFallbackTimer?.cancel();
    _settleFallbackTimer = Timer(delay, _markRouteSettled);
  }

  void _markRouteSettled() {
    if (_routeSettled || !mounted || _destroyed) return;
    _settleFallbackTimer?.cancel();
    _settleFallbackTimer = null;
    _routeAnim?.removeStatusListener(_onRouteAnimStatus);
    _routeAnim = null;
    _routeSettled = true;
    if (_pageLoaded && !_mapInitialized) {
      unawaited(_pushInitialConfig());
    }
  }

  @override
  void didUpdateWidget(covariant HistoryMapLibreView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      if (oldWidget.controller?._state == this) {
        oldWidget.controller?._state = null;
      }
      widget.controller?._state = this;
    }

    if (!_canRunWebView) return;
    if (oldWidget.points != widget.points ||
        oldWidget.isJogging != widget.isJogging) {
      if (_pageLoaded && _mapInitialized) {
        unawaited(_pushRouteUpdate());
      } else if (_pageLoaded && _routeSettled && !_mapInitialized) {
        unawaited(_pushInitialConfig());
      }
    }
  }

  void _initWebView() {
    final ctrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0E1624))
      ..addJavaScriptChannel(
        'HiqeoMapBridge',
        onMessageReceived: _handleBridgeMessage,
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (NavigationRequest request) {
            final url = request.url.trim();
            final isAllowedLocal = url == 'about:blank' ||
                url.startsWith('file:///android_asset/') ||
                (url.startsWith('file://') &&
                    url.endsWith('/assets/maplibre/history_map.html'));
            return isAllowedLocal
                ? NavigationDecision.navigate
                : NavigationDecision.prevent;
          },
          onPageFinished: (_) {
            _pageLoaded = true;
            if (!mounted || _destroyed) return;
            if (_routeSettled && !_mapInitialized) {
              unawaited(_pushInitialConfig());
            }
          },
        ),
      );
    _webController = ctrl;
    unawaited(ctrl.loadFlutterAsset('assets/maplibre/history_map.html'));
  }

  void _handleBridgeMessage(JavaScriptMessage msg) {
    if (!mounted || _destroyed) return;
    try {
      final decoded = jsonDecode(msg.message);
      if (decoded is! Map) return;
      final type = decoded['type']?.toString();
      switch (type) {
        case 'progress':
          final rawVal = decoded['value'];
          final value = rawVal is num ? rawVal.toDouble().clamp(0.0, 1.0) : 0.0;
          final playing = decoded['playing'] == true;
          widget.onProgressChanged?.call(value, playing);
        case 'offline':
          widget.onOfflineChanged?.call(decoded['value'] == true);
        case 'basemap':
          final isSat = decoded['value']?.toString() == 'satellite';
          widget.onBasemapChanged?.call(isSat);
        case 'ready':
          widget.onReady?.call();
      }
    } catch (_) {}
  }

  List<List<double>> _serializeCoordinates() {
    final valid = <KartuGeoPoint>[];
    for (final pt in widget.points) {
      if (!pt.lat.isFinite || !pt.lon.isFinite) continue;
      if (pt.lat.abs() > 90.0 || pt.lon.abs() > 180.0) continue;
      if (pt.lat == 0.0 && pt.lon == 0.0) continue;
      valid.add(pt);
    }
    if (valid.length <= _maxJsRoutePoints) {
      return valid
          .map((p) => <double>[p.lon, p.lat])
          .toList(growable: false);
    }
    final step = (valid.length - 1) / (_maxJsRoutePoints - 1);
    final sampled = <List<double>>[];
    for (var i = 0; i < _maxJsRoutePoints - 1; i++) {
      final pt = valid[(i * step).round()];
      sampled.add(<double>[pt.lon, pt.lat]);
    }
    sampled.add(<double>[valid.last.lon, valid.last.lat]);
    return sampled;
  }

  Map<String, Object?> _buildPayload({required bool includeAutoPlay}) =>
      <String, Object?>{
        'coordinates': _serializeCoordinates(),
        'basemap': widget.initialSatellite ? 'satellite' : 'default',
        'theme': _lastIsDark ? 'dark' : 'light',
        'isJogging': widget.isJogging,
        'interactive': widget.interactive,
        'autoPlay': includeAutoPlay && widget.autoPlayReplay,
      };

  Future<void> _pushInitialConfig() async {
    if (_destroyed ||
        !_pageLoaded ||
        !_routeSettled ||
        _mapInitialized ||
        _webController == null) {
      return;
    }
    _mapInitialized = true;
    final payload = jsonEncode(_buildPayload(includeAutoPlay: true));
    await _safeRunJs('window.initHistoryMap && window.initHistoryMap($payload);');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_destroyed && mounted) {
        unawaited(_safeRunJs('window.resizeHistoryMap && window.resizeHistoryMap();'));
      }
    });
  }

  Future<void> _pushRouteUpdate() async {
    if (_destroyed || !_pageLoaded || _webController == null) return;
    final payload = jsonEncode(_buildPayload(includeAutoPlay: true));
    await _safeRunJs(
      'window.updateHistoryRoute && window.updateHistoryRoute($payload);',
    );
  }

  Future<void> _setSatellite(bool satellite) async {
    if (_destroyed || !_pageLoaded) return;
    final kind = satellite ? 'satellite' : 'default';
    await _safeRunJs("window.setBasemap && window.setBasemap('$kind');");
  }

  Future<void> _replay() async {
    if (_destroyed || !_pageLoaded) return;
    await _safeRunJs('window.replayRoute && window.replayRoute();');
  }

  Future<void> _destroyMap() async {
    if (_destroyed) return;
    _destroyed = true;
    _settleFallbackTimer?.cancel();
    _settleFallbackTimer = null;
    _routeAnim?.removeStatusListener(_onRouteAnimStatus);
    _routeAnim = null;
    final ctrl = _webController;
    _webController = null;
    if (ctrl == null) return;
    try {
      await ctrl.runJavaScript(
        'window.destroyHistoryMap && window.destroyHistoryMap();',
      );
    } catch (_) {}
    try {
      await ctrl.loadHtmlString(
        '<!DOCTYPE html><html><body style="margin:0;background:#0E1624"></body></html>',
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
    if (widget.controller?._state == this) {
      widget.controller?._state = null;
    }
    unawaited(_destroyMap());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_canRunWebView || _webController == null) {
      return HiqeoRoute3DMapView(
        points: widget.points,
        showEndpoints: !widget.isJogging,
        interactive: widget.interactive,
        showControls: false,
        hideMapWatermark: true,
        allow3D: false,
        initialSatellite: widget.initialSatellite,
        initial3D: false,
        initialPitchDeg: 0.0,
        initialBearingDeg: 0.0,
        fallbackMountainSeed: widget.fallbackMountainSeed,
      );
    }

    final isDark = HiqeoPrismTheme.of(context).isDark;
    final recognizers = widget.interactive
        ? <Factory<OneSequenceGestureRecognizer>>{
            Factory<OneSequenceGestureRecognizer>(
              () => EagerGestureRecognizer(),
            ),
          }
        : const <Factory<OneSequenceGestureRecognizer>>{};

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
