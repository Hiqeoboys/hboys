import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui show Size;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:flutter/scheduler.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:geo_utils/geo_utils.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';

import '../../../core/config/hiqeo_api_config.dart';
import '../../../core/monitoring/sentry_service.dart';
import '../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../core/ui/prism/mountain_terrain_3d_view.dart';
import '../../../design/background/app_background.dart';
import '../../../design/glass/glass_surface.dart';
import '../../../design/glass/hiqeo_liquid_glass.dart';
import '../../../design/system_ui.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/hiqeo_button.dart';
import '../../../design/widgets/line_icons.dart';
import '../../../design/widgets/nav_bar_visibility.dart';
import '../../../infrastructure/auth/active_account_scope.dart';
import '../../../infrastructure/location/shared_location_service.dart';
import '../../../infrastructure/map/asset_map_catalog_repository.dart';
import '../../../infrastructure/map/mapbox_offline_map_service.dart';
import '../../../infrastructure/map/mapbox_style_cleaner.dart';
import '../../compass/domain/compass_calibration.dart';
import '../../onboarding/permission_service.dart';
import '../../preparation/application/packing_list_store.dart';
import '../../safety/presentation/sos_page.dart';
import '../../tracking/application/active_hike_session_store.dart';
import '../../tracking/application/tracking_controller.dart';
import '../../tracking/domain/finish_arrival_guard.dart';
import '../../tracking/domain/session_distance_validator.dart';
import '../../tracking/domain/track_point.dart';
import '../../tracking/domain/tracking_session.dart';
import '../../tracking/presentation/widgets/debug_simulation_panel.dart';
import '../../tracking/presentation/widgets/short_session_confirm_sheet.dart';
import '../../trails/application/recovery_guidance_service.dart';
import '../../trails/data/gpx_loader.dart';
import '../../trails/domain/guidance_state.dart';
import '../../trails/domain/heading_provider.dart';
import '../../trails/domain/track_route.dart';
import '../application/map_track_source.dart';
import '../application/offline_download_controller.dart';
import '../application/offline_map_service.dart';
import '../application/offline_pack_service.dart';
import '../data/mountain_catalog_repository.dart';
import '../domain/map_package.dart';
import '../domain/mountain_pack.dart';
import '../domain/mountain_pack_data.dart';
import '../domain/track_geojson.dart';
import 'offline_sheet.dart';
import 'widgets/directions_panel.dart';
import 'widgets/map_compass_card.dart';
import 'widgets/map_liquid_glass.dart';
import 'widgets/trail_map_bottom_panel.dart';

/// Konfigurasi titik awal tracking untuk pembaruan berikutnya.
const bool kRequireStartPointToTrack = false;

typedef MapCatalogLoader = Future<MapPackageCatalog> Function();
typedef GpxRouteLoader = Future<TrackRoute?> Function();

/// Jarak kanan tombol bulat (kompas, lokasiku, petunjuk jalur) dari tepi aman.
@visibleForTesting
const double mapControlRightMargin = 16;

/// Posisi atas minimum kolom tombol bulat kanan atas.
@visibleForTesting
const double mapControlTopOffset = 104;

/// Jarak vertikal antar tombol bulat di kanan atas.
@visibleForTesting
const double mapControlGap = 8;

/// Sisi tombol bulat; memenuhi target sentuh minimal 44 x 44 dp.
@visibleForTesting
const double mapControlSize = 44;

/// Alasan tombol petunjuk jalur belum bisa membuka panel.
enum DirectionsBlock {
  locationOff,
  permissionDenied,
  permissionDeniedForever,
  noRoute,
  searchingGps,
  locationError,
}

/// Menentukan apa yang menghalangi petunjuk jalur; `null` berarti siap.
///
/// Urutan: layanan lokasi, izin, jalur, lalu sinyal GPS. Lokasi dan izin
/// diperiksa lebih dulu karena itu syarat dasar yang harus dibereskan
/// pengguna di luar aplikasi.
@visibleForTesting
DirectionsBlock? directionsBlockFor({
  required LiveLocationState location,
  required bool hasFreshFix,
  required bool hasRoute,
}) {
  switch (location.status) {
    case LiveLocationStatus.serviceDisabled:
      return DirectionsBlock.locationOff;
    case LiveLocationStatus.permissionDenied:
      return DirectionsBlock.permissionDenied;
    case LiveLocationStatus.permissionDeniedForever:
      return DirectionsBlock.permissionDeniedForever;
    case LiveLocationStatus.idle:
    case LiveLocationStatus.searching:
    case LiveLocationStatus.active:
    case LiveLocationStatus.error:
      break;
  }
  if (!hasRoute) return DirectionsBlock.noRoute;
  if (hasFreshFix) return null;
  if (location.status == LiveLocationStatus.error) {
    return DirectionsBlock.locationError;
  }
  return DirectionsBlock.searchingGps;
}

/// Potret kamera peta 2D/3D yang tervalidasi batas koordinatnya.
@immutable
class MapCameraSnapshot {
  const MapCameraSnapshot({
    required this.lat,
    required this.lon,
    required this.zoom,
    this.bearing = 0.0,
  });

  final double lat;
  final double lon;
  final double zoom;
  final double bearing;
}

/// Menentukan posisi kamera aman saat kembali dari mode 3D ke peta 2D Mapbox.
///
/// Menolak koordinat tidak valid / null-island `(0, 0)` / lokasi di luar
/// radius gunung aktif (mis. kamera bawaan style di Dubai) dan jatuh ke kamera
/// 2D terakhir sebelum 3D atau titik tengah jalur/paket gunung yang dipilih.
@visibleForTesting
MapCameraSnapshot resolveReturn2dCamera({
  MapCameraSnapshot? threeDCamera,
  MapCameraSnapshot? saved2dCamera,
  GeoBounds? routeBounds,
  GeoBounds? packageBounds,
  double maxDistanceFromAnchorKm = 150.0,
}) {
  final GeoBounds? activeBounds = (routeBounds != null && routeBounds.isValid)
      ? routeBounds
      : ((packageBounds != null && packageBounds.isValid)
          ? packageBounds
          : null);
  final LatLng? anchor = activeBounds?.center;

  bool isValidSnapshot(MapCameraSnapshot? snap) {
    if (snap == null) return false;
    if (!snap.lat.isFinite || !snap.lon.isFinite || !snap.zoom.isFinite) {
      return false;
    }
    if (snap.lat.abs() > 90.0 || snap.lon.abs() > 180.0) return false;
    if (snap.lat == 0.0 && snap.lon == 0.0) return false;
    if (anchor != null) {
      final distM = distanceMeters(LatLng(snap.lat, snap.lon), anchor);
      if (!distM.isFinite || distM > maxDistanceFromAnchorKm * 1000.0) {
        return false;
      }
    }
    return true;
  }

  MapCameraSnapshot normalize(MapCameraSnapshot snap) {
    final rawBearing = snap.bearing.isFinite ? (snap.bearing % 360.0) : 0.0;
    return MapCameraSnapshot(
      lat: snap.lat,
      lon: snap.lon,
      zoom: snap.zoom.clamp(4.0, 18.0).toDouble(),
      bearing: rawBearing < 0 ? rawBearing + 360.0 : rawBearing,
    );
  }

  if (isValidSnapshot(threeDCamera)) return normalize(threeDCamera!);
  if (isValidSnapshot(saved2dCamera)) return normalize(saved2dCamera!);
  if (anchor != null) {
    return MapCameraSnapshot(
      lat: anchor.lat,
      lon: anchor.lon,
      zoom: 13.5,
      bearing: 0.0,
    );
  }
  return const MapCameraSnapshot(
    lat: -7.5,
    lon: 110.3695,
    zoom: 4.5,
    bearing: 0.0,
  );
}

/// Opasitas lapisan peredup peta pada mode gelap.
///
/// Gaya peta tetap `OUTDOORS` agar style pack offline yang sudah diunduh tetap
/// terpakai tanpa jaringan. Peredup navy menurunkan silau peta terang di bawah
/// kaca gelap; atribusi dan layer jalur tetap terlihat.
@visibleForTesting
double mapDimOpacityFor(Brightness brightness) =>
    brightness == Brightness.dark ? 0.35 : 0.0;

/// Jarak kecil antara navbar mengambang dan logo/atribusi Mapbox.
@visibleForTesting
const double mapOrnamentGap = 8;

/// Ruang yang disisakan di bawah panel panduan untuk logo dan atribusi
/// Mapbox, supaya keduanya tetap terlihat dan bisa diketuk.
@visibleForTesting
const double mapAttributionInset = 44;

/// Margin bawah logo dan atribusi Mapbox: di atas navbar mengambang.
@visibleForTesting
double mapOrnamentBottomMargin(double systemInset) =>
    HiqeoMetrics.floatingBottomInset(systemInset) + mapOrnamentGap;

/// Jarak panel panduan dari tepi bawah layar: di atas navbar dan baris
/// logo/atribusi.
@visibleForTesting
double mapSheetBottomOffset(double systemInset) =>
    HiqeoMetrics.floatingBottomInset(systemInset) + mapAttributionInset;

/// Jarak panel bawah dari tepi layar saat navbar tampil: 88 dp + safe area bawah.
@visibleForTesting
double mapBottomPanelOffset(double systemInset) => 88.0 + systemInset;

/// Pengendali opsional khusus widget test untuk memicu tap waypoint dan
/// state overlay 2D/3D tanpa mengekspos kelas State privat.
@visibleForTesting
class MapPageTestController {
  void Function(LatLng tapPoint)? _onTapPoint;
  void Function(Map2dWaypointItem? item)? _onSelectWaypoint;
  void Function({
    bool? directionsOpen,
    bool? userPanned,
    bool? is3dMode,
    bool? trail3dOffline,
  })? _onSetOverlayState;

  void tapMapAt(LatLng point) => _onTapPoint?.call(point);

  void selectWaypoint(Map2dWaypointItem? item) => _onSelectWaypoint?.call(item);

  void setOverlayState({
    bool? directionsOpen,
    bool? userPanned,
    bool? is3dMode,
    bool? trail3dOffline,
  }) =>
      _onSetOverlayState?.call(
        directionsOpen: directionsOpen,
        userPanned: userPanned,
        is3dMode: is3dMode,
        trail3dOffline: trail3dOffline,
      );
}

/// Layar Peta Offline: peta penuh, kartu status jalur, tombol kompas dan
/// pemusatan posisi, serta sheet panduan jalur/pengelolaan unduhan.
class MapPage extends StatefulWidget {
  MapPage({
    super.key,
    this.initialPackage,
    this.initialTrail,
    this.allowStartAscent = true,
    this.autoStartTracking = false,
    this.startButtonLabel = 'Mulai tracking',
    MapCatalogLoader? catalogLoader,
    GpxRouteLoader? gpxRouteLoader,
    OfflineMapService? offlineService,
    MapTrackSource? trackSource,
    this.mapboxToken,
    this.trackPollInterval = const Duration(seconds: 5),
    this.compassEvents,
    this.compassOffsetStore,
    this.locationService,
    this.guidanceService,
    this.permissionService = const PermissionService(),
    this.groupHikePlanStore,
    this.restoredActiveHike,
    this.initialDescentMode = false,
    this.initialDirection = ActiveHikeMode.ascent,
    @visibleForTesting this.initialMapBearingDeg,
    @visibleForTesting this.testController,
    this.onCompassReset,
    this.onRecenterPressed,
  })  : catalogLoader = catalogLoader ?? _loadAssetCatalog,
        _hasCustomGpxLoader = gpxRouteLoader != null,
        gpxRouteLoader = gpxRouteLoader ?? _loadDefaultGpxRoute,
        offlineService = offlineService ?? MapboxOfflineMapService(),
        trackSource = trackSource ?? const TrackingControllerMapTrackSource();

  static Future<MapPackageCatalog> _loadAssetCatalog() =>
      AssetMapCatalogRepository().load();

  static Future<TrackRoute?> _loadDefaultGpxRoute() async {
    try {
      return await GpxLoader.loadAsset(GpxLoader.defaultGpxAssetPath);
    } catch (_) {
      return null;
    }
  }

  final MountainMapPackage? initialPackage;
  final MapTrail? initialTrail;
  final ActiveHikeSession? restoredActiveHike;
  final bool initialDescentMode;
  final ActiveHikeMode initialDirection;

  @visibleForTesting
  final double? initialMapBearingDeg;

  @visibleForTesting
  final MapPageTestController? testController;

  /// Menentukan apakah tombol "Mulai pendakian" / "Mulai tracking" ditampilkan.
  /// Saat dibuka langsung lewat tab Peta, bernilai `false` (hanya "Mulai turun").
  final bool allowStartAscent;

  /// Jika `true`, langsung memulai tracking
  /// atau menahan lewat kartu izin GPS di tempat bila izin/GPS belum aktif.
  final bool autoStartTracking;
  final String startButtonLabel;

  final MapCatalogLoader catalogLoader;
  final bool _hasCustomGpxLoader;
  final GpxRouteLoader gpxRouteLoader;
  final OfflineMapService offlineService;
  final MapTrackSource trackSource;

  /// Null berarti memakai `--dart-define=MAPBOX_ACCESS_TOKEN=...`.
  final String? mapboxToken;
  final Duration trackPollInterval;

  /// Disuntikkan untuk uji; produksi memakai sensor perangkat.
  final Stream<CompassEvent>? compassEvents;
  final CompassOffsetStore? compassOffsetStore;

  /// Layanan lokasi bersama. Null memakai [SharedLocationService.instance];
  /// uji menyuntikkan sendiri.
  final SharedLocationService? locationService;

  /// Layanan pemandu kembali ke jalur. Null membuat instance default.
  final RecoveryGuidanceService? guidanceService;

  /// Layanan pengecekan izin lokasi dan notifikasi.
  final PermissionService permissionService;

  /// Store rencana pendakian; null memakai [GroupHikePlanStore.instance].
  final GroupHikePlanStore? groupHikePlanStore;

  /// Hook opsional untuk uji tombol Kompas (reset arah ke utara).
  final VoidCallback? onCompassReset;

  /// Hook opsional untuk uji tombol Lokasiku (pusatkan kamera ke pengguna).
  final VoidCallback? onRecenterPressed;

  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  static const _gpxRouteSourceId = 'nama-gpx-route-source';
  static const _gpxStartSourceId = 'nama-gpx-start-source';
  static const _gpxEndSourceId = 'nama-gpx-end-source';
  static const _gpxWaypointsSourceId = 'nama-gpx-waypoints-source';
  static const _trackSourceId = 'nama-track-source';
  static const _positionSourceId = 'nama-position-source';
  static const _gpxRouteCasingLayerId = 'nama-gpx-route-casing';
  static const _gpxRouteLayerId = 'nama-gpx-route-line';
  static const _gpxStartMarkerLayerId = 'nama-gpx-start-marker';
  static const _gpxEndMarkerLayerId = 'nama-gpx-end-marker';
  static const _gpxWaypointsMarkerLayerId = 'nama-gpx-waypoints-marker';
  static const _gpxWaypointsLabelLayerId = 'nama-gpx-waypoints-label';
  static const _gpxStartLabelLayerId = 'nama-gpx-start-label';
  static const _gpxEndLabelLayerId = 'nama-gpx-end-label';
  static const _trackCasingLayerId = 'nama-track-casing';
  static const _trackLayerId = 'nama-track-line';
  static const _positionHaloLayerId = 'nama-position-halo';
  static const _positionDotLayerId = 'nama-position-dot';
  static const _guidanceTrailSourceId = 'nama-guidance-trail-source';
  static const _guidanceStraightSourceId = 'nama-guidance-straight-source';
  static const _guidanceTargetSourceId = 'nama-guidance-target-source';
  static const _guidanceTrailBaseLayerId = 'nama-guidance-trail-base';
  static const _guidanceTrailDotsLayerId = 'nama-guidance-trail-dots';
  static const _guidanceStraightLayerId = 'nama-guidance-straight-line';
  static const _guidanceTargetLayerId = 'nama-guidance-target-ring';

  static const Color _gpxStartMarkerColor = Color(0xFF22C55E);
  static const Color _gpxEndMarkerColor = Color(0xFFEF4444);
  static const Color _gpxWaypointMarkerColor = Color(0xFFF59E0B);
  static const String _demSourceId = 'hiqeo-mapbox-dem';
  static const String _mapboxTerrainDemUrl =
      'mapbox://mapbox.mapbox-terrain-dem-v1';
  static const double _terrain3dPitchDeg = 60.0;
  static const double _terrain3dExaggeration = 1.5;

  late final OfflineDownloadController _offlineController;

  late final AnimationController _entranceController;
  late final CurvedAnimation _topBarAnim;
  late final CurvedAnimation _fabsAnim;
  late final CurvedAnimation _bottomPanelAnim;
  late final AnimationController _panelTrackingController;
  late final CurvedAnimation _panelTrackingAnimation;

  final GlobalKey<TrailMapBottomPanelState> _bottomPanelKey =
      GlobalKey<TrailMapBottomPanelState>();

  MapPackageCatalog? _catalog;
  bool _catalogLoading = true;
  String? _catalogError;

  TrackRoute? _gpxRoute;

  MountainMapPackage? _selectedPackage;
  MapTrail? _selectedTrail;

  List<TrackPoint> _trackPoints = const [];
  TrackPoint? _latestPoint;
  Timer? _trackTimer;
  bool _trackRefreshInFlight = false;
  String? _trackError;

  MapboxMap? _map;
  GeoJsonSource? _gpxRouteSource;
  GeoJsonSource? _gpxStartSource;
  GeoJsonSource? _gpxEndSource;
  GeoJsonSource? _gpxWaypointsSource;
  GeoJsonSource? _trackSource;
  GeoJsonSource? _positionSource;
  GeoJsonSource? _guidanceTrailSource;
  GeoJsonSource? _guidanceStraightSource;
  GeoJsonSource? _guidanceTargetSource;
  List<Map2dWaypointItem> _routeWaypointItems = const [];
  String? _lastPushedRouteSignature;
  String? _lastPushedTrackSignature;
  String? _lastPushedPositionSignature;
  DateTime? _lastPushedPositionAt;
  bool _lastKnownTrackingActive = false;
  bool _lastKnownHasGuidance = false;
  late final ValueNotifier<bool> _userPannedMapNotifier;
  late final ValueNotifier<bool> _trail3dOfflineNotifier;
  late final ValueNotifier<TrackPoint?> _userPointNotifier;
  late final ValueNotifier<NextPostProgress?> _nextPostProgressNotifier;
  late final ValueNotifier<Map2dWaypointItem?> _selectedWaypointNotifier;

  bool get _userPannedMap => _userPannedMapNotifier.value;
  set _userPannedMap(bool value) {
    if (_userPannedMapNotifier.value != value) {
      _userPannedMapNotifier.value = value;
    }
  }

  bool _layersInstalled = false;
  bool _styleReady = false;
  bool _overviewApplied = false;
  bool _cameraInitialized = false;
  bool _sheetVisible = false;
  Brightness? _lastBrightness;
  double _systemInset = 0;

  // Lokasi bersama: lease hanya dipegang saat tab Peta terlihat dan aplikasi
  // di latar depan, supaya tidak ada aliran GPS yang menyala percuma dan
  // tidak berebut dengan rekaman di tab Track.
  late final SharedLocationService _location;
  late final GroupHikePlanStore _groupPlanStore;
  late final RecoveryGuidanceService _guidanceService;
  late final bool _ownsGuidanceService;
  StreamSubscription<GuidanceState>? _guidanceSub;
  bool _straightLineAcknowledged = false;
  LocationLease? _lease;
  bool _tabVisible = true;
  bool _appActive = true;
  bool _directionsOpen = false;
  bool _directionsMinimized = false;
  bool _directionsBusy = false;
  bool _compassOpen = false;
  bool _controlsExpanded = false;
  bool _isSatelliteStyle = false;
  bool _is3dMode = false;
  bool _toggling3dMode = false;
  bool _shownLegacyOfflineNotice = false;
  double? _last2dCenterLat;
  double? _last2dCenterLon;
  double? _last2dZoom;
  double? _last2dBearing;
  MapCameraSnapshot? _pendingRestore2dCamera;
  CameraViewportState? _map2dInitialViewport;
  bool _acquiringInitialGps = false;
  bool _showDebugSimulation = false;
  bool _isDescentMode = false;
  bool _summitHandled = false;
  bool _descentHandled = false;
  final FinishArrivalGuard _ascentArrivalGuard = FinishArrivalGuard();
  final FinishArrivalGuard _descentArrivalGuard = FinishArrivalGuard();
  TrackRoute? _ascentGpxRoute;
  double _bottomPanelHeight = 0.0;
  double _currentBottomPanelOffset = 0.0;
  double _lastAppliedOrnamentMargin = -1.0;
  bool _lastOrnamentSheetVisible = false;
  late final ValueNotifier<double> _mapBearingDeg;
  PermissionReport? _blockingPermissionReport;
  bool _pendingAutoStartTracking = false;
  bool _autoStartingTracking = false;
  bool _autoStartAttempted = false;
  bool _hasRequestedLocationPrompt = false;
  Timer? _permissionPollTimer;

  static double _normalizeMapBearing(double degrees) {
    final wrapped = degrees % 360.0;
    return wrapped < 0 ? wrapped + 360.0 : wrapped;
  }

  bool get _isTrackingActive =>
      !_isDescentMode && TrackingController.instance.isRecording;

  bool get _isHikingActive =>
      _isTrackingActive ||
      (!_isDescentMode && TrackingController.instance.isPaused);

  bool get _isDescendingActive => _isDescentMode;

  bool get _showDirectionsButton => _isHikingActive || _isDescendingActive;

  String get _token =>
      (widget.mapboxToken ?? HiqeoApiConfig.mapboxAccessToken).trim();

  bool get _platformSupportsMap =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  bool _mapboxPlatformInitFailed = false;

  bool get _mapAvailable =>
      !_mapboxPlatformInitFailed && _token.isNotEmpty && _platformSupportsMap;

  /// Posisi pengguna untuk titik di peta: fix segar atau fix valid terakhir
  /// dari layanan lokasi bersama, jatuh ke titik rekaman terakhir bila belum ada.
  TrackPoint? get _userPoint =>
      _location.freshPoint ?? _location.lastValidPoint ?? _latestPoint;

  bool get _hasRoute =>
      _selectedTrail != null || (_gpxRoute != null && _gpxRoute!.isNotEmpty);

  TrackRoute? get _effectiveRoute {
    final gpx = _gpxRoute;
    if (gpx != null && gpx.isNotEmpty) return gpx;
    final trail = _selectedTrail;
    // Jangan gambar 3-titik lurus saat berkas GPX resmi masih dimuat.
    final hasAsset =
        (trail?.gpxAssetPath?.trim().isNotEmpty ?? false) ||
        (_selectedPackage?.gpxAssetPath?.trim().isNotEmpty ?? false);
    if (hasAsset) return null;
    if (trail != null && trail.points.isNotEmpty) {
      return TrackRoute.fromPoints(
        id: trail.id,
        name: trail.name,
        points: trail.points
            .map((p) => TrackRoutePoint(lat: p.lat, lon: p.lon))
            .toList(growable: false),
      );
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ActiveHikeSessionStore.instance.clearUserLeftMapFlag();
    _mapBearingDeg = ValueNotifier<double>(
      _normalizeMapBearing(widget.initialMapBearingDeg ?? 0.0),
    );
    _userPannedMapNotifier = ValueNotifier<bool>(false);
    _trail3dOfflineNotifier = ValueNotifier<bool>(false);
    _userPointNotifier = ValueNotifier<TrackPoint?>(null);
    _nextPostProgressNotifier = ValueNotifier<NextPostProgress?>(null);
    _selectedWaypointNotifier = ValueNotifier<Map2dWaypointItem?>(null);
    _isDescentMode = widget.initialDescentMode ||
        widget.initialDirection == ActiveHikeMode.descent ||
        widget.restoredActiveHike?.mode == ActiveHikeMode.descent;
    _autoStartingTracking =
        widget.autoStartTracking && !_isDescentMode && !_isTrackingActive;
    _lastKnownTrackingActive = _isTrackingActive;
    _lastKnownHasGuidance = _showDirectionsButton;

    final defaultPkg = widget.initialPackage ??
        MountainPackData.createDefaultPacks().first.package;
    _selectedPackage = defaultPkg;
    _selectedTrail = widget.initialTrail ??
        (defaultPkg.trails.isNotEmpty ? defaultPkg.trails.first : null);
    final initialSnap = resolveReturn2dCamera(
      routeBounds: _effectiveRoute?.bounds,
      packageBounds: defaultPkg.offline.bounds,
    );
    _map2dInitialViewport = _viewportFromSnapshot(initialSnap);

    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 550),
    );
    _topBarAnim = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.0, 380 / 550, curve: Curves.easeOutCubic),
    );
    _fabsAnim = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(45 / 550, (45 + 380) / 550,
          curve: Curves.easeOutCubic),
    );
    _bottomPanelAnim = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.0, 420 / 550, curve: Curves.easeOutCubic),
    );

    final isRecording = _isTrackingActive;
    if (isRecording) {
      _syncMapTrackingNavVisibility(deferred: true);
    }

    _panelTrackingController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
      value:
          (isRecording || _isDescentMode || _autoStartingTracking) ? 0.0 : 1.0,
    );
    _panelTrackingAnimation = CurvedAnimation(
      parent: _panelTrackingController,
      curve: const Cubic(0.4, 0.0, 0.2, 1.0),
    );

    _location = widget.locationService ?? SharedLocationService.instance;
    _location.addListener(_onLocationChanged);
    _groupPlanStore = widget.groupHikePlanStore ?? GroupHikePlanStore.instance;
    _groupPlanStore.addListener(_onHikePlanChanged);
    unawaited(_groupPlanStore.load());
    _ownsGuidanceService = widget.guidanceService == null;
    _guidanceService = widget.guidanceService ??
        RecoveryGuidanceService(
          locationService: _location,
          headingProvider: HeadingProvider(
            compassStream: widget.compassEvents,
          ),
        );
    _offlineController =
        OfflineDownloadController(service: widget.offlineService);
    _syncRouteDerivedState();
    _attachTestController(widget.testController);
    if (_mapAvailable) {
      try {
        MapboxOptions.setAccessToken(_token);
      } catch (error, stackTrace) {
        _mapboxPlatformInitFailed = true;
        if (kDebugMode) {
          debugPrint('MapboxOptions.setAccessToken failed: $error');
        }
        unawaited(
          HiqeoMonitoring.captureException(
            error,
            stackTrace,
            context: 'map.set_access_token',
          ),
        );
      }
    }
    unawaited(_loadCatalog());
    unawaited(_loadGpxRoute());
    TrackingController.instance.addListener(_onLiveTrackingTick);
    _trackTimer = Timer.periodic(
      widget.trackPollInterval,
      (_) => unawaited(_refreshTrack()),
    );
    unawaited(_refreshTrack());
    _entranceController.forward();
    final restored = widget.restoredActiveHike;
    if (restored != null && restored.isActiveHike) {
      final storedProgress = restored.toStoredProgress();
      if (storedProgress != null) {
        _nextPostProgressNotifier.value = storedProgress;
        ActiveHikeProgressTracker.instance.progressNotifier.value ??=
            storedProgress;
      }
      unawaited(
        ActiveHikeProgressTracker.instance.ensureRouteLoadedForSession(
          restored,
        ),
      );
      if (restored.mode == ActiveHikeMode.descent) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            unawaited(TrackingController.instance.startDescentKeepAlive(restored));
          }
        });
      }
    }
    if (widget.autoStartTracking && !_isDescentMode) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_attemptAutoStartTracking());
      });
    } else if (restored != null &&
        restored.mode == ActiveHikeMode.ascent &&
        restored.isRecording &&
        !TrackingController.instance.isRecording &&
        !TrackingController.instance.isPaused) {
      _autoStartingTracking = true;
      _panelTrackingController.value = 0.0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(
            _startTrackingFromMap(
              skipPackingConfirmation: true,
              isAutoStart: true,
            ),
          );
        }
      });
    }
  }

  @override
  void didUpdateWidget(MapPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.testController != widget.testController) {
      _detachTestController(oldWidget.testController);
      _attachTestController(widget.testController);
    }
    if (widget.autoStartTracking &&
        !oldWidget.autoStartTracking &&
        !_isDescentMode) {
      _autoStartingTracking = !_isTrackingActive;
      if (_autoStartingTracking) {
        _panelTrackingController.value = 0.0;
      }
      _autoStartAttempted = false;
      unawaited(_attemptAutoStartTracking());
    }
  }

  void _attachTestController(MapPageTestController? controller) {
    if (controller == null) return;
    controller._onTapPoint = _handleTapAtLatLng;
    controller._onSelectWaypoint = (item) {
      if (mounted) _selectedWaypointNotifier.value = item;
    };
    controller._onSetOverlayState = ({
      bool? directionsOpen,
      bool? userPanned,
      bool? is3dMode,
      bool? trail3dOffline,
    }) {
      if (!mounted) return;
      final needsRebuild =
          (directionsOpen != null && directionsOpen != _directionsOpen) ||
              (is3dMode != null && is3dMode != _is3dMode);
      if (directionsOpen != null) _directionsOpen = directionsOpen;
      if (is3dMode != null) _is3dMode = is3dMode;
      if (userPanned != null) _userPannedMap = userPanned;
      if (trail3dOffline != null) {
        _trail3dOfflineNotifier.value = trail3dOffline;
      }
      if (needsRebuild) setState(() {});
    };
  }

  void _detachTestController(MapPageTestController? controller) {
    if (controller == null) return;
    controller._onTapPoint = null;
    controller._onSelectWaypoint = null;
    controller._onSetOverlayState = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Cabang tab yang tidak aktif dibungkus TickerMode(enabled: false) oleh
    // go_router, jadi ini penanda Peta sedang terlihat atau tidak.
    _tabVisible = TickerMode.valuesOf(context).enabled;
    _syncLocationLease();
    // Inset sistem mentah dari kerangka tab; di dalam Scaffold ber-extendBody
    // padding bawah sudah termasuk tinggi navbar dan viewPadding dibuang.
    final bottomInset = HiqeoSystemInset.bottomOf(context);
    if (bottomInset != _systemInset) {
      _systemInset = bottomInset;
      _updateMapOrnaments();
    }
    final brightness = Theme.of(context).brightness;
    if (_lastBrightness == brightness) return;
    _lastBrightness = brightness;
    if (_styleReady) {
      unawaited(_syncLayerPalette());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // `inactive` terjadi saat dialog izin sistem tampil; jangan lepas lease.
    switch (state) {
      case AppLifecycleState.resumed:
        _appActive = true;
        _syncLocationLease();
        // Pengguna mungkin baru menyalakan lokasi atau memberi izin di
        // pengaturan.
        unawaited(_location.refresh());
        unawaited(_groupPlanStore.load());
        if (_blockingPermissionReport != null) {
          unawaited(_recheckInPlaceLocationGate());
        }
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _appActive = false;
        _syncLocationLease();
      case AppLifecycleState.inactive:
        break;
    }
  }

  void _syncMapTrackingNavVisibility({bool deferred = false}) {
    final active = _tabVisible && _isTrackingActive;
    final onRoute = _tabVisible;
    if (deferred) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        NavBarVisibilityController.instance.setRouteScreenOpen(_tabVisible);
        NavBarVisibilityController.instance.setMapTrackingActive(
          _tabVisible && _isTrackingActive,
        );
      });
    } else {
      NavBarVisibilityController.instance.setRouteScreenOpen(onRoute);
      NavBarVisibilityController.instance.setMapTrackingActive(active);
    }
  }

  void _syncLocationLease() {
    final wanted = _tabVisible && _appActive;
    if (wanted && _lease == null) {
      _lease = _location.acquire();
    } else if (!wanted && _lease != null) {
      _lease!.release();
      _lease = null;
    }
    _syncMapTrackingNavVisibility(deferred: true);
  }

  void _syncLocationDerivedNotifiers() {
    final pt = _userPoint;
    if (_userPointNotifier.value != pt) {
      _userPointNotifier.value = pt;
    }
    final active = _isTrackingActive || _isDescentMode || _autoStartingTracking;
    if (!active) {
      _nextPostProgressNotifier.value = null;
      return;
    }
    final route = _effectiveRoute;
    final ascentRoute = _ascentGpxRoute ?? route;
    NextPostProgress? next;
    if (route != null && route.points.length >= 2 && ascentRoute != null) {
      if (ActiveHikeSessionStore.instance.cached?.isActiveHike == true) {
        ActiveHikeProgressTracker.instance.attachRoute(
          ascentRoute: ascentRoute,
          isDescentMode: _isDescentMode,
          userPosition: pt?.position,
        );
        next = ActiveHikeProgressTracker.instance.progressNotifier.value;
        unawaited(
          TrackingController.instance.syncHikingNotificationNow(
            isDescentMode: _isDescentMode,
          ),
        );
      } else {
        next = computeNextPostProgress(
          route: route,
          userPosition: pt?.position,
          isDescentMode: _isDescentMode,
          ascentWaypoints: _ascentGpxRoute?.waypoints,
        );
      }
    } else {
      next = ActiveHikeProgressTracker.instance.progressNotifier.value ??
          widget.restoredActiveHike?.toStoredProgress() ??
          computeNextPostProgress(
            route: route,
            userPosition: pt?.position,
            isDescentMode: _isDescentMode,
            ascentWaypoints: _ascentGpxRoute?.waypoints,
          );
    }
    if (_nextPostProgressNotifier.value != next) {
      _nextPostProgressNotifier.value = next;
    }
  }

  void _syncRouteDerivedState() {
    _routeWaypointItems = buildRouteWaypointItems(_effectiveRoute);
    final selected = _selectedWaypointNotifier.value;
    if (selected != null &&
        !_routeWaypointItems.any((w) => w.name == selected.name)) {
      _selectedWaypointNotifier.value = null;
    }
    _syncLocationDerivedNotifiers();
  }

  void _onLocationChanged() {
    if (!mounted) return;
    // Melepas lease dari didChangeDependencies terjadi saat fase build; setState
    // di sana dilarang, jadi tunda sampai frame selesai.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onLocationChanged();
      });
      return;
    }
    _syncLocationDerivedNotifiers();
    unawaited(_pushPositionData());
    _checkSummitArrival();
    if (_blockingPermissionReport != null) {
      unawaited(_recheckInPlaceLocationGate());
    }
  }

  void _onHikePlanChanged() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void dispose() {
    _detachTestController(widget.testController);
    NavBarVisibilityController.instance.setRouteScreenOpen(false);
    NavBarVisibilityController.instance.setMapTrackingActive(false);
    _permissionPollTimer?.cancel();
    _permissionPollTimer = null;
    _guidanceSub?.cancel();
    _guidanceSub = null;
    WidgetsBinding.instance.removeObserver(this);
    _groupPlanStore.removeListener(_onHikePlanChanged);
    _location.removeListener(_onLocationChanged);
    _lease?.release();
    _lease = null;
    TrackingController.instance.removeListener(_onLiveTrackingTick);
    _trackTimer?.cancel();
    if (_ownsGuidanceService) {
      _guidanceService.dispose();
    }
    _mapBearingDeg.dispose();
    _userPannedMapNotifier.dispose();
    _trail3dOfflineNotifier.dispose();
    _userPointNotifier.dispose();
    _nextPostProgressNotifier.dispose();
    _selectedWaypointNotifier.dispose();
    _offlineController.dispose();
    _panelTrackingAnimation.dispose();
    _topBarAnim.dispose();
    _fabsAnim.dispose();
    _bottomPanelAnim.dispose();
    _entranceController.dispose();
    _panelTrackingController.dispose();
    super.dispose();
  }

  void _onLiveTrackingTick() {
    if (!mounted) return;
    final isRecording = _isTrackingActive;
    final hasGuidanceAccess = _showDirectionsButton;
    NavBarVisibilityController.instance.setMapTrackingActive(
      _tabVisible && isRecording,
    );
    if (isRecording) {
      if (_panelTrackingController.status != AnimationStatus.reverse &&
          _panelTrackingController.value > 0) {
        _panelTrackingController.reverse();
      }
    } else {
      if (_panelTrackingController.status != AnimationStatus.forward &&
          _panelTrackingController.value < 1.0) {
        _panelTrackingController.forward();
      }
    }
    if (!hasGuidanceAccess) {
      if (_directionsOpen) {
        _closeDirections();
      }
      _straightLineAcknowledged = false;
    }
    final changed = isRecording != _lastKnownTrackingActive ||
        hasGuidanceAccess != _lastKnownHasGuidance;
    _lastKnownTrackingActive = isRecording;
    _lastKnownHasGuidance = hasGuidanceAccess;
    _syncLocationDerivedNotifiers();
    unawaited(_refreshTrack());
    if (changed) {
      setState(() {});
    }
  }

  Future<void> _loadGpxRoute() async {
    try {
      TrackRoute? route;
      if (widget._hasCustomGpxLoader &&
          widget.initialPackage == null &&
          widget.initialTrail == null) {
        route = await widget.gpxRouteLoader();
      } else {
        final trailAsset =
            _selectedTrail?.gpxAssetPath ?? _selectedPackage?.gpxAssetPath;
        if (trailAsset != null && trailAsset.isNotEmpty) {
          try {
            route = await GpxLoader.loadAsset(
              trailAsset,
              id: _selectedTrail?.id ?? _selectedPackage?.id,
              defaultName:
                  _selectedTrail?.name ?? _selectedPackage?.name ?? 'Jalur',
            );
          } catch (_) {
            route = null;
          }
        }
        // Gunakan fallback ke koordinat trail hanya jika berkas GPX tidak ada,
        // agar tidak menggambar garis lurus buatan di atas jalur gunung asli.
        if ((route == null || route.isEmpty) &&
            (trailAsset == null || trailAsset.isEmpty)) {
          if (_selectedTrail != null && _selectedTrail!.points.length >= 2) {
            route = TrackRoute.fromPoints(
              id: _selectedTrail!.id,
              name: _selectedTrail!.name,
              points: _selectedTrail!.points
                  .map((p) => TrackRoutePoint(lat: p.lat, lon: p.lon))
                  .toList(growable: false),
            );
          } else {
            route = await widget.gpxRouteLoader();
          }
        }
      }
      if (!mounted || route == null || route.isEmpty) return;
      _ascentGpxRoute = route;
      _gpxRoute = _isDescentMode ? route.reversed() : route;
      _syncRouteDerivedState();
      if (mounted) {
        setState(() {});
      }
      await _pushGpxRouteData();
      unawaited(_maybeApplyInitialCamera());
    } catch (_) {
      // Gagal membaca GPX opsional tidak boleh menghentikan halaman Peta.
    }
  }

  Future<void> _loadCatalog() async {
    if (!_catalogLoading || _catalogError != null) {
      setState(() {
        _catalogLoading = true;
        _catalogError = null;
      });
    }
    try {
      final catalog = await widget.catalogLoader();
      if (!mounted) return;
      setState(() {
        _catalog = catalog;
        _catalogLoading = false;
        if (widget.initialPackage == null && catalog.packages.isEmpty) {
          _selectedPackage = null;
          _selectedTrail = null;
        }
      });
    } catch (error) {
      if (kDebugMode) {
        debugPrint('MapPage._loadCatalog failed: $error');
      }
      if (!mounted) return;
      setState(() {
        _catalogLoading = false;
        _catalogError = 'Daftar paket peta belum bisa dimuat. Coba lagi nanti.';
      });
    }
  }

  Future<void> _refreshTrack() async {
    if (_trackRefreshInFlight) return;
    _trackRefreshInFlight = true;
    try {
      final snapshot = await widget.trackSource.load();
      if (!mounted) return;
      final latestChanged =
          snapshot.latestPoint?.timestampUtc != _latestPoint?.timestampUtc;
      final listChanged = snapshot.points.length != _trackPoints.length;
      final hadError = _trackError != null;
      // Polling tiap beberapa detik sering tidak menemukan data baru; lewati
      // rebuild dan dorongan GeoJSON agar layar tidak di-render percuma.
      if (!latestChanged && !listChanged && !hadError) return;
      _trackPoints = snapshot.points;
      _latestPoint = snapshot.latestPoint;
      _trackError = null;
      _syncLocationDerivedNotifiers();
      if (latestChanged || listChanged) {
        if (_guidanceService.isRunning) {
          _guidanceService.syncRecordedTrail(_trackPoints);
        }
        await _pushTrackData();
        await _pushPositionData();
        _checkSummitArrival();
        unawaited(_maybeApplyInitialCamera());
      }
    } catch (error) {
      if (kDebugMode) {
        debugPrint('MapPage._refreshTrack failed: $error');
      }
      if (!mounted) return;
      _trackError = 'Jejak perjalanan di perangkat belum dapat dibaca.';
    } finally {
      _trackRefreshInFlight = false;
    }
  }

  void _selectPackage(MountainMapPackage package) {
    final snap = resolveReturn2dCamera(packageBounds: package.offline.bounds);
    setState(() {
      _selectedPackage = package;
      _selectedTrail = package.trails.isEmpty ? null : package.trails.first;
      _cameraInitialized = false;
      _pendingRestore2dCamera = null;
      _map2dInitialViewport = _viewportFromSnapshot(snap);
    });
    _offlineController.select(package);
    unawaited(_pushSelectedTrailData());
    if (_styleReady && _map != null) {
      _cameraInitialized = true;
      unawaited(_fitSelectedPackage());
    }
  }

  String? _markerNameForKind(Map2dWaypointKind kind) {
    for (final item in _routeWaypointItems) {
      if (item.kind == kind) return item.name;
    }
    return null;
  }

  String? _resolveEndMarkerLabel() {
    final endPt = _gpxRoute?.endPoint;
    final summitPt = _gpxRoute?.summitPoint;
    if (endPt != null &&
        summitPt != null &&
        distanceMeters(endPt.position, summitPt.position) > 150.0) {
      return 'Akhir Jalur';
    }
    return _markerNameForKind(Map2dWaypointKind.summit);
  }

  Future<void> _pushGpxRouteData() async {
    _syncRouteDerivedState();
    final routeSource = _gpxRouteSource;
    final startSource = _gpxStartSource;
    final endSource = _gpxEndSource;
    final waypointsSource = _gpxWaypointsSource;
    if (routeSource == null || startSource == null || endSource == null) return;
    final sig =
        '${_gpxRoute?.id ?? ''}:${_gpxRoute?.points.length ?? 0}:${_gpxRoute?.waypoints.length ?? 0}:${_isDescentMode ? 'd' : 'a'}';
    if (_lastPushedRouteSignature == sig) return;
    _lastPushedRouteSignature = sig;
    try {
      await routeSource.updateGeoJSON(trackRouteLineToGeoJson(_gpxRoute));
      await startSource.updateGeoJSON(
        trackRouteMarkerToGeoJson(
          _gpxRoute?.startPoint,
          role: 'start',
          name: _markerNameForKind(Map2dWaypointKind.basecamp),
        ),
      );
      await endSource.updateGeoJSON(
        trackRouteMarkerToGeoJson(
          _gpxRoute?.endPoint,
          role: 'end',
          name: _resolveEndMarkerLabel(),
        ),
      );
    } catch (error) {
      _lastPushedRouteSignature = null;
      _reportMapIssue('Gagal memperbarui layer jalur GPX: $error');
    }
    if (waypointsSource != null) {
      try {
        await waypointsSource.updateGeoJSON(
          trackRouteWaypointsToGeoJson(_routeWaypointItems),
        );
      } catch (error, stackTrace) {
        if (kDebugMode) {
          debugPrint('Gagal memperbarui waypoint 2D: $error');
        }
        unawaited(
          HiqeoMonitoring.captureException(
            error,
            stackTrace,
            context: 'map.waypoints_2d_update',
          ),
        );
      }
    }
  }

  Future<void> _pushTrackData() async {
    final trackSig =
        '${_trackPoints.length}:${_latestPoint?.timestampUtc.microsecondsSinceEpoch ?? 0}';
    final source = _trackSource;
    if (source == null || _lastPushedTrackSignature == trackSig) return;
    _lastPushedTrackSignature = trackSig;
    try {
      await source.updateGeoJSON(trackPointsToGeoJson(_trackPoints));
    } catch (error) {
      _lastPushedTrackSignature = null;
      _reportMapIssue('Gagal memperbarui layer jejak: $error');
    }
  }

  Future<void> _pushPositionData() async {
    final pt = _userPoint;
    final sig = pt == null
        ? 'none'
        : '${pt.lat.toStringAsFixed(6)},${pt.lon.toStringAsFixed(6)}';
    if (_lastPushedPositionSignature == sig) return;
    final now = DateTime.now();
    if (_lastPushedPositionAt != null &&
        now.difference(_lastPushedPositionAt!) <
            const Duration(milliseconds: 180)) {
      return;
    }
    _lastPushedPositionSignature = sig;
    _lastPushedPositionAt = now;
    final source = _positionSource;
    if (source == null) return;
    try {
      await source.updateGeoJSON(trackPointToGeoJson(pt));
    } catch (error) {
      _lastPushedPositionSignature = null;
      _reportMapIssue('Gagal memperbarui titik posisi: $error');
    }
  }

  void _reportMapIssue(String message) {
    if (!mounted) return;
    if (kDebugMode) {
      debugPrint(message);
    }
  }

  CameraViewportState _viewportFromSnapshot(MapCameraSnapshot snap) =>
      CameraViewportState(
        center: Point(coordinates: Position(snap.lon, snap.lat)),
        zoom: snap.zoom,
        bearing: snap.bearing,
        pitch: _is3dMode ? _terrain3dPitchDeg : 0.0,
      );

  void _onMapCreated(MapboxMap map) {
    _map = map;
    try {
      map.addInteraction(
        TapInteraction.onMap(_onMapTap),
        interactionID: 'hiqeo-waypoint-tap',
      );
    } catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint('Gagal memasang TapInteraction waypoint: $error');
      }
      unawaited(
        HiqeoMonitoring.captureException(
          error,
          stackTrace,
          context: 'map.waypoint_tap_interaction',
        ),
      );
    }
    final restore = _pendingRestore2dCamera;
    if (restore != null) {
      unawaited(_applyCameraSnapshotNow(map, restore));
    }
    // Matikan skala & kompas bawaan Mapbox (diganti tombol indikator utara Hiqeo).
    unawaited(
      map.scaleBar
          .updateSettings(ScaleBarSettings(enabled: false))
          .catchError((Object _) {}),
    );
    unawaited(
      map.compass
          .updateSettings(CompassSettings(enabled: false))
          .catchError((Object _) {}),
    );
    _updateMapOrnaments(force: true);
    unawaited(_checkAlreadyLoadedStyle(map));
  }

  Future<void> _checkAlreadyLoadedStyle(MapboxMap map) async {
    try {
      final loaded = await map.isStyleLoaded();
      if (loaded && mounted && _map == map && !_layersInstalled) {
        await _onStyleLoaded();
      }
    } catch (_) {}
  }

  Future<void> _applyCameraSnapshotNow(
    MapboxMap map,
    MapCameraSnapshot snap,
  ) async {
    try {
      await map.setCamera(
        CameraOptions(
          center: Point(coordinates: Position(snap.lon, snap.lat)),
          zoom: snap.zoom,
          bearing: snap.bearing,
          pitch: _is3dMode ? _terrain3dPitchDeg : 0.0,
        ),
      );
    } catch (_) {}
  }

  Future<void> _applyPending2dRestore(
    MapboxMap map,
    MapCameraSnapshot restore,
  ) async {
    _cameraInitialized = true;
    _overviewApplied = true;
    _last2dCenterLat = restore.lat;
    _last2dCenterLon = restore.lon;
    _last2dZoom = restore.zoom;
    _last2dBearing = restore.bearing;
    _mapBearingDeg.value = _normalizeMapBearing(restore.bearing);
    _pendingRestore2dCamera = null;
    await _applyCameraSnapshotNow(map, restore);

    // Pastikan kamera 2D/3D tidak tertimpa kamera bawaan style setelah layout native selesai.
    Future<void>.delayed(const Duration(milliseconds: 180), () async {
      if (!mounted || _userPannedMap || _map != map) return;
      try {
        final current = await map.getCameraState();
        final lat = current.center.coordinates.lat.toDouble();
        final lon = current.center.coordinates.lng.toDouble();
        final drifted = !lat.isFinite ||
            !lon.isFinite ||
            (lat == 0.0 && lon == 0.0) ||
            distanceMeters(
                  LatLng(lat, lon),
                  LatLng(restore.lat, restore.lon),
                ) >
                50000.0;
        if (drifted && mounted && !_userPannedMap) {
          await _applyCameraSnapshotNow(map, restore);
        }
      } catch (_) {}
    });
  }

  void _onCameraChanged(CameraChangedEventData event) {
    if (!_cameraInitialized) return;
    final cam = event.cameraState;
    final lat = cam.center.coordinates.lat.toDouble();
    final lon = cam.center.coordinates.lng.toDouble();
    if (!lat.isFinite ||
        !lon.isFinite ||
        lat.abs() > 90.0 ||
        lon.abs() > 180.0) {
      return;
    }
    if (lat == 0.0 && lon == 0.0) return;
    _last2dCenterLat = lat;
    _last2dCenterLon = lon;
    _last2dZoom = cam.zoom;
    _last2dBearing = cam.bearing;
    final next = _normalizeMapBearing(cam.bearing);
    if ((next - _mapBearingDeg.value).abs() < 0.25) return;
    _mapBearingDeg.value = next;
  }

  void _onBottomPanelSizeChanged(ui.Size size) {
    if (!mounted) return;
    if ((size.height - _bottomPanelHeight).abs() < 1.0) return;
    _bottomPanelHeight = size.height;
    _updateMapOrnaments();
  }

  /// Menaikkan logo dan tombol atribusi Mapbox tepat di atas panel bawah aktif.
  void _updateMapOrnaments({bool force = false}) {
    final map = _map;
    if (map == null) return;
    final double margin = (!_sheetVisible && _bottomPanelHeight > 0)
        ? (_currentBottomPanelOffset + _bottomPanelHeight + 10.0)
        : mapOrnamentBottomMargin(_systemInset);
    if (!force && (margin - _lastAppliedOrnamentMargin).abs() < 1.0) {
      return;
    }
    _lastAppliedOrnamentMargin = margin;
    unawaited(
      map.logo
          .updateSettings(LogoSettings(marginBottom: margin))
          .catchError((Object _) {}),
    );
    unawaited(
      map.attribution
          .updateSettings(AttributionSettings(marginBottom: margin))
          .catchError((Object _) {}),
    );
  }

  void _onMapLoadError(MapLoadingErrorEventData event) {
    if (!mounted) return;
    if (kDebugMode) {
      debugPrint('Peta gagal dimuat: ${event.message}');
    }
  }

  void _onMapTap(MapContentGestureContext gesture) {
    final lat = gesture.point.coordinates.lat.toDouble();
    final lng = gesture.point.coordinates.lng.toDouble();
    _handleTapAtLatLng(LatLng(lat, lng));
  }

  void _handleTapAtLatLng(LatLng tapPoint) {
    if (!mounted || _routeWaypointItems.isEmpty) return;
    final hit = findTappedWaypoint(
      tapPoint: tapPoint,
      waypoints: _routeWaypointItems,
      zoom: _last2dZoom ?? 13.5,
    );
    if (hit != null) {
      unawaited(HapticFeedback.selectionClick());
    }
    if (_selectedWaypointNotifier.value != hit) {
      _selectedWaypointNotifier.value = hit;
    }
  }

  Future<void> _onStyleLoaded() async {
    final map = _map;
    if (_layersInstalled || !mounted || map == null) return;
    _layersInstalled = true;
    _syncRouteDerivedState();

    final colors = HiqeoColors.of(context);
    try {
      await hideMapboxDefaultPoiAndLabelLayers(map);
      final gpxRouteSource = GeoJsonSource(
        id: _gpxRouteSourceId,
        data: trackRouteLineToGeoJson(_gpxRoute),
      );
      final gpxStartSource = GeoJsonSource(
        id: _gpxStartSourceId,
        data: trackRouteMarkerToGeoJson(
          _gpxRoute?.startPoint,
          role: 'start',
          name: _markerNameForKind(Map2dWaypointKind.basecamp),
        ),
      );
      final gpxEndSource = GeoJsonSource(
        id: _gpxEndSourceId,
        data: trackRouteMarkerToGeoJson(
          _gpxRoute?.endPoint,
          role: 'end',
          name: _resolveEndMarkerLabel(),
        ),
      );
      final trackSource = GeoJsonSource(
        id: _trackSourceId,
        data: trackPointsToGeoJson(_trackPoints),
      );
      final positionSource = GeoJsonSource(
        id: _positionSourceId,
        data: trackPointToGeoJson(_userPoint),
      );
      final guidanceTrailSource = GeoJsonSource(
        id: _guidanceTrailSourceId,
        data: latLngsToGeoJsonLine(const <LatLng>[]),
      );
      final guidanceStraightSource = GeoJsonSource(
        id: _guidanceStraightSourceId,
        data: latLngsToGeoJsonLine(const <LatLng>[]),
      );
      final guidanceTargetSource = GeoJsonSource(
        id: _guidanceTargetSourceId,
        data: latLngToGeoJsonPoint(null),
      );

      await map.addSource(gpxRouteSource);
      await map.addSource(gpxStartSource);
      await map.addSource(gpxEndSource);
      await map.addSource(trackSource);
      await map.addSource(positionSource);
      await map.addSource(guidanceTrailSource);
      await map.addSource(guidanceStraightSource);
      await map.addSource(guidanceTargetSource);
      for (final layer in _coreMapLayers(colors)) {
        await map.addLayer(layer);
      }

      _gpxRouteSource = gpxRouteSource;
      _gpxStartSource = gpxStartSource;
      _gpxEndSource = gpxEndSource;
      _trackSource = trackSource;
      _positionSource = positionSource;
      _guidanceTrailSource = guidanceTrailSource;
      _guidanceStraightSource = guidanceStraightSource;
      _guidanceTargetSource = guidanceTargetSource;
      _lastPushedRouteSignature =
          '${_gpxRoute?.id ?? ''}:${_gpxRoute?.points.length ?? 0}:${_gpxRoute?.waypoints.length ?? 0}:${_isDescentMode ? 'd' : 'a'}';
      _lastPushedTrackSignature =
          '${_trackPoints.length}:${_latestPoint?.timestampUtc.microsecondsSinceEpoch ?? 0}';
      _lastPushedPositionSignature = null;
      _lastPushedPositionAt = null;
      if (!mounted) return;
      setState(() {
        _styleReady = true;
      });
      await _installWaypointLayers(map);
      if (_is3dMode) {
        await _apply3dTerrain(map, enabled: true);
      }
      if (_directionsOpen) {
        unawaited(_updateGuidanceMapLayers(_guidanceService.currentState));
      }
      final pendingRestore = _pendingRestore2dCamera;
      if (pendingRestore != null) {
        await _applyPending2dRestore(map, pendingRestore);
      } else {
        await _maybeApplyInitialCamera();
      }
    } catch (error, stackTrace) {
      if (!mounted) return;
      _reportMapIssue('Gagal menyiapkan layer peta: $error');
      unawaited(
        HiqeoMonitoring.captureException(
          error,
          stackTrace,
          context: 'map.core_layers_init',
        ),
      );
    }
  }

  Future<void> _installWaypointLayers(MapboxMap map) async {
    try {
      final gpxWaypointsSource = GeoJsonSource(
        id: _gpxWaypointsSourceId,
        data: trackRouteWaypointsToGeoJson(_routeWaypointItems),
      );
      await map.addSource(gpxWaypointsSource);
      _gpxWaypointsSource = gpxWaypointsSource;
      await map.addLayer(_waypointMarkerLayer());
    } catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint('Gagal memasang source/marker waypoint 2D: $error');
      }
      unawaited(
        HiqeoMonitoring.captureException(
          error,
          stackTrace,
          context: 'map.waypoints_2d_source',
        ),
      );
    }

    for (final layer in _waypointLabelLayers()) {
      try {
        await map.addLayer(layer);
      } catch (error, stackTrace) {
        if (kDebugMode) {
          debugPrint('Gagal memasang SymbolLayer ${layer.id}: $error');
        }
        unawaited(
          HiqeoMonitoring.captureException(
            error,
            stackTrace,
            context: 'map.waypoints_2d_symbol_layer',
            extras: <String, Object?>{'layer_id': layer.id},
          ),
        );
      }
    }
  }

  List<Layer> _coreMapLayers(HiqeoColors colors) => <Layer>[
        LineLayer(
          id: _gpxRouteCasingLayerId,
          sourceId: _gpxRouteSourceId,
          lineColor: colors.background.toARGB32(),
          lineWidth: 10.0,
          lineJoin: LineJoin.ROUND,
          lineCap: LineCap.ROUND,
        ),
        LineLayer(
          id: _gpxRouteLayerId,
          sourceId: _gpxRouteSourceId,
          lineColor: colors.primary.toARGB32(),
          lineWidth: 4.5,
          lineJoin: LineJoin.ROUND,
          lineCap: LineCap.ROUND,
        ),
        LineLayer(
          id: _trackCasingLayerId,
          sourceId: _trackSourceId,
          lineColor: colors.background.toARGB32(),
          lineWidth: 5.5,
          lineJoin: LineJoin.ROUND,
          lineCap: LineCap.ROUND,
        ),
        // Jejak rekaman user: garis kuning-jingga (Amber) agar kontras terhadap jalur GPX resmi
        LineLayer(
          id: _trackLayerId,
          sourceId: _trackSourceId,
          lineColor: const Color(0xFFF59E0B).toARGB32(),
          lineWidth: 3.2,
          lineJoin: LineJoin.ROUND,
          lineCap: LineCap.ROUND,
        ),
        // Garis panduan Backtrack: Sky Cyan 5,5 px agar menonjol di atas jalur & jejak rekaman
        LineLayer(
          id: _guidanceTrailBaseLayerId,
          sourceId: _guidanceTrailSourceId,
          lineColor: const Color(0xFF0EA5E9).toARGB32(),
          lineWidth: 5.5,
          lineJoin: LineJoin.ROUND,
          lineCap: LineCap.ROUND,
        ),
        // Lapisan atas titik mengalir putih 2 px pola 4/8
        LineLayer(
          id: _guidanceTrailDotsLayerId,
          sourceId: _guidanceTrailSourceId,
          lineColor: Colors.white.toARGB32(),
          lineWidth: 2.0,
          lineDasharray: <double?>[4.0, 8.0],
          lineJoin: LineJoin.ROUND,
          lineCap: LineCap.ROUND,
        ),
        // Garis lurus: warning 3,5 px pola 7/5 mengalir searah target
        LineLayer(
          id: _guidanceStraightLayerId,
          sourceId: _guidanceStraightSourceId,
          lineColor: colors.warning.toARGB32(),
          lineWidth: 3.5,
          lineDasharray: <double?>[7.0, 5.0],
          lineJoin: LineJoin.ROUND,
          lineCap: LineCap.ROUND,
        ),
        // Titik target: cincin 7 dp (Sky Cyan pada mode backtrack, warning pada garis lurus)
        CircleLayer(
          id: _guidanceTargetLayerId,
          sourceId: _guidanceTargetSourceId,
          circleRadius: 7.0,
          circleColor: Colors.transparent.toARGB32(),
          circleStrokeColor: const Color(0xFF0EA5E9).toARGB32(),
          circleStrokeWidth: 2.5,
        ),
        CircleLayer(
          id: _gpxStartMarkerLayerId,
          sourceId: _gpxStartSourceId,
          circleColor: _gpxStartMarkerColor.toARGB32(),
          circleRadius: 7,
          circleStrokeColor: Colors.white.toARGB32(),
          circleStrokeWidth: 2.5,
        ),
        CircleLayer(
          id: _gpxEndMarkerLayerId,
          sourceId: _gpxEndSourceId,
          circleColor: _gpxEndMarkerColor.toARGB32(),
          circleRadius: 7,
          circleStrokeColor: Colors.white.toARGB32(),
          circleStrokeWidth: 2.5,
        ),
        CircleLayer(
          id: _positionHaloLayerId,
          sourceId: _positionSourceId,
          circleColor: colors.primary.withValues(alpha: 0.20).toARGB32(),
          circleOpacity: 0.6,
          circleRadius: 16,
        ),
        CircleLayer(
          id: _positionDotLayerId,
          sourceId: _positionSourceId,
          circleColor: colors.primary.toARGB32(),
          circleRadius: 7,
          circleStrokeColor: colors.background.toARGB32(),
          circleStrokeWidth: 3,
        ),
      ];

  CircleLayer _waypointMarkerLayer() => CircleLayer(
        id: _gpxWaypointsMarkerLayerId,
        sourceId: _gpxWaypointsSourceId,
        circleColor: _gpxWaypointMarkerColor.toARGB32(),
        circleRadius: 6.0,
        circleStrokeColor: Colors.white.toARGB32(),
        circleStrokeWidth: 2.0,
      );

  List<SymbolLayer> _waypointLabelLayers() => <SymbolLayer>[
        SymbolLayer(
          id: _gpxWaypointsLabelLayerId,
          sourceId: _gpxWaypointsSourceId,
          textFieldExpression: const <Object>['get', 'name'],
          textSize: 11.5,
          textColor: Colors.white.toARGB32(),
          textHaloColor: const Color(0xFF080B12).toARGB32(),
          textHaloWidth: 1.8,
          textHaloBlur: 0.4,
          textOffset: const <double>[0.0, 1.15],
          textAnchor: TextAnchor.TOP,
          textAllowOverlap: false,
          textIgnorePlacement: false,
          textPadding: 5.0,
          textMaxWidth: 9.0,
        ),
        SymbolLayer(
          id: _gpxStartLabelLayerId,
          sourceId: _gpxStartSourceId,
          textFieldExpression: const <Object>['get', 'name'],
          textSize: 11.5,
          textColor: Colors.white.toARGB32(),
          textHaloColor: const Color(0xFF080B12).toARGB32(),
          textHaloWidth: 1.8,
          textHaloBlur: 0.4,
          textOffset: const <double>[0.0, 1.25],
          textAnchor: TextAnchor.TOP,
          textAllowOverlap: false,
          textIgnorePlacement: false,
          textPadding: 5.0,
          textMaxWidth: 9.0,
        ),
        SymbolLayer(
          id: _gpxEndLabelLayerId,
          sourceId: _gpxEndSourceId,
          textFieldExpression: const <Object>['get', 'name'],
          textSize: 11.5,
          textColor: Colors.white.toARGB32(),
          textHaloColor: const Color(0xFF080B12).toARGB32(),
          textHaloWidth: 1.8,
          textHaloBlur: 0.4,
          textOffset: const <double>[0.0, 1.25],
          textAnchor: TextAnchor.TOP,
          textAllowOverlap: false,
          textIgnorePlacement: false,
          textPadding: 5.0,
          textMaxWidth: 9.0,
        ),
      ];

  /// Gaya dasar peta sengaja tidak diganti saat tema berubah; hanya layer
  /// jalur, jejak, dan posisi yang diwarnai ulang agar tetap kontras.
  Future<void> _syncLayerPalette() async {
    final map = _map;
    if (map == null || !_styleReady) return;
    final colors = HiqeoColors.of(context);
    try {
      for (final layer in _coreMapLayers(colors)) {
        await map.updateLayer(layer);
      }
    } catch (error) {
      _reportMapIssue('Gagal memperbarui warna layer peta: $error');
    }
  }

  Future<void> _maybeApplyInitialCamera() async {
    if (!_styleReady || _cameraInitialized || _pendingRestore2dCamera != null) {
      return;
    }
    if (_selectedPackage != null) {
      _cameraInitialized = true;
      await _fitSelectedPackage();
      return;
    }
    final gpxRoute = _gpxRoute;
    if (gpxRoute != null && gpxRoute.isNotEmpty) {
      _cameraInitialized = true;
      await _fitGpxRoute();
      return;
    }
    final point = _latestPoint;
    if (point != null) {
      _cameraInitialized = true;
      await _centerOn(point.position, 14);
      return;
    }
    if (_overviewApplied) return;
    _overviewApplied = true;
    await _showOverview();
  }

  Future<void> _showOverview() async {
    final map = _map;
    if (map == null) return;
    try {
      await map.setCamera(CameraOptions(
        center: Point(coordinates: Position(110.3695, -7.5)),
        zoom: 4.5,
        bearing: 0,
        pitch: 0,
      ));
    } catch (error) {
      _overviewApplied = false;
      _reportMapIssue('Gagal mengatur kamera awal: $error');
    }
  }

  bool _isValidBoundsCamera(CameraOptions camera, GeoBounds bounds) {
    final coords = camera.center?.coordinates;
    if (coords == null) return false;
    final lat = coords.lat.toDouble();
    final lon = coords.lng.toDouble();
    if (!lat.isFinite ||
        !lon.isFinite ||
        lat.abs() > 90.0 ||
        lon.abs() > 180.0) {
      return false;
    }
    if (lat == 0.0 && lon == 0.0) return false;
    if (bounds.isValid &&
        distanceMeters(LatLng(lat, lon), bounds.center) > 150000.0) {
      return false;
    }
    return true;
  }

  Future<void> _fitSelectedPackage() async {
    final package = _selectedPackage;
    final map = _map;
    if (package == null || map == null || !_styleReady) return;
    final bounds = package.offline.bounds;
    try {
      final camera = await map.cameraForCoordinateBounds(
        CoordinateBounds(
          southwest: Point(coordinates: Position(bounds.west, bounds.south)),
          northeast: Point(coordinates: Position(bounds.east, bounds.north)),
          infiniteBounds: false,
        ),
        MbxEdgeInsets(top: 160, left: 40, bottom: 240, right: 40),
        0,
        _is3dMode ? _terrain3dPitchDeg : 0,
        package.offline.maxZoom.toDouble(),
        null,
      );
      if (!mounted || _selectedPackage?.id != package.id) return;
      if (_isValidBoundsCamera(camera, bounds)) {
        await map.setCamera(camera);
      } else {
        await map.setCamera(
          CameraOptions(
            center: Point(
              coordinates: Position(bounds.center.lon, bounds.center.lat),
            ),
            zoom: 13.5,
            bearing: 0.0,
            pitch: _is3dMode ? _terrain3dPitchDeg : 0.0,
          ),
        );
      }
      _overviewApplied = true;
    } catch (error) {
      _reportMapIssue('Gagal mengarahkan kamera ke paket: $error');
    }
  }

  Future<void> _fitGpxRoute() async {
    final route = _gpxRoute;
    final map = _map;
    if (route == null || route.isEmpty || map == null || !_styleReady) return;
    final bounds = route.bounds;
    final bottomPad = mapSheetBottomOffset(_systemInset) + 140;
    try {
      final camera = await map.cameraForCoordinateBounds(
        CoordinateBounds(
          southwest: Point(coordinates: Position(bounds.west, bounds.south)),
          northeast: Point(coordinates: Position(bounds.east, bounds.north)),
          infiniteBounds: false,
        ),
        MbxEdgeInsets(top: 230, left: 44, bottom: bottomPad, right: 44),
        0,
        _is3dMode ? _terrain3dPitchDeg : 0,
        16.0,
        null,
      );
      if (!mounted) return;
      if (_isValidBoundsCamera(camera, bounds)) {
        await map.setCamera(camera);
      } else {
        await map.setCamera(
          CameraOptions(
            center: Point(
              coordinates: Position(bounds.center.lon, bounds.center.lat),
            ),
            zoom: 13.5,
            bearing: 0.0,
            pitch: _is3dMode ? _terrain3dPitchDeg : 0.0,
          ),
        );
      }
      _overviewApplied = true;
    } catch (error) {
      _reportMapIssue('Gagal mengarahkan kamera ke jalur GPX: $error');
    }
  }

  Future<void> _centerOn(LatLng point, double zoom) async {
    final map = _map;
    if (map == null) return;
    try {
      await map.setCamera(CameraOptions(
        center: Point(coordinates: Position(point.lon, point.lat)),
        zoom: zoom,
        bearing: 0,
        pitch: _is3dMode ? _terrain3dPitchDeg : 0,
      ));
    } catch (error) {
      _reportMapIssue('Gagal memusatkan peta: $error');
    }
  }

  /// Tombol petunjuk jalur selalu bisa ditekan. Bila syarat belum terpenuhi,
  /// alasan dan jalan keluarnya ditampilkan; bila terpenuhi, panel dibuka.
  Future<void> _onDirectionsPressed() async {
    if (_directionsBusy) return;
    if (_directionsOpen) {
      if (_directionsMinimized) {
        setState(() => _directionsMinimized = false);
        return;
      }
      _closeDirections();
      return;
    }
    _directionsBusy = true;
    try {
      // Periksa ulang layanan lokasi dan izin agar keputusan memakai kondisi
      // terbaru, bukan keadaan saat Peta dibuka.
      await _location.refresh();
      if (!mounted) return;
      final block = directionsBlockFor(
        location: _location.state,
        hasFreshFix: _userPoint != null,
        hasRoute: _hasRoute,
      );
      if (block == null || block == DirectionsBlock.searchingGps) {
        final route = _effectiveRoute;
        if (route != null) {
          _startGuidance(route);
        }
        setState(() {
          _compassOpen = false;
          _directionsOpen = true;
          _directionsMinimized = false;
        });
        return;
      }
      await _showDirectionsBlockSheet(block);
    } finally {
      _directionsBusy = false;
    }
  }

  void _toggleCompassCard() {
    if (_compassOpen) {
      setState(() => _compassOpen = false);
      return;
    }
    if (_directionsOpen) {
      _closeDirections();
    }
    setState(() => _compassOpen = true);
  }

  void _startGuidance(TrackRoute route) {
    _userPannedMap = false;
    _guidanceSub?.cancel();
    _guidanceSub = _guidanceService.states.listen(_onGuidanceStateChanged);
    _guidanceService.start(
      route,
      initialTrail: _trackPoints,
      initialFix: _userPoint,
    );
    _onGuidanceStateChanged(_guidanceService.currentState);
  }

  Future<void> _updateGuidanceMapLayers(GuidanceState state) async {
    final map = _map;
    if (map == null || !_styleReady) return;
    final colors = HiqeoColors.of(context);

    try {
      if (state is GuidanceFollowingTrail) {
        await _guidanceTrailSource?.updateGeoJSON(
          latLngsToGeoJsonLine(state.guidePath),
        );
        await _guidanceStraightSource?.updateGeoJSON(
          latLngsToGeoJsonLine(const <LatLng>[]),
        );
        await _guidanceTargetSource?.updateGeoJSON(
          latLngToGeoJsonPoint(state.targetPoint),
        );
        await map.updateLayer(
          CircleLayer(
            id: _guidanceTargetLayerId,
            sourceId: _guidanceTargetSourceId,
            circleRadius: 7.0,
            circleColor: Colors.transparent.toARGB32(),
            circleStrokeColor: const Color(0xFF0EA5E9).toARGB32(),
            circleStrokeWidth: 2.5,
          ),
        );
      } else if (state is GuidanceStraightLine) {
        final userFix = _userPoint;
        final points = <LatLng>[
          if (userFix != null) LatLng(userFix.lat, userFix.lon),
          state.targetPoint,
        ];
        await _guidanceTrailSource?.updateGeoJSON(
          latLngsToGeoJsonLine(const <LatLng>[]),
        );
        await _guidanceStraightSource?.updateGeoJSON(
          latLngsToGeoJsonLine(points),
        );
        await _guidanceTargetSource?.updateGeoJSON(
          latLngToGeoJsonPoint(state.targetPoint),
        );
        await map.updateLayer(
          CircleLayer(
            id: _guidanceTargetLayerId,
            sourceId: _guidanceTargetSourceId,
            circleRadius: 7.0,
            circleColor: Colors.transparent.toARGB32(),
            circleStrokeColor: colors.warning.toARGB32(),
            circleStrokeWidth: 2.5,
          ),
        );
      } else {
        await _guidanceTrailSource?.updateGeoJSON(
          latLngsToGeoJsonLine(const <LatLng>[]),
        );
        await _guidanceStraightSource?.updateGeoJSON(
          latLngsToGeoJsonLine(const <LatLng>[]),
        );
        await _guidanceTargetSource?.updateGeoJSON(
          latLngToGeoJsonPoint(null),
        );
      }
    } catch (_) {}
  }

  Future<void> _frameGuidanceTarget({bool force = false}) async {
    final map = _map;
    if (map == null || !_styleReady) return;
    if (_userPannedMap && !force) return;

    final userFix = _userPoint;
    final state = _guidanceService.currentState;
    LatLng? target;
    if (state is GuidanceFollowingTrail) {
      target = state.targetPoint;
    } else if (state is GuidanceStraightLine) {
      target = state.targetPoint;
    }

    if (userFix == null) return;
    final points = <Point>[
      Point(coordinates: Position(userFix.lon, userFix.lat)),
      if (target != null) Point(coordinates: Position(target.lon, target.lat)),
    ];

    final minLon =
        points.map((p) => p.coordinates.lng.toDouble()).reduce(math.min);
    final maxLon =
        points.map((p) => p.coordinates.lng.toDouble()).reduce(math.max);
    final minLat =
        points.map((p) => p.coordinates.lat.toDouble()).reduce(math.min);
    final maxLat =
        points.map((p) => p.coordinates.lat.toDouble()).reduce(math.max);

    final bottomPadding = mapSheetBottomOffset(_systemInset) + 180.0;
    try {
      final camera = await map.cameraForCoordinateBounds(
        CoordinateBounds(
          southwest: Point(coordinates: Position(minLon, minLat)),
          northeast: Point(coordinates: Position(maxLon, maxLat)),
          infiniteBounds: false,
        ),
        MbxEdgeInsets(
          top: 120.0,
          left: 24.0,
          bottom: bottomPadding,
          right: 24.0,
        ),
        0,
        0,
        17.0,
        null,
      );
      await map.setCamera(camera);
    } catch (_) {}
  }

  void _onGuidanceStateChanged(GuidanceState state) {
    if (!mounted) return;
    unawaited(_updateGuidanceMapLayers(state));
    if (_directionsOpen) {
      unawaited(_frameGuidanceTarget());
    }

    if (state is GuidanceStraightLine) {
      if (!_directionsOpen) {
        unawaited(HapticFeedback.heavyImpact());
      }
    } else if (state is GuidanceReturned) {
      unawaited(HapticFeedback.lightImpact());
      try {
        final view = View.of(context);
        SemanticsService.sendAnnouncement(
          view,
          'Kamu sudah kembali di jalur utama',
          TextDirection.ltr,
        );
      } catch (_) {}
    }
  }

  void _closeDirections() {
    _guidanceSub?.cancel();
    _guidanceSub = null;
    _userPannedMap = false;
    _guidanceService.stop();
    unawaited(_updateGuidanceMapLayers(
      const GuidanceUnavailable(GuidanceUnavailableReason.noRoute),
    ));
    if (mounted) {
      setState(() {
        _directionsOpen = false;
        _directionsMinimized = false;
      });
    }
  }

  void _openSos([BuildContext? targetContext]) {
    final ctx = targetContext ?? context;
    try {
      ctx.push('/sos');
    } catch (_) {
      Navigator.of(ctx).push(
        MaterialPageRoute<void>(builder: (_) => const SosPage()),
      );
    }
  }

  Future<void> _showDirectionsBlockSheet(DirectionsBlock block) async {
    final content = _directionsBlockContent(block);
    VoidCallback? afterClose;
    setState(() => _sheetVisible = true);
    try {
      await showModalBottomSheet<void>(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (sheetContext) => _DirectionsReasonSheet(
          key: const ValueKey('map-directions-reason'),
          title: content.title,
          message: content.message,
          actionLabel: content.actionLabel,
          onAction: content.action == null
              ? null
              : () {
                  afterClose = content.action;
                  Navigator.of(sheetContext).pop();
                },
        ),
      );
    } finally {
      if (mounted) setState(() => _sheetVisible = false);
    }
    // Aksi dijalankan setelah sheet alasan tertutup supaya sheet berikutnya
    // (mis. peta offline) tidak ikut menyalakan kembali panel panduan.
    if (mounted) afterClose?.call();
  }

  ({String title, String message, String? actionLabel, VoidCallback? action})
      _directionsBlockContent(DirectionsBlock block) {
    switch (block) {
      case DirectionsBlock.locationOff:
        return (
          title: 'Lokasi mati',
          message: 'Nyalakan lokasi di HP agar posisimu terbaca di peta.',
          actionLabel: 'Buka pengaturan lokasi',
          action: () => unawaited(_location.openLocationSettings()),
        );
      case DirectionsBlock.permissionDenied:
        return (
          title: 'Izin lokasi belum diberikan',
          message: 'Beri izin lokasi agar petunjuk jalur tahu posisimu.',
          actionLabel: 'Beri izin',
          action: () => unawaited(_location.requestPermission()),
        );
      case DirectionsBlock.permissionDeniedForever:
        return (
          title: 'Izin lokasi ditolak',
          message: 'Izin ditolak permanen. Buka pengaturan aplikasi lalu '
              'izinkan lokasi.',
          actionLabel: 'Beri izin',
          action: () => unawaited(_location.openAppSettings()),
        );
      case DirectionsBlock.noRoute:
        return (
          title: 'Pilih jalur dulu',
          message: 'Pilih jalur lewat peta offline agar petunjuk punya tujuan.',
          actionLabel: 'Pilih jalur',
          action: () => unawaited(_openOfflineSheet()),
        );
      case DirectionsBlock.searchingGps:
        return (
          title: 'Mencari sinyal GPS',
          message: 'Tunggu sebentar atau pindah ke tempat terbuka. Petunjuk '
              'jalur aktif begitu posisimu ditemukan.',
          actionLabel: null,
          action: null,
        );
      case DirectionsBlock.locationError:
        return (
          title: 'Lokasi belum terbaca',
          message: 'Posisi belum bisa dibaca. Coba lagi sebentar lagi.',
          actionLabel: 'Coba lagi',
          action: () => unawaited(_location.refresh()),
        );
    }
  }

  Future<void> _openOfflineSheet() async {
    if (_offlineController.package != null) {
      unawaited(_offlineController.refreshStatus());
    }
    setState(() => _sheetVisible = true);
    try {
      await showOfflineMapSheet(
        context,
        catalog: _catalog,
        loading: _catalogLoading,
        error: _catalogError,
        controller: _offlineController,
        mapAvailable: _mapAvailable,
        onSelect: _selectPackage,
        onRetry: () => unawaited(_loadCatalog()),
      );
    } finally {
      if (mounted) setState(() => _sheetVisible = false);
    }
  }

  /// Mereset arah peta kembali menghadap utara (0°) sambil mempertahankan mode 2D/3D.
  Future<void> _resetBearingToNorth() async {
    widget.onCompassReset?.call();
    _mapBearingDeg.value = 0.0;
    final map = _map;
    if (map == null) return;
    try {
      await map.flyTo(
        CameraOptions(
          bearing: 0.0,
          pitch: _is3dMode ? _terrain3dPitchDeg : 0.0,
        ),
        MapAnimationOptions(duration: 400),
      );
    } catch (error) {
      _reportMapIssue('Gagal mereset arah peta ke utara: $error');
    }
  }

  Future<void> _apply3dTerrain(
    MapboxMap map, {
    required bool enabled,
  }) async {
    try {
      if (enabled) {
        final exists = await map.styleSourceExists(_demSourceId);
        if (!exists) {
          await map.addSource(
            RasterDemSource(
              id: _demSourceId,
              url: _mapboxTerrainDemUrl,
              tileSize: 512.0,
              maxzoom: 14.0,
            ),
          );
        }
        await map.setStyleTerrain(
          jsonEncode(<String, Object?>{
            'source': _demSourceId,
            'exaggeration': _terrain3dExaggeration,
          }),
        );
      } else {
        await map.removeStyleTerrain();
      }
    } catch (error) {
      _reportMapIssue('Penyesuaian terrain 3D gagal: $error');
    }
  }

  Future<void> _warnIfLegacyOfflinePackMissingModes({
    required String featureLabel,
  }) async {
    if (_shownLegacyOfflineNotice || !mounted) return;
    final packId = _selectedPackage?.id;
    if (packId == null || packId.isEmpty) return;
    try {
      final conn = await Connectivity().checkConnectivity();
      final isOffline =
          conn.isEmpty || conn.every((r) => r == ConnectivityResult.none);
      if (!isOffline) return;
      final downloadKey = OfflinePackService.downloadKeyFor(
        mountainId: packId,
        trailId: _selectedTrail?.id,
      );
      final status = await OfflinePackService.instance.getTrailStatus(
        mountainId: packId,
        trailId: _selectedTrail?.id,
      );
      if (status != MountainDownloadStatus.downloaded) return;
      final hasModes =
          await OfflinePackService.instance.hasFullOfflineModes(downloadKey) ||
              (downloadKey != packId &&
                  await OfflinePackService.instance
                      .hasFullOfflineModes(packId));
      if (hasModes || !mounted) return;
      _shownLegacyOfflineNotice = true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 5),
          content: Text(
            'Paket peta lama belum menyimpan $featureLabel offline. Unduh ulang '
            'paket gunung ini 1 kali saat online agar semua mode 2D/3D dan '
            'satelit tersedia offline.',
          ),
        ),
      );
    } catch (_) {}
  }

  /// Mengganti gaya peta Default <-> Satelit secara 100% offline-ready di 2D maupun 3D.
  Future<void> _toggleMapStyle() async {
    unawaited(HapticFeedback.selectionClick());
    final nextSatellite = !_isSatelliteStyle;
    setState(() => _isSatelliteStyle = nextSatellite);
    if (nextSatellite) {
      unawaited(
        _warnIfLegacyOfflinePackMissingModes(featureLabel: 'peta satelit'),
      );
    }
    final map = _map;
    if (map == null) return;
    MapCameraSnapshot? liveSnapshot;
    try {
      final cam = await map
          .getCameraState()
          .timeout(const Duration(milliseconds: 350));
      final lat = cam.center.coordinates.lat.toDouble();
      final lon = cam.center.coordinates.lng.toDouble();
      if (lat.isFinite &&
          lon.isFinite &&
          lat.abs() <= 90.0 &&
          lon.abs() <= 180.0 &&
          !(lat == 0.0 && lon == 0.0)) {
        liveSnapshot = MapCameraSnapshot(
          lat: lat,
          lon: lon,
          zoom: cam.zoom,
          bearing: cam.bearing,
        );
      }
    } catch (_) {}
    final saved = liveSnapshot ??
        ((_last2dCenterLat != null && _last2dCenterLon != null)
            ? MapCameraSnapshot(
                lat: _last2dCenterLat!,
                lon: _last2dCenterLon!,
                zoom: _last2dZoom ?? 13.5,
                bearing: _last2dBearing ?? _mapBearingDeg.value,
              )
            : null);
    if (saved != null) {
      _pendingRestore2dCamera = resolveReturn2dCamera(
        saved2dCamera: saved,
        routeBounds: _effectiveRoute?.bounds,
        packageBounds: _selectedPackage?.offline.bounds,
      );
    }
    _layersInstalled = false;
    _styleReady = false;
    _cameraInitialized = false;
    _gpxRouteSource = null;
    _gpxStartSource = null;
    _gpxEndSource = null;
    _gpxWaypointsSource = null;
    _trackSource = null;
    _positionSource = null;
    _guidanceTrailSource = null;
    _guidanceStraightSource = null;
    _guidanceTargetSource = null;
    _lastPushedRouteSignature = null;
    _lastPushedTrackSignature = null;
    _lastPushedPositionSignature = null;
    _selectedWaypointNotifier.value = null;
    final styleUri =
        nextSatellite ? MapboxStyles.SATELLITE_STREETS : MapboxStyles.OUTDOORS;
    try {
      await map.loadStyleURI(styleUri);
    } catch (error) {
      _reportMapIssue('Gagal mengganti gaya peta: $error');
    }
  }

  /// Mengganti mode tampilan 2D <-> 3D langsung pada MapWidget native Mapbox
  /// sehingga perpindahan 2D/3D dan Default/Satelit berjalan 100% offline.
  Future<void> _toggle3dMode() async {
    if (_toggling3dMode) return;
    _toggling3dMode = true;
    try {
      unawaited(HapticFeedback.selectionClick());
      final next3d = !_is3dMode;
      setState(() {
        _is3dMode = next3d;
        _trail3dOfflineNotifier.value = false;
      });
      if (next3d) {
        unawaited(
          _warnIfLegacyOfflinePackMissingModes(featureLabel: 'terrain 3D'),
        );
      }
      final map = _map;
      if (map != null && _styleReady) {
        await _apply3dTerrain(map, enabled: next3d);
        try {
          await map.flyTo(
            CameraOptions(pitch: next3d ? _terrain3dPitchDeg : 0.0),
            MapAnimationOptions(duration: 450),
          );
        } catch (_) {}
      }
    } finally {
      _toggling3dMode = false;
    }
  }

  Future<void> _onAscentButtonPressed() async {
    if (!widget.allowStartAscent) {
      final pkg = _selectedPackage;
      if (pkg != null) {
        await _groupPlanStore.setSoloPlan(
          SoloHikePlan(
            mountainId: pkg.id,
            mountainName: pkg.name,
            trailId: _selectedTrail?.id,
            trailName: _selectedTrail?.name,
            isStarted: false,
          ),
        );
      }
      if (!mounted) return;
      final router = GoRouter.maybeOf(context);
      if (router != null) {
        await router.push('/siap-naik');
      }
      return;
    }
    await _startTrackingFromMap();
  }

  void _openTrackingFromHud() {
    unawaited(HapticFeedback.selectionClick());
    ActiveHikeSessionStore.instance.markUserLeftMapInCurrentRun();
    NavBarVisibilityController.instance.setMapTrackingActive(false);
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      unawaited(router.push('/lacak/hiking'));
    }
  }

  Widget _buildStaggeredTopBar({
    required Widget child,
    required bool disableAnimations,
  }) {
    if (disableAnimations) return child;
    return AnimatedBuilder(
      animation: _topBarAnim,
      builder: (context, _) {
        if (_topBarAnim.value >= 1.0) return child;
        return Opacity(
          opacity: _topBarAnim.value,
          child: Transform.translate(
            offset: Offset(0, -10 * (1 - _topBarAnim.value)),
            child: child,
          ),
        );
      },
    );
  }

  Widget _buildStaggeredFabs({
    required Widget child,
    required bool disableAnimations,
  }) {
    if (disableAnimations) return child;
    return AnimatedBuilder(
      animation: _fabsAnim,
      builder: (context, _) {
        if (_fabsAnim.value >= 1.0) return child;
        return Opacity(
          opacity: _fabsAnim.value,
          child: Transform.translate(
            offset: Offset(0, -10 * (1 - _fabsAnim.value)),
            child: child,
          ),
        );
      },
    );
  }

  Widget _buildStaggeredBottomPanel({
    required Widget child,
    required bool disableAnimations,
  }) {
    if (disableAnimations) return child;
    return AnimatedBuilder(
      animation: _bottomPanelAnim,
      builder: (context, _) {
        if (_bottomPanelAnim.value >= 1.0) return child;
        return Opacity(
          opacity: _bottomPanelAnim.value,
          child: Transform.translate(
            offset: Offset(0, 24 * (1 - _bottomPanelAnim.value)),
            child: child,
          ),
        );
      },
    );
  }

  void _popOrHome() {
    if (!mounted) return;
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
    } else {
      GoRouter.maybeOf(context)?.go('/beranda');
    }
  }

  Future<bool> _handleBack() async {
    if (_isTrackingActive) {
      final choice = await showDialog<String>(
        context: context,
        builder: (dialogContext) {
          final colors = HiqeoColors.of(dialogContext);
          return AlertDialog(
            backgroundColor: colors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            title: Text(
              'Tracking masih berjalan',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: colors.textPrimary,
              ),
            ),
            content: Text(
              'Sesi perekaman sedang aktif di latar belakang. Pilih kelanjutan tracking:',
              style: TextStyle(
                fontSize: 14,
                color: colors.textSecondary,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop('stay'),
                child: Text(
                  'Tetap di peta',
                  style: TextStyle(
                    color: colors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop('leave'),
                child: Text(
                  'Keluar dari peta',
                  style: TextStyle(color: colors.textPrimary),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop('stop'),
                child: Text(
                  'Selesaikan tracking',
                  style: TextStyle(
                    color: colors.warning,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          );
        },
      );

      if (choice == 'stay' || choice == null) {
        return false;
      }
      if (choice == 'stop') {
        final activityType = TrackingController.instance.activeActivityType;
        final distanceM =
            await TrackingController.instance.resolveCurrentDistanceM();
        if (!mounted) return false;
        if (!isValidSessionDistance(
          activityType: activityType,
          distanceM: distanceM,
        )) {
          final shouldDiscard = await showShortSessionConfirmSheet(
            context,
            activityType: activityType,
            distanceM: distanceM,
          );
          if (!shouldDiscard || !mounted) return false;
          final messenger = ScaffoldMessenger.maybeOf(context);
          await _discardActiveTracking();
          _popOrHome();
          messenger?.showSnackBar(
            const SnackBar(
              content: Text(kShortSessionDiscardedSnackMessage),
            ),
          );
          return false;
        }
        final confirmed = await _confirmStopBeforeSummit();
        if (!confirmed || !mounted) return false;
        final messenger = ScaffoldMessenger.maybeOf(context);
        final outcome = await _finishActiveTracking(reachedSummit: false);
        _popOrHome();
        if (outcome == TrackingStopOutcome.discardedTooShort) {
          messenger?.showSnackBar(
            const SnackBar(
              content: Text(kShortSessionDiscardedSnackMessage),
            ),
          );
        }
        return false;
      } else {
        ActiveHikeSessionStore.instance.markUserLeftMapInCurrentRun();
        NavBarVisibilityController.instance.setMapTrackingActive(false);
      }
      _popOrHome();
      return false;
    }

    if (_isDescentMode) {
      final choice = await showDialog<String>(
        context: context,
        builder: (dialogContext) {
          final colors = HiqeoColors.of(dialogContext);
          return AlertDialog(
            backgroundColor: colors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            title: Text(
              'Mode turun sedang aktif',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: colors.textPrimary,
              ),
            ),
            content: Text(
              'Navigasi jalur turun sedang berjalan. Pilih kelanjutan mode turun:',
              style: TextStyle(
                fontSize: 14,
                color: colors.textSecondary,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop('stay'),
                child: Text(
                  'Tetap turun',
                  style: TextStyle(
                    color: colors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop('leave'),
                child: Text(
                  'Keluar dari peta',
                  style: TextStyle(color: colors.textPrimary),
                ),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop('stop'),
                child: const Text('Hentikan'),
              ),
            ],
          );
        },
      );
      if (choice == 'stay' || choice == null || !mounted) return false;
      if (choice == 'stop') {
        await _stopDescentMode();
      } else {
        ActiveHikeSessionStore.instance.markUserLeftMapInCurrentRun();
      }
      _popOrHome();
      return false;
    }

    _popOrHome();
    return true;
  }

  Future<bool> _confirmStopBeforeSummit() async {
    final res = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colors = HiqeoColors.of(dialogContext);
        return AlertDialog(
          backgroundColor: colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Text(
            'Belum sampai puncak',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: colors.textPrimary,
            ),
          ),
          content: Text(
            'Kamu belum mencapai titik puncak pada jalur ini. Yakin ingin menghentikan tracking sekarang? Sesi akan disimpan dengan status belum sampai puncak.',
            style: TextStyle(fontSize: 14, color: colors.textSecondary),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Lanjut tracking'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Hentikan'),
            ),
          ],
        );
      },
    );
    return res == true;
  }

  Future<void> _discardActiveTracking() async {
    NavBarVisibilityController.instance.setMapTrackingActive(false);
    if (TrackingController.instance.isRecording) {
      await TrackingController.instance.discardActiveSession();
    } else {
      await ActiveHikeSessionStore.instance.clear();
      TrackingController.instance.clearActiveRoute();
      await PackingListStore.instance.clearAll();
      await GroupHikePlanStore.instance.completeAndResetAfterHike();
    }
    if (mounted) {
      if (_panelTrackingController.value < 1.0) {
        _panelTrackingController.forward();
      }
      setState(() {});
    }
  }

  Future<TrackingStopOutcome> _finishActiveTracking({
    required bool reachedSummit,
  }) async {
    NavBarVisibilityController.instance.setMapTrackingActive(false);
    var outcome = TrackingStopOutcome.ignored;
    if (TrackingController.instance.isRecording) {
      outcome = await TrackingController.instance.stop(
        reachedSummit: reachedSummit,
        mountainId: _selectedPackage?.id,
        mountainName: _selectedPackage?.name,
        trailName: _selectedTrail?.name,
        route: _ascentGpxRoute ?? _effectiveRoute,
      );
    } else {
      await ActiveHikeSessionStore.instance.clear();
      TrackingController.instance.clearActiveRoute();
      await PackingListStore.instance.clearAll();
      await GroupHikePlanStore.instance.completeAndResetAfterHike();
    }
    if (mounted) {
      if (_panelTrackingController.value < 1.0) {
        _panelTrackingController.forward();
      }
      setState(() {});
    }
    return outcome;
  }

  void _checkSummitArrival() {
    final userPt = _location.freshPoint ?? _latestPoint ?? _location.lastValidPoint;
    if (userPt == null) return;
    final nowUtc = DateTime.now().toUtc();
    final allowMocked = TrackingController.instance.simulationEnabled;
    if (_isDescentMode) {
      if (_descentHandled) return;
      final basecamp = _ascentGpxRoute?.startPoint ?? _gpxRoute?.endPoint;
      if (basecamp == null) return;
      final decision = _descentArrivalGuard.evaluate(
        fix: userPt,
        target: basecamp.position,
        nowUtc: nowUtc,
        allowMocked: allowMocked,
      );
      if (decision.shouldComplete) {
        _descentHandled = true;
        unawaited(_onDescentBasecampReached());
      }
      return;
    }
    if (!_isTrackingActive || _summitHandled) return;
    final route = _ascentGpxRoute ?? _effectiveRoute;
    final summit = route?.summitPoint;
    if (summit == null) return;
    final decision = _ascentArrivalGuard.evaluate(
      fix: userPt,
      target: summit.position,
      nowUtc: nowUtc,
      isPaused: TrackingController.instance.isPaused,
      allowMocked: allowMocked,
      traveledDistanceM: TrackingController.instance.status?.distanceM,
    );
    if (decision.shouldComplete) {
      _summitHandled = true;
      unawaited(_onSummitReached());
    }
  }

  Future<void> _onDescentBasecampReached() async {
    await _stopDescentMode();
    if (!mounted) return;
    unawaited(HapticFeedback.heavyImpact());
    final mountain = _selectedPackage?.name ?? 'basecamp';
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final colors = HiqeoColors.of(dialogContext);
        return AlertDialog(
          backgroundColor: colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          title: Row(
            children: [
              Icon(Icons.flag_rounded, color: colors.primary, size: 24),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Sampai di Basecamp!',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            'Selamat! Kamu telah tiba di titik akhir turun $mountain. Mode navigasi turun otomatis diselesaikan.',
            style: TextStyle(fontSize: 14, color: colors.textSecondary),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Tutup'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _onSummitReached() async {
    final outcome = await _finishActiveTracking(reachedSummit: true);
    if (!mounted) return;
    if (outcome == TrackingStopOutcome.discardedTooShort) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text(kShortSessionDiscardedSnackMessage),
        ),
      );
      return;
    }
    unawaited(HapticFeedback.heavyImpact());
    final mountain = _selectedPackage?.name ?? 'puncak';
    final startDescent = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colors = HiqeoColors.of(dialogContext);
        return AlertDialog(
          backgroundColor: colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          title: Row(
            children: [
              Icon(Icons.flag_rounded, color: colors.primary, size: 24),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Sampai di Puncak!',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            'Selamat! Kamu telah mencapai puncak $mountain. Tracking otomatis berhenti dan tersimpan ke Riwayat Pendakian.',
            style: TextStyle(fontSize: 14, color: colors.textSecondary),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Tutup'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              icon: const Icon(Icons.trending_down_rounded, size: 18),
              label: const Text('Mulai turun'),
            ),
          ],
        );
      },
    );
    if (startDescent == true && mounted) {
      await _startDescentMode();
    }
  }

  Future<TrackPoint?> _lockInitialGpsFix() async {
    if (TrackingController.instance.simulationEnabled ||
        TrackingController.instance.hasCustomStartOverride) {
      final existing = _userPoint;
      if (existing != null) _guidanceService.seedInitialFix(existing);
      return existing;
    }
    final cached = _userPoint;
    if (cached != null) {
      _guidanceService.seedInitialFix(cached);
      return cached;
    }
    if (!mounted) return null;
    setState(() => _acquiringInitialGps = true);
    try {
      final fix = await _location.acquireInitialFix(
        timeout: const Duration(seconds: 6),
      );
      if (!mounted) return fix;
      if (fix != null) {
        _latestPoint = fix;
        _syncLocationDerivedNotifiers();
        _guidanceService.seedInitialFix(fix);
        unawaited(_pushPositionData());
        unawaited(_maybeApplyInitialCamera());
      }
      return fix;
    } finally {
      if (mounted) {
        setState(() => _acquiringInitialGps = false);
      }
    }
  }

  Future<ActiveHikeSession?> _persistActiveHikeSession({
    required ActiveHikeMode mode,
    required bool isRecording,
  }) async {
    final pkg = _selectedPackage;
    if (pkg == null) return null;
    final trail = _selectedTrail;
    final prog = _nextPostProgressNotifier.value ??
        ActiveHikeProgressTracker.instance.progressNotifier.value;
    final session = ActiveHikeSession(
      isActiveHike: true,
      mountainId: pkg.id,
      mountainName: pkg.name,
      routeId: trail?.id,
      trailName: trail?.name,
      gpxAssetPath: trail?.gpxAssetPath ?? pkg.gpxAssetPath,
      mode: mode,
      startedAtUtc: TrackingController.instance.status?.startedAtUtc ??
          DateTime.now().toUtc(),
      isRecording: isRecording,
      allowStartAscent: widget.allowStartAscent,
      ownerUserId: ActiveAccountScope.currentUserId(),
      sessionId: TrackingController.instance.currentSessionId,
      currentWaypointIndex: prog?.currentWaypointIndex ?? 0,
      nextWaypointName: prog?.nextPostName,
      progressToNextPercent: prog?.percent ?? 0,
    );
    await ActiveHikeSessionStore.instance.save(session);
    return session;
  }

  Future<void> _startDescentMode() async {
    unawaited(_lockInitialGpsFix());
    if (!mounted) return;
    final baseRoute = _ascentGpxRoute ?? _effectiveRoute;
    if (baseRoute == null || baseRoute.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Rute jalur belum tersedia.')),
        );
      }
      return;
    }
    final reversed = baseRoute.reversed();
    _ascentGpxRoute ??= baseRoute;
    _descentHandled = false;
    _descentArrivalGuard.reset();
    _isDescentMode = true;
    _gpxRoute = reversed;
    _syncRouteDerivedState();
    setState(() {});
    final savedSession = await _persistActiveHikeSession(
      mode: ActiveHikeMode.descent,
      isRecording: false,
    );
    ActiveHikeProgressTracker.instance.attachRoute(
      ascentRoute: baseRoute,
      isDescentMode: true,
      userPosition: _userPoint?.position,
      sessionOverride: savedSession,
    );
    if (savedSession != null) {
      unawaited(TrackingController.instance.startDescentKeepAlive(savedSession));
    }
    await _pushGpxRouteData();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Mode turun aktif (rute dibalik dari puncak ke awal, tidak direkam ke Riwayat).',
          ),
        ),
      );
    }
  }

  Future<void> _stopDescentMode() async {
    final original = _ascentGpxRoute;
    _descentHandled = false;
    _descentArrivalGuard.reset();
    _isDescentMode = false;
    if (original != null) {
      _gpxRoute = original;
    }
    _syncRouteDerivedState();
    setState(() {});
    await TrackingController.instance.stopDescentKeepAlive();
    await ActiveHikeSessionStore.instance.clear();
    if (_directionsOpen) {
      _closeDirections();
    }
    await _pushGpxRouteData();
  }

  void _onTrailSelected(MapTrail trail) {
    if (_selectedTrail?.id == trail.id) return;
    setState(() {
      _selectedTrail = trail;
    });
    unawaited(_pushSelectedTrailData());
    if (_styleReady && _map != null) {
      unawaited(_fitSelectedTrail(trail));
    }
    if (_selectedPackage != null) {
      unawaited(MountainCatalogRepository.instance
          .saveSelectedTrailId(_selectedPackage!.id, trail.id));
    }
  }

  Future<void> _pushSelectedTrailData() async {
    final trail = _selectedTrail;
    if (trail != null) {
      TrackRoute? route;
      final assetPath = trail.gpxAssetPath;
      if (assetPath != null && assetPath.isNotEmpty) {
        try {
          route = await GpxLoader.loadAsset(
            assetPath,
            id: trail.id,
            defaultName: trail.name,
          );
        } catch (_) {
          route = null;
        }
      }
      if ((route == null || route.isEmpty) &&
          (assetPath == null || assetPath.isEmpty) &&
          trail.points.isNotEmpty) {
        route = TrackRoute.fromPoints(
          id: trail.id,
          name: trail.name,
          points: trail.points
              .map((p) => TrackRoutePoint(lat: p.lat, lon: p.lon))
              .toList(growable: false),
        );
      }
      if (route != null) {
        _ascentGpxRoute = route;
        _gpxRoute = _isDescentMode ? route.reversed() : route;
        _syncRouteDerivedState();
        await _pushGpxRouteData();
      }
    }
  }

  Future<void> _fitSelectedTrail(MapTrail trail) async {
    final map = _map;
    if (map == null || trail.points.isEmpty) return;
    double minLat = trail.points.first.lat;
    double maxLat = trail.points.first.lat;
    double minLon = trail.points.first.lon;
    double maxLon = trail.points.first.lon;
    for (final p in trail.points) {
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lon < minLon) minLon = p.lon;
      if (p.lon > maxLon) maxLon = p.lon;
    }
    final bounds = CoordinateBounds(
      southwest: Point(coordinates: Position(minLon, minLat)),
      northeast: Point(coordinates: Position(maxLon, maxLat)),
      infiniteBounds: false,
    );
    try {
      final camera = await map.cameraForCoordinateBounds(
        bounds,
        MbxEdgeInsets(
          top: 120,
          left: 32,
          bottom: mapBottomPanelOffset(_systemInset) + 60,
          right: 32,
        ),
        null,
        _is3dMode ? _terrain3dPitchDeg : null,
        null,
        null,
      );
      await map.flyTo(camera, MapAnimationOptions(duration: 600));
    } catch (_) {}
  }

  Future<void> _recenterPosition() async {
    widget.onRecenterPressed?.call();
    final userPt = _userPoint;
    final map = _map;
    if (map != null && userPt != null) {
      try {
        await map.flyTo(
          CameraOptions(
            center: Point(coordinates: Position(userPt.lon, userPt.lat)),
            zoom: 14.5,
            pitch: _is3dMode ? _terrain3dPitchDeg : 0.0,
          ),
          MapAnimationOptions(duration: 500),
        );
        _userPannedMap = false;
        return;
      } catch (_) {}
    }
    if (_selectedTrail != null) {
      await _fitSelectedTrail(_selectedTrail!);
    } else if (_gpxRoute != null) {
      await _fitGpxRoute();
    }
    _userPannedMap = false;
  }

  Future<bool> _confirmPackingBeforeTracking() async {
    final store = PackingListStore.instance;
    await store.load();
    if (!store.hasPackingList) {
      // User tidak membuat packing list -> langsung mulai tracking tanpa dialog.
      return true;
    }
    if (!mounted) return false;
    final missing = store.missingItems;
    if (missing.isNotEmpty) {
      // Ada item packing list yang terlewat -> dialog 2 tombol (Kembali & Lanjutkan).
      final proceed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) {
          final colors = HiqeoColors.of(dialogContext);
          return AlertDialog(
            backgroundColor: colors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
            ),
            title: Text(
              'Ada perlengkapan yang terlewat',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: colors.textPrimary,
              ),
            ),
            content: SizedBox(
              width: double.maxFinite,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 260),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Barang berikut belum diceklis dibawa dari daftar packing kamu:',
                      style: TextStyle(
                        fontSize: 13.5,
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: missing.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 6),
                        itemBuilder: (_, idx) => Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.warning_amber_rounded,
                              size: 16,
                              color: colors.warning,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                missing[idx].name,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w500,
                                  color: colors.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                key: const ValueKey('packing-reminder-back'),
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Kembali'),
              ),
              FilledButton(
                key: const ValueKey('packing-reminder-continue'),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Lanjutkan'),
              ),
            ],
          );
        },
      );
      return proceed == true;
    }

    // Semua item sudah diceklis -> dialog cek ulang 1 tombol (Selesai).
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        final colors = HiqeoColors.of(dialogContext);
        return AlertDialog(
          backgroundColor: colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          title: Row(
            children: [
              Icon(Icons.check_circle_rounded, color: colors.primary, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Cek ulang perlengkapan',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            'Semua ${store.selectedItems.length} perlengkapan di daftar packing sudah diceklis. Pastikan seluruh barang benar-benar sudah dibawa di dalam tas sebelum berangkat.',
            style: TextStyle(fontSize: 14, color: colors.textSecondary),
          ),
          actions: [
            FilledButton(
              key: const ValueKey('packing-reminder-done'),
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Selesai'),
            ),
          ],
        );
      },
    );
    return mounted;
  }

  Future<void> _attemptAutoStartTracking() async {
    if (!mounted || !widget.autoStartTracking || _autoStartAttempted) return;
    _autoStartAttempted = true;
    await _startTrackingFromMap(
      skipPackingConfirmation: true,
      isAutoStart: true,
    );
  }

  bool _isPermissionReportReady(PermissionReport report) {
    return report.locationServiceEnabled &&
        (report.locationWhileInUse || report.locationAlways);
  }

  Future<bool> _ensureLocationReadyInPlace({bool isAutoStart = false}) async {
    if (TrackingController.instance.simulationEnabled) {
      return true;
    }
    final report = await widget.permissionService.check();
    if (!mounted) return false;
    if (_isPermissionReportReady(report)) {
      _permissionPollTimer?.cancel();
      _permissionPollTimer = null;
      if (_blockingPermissionReport != null) {
        setState(() => _blockingPermissionReport = null);
      }
      return true;
    }
    setState(() {
      _blockingPermissionReport = report;
      _pendingAutoStartTracking = true;
    });
    _startPermissionGatePolling();
    return false;
  }

  void _startPermissionGatePolling() {
    _permissionPollTimer?.cancel();
    _permissionPollTimer = Timer.periodic(
      const Duration(milliseconds: 1400),
      (_) => unawaited(_recheckInPlaceLocationGate()),
    );
  }

  Future<void> _recheckInPlaceLocationGate() async {
    if (!mounted) return;
    final report = await widget.permissionService.check();
    if (!mounted) return;
    if (_isPermissionReportReady(report)) {
      _permissionPollTimer?.cancel();
      _permissionPollTimer = null;
      final shouldResumeAutoStart = _pendingAutoStartTracking;
      _pendingAutoStartTracking = false;
      setState(() => _blockingPermissionReport = null);
      unawaited(_location.refresh());
      if (shouldResumeAutoStart) {
        await _startTrackingFromMap(
          skipPackingConfirmation: true,
          isAutoStart: true,
        );
      }
      return;
    }
    setState(() => _blockingPermissionReport = report);
  }

  Future<void> _handleInPlacePermissionPrimaryAction() async {
    final report = _blockingPermissionReport;
    if (report == null) return;
    if (!report.locationWhileInUse && !report.locationAlways) {
      if (_hasRequestedLocationPrompt) {
        await widget.permissionService.openSettings();
      } else {
        _hasRequestedLocationPrompt = true;
        await widget.permissionService.requestCore();
      }
    } else if (!report.locationServiceEnabled) {
      await widget.permissionService.openLocationSettings();
    }
    if (mounted) {
      await _recheckInPlaceLocationGate();
    }
  }

  Future<void> _handleInPlaceOpenSettingsAction() async {
    final report = _blockingPermissionReport;
    if (report != null &&
        !report.locationServiceEnabled &&
        (report.locationWhileInUse || report.locationAlways)) {
      await widget.permissionService.openLocationSettings();
    } else {
      await widget.permissionService.openSettings();
    }
    if (mounted) {
      await _recheckInPlaceLocationGate();
    }
  }

  Future<void> _startTrackingFromMap({
    bool skipPackingConfirmation = false,
    bool isAutoStart = false,
  }) async {
    if (isAutoStart && !_isDescentMode && !_isTrackingActive && !_autoStartingTracking) {
      setState(() {
        _autoStartingTracking = true;
        _panelTrackingController.value = 0.0;
      });
    }
    if (!skipPackingConfirmation) {
      final canProceed = await _confirmPackingBeforeTracking();
      if (!canProceed || !mounted) return;
    }

    final locationReady = await _ensureLocationReadyInPlace(
      isAutoStart: isAutoStart,
    );
    if (!locationReady || !mounted) return;

    unawaited(_lockInitialGpsFix());

    try {
      if (_isDescentMode) {
        await _stopDescentMode();
      }
      _summitHandled = false;
      _descentHandled = false;
      _ascentArrivalGuard.reset();
      _descentArrivalGuard.reset();
      _straightLineAcknowledged = false;
      TrackingController.instance.setActiveRoute(
        mountainId: _selectedPackage?.id,
        mountainName: _selectedPackage?.name,
        trailName: _selectedTrail?.name,
        trailId: _selectedTrail?.id,
        route: _ascentGpxRoute ?? _effectiveRoute,
      );
      if (_selectedPackage != null) {
        unawaited(
          _groupPlanStore.setSoloPlan(
            SoloHikePlan(
              mountainId: _selectedPackage!.id,
              mountainName: _selectedPackage!.name,
              trailId: _selectedTrail?.id,
              trailName: _selectedTrail?.name,
              isStarted: true,
            ),
          ),
        );
      }
      final started = await TrackingController.instance.start(
        activityType: TrackingSession.activityHiking,
        allowForegroundOnly: true,
      );
      if (!mounted) return;
      if (!started && !TrackingController.instance.isRecording) {
        if (_autoStartingTracking) {
          setState(() => _autoStartingTracking = false);
          _panelTrackingController.forward();
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              TrackingController.instance.notice ??
                  'Rekaman perjalanan belum bisa dimulai. Pastikan GPS aktif lalu coba lagi.',
            ),
          ),
        );
        return;
      }

      final saved = await _persistActiveHikeSession(
        mode: ActiveHikeMode.ascent,
        isRecording: true,
      );
      final ascentRoute = _ascentGpxRoute ?? _effectiveRoute;
      if (ascentRoute != null && ascentRoute.points.length >= 2) {
        ActiveHikeProgressTracker.instance.attachRoute(
          ascentRoute: ascentRoute,
          isDescentMode: false,
          userPosition: _userPoint?.position,
          sessionOverride: saved,
        );
      }
      _syncLocationDerivedNotifiers();

      _syncMapTrackingNavVisibility();
      if (_panelTrackingController.status != AnimationStatus.reverse &&
          _panelTrackingController.value > 0) {
        _panelTrackingController.reverse();
      }
      setState(() => _autoStartingTracking = false);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('MapPage start tracking failed: $e');
      }
      if (mounted) {
        if (_autoStartingTracking) {
          setState(() => _autoStartingTracking = false);
          _panelTrackingController.forward();
        }
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Rekaman perjalanan belum bisa dimulai. Coba lagi.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final dimOpacity = _isSatelliteStyle
        ? 0.0
        : mapDimOpacityFor(Theme.of(context).brightness);
    final colors = HiqeoColors.of(context);
    final systemInset = HiqeoSystemInset.bottomOf(context);
    final safeTop = MediaQuery.paddingOf(context).top;
    final safeRight = MediaQuery.paddingOf(context).right;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final hasShellBackdrop = AppBackgroundScope.maybeOf(context) != null;
    final bottomSafe =
        math.max(systemInset, MediaQuery.paddingOf(context).bottom);

    final bottomPanelOffset =
        (!hasShellBackdrop || _isTrackingActive || kHideNavbarOnRouteScreen)
            ? (bottomSafe + 16.0)
            : mapBottomPanelOffset(systemInset);
    if ((_currentBottomPanelOffset - bottomPanelOffset).abs() >= 1.0 ||
        _lastOrnamentSheetVisible != _sheetVisible) {
      _currentBottomPanelOffset = bottomPanelOffset;
      _lastOrnamentSheetVisible = _sheetVisible;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) _updateMapOrnaments();
      });
    }

    if (disableAnimations && _entranceController.value < 1.0) {
      _entranceController.value = 1.0;
    }

    final targetDestination = (_isTrackingActive || _isDescentMode)
        ? (_isDescentMode
            ? (_ascentGpxRoute ?? _effectiveRoute)?.startPoint?.position
            : (_ascentGpxRoute ?? _effectiveRoute)?.summitPoint?.position)
        : null;
    final targetLabel = _isDescentMode ? 'Basecamp' : 'Puncak';

    return PopScope(
      canPop: !_isTrackingActive && !_isDescentMode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          unawaited(_handleBack());
        }
      },
      child: ColoredBox(
        color: colors.background,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: Stack(
            children: <Widget>[
              // 1. Peta Penuh
              Positioned.fill(
                child: _mapAvailable ? _buildMap() : _buildMapUnavailable(),
              ),
              if (_mapAvailable && dimOpacity > 0 && !_is3dMode)
                Positioned.fill(
                  child: IgnorePointer(
                    child: ColoredBox(
                      key: const ValueKey('map-dark-dim'),
                      color: colors.background.withValues(alpha: dimOpacity),
                    ),
                  ),
                ),

              Positioned(
                left: 72,
                right: 72,
                top: safeTop + 14,
                child: ValueListenableBuilder<bool>(
                  valueListenable: _trail3dOfflineNotifier,
                  builder: (context, offline3d, _) {
                    if (!_is3dMode || !offline3d || _acquiringInitialGps) {
                      return const IgnorePointer(child: SizedBox.shrink());
                    }
                    return const Center(
                      child: MapLiquidGlass(
                        borderRadius: 999,
                        padding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              LucideIcons.wifiOff,
                              size: 13.5,
                              color: Colors.white,
                            ),
                            SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'Offline · Memuat jalur lokal',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),

              // 2. Kiri Atas: Tombol Kembali Liquid Glass
              Positioned(
                left: 16,
                top: safeTop + 10,
                child: _buildStaggeredTopBar(
                  disableAnimations: disableAnimations,
                  child: MapLiquidGlassCircleButton(
                    key: const ValueKey<String>('map-back-button'),
                    semanticLabel: 'Kembali',
                    icon: LucideIcons.chevronLeft,
                    onTap: () => unawaited(_handleBack()),
                  ),
                ),
              ),

              if (_acquiringInitialGps)
                Positioned(
                  left: 72,
                  right: 72,
                  top: safeTop + 14,
                  child: Center(
                    child: _GpsReadingLoadingBadge(
                      key: const ValueKey('map-gps-loading-badge'),
                      colors: colors,
                    ),
                  ),
                ),

              // 3. Kanan Atas: Hamburger + 5 Tombol Kontrol Liquid Glass + Indikator Utara
              Positioned(
                right: mapControlRightMargin + safeRight,
                top: safeTop + 10,
                child: _buildStaggeredFabs(
                  disableAnimations: disableAnimations,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      MapLiquidGlassCircleButton(
                        key: const ValueKey<String>('map-menu-toggle'),
                        semanticLabel: _controlsExpanded
                            ? 'Tutup menu kontrol peta'
                            : 'Buka menu kontrol peta',
                        icon: _controlsExpanded
                            ? LucideIcons.x
                            : LucideIcons.menu,
                        active: _controlsExpanded,
                        onTap: () {
                          unawaited(HapticFeedback.selectionClick());
                          setState(
                              () => _controlsExpanded = !_controlsExpanded);
                        },
                      ),
                      Builder(
                        builder: (context) {
                          final content = _controlsExpanded
                              ? Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      MapLiquidGlassCircleButton(
                                        key: const ValueKey<String>(
                                          'map-compass-button',
                                        ),
                                        icon: LucideIcons.compass,
                                        semanticLabel: 'Kompas',
                                        active: _compassOpen,
                                        onTap: _toggleCompassCard,
                                      ),
                                      const SizedBox(height: 10),
                                      MapLiquidGlassCircleButton(
                                        key: const ValueKey<String>(
                                          'map-recenter-button',
                                        ),
                                        icon: LucideIcons.crosshair,
                                        semanticLabel: 'Lokasiku',
                                        onTap: () =>
                                            unawaited(_recenterPosition()),
                                      ),
                                      const SizedBox(height: 10),
                                      MapLiquidGlassCircleButton(
                                        key: const ValueKey<String>(
                                          'map-style-toggle-button',
                                        ),
                                        icon: LucideIcons.layers,
                                        semanticLabel: _isSatelliteStyle
                                            ? 'Ganti gaya peta ke Default'
                                            : 'Ganti gaya peta ke Satelit',
                                        active: _isSatelliteStyle,
                                        onTap: () =>
                                            unawaited(_toggleMapStyle()),
                                      ),
                                      if (_showDirectionsButton) ...<Widget>[
                                        const SizedBox(height: 10),
                                        MapLiquidGlassCircleButton(
                                          key: const ValueKey<String>(
                                            'map-directions-button',
                                          ),
                                          icon: LucideIcons.navigation,
                                          semanticLabel: 'Rute jalur',
                                          active: _directionsOpen,
                                          onTap: () =>
                                              unawaited(_onDirectionsPressed()),
                                        ),
                                      ],
                                      const SizedBox(height: 10),
                                      MapLiquidGlassCircleButton(
                                        key: const ValueKey<String>(
                                          'map-3d-toggle-button',
                                        ),
                                        label: _is3dMode ? '3D' : '2D',
                                        semanticLabel: _is3dMode
                                            ? 'Beralih ke peta 2D'
                                            : 'Beralih ke peta 3D',
                                        active: _is3dMode,
                                        onTap: () => unawaited(_toggle3dMode()),
                                      ),
                                    ],
                                  ),
                                )
                              : const SizedBox.shrink();
                          if (disableAnimations) return content;
                          return AnimatedSize(
                            duration: const Duration(milliseconds: 240),
                            curve: Curves.easeOutCubic,
                            alignment: Alignment.topCenter,
                            child: content,
                          );
                        },
                      ),
                      _NorthIndicatorButton(
                        bearingDeg: _mapBearingDeg,
                        disableAnimations: disableAnimations,
                        onResetNorth: () => unawaited(_resetBearingToNorth()),
                      ),
                    ],
                  ),
                ),
              ),

              if (kDebugMode && _showDebugSimulation)
                Positioned(
                  left: HiqeoSpacing.lg,
                  right: HiqeoSpacing.lg,
                  top: safeTop + 68,
                  bottom: bottomPanelOffset + 12,
                  child: DebugSimulationPanel(
                    onClose: () => setState(() => _showDebugSimulation = false),
                  ),
                ),

              Positioned(
                right: mapControlRightMargin,
                bottom: bottomPanelOffset +
                    (_bottomPanelHeight > 0
                        ? _bottomPanelHeight + 12.0
                        : (_directionsMinimized ? 84.0 : 170.0)),
                child: ValueListenableBuilder<bool>(
                  valueListenable: _userPannedMapNotifier,
                  builder: (context, panned, _) {
                    if (!_directionsOpen || !panned) {
                      return const IgnorePointer(child: SizedBox.shrink());
                    }
                    return Semantics(
                      button: true,
                      label: 'Pusatkan peta',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () async {
                          unawaited(HapticFeedback.selectionClick());
                          _userPannedMap = false;
                          await _frameGuidanceTarget(force: true);
                        },
                        child: const MapLiquidGlass(
                          borderRadius: 999,
                          padding: EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(
                                LucideIcons.crosshair,
                                size: 16,
                                color: Colors.white,
                              ),
                              SizedBox(width: 6),
                              Text(
                                'Pusatkan',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),

              Positioned(
                left: 16,
                right: 16,
                bottom: bottomPanelOffset +
                    (_bottomPanelHeight > 0
                        ? _bottomPanelHeight + 12.0
                        : 120.0),
                child: ValueListenableBuilder<Map2dWaypointItem?>(
                  valueListenable: _selectedWaypointNotifier,
                  builder: (context, waypoint, _) {
                    if (waypoint == null || _is3dMode || _sheetVisible) {
                      return const IgnorePointer(child: SizedBox.shrink());
                    }
                    return _WaypointInfoCard(
                      key: const ValueKey<String>('map-waypoint-info-card'),
                      item: waypoint,
                      onClose: () => _selectedWaypointNotifier.value = null,
                    );
                  },
                ),
              ),

              // 4. Panel Bawah Liquid Glass
              if (!_sheetVisible)
                AnimatedPositioned(
                  duration: disableAnimations
                      ? Duration.zero
                      : const Duration(milliseconds: 300),
                  curve: const Cubic(0.4, 0.0, 0.2, 1.0),
                  left: 16,
                  right: 16,
                  bottom: bottomPanelOffset,
                  child: _MeasureSize(
                    onChange: _onBottomPanelSizeChanged,
                    child: _directionsOpen
                        ? DirectionsPanel(
                            key: const ValueKey('map-directions-panel'),
                            guidanceService: _guidanceService,
                            straightLineAcknowledged: _straightLineAcknowledged,
                            initialMinimized: _directionsMinimized,
                            onMinimizedChanged: (min) {
                              if (mounted) {
                                setState(() => _directionsMinimized = min);
                              }
                            },
                            onClose: _closeDirections,
                            onSos: () => _openSos(),
                            onAcknowledge: () {
                              setState(() => _straightLineAcknowledged = true);
                            },
                            onActionUnavailable: (reason) {
                              final block = switch (reason) {
                                GuidanceUnavailableReason.needsLocation =>
                                  DirectionsBlock.locationOff,
                                GuidanceUnavailableReason.needsPermission =>
                                  DirectionsBlock.permissionDenied,
                                GuidanceUnavailableReason.noRoute =>
                                  DirectionsBlock.noRoute,
                                GuidanceUnavailableReason.waitingGps =>
                                  DirectionsBlock.searchingGps,
                              };
                              unawaited(_showDirectionsBlockSheet(block));
                            },
                          )
                        : _compassOpen
                            ? ValueListenableBuilder<TrackPoint?>(
                                valueListenable: _userPointNotifier,
                                builder: (context, livePoint, _) =>
                                    MapCompassCard(
                                  key: const ValueKey('map-compass-card'),
                                  compassEvents: widget.compassEvents,
                                  onClose: () =>
                                      setState(() => _compassOpen = false),
                                  userPoint: livePoint,
                                  destinationPoint: targetDestination,
                                  destinationLabel: targetLabel,
                                ),
                              )
                            : (_isTrackingActive ||
                                    _isDescentMode ||
                                    (_autoStartingTracking &&
                                        _blockingPermissionReport == null))
                                ? ValueListenableBuilder<NextPostProgress?>(
                                    valueListenable: _nextPostProgressNotifier,
                                    builder: (context, progress, _) =>
                                        ActiveTrailHudCard(
                                      key: const ValueKey<String>(
                                        'map-active-hud-card',
                                      ),
                                      mountainName: _selectedPackage?.name ??
                                          'Pendakian Aktif',
                                      progress: progress ??
                                          computeNextPostProgress(
                                            route: _effectiveRoute,
                                            userPosition: _userPoint?.position,
                                            isDescentMode: _isDescentMode,
                                            ascentWaypoints:
                                                _ascentGpxRoute?.waypoints,
                                          ),
                                      onOpenTracking: _openTrackingFromHud,
                                    ),
                                  )
                                : AnimatedBuilder(
                                    animation: _panelTrackingAnimation,
                                    builder: (context, child) {
                                      final t = _panelTrackingAnimation.value;
                                      if (t >= 1.0) return child!;
                                      if (t <= 0.0) {
                                        return const SizedBox.shrink();
                                      }
                                      final dy = (1.0 - t) * 28.0;
                                      return Transform.translate(
                                        offset: Offset(0, dy),
                                        child: Opacity(
                                          opacity: t,
                                          child: IgnorePointer(
                                            ignoring: t < 0.5,
                                            child: child,
                                          ),
                                        ),
                                      );
                                    },
                                    child: _buildStaggeredBottomPanel(
                                      disableAnimations: disableAnimations,
                                      child: TrailMapBottomPanel(
                                        key: _bottomPanelKey,
                                        mountainName:
                                            _selectedPackage?.name ?? '',
                                        trails: _selectedPackage?.trails ??
                                            const [],
                                        selectedTrail: _selectedTrail,
                                        onSelectTrail: _onTrailSelected,
                                        onStartTracking: () => unawaited(
                                          _onAscentButtonPressed(),
                                        ),
                                        onStartDescent: () => unawaited(
                                          _startDescentMode(),
                                        ),
                                        showStartTracking:
                                            widget.allowStartAscent,
                                        startButtonLabel: 'Naik',
                                      ),
                                    ),
                                  ),
                  ),
                ),

              // 6. Overlay izin lokasi & GPS non-dismissible di tempat
              if (_blockingPermissionReport != null)
                Positioned.fill(
                  child: _InPlaceLocationGateOverlay(
                    key: const ValueKey('map-inplace-permission-overlay'),
                    report: _blockingPermissionReport!,
                    onPrimaryAction: () =>
                        unawaited(_handleInPlacePermissionPrimaryAction()),
                    onSecondarySettings: () =>
                        unawaited(_handleInPlaceOpenSettingsAction()),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMap() {
    return Listener(
      onPointerDown: (_) {
        _bottomPanelKey.currentState?.closeSelection();
      },
      onPointerMove: (_) {
        if (mounted) {
          _userPannedMap = true;
        }
      },
      child: MapWidget(
        viewport: _map2dInitialViewport,
        styleUri: _isSatelliteStyle
            ? MapboxStyles.SATELLITE_STREETS
            : MapboxStyles.OUTDOORS,
        onMapCreated: _onMapCreated,
        onStyleLoadedListener: (_) => unawaited(_onStyleLoaded()),
        onCameraChangeListener: _onCameraChanged,
        onMapLoadErrorListener: _onMapLoadError,
      ),
    );
  }

  List<TerrainRoutePoint> _routePointsFor3d() {
    final route = _effectiveRoute;
    if (route == null || route.points.isEmpty) {
      return const <TerrainRoutePoint>[];
    }
    final step = math.max(1, route.points.length ~/ 60);
    final sampled = <({double lat, double lng, double? eleMeters})>[];
    for (var i = 0; i < route.points.length; i += step) {
      final p = route.points[i];
      sampled.add((lat: p.lat, lng: p.lon, eleMeters: p.ele));
    }
    return TerrainRoutePoint.fromGeoCoordinates(sampled);
  }

  Widget _buildMapUnavailable() {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    final bottomClearance = HiqeoMetrics.floatingBottomInset(
      HiqeoSystemInset.bottomOf(context),
    );
    if (_is3dMode) {
      final routePts = _routePointsFor3d();
      final seed = (_selectedTrail?.maxElevationM ??
              _selectedPackage?.elevationM?.toDouble() ??
              3145.0)
          .round();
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
                key: const ValueKey<String>('map-3d-relief-fallback'),
                mountainSeed: seed,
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
    final tokenMissing = _token.isEmpty;
    final title =
        tokenMissing ? 'Token peta tidak tersedia' : 'Peta belum tersedia';
    final body = tokenMissing
        ? 'Konfigurasi MAPBOX_ACCESS_TOKEN kosong pada build ini. Pastikan '
            'token peta terpasang lalu buka ulang halaman Peta.'
        : 'Peta interaktif hanya tersedia di perangkat Android dan iOS. Jalur, '
            'jejak, dan peta offline belum bisa ditampilkan di perangkat ini.';
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          HiqeoSpacing.lg,
          140,
          HiqeoSpacing.lg,
          230 + bottomClearance,
        ),
        child: GlassSurface(
          key: const ValueKey<String>('map-unavailable-card'),
          tier: GlassTier.overMap,
          borderRadius: 24,
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  HiqeoIcon(
                    HiqeoIcons.mountain,
                    color: colors.textPrimary,
                  ),
                  const SizedBox(width: HiqeoSpacing.md),
                  Expanded(
                    child: Text(
                      title,
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: HiqeoSpacing.sm),
              Text(
                body,
                key: tokenMissing
                    ? const ValueKey<String>('map-token-missing-notice')
                    : null,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: HiqeoSpacing.sm),
              Text(
                'Kompas dan pengelolaan paket offline tetap bisa dibuka. Saat '
                'peta dipakai, logo dan atribusi Mapbox/OpenStreetMap wajib '
                'tetap terlihat.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Alasan singkat dan jalan keluar saat petunjuk jalur belum bisa dibuka.
class _DirectionsReasonSheet extends StatelessWidget {
  const _DirectionsReasonSheet({
    super.key,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  IconData _iconForTitle() {
    final lower = title.toLowerCase();
    if (lower.contains('lokasi mati') || lower.contains('lokasi belum')) {
      return LucideIcons.mapPinOff;
    }
    if (lower.contains('izin')) {
      return LucideIcons.shieldAlert;
    }
    return LucideIcons.compass;
  }

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);
    // Navbar mengambang menutupi dasar layar, jadi sheet diangkat di atasnya.
    final bottom =
        HiqeoMetrics.floatingBottomInset(HiqeoSystemInset.bottomOf(context)) +
            HiqeoSpacing.sm;
    final fillColor =
        prism.isDark ? const Color(0xDE131926) : const Color(0xEBFFFFFF);
    final iconBgColor = prism.isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.05);
    final secondaryBtnBg = prism.isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.05);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        HiqeoSpacing.lg,
        0,
        HiqeoSpacing.lg,
        bottom,
      ),
      child: HiqeoLiquidGlassSurface(
        borderRadius: 28,
        blurSigma: 14,
        fillColor: fillColor,
        borderColor: prism.cardSpecularTop,
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: prism.textSecondary.withValues(alpha: 0.30),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: iconBgColor,
                    border: Border.all(color: prism.cardBorderSubtle),
                  ),
                  child: Center(
                    child: Icon(
                      _iconForTitle(),
                      size: 20,
                      color: prism.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontSize: 18.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                          color: prism.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        message,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontSize: 13.5,
                          height: 1.4,
                          color: prism.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            if (actionLabel != null && onAction != null) ...<Widget>[
              SizedBox(
                height: 48,
                child: Material(
                  color: prism.ctaBackground,
                  borderRadius: BorderRadius.circular(999),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onAction,
                    child: Center(
                      child: Text(
                        actionLabel!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: prism.ctaForeground,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
            SizedBox(
              height: 48,
              child: Material(
                color: secondaryBtnBg,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                  side: BorderSide(color: prism.cardBorderSubtle),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => Navigator.of(context).pop(),
                  child: Center(
                    child: Text(
                      'Tutup',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: prism.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Overlay peringatan non-dismissible ketika anggota terbawa otomatis ke peta
/// namun izin lokasi atau layanan GPS belum aktif. Tidak menutup halaman Peta.
class _InPlaceLocationGateOverlay extends StatelessWidget {
  const _InPlaceLocationGateOverlay({
    super.key,
    required this.report,
    required this.onPrimaryAction,
    required this.onSecondarySettings,
  });

  final PermissionReport report;
  final VoidCallback onPrimaryAction;
  final VoidCallback onSecondarySettings;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    final safePad = MediaQuery.paddingOf(context);
    final hasPermission = report.locationWhileInUse || report.locationAlways;
    final hasGps = report.locationServiceEnabled;

    final String title = !hasPermission
        ? 'Izin lokasi diperlukan untuk tracking'
        : 'Aktifkan GPS perangkat';
    final String body = !hasPermission
        ? 'Pendakian grup sudah dimulai. Izinkan akses lokasi langsung di '
            'layar ini agar posisimu otomatis terekam dan terlihat rombongan.'
        : 'Layanan lokasi (GPS) HP kamu sedang mati. Nyalakan GPS sekarang '
            'supaya tracking pendakian langsung berjalan otomatis.';
    final String primaryLabel =
        !hasPermission ? 'Izinkan lokasi sekarang' : 'Nyalakan GPS sekarang';

    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.56),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          safePad.top + 16,
          20,
          safePad.bottom + 24,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: colors.hairline),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.28),
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: colors.warning.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            !hasPermission
                                ? Icons.location_searching_rounded
                                : Icons.gps_off_rounded,
                            color: colors.warningText,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            title,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      body,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.textSecondary,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 14),
                    _PermissionStatusRow(
                      label: 'Izin lokasi aplikasi',
                      ready: hasPermission,
                      colors: colors,
                    ),
                    const SizedBox(height: 8),
                    _PermissionStatusRow(
                      label: 'Layanan GPS perangkat',
                      ready: hasGps,
                      colors: colors,
                    ),
                    const SizedBox(height: 18),
                    HiqeoButton(
                      key: const ValueKey('map-inplace-permission-primary'),
                      label: primaryLabel,
                      onPressed: onPrimaryAction,
                    ),
                    const SizedBox(height: 8),
                    HiqeoButton(
                      key: const ValueKey('map-inplace-permission-settings'),
                      label: 'Buka pengaturan',
                      variant: HiqeoButtonVariant.secondary,
                      onPressed: onSecondarySettings,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PermissionStatusRow extends StatelessWidget {
  const _PermissionStatusRow({
    required this.label,
    required this.ready,
    required this.colors,
  });

  final String label;
  final bool ready;
  final HiqeoColors colors;

  @override
  Widget build(BuildContext context) {
    final accent = ready ? colors.successText : colors.warningText;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: ready
              ? colors.successText.withValues(alpha: 0.35)
              : colors.hairline,
        ),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            ready ? Icons.check_circle_rounded : Icons.error_outline_rounded,
            size: 18,
            color: accent,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
          ),
          Text(
            ready ? 'Aktif' : 'Belum aktif',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }
}

/// Banner peringatan non-blocking saat ada anggota rombongan >= 5 menit tidak
/// mengirim pembaruan lokasi saat pendakian berlangsung.
class _GpsReadingLoadingBadge extends StatelessWidget {
  const _GpsReadingLoadingBadge({
    super.key,
    required this.colors,
  });

  final HiqeoColors colors;

  @override
  Widget build(BuildContext context) {
    return const MapLiquidGlass(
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
              'Membaca sinyal GPS...',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NorthIndicatorButton extends StatelessWidget {
  const _NorthIndicatorButton({
    required this.bearingDeg,
    required this.disableAnimations,
    required this.onResetNorth,
  });

  final ValueListenable<double> bearingDeg;
  final bool disableAnimations;
  final VoidCallback onResetNorth;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: bearingDeg,
      builder: (context, bearing, _) {
        final deltaFromNorth = bearing > 180.0 ? 360.0 - bearing : bearing;
        final visible = deltaFromNorth >= 0.8;
        if (!visible && disableAnimations) {
          return const SizedBox.shrink();
        }
        final buttonChild = MapLiquidGlassCircleButton(
          key: const ValueKey<String>(
            'map-north-indicator-button',
          ),
          semanticLabel: 'Reset arah ke utara',
          onTap: onResetNorth,
          child: RepaintBoundary(
            child: Transform.rotate(
              angle: -bearing * math.pi / 180.0,
              child: const CustomPaint(
                size: ui.Size(22, 22),
                painter: _NorthNeedlePainter(
                  northColor: Color(0xFFEF4444),
                  southColor: Colors.white,
                ),
              ),
            ),
          ),
        );
        if (disableAnimations) {
          return Padding(
            padding: const EdgeInsets.only(top: 10),
            child: buttonChild,
          );
        }
        return AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: visible
              ? Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: AnimatedOpacity(
                    opacity: visible ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 200),
                    child: AnimatedScale(
                      scale: visible ? 1.0 : 0.6,
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutBack,
                      child: buttonChild,
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        );
      },
    );
  }
}

class _NorthNeedlePainter extends CustomPainter {
  const _NorthNeedlePainter({
    required this.northColor,
    required this.southColor,
  });

  final Color northColor;
  final Color southColor;

  @override
  void paint(Canvas canvas, ui.Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final halfW = size.width * 0.22;
    final tipY = size.height * 0.08;
    final bottomY = size.height * 0.92;

    final northPath = Path()
      ..moveTo(cx, tipY)
      ..lineTo(cx - halfW, cy)
      ..lineTo(cx + halfW, cy)
      ..close();
    canvas.drawPath(northPath, Paint()..color = northColor);

    final southPath = Path()
      ..moveTo(cx, bottomY)
      ..lineTo(cx - halfW, cy)
      ..lineTo(cx + halfW, cy)
      ..close();
    canvas.drawPath(
      southPath,
      Paint()..color = southColor.withValues(alpha: 0.45),
    );
  }

  @override
  bool shouldRepaint(covariant _NorthNeedlePainter oldDelegate) =>
      oldDelegate.northColor != northColor ||
      oldDelegate.southColor != southColor;
}

class _MeasureSize extends SingleChildRenderObjectWidget {
  const _MeasureSize({
    required this.onChange,
    required super.child,
  });

  final ValueChanged<ui.Size> onChange;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMeasureSize(onChange);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderMeasureSize renderObject,
  ) {
    renderObject.onChange = onChange;
  }
}

class _RenderMeasureSize extends RenderProxyBox {
  _RenderMeasureSize(this.onChange);

  ValueChanged<ui.Size> onChange;
  ui.Size? _oldSize;

  @override
  void performLayout() {
    super.performLayout();
    final newSize = child?.size ?? ui.Size.zero;
    if (_oldSize == newSize) return;
    _oldSize = newSize;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      onChange(newSize);
    });
  }
}

class _WaypointInfoCard extends StatelessWidget {
  const _WaypointInfoCard({
    super.key,
    required this.item,
    required this.onClose,
  });

  final Map2dWaypointItem item;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final (accentColor, kindLabel) = switch (item.kind) {
      Map2dWaypointKind.basecamp => (const Color(0xFF22C55E), 'Basecamp'),
      Map2dWaypointKind.pos => (const Color(0xFFF59E0B), 'Pos Jalur'),
      Map2dWaypointKind.summit => (const Color(0xFFEF4444), 'Puncak'),
    };
    final metrics = <String>[
      if (item.elevationM != null && item.elevationM!.isFinite)
        '${item.elevationM!.round()} mdpl',
      if (item.distanceFromStartM.isFinite && item.distanceFromStartM > 0)
        item.distanceFromStartM >= 1000.0
            ? '${(item.distanceFromStartM / 1000.0).toStringAsFixed(2)} km dari awal'
            : '${item.distanceFromStartM.round()} m dari awal',
    ];
    final desc = item.description?.trim();
    final secondaryText = Colors.white.withValues(alpha: 0.78);

    return MapLiquidGlass(
      borderRadius: 18,
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Container(
              width: 11,
              height: 11,
              decoration: BoxDecoration(
                color: accentColor,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2.0),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: accentColor.withValues(alpha: 0.40),
                    ),
                  ),
                  child: Text(
                    kindLabel,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: accentColor,
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  item.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                if (metrics.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    metrics.join(' · '),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                      color: secondaryText,
                    ),
                  ),
                ],
                if (desc != null && desc.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    desc,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: secondaryText,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Semantics(
            button: true,
            label: 'Tutup info titik jalur',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onClose,
              child: SizedBox(
                width: 44,
                height: 44,
                child: Icon(
                  LucideIcons.x,
                  size: 16,
                  color: Colors.white.withValues(alpha: 0.85),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
