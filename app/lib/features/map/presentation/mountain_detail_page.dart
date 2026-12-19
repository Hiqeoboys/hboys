import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geo_utils/geo_utils.dart' show LatLng;
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/ui/prism/dot_matrix_text.dart';
import '../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../design/glass/glass_surface.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/hiqeo_back_button.dart';
import '../../../design/widgets/hiqeo_button.dart';
import '../../../infrastructure/auth/active_account_scope.dart';
import '../../kartu/domain/kartu_data.dart';
import '../../plus/application/plus_navigation.dart';
import '../../plus/application/plus_scope.dart';
import '../../plus/domain/plus_format.dart';
import '../../plus/domain/route_estimate.dart';
import '../../plus/domain/route_weather.dart';
import '../../plus/infrastructure/open_meteo_route_weather.dart';
import '../../plus/plus_content_dependencies.dart';
import '../../plus/plus_dependencies.dart';
import '../../plus/presentation/widgets/piko_plus_gateway_sheet.dart';
import '../../trails/data/gpx_loader.dart';
import '../../trails/domain/track_route.dart';
import '../application/offline_map_access_guard.dart';
import '../application/offline_pack_service.dart';
import '../data/mountain_catalog_repository.dart';
import '../data/mountain_trail_guide_repository.dart';
import '../domain/map_package.dart';
import '../domain/mountain_pack.dart';
import '../domain/mountain_trail_guide.dart';
import 'map_page.dart';
import 'widgets/hiqeo_route_3d_map_view.dart';
import 'widgets/mountain_trail_guide_card.dart';

/// Halaman detail gunung: ringkasan elevasi puncak, daftar jalur (Unduh / Buka Peta),
/// pintasan Cuaca Rute dan Estimasi, serta kartu INFORMASI JALUR terkurasi.
class MountainDetailPage extends StatefulWidget {
  const MountainDetailPage({
    super.key,
    required this.pack,
    this.repository,
    this.offlineService,
    this.trailGuideRepository,
    this.gpxRouteLoader,
  });

  final MountainPack pack;
  final MountainCatalogRepository? repository;
  final OfflinePackService? offlineService;
  final MountainTrailGuideRepository? trailGuideRepository;
  final Future<TrackRoute?> Function(String assetPath)? gpxRouteLoader;

  @override
  State<MountainDetailPage> createState() => _MountainDetailPageState();
}

class _MountainDetailPageState extends State<MountainDetailPage> {
  late MountainPack _pack;
  late final MountainCatalogRepository _repository;
  late final OfflinePackService _offlineService;
  late final MountainTrailGuideRepository _guideRepository;

  StreamSubscription<MountainTrailGuide>? _guideUpdatesSub;
  final Map<String, OfflineTrailDownloadState> _trailStates =
      <String, OfflineTrailDownloadState>{};
  final Map<String, int> _trailTotalBytes = <String, int>{};
  bool _previewIsSatellite = false;
  String? _selectedTrailId;
  MountainTrailGuide? _trailGuide;
  TrackRoute? _loadedGpxRoute;
  RouteWeatherForecast? _weatherForecast;
  bool _loadingWeather = false;
  bool _loadingTrailGuide = false;
  int _guideLoadTicket = 0;
  int _weatherLoadTicket = 0;

  @override
  void initState() {
    super.initState();
    _pack = widget.pack;
    _repository = widget.repository ?? MountainCatalogRepository.instance;
    _offlineService = widget.offlineService ?? OfflinePackService.instance;
    _guideRepository =
        widget.trailGuideRepository ?? MountainTrailGuideRepository.instance;

    _selectedTrailId =
        _pack.package.trails.isNotEmpty ? _pack.package.trails.first.id : null;

    final initialTrail = _primaryTrail;
    final initialFallback = _buildGuideFallback(initialTrail);
    final syncCached = _guideRepository.getCachedSync(initialFallback.trailId);
    _trailGuide = syncCached != null
        ? syncCached.mergeWithLocalGpx(initialFallback)
        : initialFallback;
    _loadingTrailGuide = true;

    _syncLiveStatesFromService(notify: false);
    _repository.addListener(_onRepoChanged);
    _offlineService.addListener(_onOfflineServiceChanged);
    OfflineMapAccessGuard.instance.addListener(_onAccessGuardChanged);
    ActiveAccountScope.activeUserId.addListener(_onActiveAccountChanged);
    _guideUpdatesSub = _guideRepository.updates.listen((updated) {
      if (!mounted) return;
      final activeGuideTrailId = _guideTrailIdFor(_primaryTrail);
      if (updated.trailId == activeGuideTrailId) {
        final fallback = _trailGuide ?? _buildGuideFallback(_primaryTrail);
        setState(() {
          _trailGuide = updated.mergeWithLocalGpx(fallback);
          _loadingTrailGuide = false;
        });
      }
    });
    unawaited(_checkInitialStatus());
    unawaited(OfflineMapAccessGuard.instance.ensureLoaded());
    unawaited(_refreshAccurateSizeEstimates());
    unawaited(_loadTrailGuideFor(initialTrail));
    unawaited(_loadWeatherPreviewFor(initialTrail));
  }

  List<String> _allDownloadKeys() {
    final trails = _pack.package.trails;
    if (trails.isEmpty) return <String>[_pack.id];
    return <String>[for (final t in trails) t.id];
  }

  String _downloadKeyForTrail(String? trailId) =>
      OfflinePackService.downloadKeyFor(
        mountainId: _pack.id,
        trailId: trailId,
      );

  OfflineTrailDownloadState _defaultStateFor(
    String downloadKey, {
    String? trailId,
  }) {
    final defaultBytes =
        _trailTotalBytes[downloadKey] ?? (_pack.sizeMb * 1024 * 1024);
    return OfflineTrailDownloadState(
      downloadKey: downloadKey,
      mountainId: _pack.id,
      trailId: trailId,
      status: MountainDownloadStatus.notDownloaded,
      totalBytes: defaultBytes,
    );
  }

  OfflineTrailDownloadState _trailStateFor(
    String downloadKey, {
    String? trailId,
  }) {
    final live = _offlineService.getTaskState(downloadKey);
    if (live != null) return live;
    return _trailStates[downloadKey] ??
        _defaultStateFor(downloadKey, trailId: trailId);
  }

  bool get _hasAnyDownloadedTrail {
    for (final key in _allDownloadKeys()) {
      final state = _trailStateFor(key, trailId: key == _pack.id ? null : key);
      if (state.isDownloaded || state.isUpdateAvailable) return true;
    }
    return false;
  }

  bool get _hasAnyUpdateAvailable {
    for (final key in _allDownloadKeys()) {
      final state = _trailStateFor(key, trailId: key == _pack.id ? null : key);
      if (state.isUpdateAvailable) return true;
    }
    return false;
  }

  void _syncLiveStatesFromService({required bool notify}) {
    var newlyCompleted = false;
    void apply() {
      for (final key in _allDownloadKeys()) {
        final trailId = key == _pack.id ? null : key;
        final live = _offlineService.getTaskState(key);
        final prev = _trailStates[key];
        if (live != null) {
          if (live.isDownloaded && !(prev?.isDownloaded ?? false)) {
            newlyCompleted = true;
          }
          _trailStates[key] = live;
          if (live.totalBytes > 0) {
            _trailTotalBytes[key] = live.totalBytes;
          }
        } else {
          final stillKnownDownloaded =
              _offlineService.isKnownDownloadedSync(key) ||
                  _offlineService.isKnownDownloadedSync(_pack.id);
          if (prev != null &&
              (prev.isDownloadingOrPaused ||
                  (prev.isDownloaded && !stillKnownDownloaded))) {
            _trailStates[key] = _defaultStateFor(key, trailId: trailId);
          }
        }
      }
    }

    if (notify) {
      if (!mounted) return;
      setState(apply);
    } else {
      apply();
    }
    if (newlyCompleted) {
      unawaited(HapticFeedback.lightImpact());
    }
  }

  Future<void> _refreshAccurateSizeEstimates() async {
    final trails = _pack.package.trails;
    if (trails.isEmpty) {
      final key = _pack.id;
      if (_offlineService.isActivelyDownloading(key)) return;
      try {
        final est = await _offlineService.estimatePackSize(_pack);
        if (!mounted || _offlineService.isActivelyDownloading(key)) return;
        setState(() {
          _trailTotalBytes[key] = est.totalBytes;
          _pack = _pack.copyWith(sizeMb: est.sizeMb);
        });
      } catch (_) {}
      return;
    }

    for (final trail in trails) {
      final key = trail.id;
      if (_offlineService.isActivelyDownloading(key)) continue;
      try {
        final est = await _offlineService.estimatePackSize(
          _pack,
          trailId: trail.id,
        );
        if (!mounted || _offlineService.isActivelyDownloading(key)) continue;
        setState(() {
          _trailTotalBytes[key] = est.totalBytes;
        });
      } catch (_) {}
    }
  }

  @override
  void didUpdateWidget(MountainDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pack.id != oldWidget.pack.id) {
      _pack = widget.pack;
      _previewIsSatellite = false;
      _trailStates.clear();
      _trailTotalBytes.clear();
      _selectedTrailId = _pack.package.trails.isNotEmpty
          ? _pack.package.trails.first.id
          : null;
      _syncLiveStatesFromService(notify: false);
      unawaited(_checkInitialStatus());
      unawaited(_refreshAccurateSizeEstimates());
      unawaited(_loadTrailGuideFor(_primaryTrail));
      unawaited(_loadWeatherPreviewFor(_primaryTrail));
    }
  }

  @override
  void dispose() {
    _guideUpdatesSub?.cancel();
    _repository.removeListener(_onRepoChanged);
    _offlineService.removeListener(_onOfflineServiceChanged);
    OfflineMapAccessGuard.instance.removeListener(_onAccessGuardChanged);
    ActiveAccountScope.activeUserId.removeListener(_onActiveAccountChanged);
    super.dispose();
  }

  void _onAccessGuardChanged() {
    if (!mounted) return;
    setState(() {});
  }

  void _onActiveAccountChanged() {
    unawaited(OfflineMapAccessGuard.instance.ensureLoaded());
    if (!mounted) return;
    setState(() {});
  }

  void _onRepoChanged() {
    if (!mounted) return;
    final updated = _repository.packs.firstWhere(
      (p) => p.id == _pack.id,
      orElse: () => _pack,
    );
    setState(() {
      _pack = updated;
    });
  }

  void _onOfflineServiceChanged() {
    _syncLiveStatesFromService(notify: true);
  }

  Future<void> _checkInitialStatus() async {
    final savedTrailId = await _repository.getLastSelectedTrailId(_pack.id);
    final keys = _allDownloadKeys();
    final loadedStates = <String, OfflineTrailDownloadState>{};
    final isSingleTrailOrLegacy = _pack.package.trails.length <= 1;

    for (final key in keys) {
      final trailId = key == _pack.id ? null : key;
      final live = _offlineService.getTaskState(key);
      if (live != null) {
        loadedStates[key] = live;
        continue;
      }

      var status = await _offlineService.getTrailStatus(
        mountainId: _pack.id,
        trailId: trailId,
        remoteVersion: _pack.version,
      );
      var savedProg = await _offlineService.getSavedProgress(key);
      var errorMsg = await _offlineService.getFailureReason(key);

      if (status == MountainDownloadStatus.notDownloaded &&
          isSingleTrailOrLegacy &&
          _pack.status != MountainDownloadStatus.notDownloaded) {
        status = _pack.status;
        if (savedProg == 0.0 && _pack.progress > 0.0) {
          savedProg = _pack.progress;
        }
        errorMsg ??= _pack.failureReason;
      }

      final activeNow = _offlineService.isActivelyDownloading(key);
      final paused = status == MountainDownloadStatus.downloading && !activeNow;
      final totalBytes =
          _trailTotalBytes[key] ?? (_pack.sizeMb * 1024 * 1024);
      final effectiveFrac = status == MountainDownloadStatus.downloaded ||
              status == MountainDownloadStatus.updateAvailable
          ? 1.0
          : savedProg;

      loadedStates[key] = OfflineTrailDownloadState(
        downloadKey: key,
        mountainId: _pack.id,
        trailId: trailId,
        status: status,
        isPaused: paused,
        fraction: effectiveFrac,
        completedBytes: (effectiveFrac * totalBytes).round(),
        totalBytes: totalBytes,
        errorMessage: errorMsg,
      );
    }

    if (!mounted) return;
    var selectedTrailChanged = false;
    setState(() {
      if (savedTrailId != null &&
          _pack.package.trails.any((t) => t.id == savedTrailId) &&
          savedTrailId != _selectedTrailId) {
        _selectedTrailId = savedTrailId;
        selectedTrailChanged = true;
      }
      for (final entry in loadedStates.entries) {
        final liveNow = _offlineService.getTaskState(entry.key);
        _trailStates[entry.key] = liveNow ?? entry.value;
      }
    });
    if (selectedTrailChanged) {
      unawaited(_loadTrailGuideFor(_primaryTrail));
      unawaited(_loadWeatherPreviewFor(_primaryTrail));
    }
  }

  Future<void> _handleDownload({
    bool ignoreMobileData = false,
    String? trailId,
  }) async {
    final downloadKey = _downloadKeyForTrail(trailId);
    if (_offlineService.isActivelyDownloading(downloadKey)) {
      return;
    }

    final plus = PlusScope.maybeOf(context) ?? PlusDependencies.controller;
    final identity = OfflineMapAccessGuard.resolveIdentity(
      context: context,
      plusController: plus,
    );
    final trailName = trailId == null
        ? null
        : _pack.package.trails
            .where((t) => t.id == trailId)
            .map((t) => t.name)
            .firstOrNull;
    final routeName = OfflineMapAccessGuard.formatRouteDisplayName(
      mountainName: _pack.name,
      trailName: trailName,
    );
    final occupied = await _offlineService.getOccupiedPackIds();
    final decision = await OfflineMapAccessGuard.instance.evaluateDownload(
      routeId: downloadKey,
      routeName: routeName,
      identity: identity,
      occupiedIdsOverride: occupied,
    );
    if (!decision.allowed) {
      if (!mounted) return;
      await showOfflineMapAccessGateway(context, decision: decision);
      return;
    }
    final effectiveHasPlus = identity.isPlus;
    if (trailId != null) {
      final trailChanged = _selectedTrailId != trailId;
      _selectedTrailId = trailId;
      unawaited(_repository.saveSelectedTrailId(_pack.id, trailId));
      if (trailChanged) {
        unawaited(_loadTrailGuideFor(_primaryTrail));
      }
    }
    unawaited(HapticFeedback.lightImpact());
    final estimatedBytes = _trailTotalBytes[downloadKey];
    final check = await _offlineService.checkPreDownload(
      _pack,
      estimatedBytes: estimatedBytes,
    );

    if (check == PreDownloadCheckResult.noInternet) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Butuh internet untuk mengunduh')),
      );
      return;
    }

    if (check == PreDownloadCheckResult.insufficientDiskSpace) {
      if (!mounted) return;
      final neededMb = estimatedBytes != null
          ? ((estimatedBytes / (1024 * 1024)) * 1.5).ceil().toString()
          : (widget.pack.sizeMb * 1.5).toStringAsFixed(0);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Ruang penyimpanan tidak mencukupi (dibutuhkan $neededMb MB).',
          ),
        ),
      );
      return;
    }

    if (!ignoreMobileData &&
        check == PreDownloadCheckResult.mobileDataWarning) {
      final proceed = await _showMobileDataConfirmationDialog(
        sizeMb: estimatedBytes != null
            ? (estimatedBytes / (1024 * 1024)).ceil()
            : _pack.sizeMb,
      );
      if (proceed != true || !mounted) return;
    }

    if (!mounted) return;
    // Delegasikan eksekusi sepenuhnya ke service global (app-scoped) agar
    // unduhan tetap berjalan di latar belakang meski halaman di-dispose().
    unawaited(
      _offlineService.enqueueDownload(
        _pack,
        trailId: trailId,
        ignoreMobileData: true,
        hasPlus: effectiveHasPlus,
      ),
    );
  }

  Future<void> _handlePauseResume({String? trailId}) async {
    unawaited(HapticFeedback.lightImpact());
    final downloadKey = _downloadKeyForTrail(trailId);
    final current = _trailStateFor(downloadKey, trailId: trailId);
    if (current.isPaused) {
      final plus = PlusScope.maybeOf(context) ?? PlusDependencies.controller;
      final identity = OfflineMapAccessGuard.resolveIdentity(
        context: context,
        plusController: plus,
      );
      final trailName = trailId == null
          ? null
          : _pack.package.trails
              .where((t) => t.id == trailId)
              .map((t) => t.name)
              .firstOrNull;
      final routeName = OfflineMapAccessGuard.formatRouteDisplayName(
        mountainName: _pack.name,
        trailName: trailName,
      );
      final occupied = await _offlineService.getOccupiedPackIds();
      final decision = await OfflineMapAccessGuard.instance.evaluateDownload(
        routeId: downloadKey,
        routeName: routeName,
        identity: identity,
        occupiedIdsOverride: occupied,
      );
      if (!decision.allowed) {
        if (!mounted) return;
        await showOfflineMapAccessGateway(context, decision: decision);
        return;
      }
      final effectiveHasPlus = identity.isPlus;
      if (!mounted) return;
      unawaited(
        _offlineService.enqueueDownload(
          _pack,
          trailId: trailId,
          ignoreMobileData: true,
          hasPlus: effectiveHasPlus,
        ),
      );
    } else {
      await _offlineService.pauseDownload(downloadKey);
    }
  }

  Future<void> _handleCancel({String? trailId}) async {
    unawaited(HapticFeedback.lightImpact());
    final downloadKey = _downloadKeyForTrail(trailId);
    await _offlineService.cancelDownload(downloadKey);
    if (!mounted) return;
    setState(() {
      _trailStates[downloadKey] = _defaultStateFor(
        downloadKey,
        trailId: trailId,
      );
    });
  }

  Future<void> _handleDelete() async {
    unawaited(HapticFeedback.lightImpact());
    final confirmed = await _showDeleteConfirmationDialog();
    if (confirmed != true) return;

    final keysToDelete = <String>{
      _pack.id,
      for (final key in _allDownloadKeys()) key,
    };
    for (final key in keysToDelete) {
      await _offlineService.deletePack(key);
      await OfflineMapAccessGuard.instance.onRouteDeleted(key);
    }
    await _repository.markDeleted(_pack.id);
    await _repository.syncStatusesFromOfflineService();
    if (!mounted) return;
    setState(() {
      for (final key in _allDownloadKeys()) {
        _trailStates[key] = _defaultStateFor(
          key,
          trailId: key == _pack.id ? null : key,
        );
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Peta offline ${_pack.name} telah dihapus.')),
    );
  }

  Future<bool?> _showMobileDataConfirmationDialog({int? sizeMb}) {
    final displayMb = sizeMb ?? _pack.sizeMb;
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Unduh lewat data seluler?'),
        content: Text(
          'Kamu memakai data seluler. Lanjutkan unduh $displayMb MB?',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Tunggu Wi-Fi'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Lanjutkan'),
          ),
        ],
      ),
    );
  }

  Future<bool?> _showDeleteConfirmationDialog() {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus peta offline?'),
        content: Text(
          'Peta offline ${_pack.name} akan dihapus dari penyimpanan lokal. '
          'Berkas jalur dan ubin peta tidak dapat diakses tanpa internet.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
  }

  Future<void> _openTrailMap(MapTrail? trail) async {
    final downloadKey = _downloadKeyForTrail(trail?.id);
    final trailState = _trailStateFor(downloadKey, trailId: trail?.id);
    if (trailState.isDownloadingOrPaused ||
        (!trailState.isDownloaded && !trailState.isUpdateAvailable)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Unduh peta jalur ini sampai selesai sebelum membuka peta jalur.',
          ),
        ),
      );
      return;
    }

    final plus = PlusScope.maybeOf(context) ?? PlusDependencies.controller;
    final identity = OfflineMapAccessGuard.resolveIdentity(
      context: context,
      plusController: plus,
    );
    final routeName = OfflineMapAccessGuard.formatRouteDisplayName(
      mountainName: _pack.name,
      trailName: trail?.name,
    );
    final downloadedIds = await _offlineService.getDownloadedPackIds();
    final decision = await OfflineMapAccessGuard.instance.evaluateOpen(
      routeId: downloadKey,
      routeName: routeName,
      identity: identity,
      downloadedIdsOverride: <String>{...downloadedIds, downloadKey},
    );
    if (!mounted) return;
    if (!decision.allowed) {
      unawaited(HapticFeedback.lightImpact());
      await showOfflineMapAccessGateway(context, decision: decision);
      return;
    }

    unawaited(HapticFeedback.lightImpact());
    if (trail != null) {
      setState(() => _selectedTrailId = trail.id);
      unawaited(_repository.saveSelectedTrailId(_pack.id, trail.id));
    }
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      unawaited(
        router.push(
          '/peta/jalur',
          extra: <String, dynamic>{
            'package': _pack.package,
            'trail': trail,
            'allowStartAscent': false,
          },
        ),
      );
      return;
    }
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => MapPage(
            initialPackage: _pack.package,
            initialTrail: trail,
            allowStartAscent: false,
          ),
        ),
      ),
    );
  }

  MapTrail? get _primaryTrail {
    final trails = _pack.package.trails;
    if (trails.isEmpty) return null;
    return trails.firstWhere(
      (t) => t.id == _selectedTrailId,
      orElse: () => trails.first,
    );
  }

  String _guideTrailIdFor(MapTrail? trail) {
    final rawId = trail?.id.trim();
    if (rawId != null && rawId.isNotEmpty) {
      return rawId.replaceFirst(RegExp(r'_turun$'), '');
    }
    return _pack.id;
  }

  MountainTrailGuide _buildGuideFallback(
    MapTrail? trail, {
    TrackRoute? route,
  }) {
    final trailId = _guideTrailIdFor(trail);
    final routeName = (trail?.name.trim().isNotEmpty == true)
        ? trail!.name.trim()
        : 'Jalur Utama';
    return MountainTrailGuide.fromLocalGpx(
      trailId: trailId,
      mountainName: _pack.name,
      routeName: routeName,
      gpxFilename: trail?.gpxAssetPath ?? _pack.gpxAssetPath,
      route: route,
      fallbackTrail: trail,
    );
  }

  void _selectTrailForGuide(MapTrail trail) {
    if (_selectedTrailId == trail.id) return;
    setState(() {
      _selectedTrailId = trail.id;
      _loadedGpxRoute = null;
    });
    unawaited(_repository.saveSelectedTrailId(_pack.id, trail.id));
    unawaited(_loadTrailGuideFor(trail));
    unawaited(_loadWeatherPreviewFor(trail));
  }

  Future<void> _handlePullToRefresh() async {
    unawaited(HapticFeedback.lightImpact());
    await Future.wait<void>(<Future<void>>[
      _loadTrailGuideFor(_primaryTrail, forceRefresh: true),
      _loadWeatherPreviewFor(_primaryTrail, forceRefresh: true),
    ]);
  }

  Future<void> _loadWeatherPreviewFor(
    MapTrail? trail, {
    bool forceRefresh = false,
  }) async {
    final ticket = ++_weatherLoadTicket;
    final routeCtx = _buildRouteContext(trail);
    final cache = PlusContentDependencies.weatherCache;
    final repo = PlusContentDependencies.routeWeather;

    RouteWeatherForecast? cached;
    try {
      cached = await cache.read(routeCtx.weatherCacheKey);
      cached ??= await cache.read(routeCtx.name);
    } catch (_) {
      cached = null;
    }
    if (!mounted || ticket != _weatherLoadTicket) return;
    if (cached != null) {
      setState(() {
        _weatherForecast = cached;
        _loadingWeather = false;
      });
      final age = DateTime.now().toUtc().difference(cached.fetchedAtUtc);
      if (!forceRefresh &&
          age >= Duration.zero &&
          age < RouteWeatherForecast.cacheTtl) {
        return;
      }
    } else {
      setState(() => _loadingWeather = true);
    }

    try {
      final nowLocal = DateTime.now();
      final fresh = repo is OpenMeteoRouteWeatherRepository
          ? await repo.fetchForContext(route: routeCtx, nowLocal: nowLocal)
          : await repo.fetch(routeName: routeCtx.name, nowLocal: nowLocal);
      try {
        await cache.write(fresh);
      } catch (_) {}
      PlusContentDependencies.notifyWeatherUpdated(fresh);
      if (!mounted || ticket != _weatherLoadTicket) return;
      setState(() {
        _weatherForecast = fresh;
        _loadingWeather = false;
      });
    } catch (_) {
      if (!mounted || ticket != _weatherLoadTicket) return;
      setState(() => _loadingWeather = false);
    }
  }

  Future<void> _loadTrailGuideFor(
    MapTrail? trail, {
    bool forceRefresh = false,
  }) async {
    final ticket = ++_guideLoadTicket;
    final initialFallback = _buildGuideFallback(trail);
    final syncCached = _guideRepository.getCachedSync(initialFallback.trailId);
    if (mounted) {
      setState(() {
        _loadingTrailGuide = true;
        _trailGuide = syncCached != null
            ? syncCached.mergeWithLocalGpx(initialFallback)
            : initialFallback;
      });
    }

    MountainTrailGuide? diskCached;
    try {
      diskCached = await _guideRepository.getCached(initialFallback.trailId);
    } catch (_) {
      diskCached = null;
    }
    if (!mounted || ticket != _guideLoadTicket) return;
    if (diskCached != null) {
      setState(() {
        _trailGuide = diskCached!.mergeWithLocalGpx(initialFallback);
      });
    }

    TrackRoute? route;
    final assetPath = (trail?.gpxAssetPath ?? _pack.gpxAssetPath ?? '').trim();
    if (assetPath.isNotEmpty) {
      try {
        final loader = widget.gpxRouteLoader;
        if (loader != null) {
          route = await loader(assetPath);
        } else {
          route = await GpxLoader.loadAsset(
            assetPath,
            id: initialFallback.trailId,
            defaultName: initialFallback.routeName,
          );
        }
      } catch (_) {
        route = null;
      }
    }
    if (!mounted || ticket != _guideLoadTicket) return;
    if (route != null) {
      setState(() => _loadedGpxRoute = route);
    }

    final gpxFallback = _buildGuideFallback(trail, route: route);
    if (diskCached != null) {
      setState(() {
        _trailGuide = diskCached!.mergeWithLocalGpx(gpxFallback);
      });
    }

    try {
      final loaded = await _guideRepository.loadForTrail(
        trailId: gpxFallback.trailId,
        mountainName: gpxFallback.mountainName,
        routeName: gpxFallback.routeName,
        gpxFilename: gpxFallback.gpxFilename,
        route: route,
        fallbackTrail: trail,
        forceRefresh: forceRefresh,
      );
      if (!mounted || ticket != _guideLoadTicket) return;
      setState(() {
        _trailGuide = loaded;
        _loadingTrailGuide = false;
      });
    } catch (_) {
      if (!mounted || ticket != _guideLoadTicket) return;
      setState(() {
        _trailGuide = diskCached != null
            ? diskCached.mergeWithLocalGpx(gpxFallback)
            : gpxFallback;
        _loadingTrailGuide = false;
      });
    }
  }

  PlusRouteContext _buildRouteContext(MapTrail? trail) {
    final pts = trail?.points ?? const <LatLng>[];
    final center = _pack.package.offline.bounds.center;
    final summitM =
        (trail?.maxElevationM ?? _pack.elevationM.toDouble()).toDouble();
    final gainM =
        (trail?.elevationGainM ?? (_pack.elevationM * 0.42)).toDouble();
    final basecampM = (summitM - gainM).clamp(100.0, summitM);
    return PlusRouteContext(
      name: trail != null ? '${_pack.name} - ${trail.name}' : _pack.name,
      points: pts,
      trailId: trail?.id,
      mountainId: _pack.id,
      trailName: trail?.name,
      gpxAssetPath: trail?.gpxAssetPath ?? _pack.gpxAssetPath,
      distanceM: trail?.effectiveDistanceM,
      elevationGainM: gainM,
      basecampElevationM: basecampM,
      summitElevationM: summitM,
      basecampCoord: pts.isNotEmpty ? pts.first : center,
      summitCoord: pts.isNotEmpty ? pts.last : center,
    );
  }

  static String _formatGrouped(int value) {
    final digits = value.abs().toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buffer.write('.');
      buffer.write(digits[i]);
    }
    return value < 0 ? '-$buffer' : buffer.toString();
  }

  static String _formatKm(double? meters) {
    final m = (meters != null && meters.isFinite && meters > 0) ? meters : 0.0;
    if (m <= 0) return '0,0 km';
    return '${(m / 1000.0).toStringAsFixed(1).replaceAll('.', ',')} km';
  }

  List<KartuGeoPoint> _resolvePreviewPoints(MapTrail? activeTrail) {
    final gpx = _loadedGpxRoute;
    if (gpx != null && gpx.simplifiedPoints.length >= 2) {
      return <KartuGeoPoint>[
        for (final p in gpx.simplifiedPoints)
          KartuGeoPoint(lat: p.lat, lon: p.lon, altitudeM: p.ele),
      ];
    }
    if (gpx != null && gpx.points.length >= 2) {
      return <KartuGeoPoint>[
        for (final p in gpx.points)
          KartuGeoPoint(lat: p.lat, lon: p.lon, altitudeM: p.ele),
      ];
    }
    final trailPts = activeTrail?.points ?? const <LatLng>[];
    if (trailPts.length >= 2) {
      return <KartuGeoPoint>[
        for (final p in trailPts) KartuGeoPoint(lat: p.lat, lon: p.lon),
      ];
    }
    return const <KartuGeoPoint>[];
  }

  HikingPlanEstimate _computeQuickEstimate(MapTrail? activeTrail) {
    final routeCtx = _buildRouteContext(activeTrail);
    final now = DateTime.now();
    final defaultStart = DateTime(now.year, now.month, now.day, 6, 0);
    return HikingPlanEstimate.calculate(
      routeName: routeCtx.name,
      trailName: routeCtx.trailName,
      distanceM: _loadedGpxRoute?.totalDistanceM ??
          routeCtx.distanceM ??
          activeTrail?.effectiveDistanceM ??
          4200,
      elevationGainM: _loadedGpxRoute?.totalElevationGainM ??
          routeCtx.elevationGainM ??
          (_pack.elevationM * 0.42),
      basecampElevationM: routeCtx.basecampElevationM ??
          (_pack.elevationM * 0.58).clamp(100.0, _pack.elevationM.toDouble()),
      summitElevationM:
          routeCtx.summitElevationM ?? _pack.elevationM.toDouble(),
      startLocal: defaultStart,
      pace: HikingPace.normal,
      load: CarrierLoad.sedang,
      centerCoord: routeCtx.summitCoord ?? _pack.package.offline.bounds.center,
      waypoints: _loadedGpxRoute?.waypoints ?? const <TrackWaypoint>[],
    );
  }

  Future<void> _showWeatherPerPosSheet(MapTrail? activeTrail) async {
    unawaited(HapticFeedback.selectionClick());
    final routeCtx = _buildRouteContext(activeTrail);
    final today = (_weatherForecast != null && _weatherForecast!.days.isNotEmpty)
        ? _weatherForecast!.days.first
        : null;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) {
        final colors = HiqeoColors.of(sheetCtx);
        final theme = Theme.of(sheetCtx);
        final safeBottom = MediaQuery.paddingOf(sheetCtx).bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(16, 20, 16, 16 + safeBottom),
          child: GlassSurface(
            key: const ValueKey<String>('mountain-weather-sheet'),
            tier: GlassTier.panel,
            borderRadius: 28,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.72,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: colors.textSecondary.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(HiqeoRadius.pill),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Cuaca Rute per Pos',
                      style: theme.textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      routeCtx.name,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (today == null)
                      Text(
                        _loadingWeather
                            ? 'Sedang mengambil prakiraan cuaca jalur...'
                            : 'Data cuaca offline belum tersimpan. Buka Cuaca Rute saat terhubung internet untuk menyimpan prakiraan per pos.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.textSecondary,
                        ),
                      )
                    else ...<Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  'Suhu Puncak',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.textSecondary,
                                  ),
                                ),
                                Text(
                                  '${today.peakTemperatureC.round()} °C · ${today.condition.label}',
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    fontFeatures: kHiqeoTabularFigures,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: <Widget>[
                              Text(
                                'Peluang hujan ${today.peakRainPercent}%',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: colors.textPrimary,
                                  fontFeatures: kHiqeoTabularFigures,
                                ),
                              ),
                              if (today.windSpeedKmh != null)
                                Text(
                                  'Angin ${today.windSpeedKmh!.round()} km/jam',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.textSecondary,
                                    fontFeatures: kHiqeoTabularFigures,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Divider(height: 1, thickness: 0.75, color: colors.hairline),
                      for (var i = 0; i < today.posts.length; i++) ...<Widget>[
                        if (i > 0)
                          Divider(
                            height: 1,
                            thickness: 0.75,
                            color: colors.hairline,
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          child: Row(
                            children: <Widget>[
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      today.posts[i].name,
                                      style: theme.textTheme.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    if (today.posts[i].altitudeM != null)
                                      Text(
                                        '${_formatGrouped(today.posts[i].altitudeM!.round())} mdpl · ${today.posts[i].condition.label}',
                                        style:
                                            theme.textTheme.bodySmall?.copyWith(
                                          fontSize: 11.5,
                                          color: colors.textSecondary,
                                          fontFeatures: kHiqeoTabularFigures,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: <Widget>[
                                  Text(
                                    '${today.posts[i].temperatureC.round()} °C',
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      fontFeatures: kHiqeoTabularFigures,
                                    ),
                                  ),
                                  Text(
                                    'Hujan ${today.posts[i].rainPercent}%',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontSize: 11,
                                      color: colors.textSecondary,
                                      fontFeatures: kHiqeoTabularFigures,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                    const SizedBox(height: 14),
                    HiqeoButton(
                      label: 'Buka Prakiraan Lengkap',
                      onPressed: () {
                        final hasPlus =
                            PlusScope.maybeOf(context)?.hasPlus ?? false;
                        Navigator.of(sheetCtx).pop();
                        if (!hasPlus) {
                          unawaited(
                            showPikoPlusFeatureGateway(
                              context,
                              featureName: 'Cuaca Rute',
                              featureSummary:
                                  'Buka prakiraan suhu puncak, peringatan bahaya, dan cuaca tiap pos secara offline dengan Hiqeo Plus.',
                            ),
                          );
                          return;
                        }
                        openPlusWeather(
                          context,
                          routeCtx.name,
                          route: routeCtx,
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _showEstimatePerPosSheet(
    MapTrail? activeTrail,
    HikingPlanEstimate estimate,
  ) async {
    unawaited(HapticFeedback.selectionClick());
    final routeCtx = _buildRouteContext(activeTrail);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) {
        final colors = HiqeoColors.of(sheetCtx);
        final theme = Theme.of(sheetCtx);
        final safeBottom = MediaQuery.paddingOf(sheetCtx).bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(16, 20, 16, 16 + safeBottom),
          child: GlassSurface(
            key: const ValueKey<String>('mountain-estimate-sheet'),
            tier: GlassTier.panel,
            borderRadius: 28,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.74,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: colors.textSecondary.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(HiqeoRadius.pill),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Estimasi Waktu & Logistik per Pos',
                      style: theme.textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Kecepatan ${estimate.pace.label} · Beban ${estimate.load.label} · Mulai ${formatClock(estimate.startLocal)} ${estimate.timeZoneLabel}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                        fontFeatures: kHiqeoTabularFigures,
                      ),
                    ),
                    const SizedBox(height: 14),
                    IntrinsicHeight(
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  'Total PP',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontSize: 11,
                                    color: colors.textSecondary,
                                  ),
                                ),
                                Text(
                                  formatDuration(
                                    estimate.totalRoundTrip.inSeconds,
                                  ),
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    fontFeatures: kHiqeoTabularFigures,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          VerticalDivider(
                            width: 18,
                            thickness: 0.75,
                            color: colors.hairline,
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  'Air minimal',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontSize: 11,
                                    color: colors.textSecondary,
                                  ),
                                ),
                                Text(
                                  '${formatDecimal(estimate.waterLiters)} L',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    fontFeatures: kHiqeoTabularFigures,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          VerticalDivider(
                            width: 18,
                            thickness: 0.75,
                            color: colors.hairline,
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  'Energi',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontSize: 11,
                                    color: colors.textSecondary,
                                  ),
                                ),
                                Text(
                                  '${groupDigits(estimate.caloriesKcal)} kkal',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    fontFeatures: kHiqeoTabularFigures,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Divider(height: 1, thickness: 0.75, color: colors.hairline),
                    for (var i = 0; i < estimate.postEtas.length; i++) ...<Widget>[
                      if (i > 0)
                        Divider(
                          height: 1,
                          thickness: 0.75,
                          color: colors.hairline,
                        ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    estimate.postEtas[i].name,
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: estimate.postEtas[i].isSummit
                                          ? FontWeight.w800
                                          : FontWeight.w600,
                                    ),
                                  ),
                                  if (estimate.postEtas[i].note != null)
                                    Text(
                                      estimate.postEtas[i].note!,
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        fontSize: 11.5,
                                        color: colors.textSecondary,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: <Widget>[
                                Text(
                                  '${formatClock(estimate.postEtas[i].etaLocal)} ${estimate.timeZoneLabel}',
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    fontFeatures: kHiqeoTabularFigures,
                                  ),
                                ),
                                if (estimate.postEtas[i].elevationM != null)
                                  Text(
                                    '${_formatGrouped(estimate.postEtas[i].elevationM!.round())} mdpl',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontSize: 11,
                                      color: colors.textSecondary,
                                      fontFeatures: kHiqeoTabularFigures,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    HiqeoButton(
                      label: 'Atur Kecepatan & Logistik',
                      onPressed: () {
                        final hasPlus =
                            PlusScope.maybeOf(context)?.hasPlus ?? false;
                        Navigator.of(sheetCtx).pop();
                        if (!hasPlus) {
                          unawaited(
                            showPikoPlusFeatureGateway(
                              context,
                              featureName: 'Estimasi & Itinerary',
                              featureSummary:
                                  'Hitung durasi tiap pos, margin sebelum gelap, serta kebutuhan air dan kalori jalurmu dengan Hiqeo Plus.',
                            ),
                          );
                          return;
                        }
                        openPlusEstimate(context, routeCtx);
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    final plus = PlusScope.maybeOf(context);
    final identity = OfflineMapAccessGuard.resolveIdentity(
      context: context,
      plusController: plus,
    );
    final padding = MediaQuery.paddingOf(context);
    final activeTrail = _primaryTrail;
    final trails = _pack.package.trails;
    final activeGuide = _trailGuide ?? _buildGuideFallback(activeTrail);
    final previewPoints = _resolvePreviewPoints(activeTrail);
    final quickEstimate = _computeQuickEstimate(activeTrail);
    final todayWeather =
        (_weatherForecast != null && _weatherForecast!.days.isNotEmpty)
            ? _weatherForecast!.days.first
            : null;
    final weatherPrimaryText = todayWeather != null
        ? '${todayWeather.peakTemperatureC.round()} °C'
        : (_loadingWeather ? 'Memuat...' : 'Cek cuaca');
    final weatherSubText = todayWeather != null
        ? '${todayWeather.condition.label} · Hujan ${todayWeather.peakRainPercent}%'
        : 'Suhu puncak & per pos';
    final estimatePrimaryText =
        formatDuration(quickEstimate.totalRoundTrip.inSeconds);
    final estimateSubText =
        'Naik ${formatDuration(quickEstimate.ascentTotal.inSeconds)} · ${formatDecimal(quickEstimate.waterLiters)} L';

    final heroDistM = activeTrail?.effectiveDistanceM ?? 0.0;
    final heroGainM = (activeTrail?.elevationGainM ?? 0.0).round();

    Widget buildTrailCard({
      required String trailName,
      required String downloadKey,
      String? trailId,
      MapTrail? trail,
      required String baseSubtitle,
    }) {
      final state = _trailStateFor(downloadKey, trailId: trailId);
      final totalBytes = state.totalBytes > 0
          ? state.totalBytes
          : (_trailTotalBytes[downloadKey] ?? (_pack.sizeMb * 1024 * 1024));
      final pct = state.percentage;
      final completedMb =
          (state.completedBytes / (1024 * 1024)).toStringAsFixed(1);
      final totalMb = totalBytes > 0
          ? (totalBytes / (1024 * 1024)).toStringAsFixed(1)
          : _pack.sizeMb.toStringAsFixed(1);
      final isDownloaded = state.isDownloaded || state.isUpdateAvailable;
      final isLocked = OfflineMapAccessGuard.instance.isRouteLockedSync(
        routeId: downloadKey,
        isDownloaded: isDownloaded,
        identity: identity,
      );

      return _TrailActionCard(
        trailName: trailName,
        trailId: downloadKey,
        subtitle: isDownloaded
            ? (isLocked ? 'Tersimpan · Terkunci' : 'Peta offline & GPX siap')
            : baseSubtitle,
        isDownloaded: isDownloaded,
        isLocked: isLocked,
        isDownloading: state.isDownloadingOrPaused,
        isPaused: state.isPaused,
        progressFraction: state.fraction,
        progressPct: pct,
        completedMb: completedMb,
        totalMb: totalMb,
        errorMessage: state.isFailed
            ? (state.errorMessage ?? 'Unduhan gagal')
            : null,
        prism: prism,
        onDownload: () => unawaited(_handleDownload(trailId: trailId)),
        onPauseResume: () => unawaited(_handlePauseResume(trailId: trailId)),
        onCancel: () => unawaited(_handleCancel(trailId: trailId)),
        onOpenMap: () => unawaited(_openTrailMap(trail)),
      );
    }

    return Scaffold(
      backgroundColor: prism.canvasColor,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const Positioned.fill(child: HiqeoMicroDotGrid()),
          SafeArea(
            bottom: false,
            child: RefreshIndicator(
              key: const ValueKey<String>('mountain-detail-refresh'),
              onRefresh: _handlePullToRefresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(20, 10, 20, padding.bottom + 28),
                children: <Widget>[
                // Top Bar: Back + Nama Gunung
                Row(
                  children: <Widget>[
                    HiqeoBackButton(
                      key:
                          const ValueKey<String>('mountain-detail-back-button'),
                      onTap: () {
                        unawaited(HapticFeedback.lightImpact());
                        Navigator.of(context).maybePop();
                      },
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _pack.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                          color: prism.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                // Hero Elevasi Puncak + Blooming Glow
                HiqeoGradientCard(
                  key: const ValueKey<String>('mountain-detail-hero'),
                  palette: HiqeoMeshPaletteId.alpenglowRose,
                  borderRadius: 28,
                  padding: const EdgeInsets.all(20),
                  child: Builder(
                    builder: (cardCtx) {
                      final fg = HiqeoGradientCard.foregroundFor(cardCtx);
                      final fgSub =
                          HiqeoGradientCard.secondaryForegroundFor(cardCtx);
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            _pack.province.toUpperCase(),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.3,
                              color: fgSub,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: <Widget>[
                              Expanded(
                                flex: 5,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      'Elevasi Puncak',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w500,
                                        color: fgSub,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.centerLeft,
                                      child: DotMatrixText(
                                        '${_pack.elevationM}',
                                        dotSize: 3.4,
                                        dotGap: 1.2,
                                        letterSpacing: 3.4,
                                        color: fg,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Flexible(
                                flex: 5,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                      Text(
                                        'Jarak · ${_formatKm(heroDistM)}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: fg,
                                          fontFeatures: kHiqeoTabularFigures,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        heroGainM > 0
                                            ? 'Tanjakan · +${_formatGrouped(heroGainM)} m'
                                            : 'Paket · ${_pack.sizeMb} MB',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: fgSub,
                                          fontFeatures: kHiqeoTabularFigures,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 22),

                  // Pratinjau Peta Mapbox 2D Jalur Gunung
                  Column(
                    key: const ValueKey<String>('mountain-detail-mapbox-preview'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              'PRATINJAU JALUR',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.1,
                                color: prism.textSecondary,
                              ),
                            ),
                          ),
                          if (activeTrail != null)
                            Flexible(
                              child: Text(
                                activeTrail.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: prism.textPrimary,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: SizedBox(
                          height: 204,
                          child: HiqeoRoute3DMapView(
                            points: previewPoints,
                            height: 204,
                            showEndpoints: true,
                            interactive: true,
                            showControls: true,
                            hideMapWatermark: true,
                            showStyleLabelToggle: true,
                            show2D3DToggle: false,
                            allow3D: false,
                            keepAlive: true,
                            showResetButton: false,
                            initialSatellite: _previewIsSatellite,
                            initial3D: false,
                            initialPitchDeg: 0.0,
                            initialBearingDeg: 0.0,
                            routeColor: const Color(0xFF38BDF8),
                            fallbackMountainSeed: _pack.elevationM,
                            onStyleChanged: (sat) {
                              if (mounted && _previewIsSatellite != sat) {
                                setState(() => _previewIsSatellite = sat);
                              }
                            },
                          ),
                        ),
                      ),
                    ],
                  ),

                  const HiqeoOpenCanvasDivider(verticalSpacing: 24),

                  // Judul Bagian Jalur & Unduh Offline (Open Canvas bersih)
                  Text(
                    'JALUR PENDAKIAN & UNDUH OFFLINE',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                      color: prism.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),

                  if (trails.isEmpty)
                    buildTrailCard(
                      trailName: 'Jalur Utama ${_pack.name}',
                      downloadKey: _pack.id,
                      trailId: null,
                      trail: null,
                      baseSubtitle: 'Paket peta · ${_pack.sizeMb} MB',
                    )
                  else
                    for (var i = 0; i < trails.length; i++) ...<Widget>[
                      buildTrailCard(
                        trailName: trails[i].name,
                        downloadKey: trails[i].id,
                        trailId: trails[i].id,
                        trail: trails[i],
                        baseSubtitle: () {
                          final estBytes = _trailTotalBytes[trails[i].id];
                          final estMb = estBytes != null
                              ? (estBytes / (1024 * 1024)).ceil()
                              : _pack.sizeMb;
                          return '${_formatKm(trails[i].effectiveDistanceM)} · $estMb MB';
                        }(),
                      ),
                      if (i < trails.length - 1)
                        Divider(
                          height: 1,
                          thickness: 0.75,
                          color: colors.hairline,
                        ),
                    ],

                  const HiqeoOpenCanvasDivider(verticalSpacing: 24),

                  // Cuaca Rute & Estimasi (Waktu & Logistik) berdampingan, angka langsung -> sheet detail per pos
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Expanded(
                          child: Material(
                            type: MaterialType.transparency,
                            child: InkWell(
                              key: const ValueKey<String>(
                                'mountain-weather-card',
                              ),
                              borderRadius: BorderRadius.circular(14),
                              onTap: () => unawaited(
                                _showWeatherPerPosSheet(activeTrail),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 6,
                                  horizontal: 2,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Row(
                                      children: <Widget>[
                                        Icon(
                                          LucideIcons.cloudSun,
                                          size: 15,
                                          color: prism.textPrimary,
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            'Cuaca Rute',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: prism.textSecondary,
                                            ),
                                          ),
                                        ),
                                        Icon(
                                          LucideIcons.chevronRight,
                                          size: 14,
                                          color: prism.textSecondary,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      weatherPrimaryText,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800,
                                        color: prism.textPrimary,
                                        fontFeatures: kHiqeoTabularFigures,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      weatherSubText,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: prism.textSecondary,
                                        fontFeatures: kHiqeoTabularFigures,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        VerticalDivider(
                          width: 24,
                          thickness: 0.75,
                          color: colors.hairline,
                        ),
                        Expanded(
                          child: Material(
                            type: MaterialType.transparency,
                            child: InkWell(
                              key: const ValueKey<String>(
                                'mountain-estimate-card',
                              ),
                              borderRadius: BorderRadius.circular(14),
                              onTap: () => unawaited(
                                _showEstimatePerPosSheet(
                                  activeTrail,
                                  quickEstimate,
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 6,
                                  horizontal: 2,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Row(
                                      children: <Widget>[
                                        Icon(
                                          LucideIcons.clock,
                                          size: 15,
                                          color: prism.textPrimary,
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            'Estimasi',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: prism.textSecondary,
                                            ),
                                          ),
                                        ),
                                        Icon(
                                          LucideIcons.chevronRight,
                                          size: 14,
                                          color: prism.textSecondary,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      estimatePrimaryText,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800,
                                        color: prism.textPrimary,
                                        fontFeatures: kHiqeoTabularFigures,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      estimateSubText,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: prism.textSecondary,
                                        fontFeatures: kHiqeoTabularFigures,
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
                  ),

                  const HiqeoOpenCanvasDivider(verticalSpacing: 26),

                  MountainTrailGuideCard(
                    guide: activeGuide,
                    isLoading: _loadingTrailGuide,
                    availableTrails: trails,
                    selectedTrailId: activeTrail?.id,
                    onSelectTrail: _selectTrailForGuide,
                  ),

                if (_hasAnyDownloadedTrail) ...<Widget>[
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      if (_hasAnyUpdateAvailable)
                        TextButton.icon(
                          onPressed: () => unawaited(
                            _handleDownload(trailId: activeTrail?.id),
                          ),
                          icon: Icon(
                            LucideIcons.refreshCw,
                            size: 15,
                            color: prism.textPrimary,
                          ),
                          label: Text(
                            'Perbarui peta',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: prism.textPrimary,
                            ),
                          ),
                        ),
                      TextButton.icon(
                        key: const ValueKey<String>('mountain-delete-offline'),
                        onPressed: () => unawaited(_handleDelete()),
                        icon: Icon(
                          LucideIcons.trash2,
                          size: 15,
                          color: prism.textSecondary,
                        ),
                        label: Text(
                          'Hapus peta offline',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: prism.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        ],
      ),
    );
  }
}

class _TrailActionCard extends StatelessWidget {
  const _TrailActionCard({
    required this.trailName,
    required this.trailId,
    required this.subtitle,
    required this.isDownloaded,
    required this.isLocked,
    required this.isDownloading,
    required this.isPaused,
    required this.progressFraction,
    required this.progressPct,
    required this.completedMb,
    required this.totalMb,
    required this.errorMessage,
    required this.prism,
    required this.onDownload,
    required this.onPauseResume,
    required this.onCancel,
    required this.onOpenMap,
  });

  final String trailName;
  final String trailId;
  final String subtitle;
  final bool isDownloaded;
  final bool isLocked;
  final bool isDownloading;
  final bool isPaused;
  final double progressFraction;
  final int progressPct;
  final String completedMb;
  final String totalMb;
  final String? errorMessage;
  final HiqeoPrismTheme prism;
  final VoidCallback onDownload;
  final VoidCallback onPauseResume;
  final VoidCallback onCancel;
  final VoidCallback onOpenMap;

  @override
  Widget build(BuildContext context) {
    if (isDownloading) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        trailName,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: prism.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isPaused
                            ? 'Unduhan terjeda · $completedMb / $totalMb MB'
                            : 'Mengunduh peta · $completedMb / $totalMb MB',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: prism.textSecondary,
                          fontFeatures: kHiqeoTabularFigures,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  '$progressPct%',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: prism.textPrimary,
                    fontFeatures: kHiqeoTabularFigures,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: progressFraction.clamp(0.0, 1.0),
                minHeight: 6,
                backgroundColor: prism.cardBorderSubtle,
                valueColor: AlwaysStoppedAnimation<Color>(prism.ctaBackground),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton.icon(
                    key: ValueKey<String>('mountain-pause-resume-$trailId'),
                    onPressed: onPauseResume,
                    icon: Icon(
                      isPaused ? LucideIcons.play : LucideIcons.pause,
                      size: 16,
                    ),
                    label: Text(isPaused ? 'Lanjut' : 'Jeda'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    key: ValueKey<String>('mountain-cancel-$trailId'),
                    onPressed: onCancel,
                    icon: const Icon(LucideIcons.x, size: 16),
                    label: const Text('Batal'),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  trailName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: prism.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  errorMessage != null && !isDownloaded
                      ? errorMessage!
                      : subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: errorMessage != null && !isDownloaded
                        ? prism.crimson
                        : prism.textSecondary,
                    fontFeatures: kHiqeoTabularFigures,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (isDownloaded && isLocked)
            OutlinedButton.icon(
              key: ValueKey<String>('mountain-locked-map-$trailId'),
              onPressed: onOpenMap,
              style: OutlinedButton.styleFrom(
                foregroundColor: prism.textSecondary,
                side: BorderSide(color: prism.cardBorderSubtle),
                minimumSize: const Size(98, 44),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                shape: const StadiumBorder(),
              ),
              icon: Icon(
                LucideIcons.lock,
                size: 14,
                color: prism.textSecondary,
              ),
              label: Text(
                'Terkunci',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: prism.textSecondary,
                ),
              ),
            )
          else if (isDownloaded)
            FilledButton(
              key: ValueKey<String>('mountain-open-map-$trailId'),
              onPressed: onOpenMap,
              style: FilledButton.styleFrom(
                backgroundColor: prism.ctaBackground,
                foregroundColor: prism.ctaForeground,
                elevation: 0,
                minimumSize: const Size(98, 44),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                shape: const StadiumBorder(),
              ),
              child: const Text(
                'Buka Peta',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
            )
          else
            FilledButton(
              key: ValueKey<String>('mountain-download-$trailId'),
              onPressed: onDownload,
              style: FilledButton.styleFrom(
                backgroundColor: prism.ctaBackground,
                foregroundColor: prism.ctaForeground,
                elevation: 0,
                minimumSize: const Size(86, 44),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                shape: const StadiumBorder(),
              ),
              child: Text(
                errorMessage != null ? 'Coba lagi' : 'Unduh',
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
