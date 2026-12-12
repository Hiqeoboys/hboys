import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geo_utils/geo_utils.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/ui/prism/dot_matrix_text.dart';
import '../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../design/widgets/hiqeo_back_button.dart';
import '../../../infrastructure/api/hiqeo_backend_services.dart';
import '../../plus/application/plus_navigation.dart';
import '../../plus/application/plus_scope.dart';
import '../../plus/plus_dependencies.dart';
import '../../plus/presentation/widgets/piko_plus_gateway_sheet.dart';
import '../../trails/data/gpx_loader.dart';
import '../../trails/domain/track_route.dart';
import '../application/offline_pack_service.dart';
import '../data/mountain_catalog_repository.dart';
import '../data/mountain_trail_guide_repository.dart';
import '../domain/map_package.dart';
import '../domain/mountain_pack.dart';
import '../domain/mountain_trail_guide.dart';
import 'map_page.dart';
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

  StreamSubscription<OfflineDownloadProgress>? _progressSub;
  StreamSubscription<MountainTrailGuide>? _guideUpdatesSub;
  bool _isDownloading = false;
  bool _isPaused = false;
  double _progressFraction = 0.0;
  int _completedBytes = 0;
  int _totalBytes = 0;
  String? _errorMessage;
  String? _selectedTrailId;
  MountainTrailGuide? _trailGuide;
  bool _loadingTrailGuide = false;
  int _guideLoadTicket = 0;

  @override
  void initState() {
    super.initState();
    _pack = widget.pack;
    _repository = widget.repository ?? MountainCatalogRepository.instance;
    _offlineService = widget.offlineService ?? OfflinePackService.instance;
    _guideRepository =
        widget.trailGuideRepository ?? MountainTrailGuideRepository.instance;

    _totalBytes = _pack.sizeMb * 1024 * 1024;
    _progressFraction = _pack.progress;
    _isDownloading = _pack.isDownloading;
    _selectedTrailId =
        _pack.package.trails.isNotEmpty ? _pack.package.trails.first.id : null;

    final initialTrail = _primaryTrail;
    final initialFallback = _buildGuideFallback(initialTrail);
    final syncCached = _guideRepository.getCachedSync(initialFallback.trailId);
    _trailGuide = syncCached != null
        ? syncCached.mergeWithLocalGpx(initialFallback)
        : initialFallback;
    _loadingTrailGuide = true;

    _repository.addListener(_onRepoChanged);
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
    _listenProgress();
    unawaited(_checkInitialStatus());
    unawaited(_refreshAccurateSizeEstimate());
    unawaited(_loadTrailGuideFor(initialTrail));
  }

  Future<void> _refreshAccurateSizeEstimate() async {
    try {
      final est = await _offlineService.estimatePackSize(_pack);
      if (!mounted || _isDownloading) return;
      setState(() {
        _totalBytes = est.totalBytes;
        _pack = _pack.copyWith(sizeMb: est.sizeMb);
      });
    } catch (_) {}
  }

  @override
  void didUpdateWidget(MountainDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pack.id != oldWidget.pack.id) {
      _pack = widget.pack;
      _selectedTrailId = _pack.package.trails.isNotEmpty
          ? _pack.package.trails.first.id
          : null;
      _listenProgress();
      unawaited(_checkInitialStatus());
      unawaited(_refreshAccurateSizeEstimate());
      unawaited(_loadTrailGuideFor(_primaryTrail));
    }
  }

  @override
  void dispose() {
    _progressSub?.cancel();
    _guideUpdatesSub?.cancel();
    _repository.removeListener(_onRepoChanged);
    super.dispose();
  }

  void _onRepoChanged() {
    if (!mounted) return;
    final updated = _repository.packs.firstWhere(
      (p) => p.id == _pack.id,
      orElse: () => _pack,
    );
    setState(() {
      _pack = updated;
      _isDownloading = updated.isDownloading;
      _progressFraction = updated.progress;
    });
  }

  void _listenProgress() {
    _progressSub?.cancel();
    _progressSub = _offlineService.progressStream(_pack.id).listen(
      (event) {
        if (!mounted) return;
        setState(() {
          _progressFraction = event.fraction;
          _completedBytes = event.completedBytes;
          _totalBytes = event.totalBytes;
          if (event.fraction >= 1.0) {
            _isDownloading = false;
            _isPaused = false;
            _pack = _pack.copyWith(
              status: MountainDownloadStatus.downloaded,
              progress: 1.0,
            );
            unawaited(_repository.markDownloaded(_pack.id));
            unawaited(HapticFeedback.lightImpact());
          }
        });
      },
      onError: (Object err) {
        if (!mounted) return;
        setState(() {
          _isDownloading = false;
          _isPaused = false;
          _errorMessage = err.toString();
          _pack = _pack.copyWith(
            status: MountainDownloadStatus.failed,
            failureReason: err.toString(),
          );
        });
      },
    );
  }

  Future<void> _checkInitialStatus() async {
    final serviceStatus =
        await _offlineService.getStatus(_pack.id, remoteVersion: _pack.version);
    final savedProg = await _offlineService.getSavedProgress(_pack.id);
    final errorMsg = await _offlineService.getFailureReason(_pack.id);
    final savedTrailId = await _repository.getLastSelectedTrailId(_pack.id);

    final repoPack = _repository.packs.where((p) => p.id == _pack.id);
    final alreadyDownloaded = _pack.isDownloaded ||
        (repoPack.isNotEmpty && repoPack.first.isDownloaded) ||
        serviceStatus == MountainDownloadStatus.downloaded ||
        serviceStatus == MountainDownloadStatus.updateAvailable;
    final effectiveStatus =
        alreadyDownloaded ? MountainDownloadStatus.downloaded : serviceStatus;

    if (!mounted) return;
    var selectedTrailChanged = false;
    setState(() {
      if (savedTrailId != null &&
          _pack.package.trails.any((t) => t.id == savedTrailId) &&
          savedTrailId != _selectedTrailId) {
        _selectedTrailId = savedTrailId;
        selectedTrailChanged = true;
      }
      if (effectiveStatus == MountainDownloadStatus.downloading &&
          savedProg > 0 &&
          savedProg < 1.0) {
        _isPaused = true;
        _isDownloading = true;
        _progressFraction = savedProg;
      }
      _errorMessage = errorMsg;
      _pack = _pack.copyWith(
        status: effectiveStatus,
        progress: alreadyDownloaded
            ? 1.0
            : (savedProg > 0 ? savedProg : _pack.progress),
        failureReason: errorMsg,
      );
    });
    if (selectedTrailChanged) {
      unawaited(_loadTrailGuideFor(_primaryTrail));
    }
  }

  Future<void> _handleDownload({
    bool ignoreMobileData = false,
    String? trailId,
  }) async {
    final plus = PlusScope.maybeOf(context) ?? PlusDependencies.controller;
    final isSignedIn = HiqeoBackendServices.isSignedIn;
    final effectiveHasPlus = isSignedIn && plus.hasPlus;
    final allowed = await _offlineService.canDownloadMoreForPlan(
      hasPlus: effectiveHasPlus,
      packId: _pack.id,
    );
    if (!allowed) {
      if (!mounted) return;
      await showPikoOfflineLimitGateway(
        context,
        isSignedIn: isSignedIn,
        mountainName: _pack.name,
      );
      return;
    }
    if (trailId != null) {
      final trailChanged = _selectedTrailId != trailId;
      _selectedTrailId = trailId;
      unawaited(_repository.saveSelectedTrailId(_pack.id, trailId));
      if (trailChanged) {
        unawaited(_loadTrailGuideFor(_primaryTrail));
      }
    }
    unawaited(HapticFeedback.lightImpact());
    final check = await _offlineService.checkPreDownload(_pack);

    if (check == PreDownloadCheckResult.noInternet) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Butuh internet untuk mengunduh')),
      );
      return;
    }

    if (check == PreDownloadCheckResult.insufficientDiskSpace) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Ruang penyimpanan tidak mencukupi (dibutuhkan ${(widget.pack.sizeMb * 1.5).toStringAsFixed(0)} MB).',
          ),
        ),
      );
      return;
    }

    if (!ignoreMobileData &&
        check == PreDownloadCheckResult.mobileDataWarning) {
      final proceed = await _showMobileDataConfirmationDialog();
      if (proceed != true || !mounted) return;
    }

    if (!mounted) return;
    setState(() {
      _isDownloading = true;
      _isPaused = false;
      _errorMessage = null;
      _pack = _pack.copyWith(
        status: MountainDownloadStatus.downloading,
        progress: _progressFraction > 0 ? _progressFraction : 0.05,
      );
    });

    try {
      final plus = PlusScope.maybeOf(context) ?? PlusDependencies.controller;
      final effectiveHasPlus = HiqeoBackendServices.isSignedIn && plus.hasPlus;
      await _offlineService.startDownload(
        _pack,
        ignoreMobileData: true,
        hasPlus: effectiveHasPlus,
      );
    } on OfflineMapLimitReachedException {
      if (!mounted) return;
      setState(() {
        _isDownloading = false;
        _isPaused = false;
        _pack = _pack.copyWith(
          status: MountainDownloadStatus.notDownloaded,
          progress: 0.0,
        );
      });
      await showPikoOfflineLimitGateway(
        context,
        isSignedIn: HiqeoBackendServices.isSignedIn,
        mountainName: _pack.name,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isDownloading = false;
        _isPaused = false;
        _errorMessage = e.toString();
        _pack = _pack.copyWith(
          status: MountainDownloadStatus.failed,
          failureReason: e.toString(),
        );
      });
    }
  }

  Future<void> _handlePauseResume() async {
    unawaited(HapticFeedback.lightImpact());
    if (_isPaused) {
      final plus = PlusScope.maybeOf(context) ?? PlusDependencies.controller;
      final isSignedIn = HiqeoBackendServices.isSignedIn;
      final effectiveHasPlus = isSignedIn && plus.hasPlus;
      final allowed = await _offlineService.canDownloadMoreForPlan(
        hasPlus: effectiveHasPlus,
        packId: _pack.id,
      );
      if (!allowed) {
        if (!mounted) return;
        await showPikoOfflineLimitGateway(
          context,
          isSignedIn: isSignedIn,
          mountainName: _pack.name,
        );
        return;
      }
      if (!mounted) return;
      setState(() {
        _isPaused = false;
        _isDownloading = true;
      });
      try {
        await _offlineService.startDownload(
          _pack,
          ignoreMobileData: true,
          hasPlus: effectiveHasPlus,
        );
      } on OfflineMapLimitReachedException {
        if (!mounted) return;
        setState(() {
          _isDownloading = false;
          _isPaused = true;
        });
        await showPikoOfflineLimitGateway(
          context,
          isSignedIn: HiqeoBackendServices.isSignedIn,
          mountainName: _pack.name,
        );
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _isDownloading = false;
          _isPaused = false;
          _errorMessage = e.toString();
          _pack = _pack.copyWith(
            status: MountainDownloadStatus.failed,
            failureReason: e.toString(),
          );
        });
      }
    } else {
      setState(() => _isPaused = true);
      await _offlineService.pauseDownload(_pack.id);
    }
  }

  Future<void> _handleCancel() async {
    unawaited(HapticFeedback.lightImpact());
    await _offlineService.cancelDownload(_pack.id);
    if (!mounted) return;
    setState(() {
      _isDownloading = false;
      _isPaused = false;
      _progressFraction = 0.0;
      _completedBytes = 0;
      _errorMessage = null;
      _pack = _pack.copyWith(
        status: MountainDownloadStatus.notDownloaded,
        progress: 0.0,
      );
    });
  }

  Future<void> _handleDelete() async {
    unawaited(HapticFeedback.lightImpact());
    final confirmed = await _showDeleteConfirmationDialog();
    if (confirmed != true) return;

    await _offlineService.deletePack(_pack.id);
    await _repository.markDeleted(_pack.id);
    if (!mounted) return;
    setState(() {
      _isDownloading = false;
      _isPaused = false;
      _progressFraction = 0.0;
      _completedBytes = 0;
      _pack = _pack.copyWith(
        status: MountainDownloadStatus.notDownloaded,
        progress: 0.0,
      );
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Peta offline ${_pack.name} telah dihapus.')),
    );
  }

  Future<bool?> _showMobileDataConfirmationDialog() {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Unduh lewat data seluler?'),
        content: Text(
          'Kamu memakai data seluler. Lanjutkan unduh ${_pack.sizeMb} MB?',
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

  void _openTrailMap(MapTrail? trail) {
    if (_isDownloading || (!_pack.isDownloaded && !_pack.isUpdateAvailable)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Unduh peta gunung sampai selesai sebelum membuka peta jalur.',
          ),
        ),
      );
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
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MapPage(
          initialPackage: _pack.package,
          initialTrail: trail,
          allowStartAscent: false,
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
    setState(() => _selectedTrailId = trail.id);
    unawaited(_repository.saveSelectedTrailId(_pack.id, trail.id));
    unawaited(_loadTrailGuideFor(trail));
  }

  Future<void> _handlePullToRefresh() async {
    unawaited(HapticFeedback.lightImpact());
    await _loadTrailGuideFor(_primaryTrail, forceRefresh: true);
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

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);
    final padding = MediaQuery.paddingOf(context);
    final activeTrail = _primaryTrail;
    final trails = _pack.package.trails;
    final activeGuide = _trailGuide ?? _buildGuideFallback(activeTrail);

    final heroDistM = activeTrail?.effectiveDistanceM ?? 0.0;
    final heroGainM = (activeTrail?.elevationGainM ?? 0.0).round();
    final pct = (_progressFraction * 100).clamp(0, 100).round();
    final completedMb = (_completedBytes / (1024 * 1024)).toStringAsFixed(1);
    final totalMb = _totalBytes > 0
        ? (_totalBytes / (1024 * 1024)).toStringAsFixed(1)
        : _pack.sizeMb.toStringAsFixed(1);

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
                                        fontWeight: FontWeight.w600,
                                        color: fg,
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

                // Judul Bagian Jalur
                Text(
                  'JALUR PENDAKIAN TERSEDIA',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                    color: prism.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),

                if (trails.isEmpty)
                  _TrailActionCard(
                    trailName: 'Jalur Utama ${_pack.name}',
                    trailId: _pack.id,
                    subtitle: _pack.isDownloaded
                        ? 'Peta offline & GPX siap'
                        : 'Paket peta · ${_pack.sizeMb} MB',
                    isDownloaded: _pack.isDownloaded || _pack.isUpdateAvailable,
                    isDownloading: _isDownloading,
                    isPaused: _isPaused,
                    progressFraction: _progressFraction,
                    progressPct: pct,
                    completedMb: completedMb,
                    totalMb: totalMb,
                    errorMessage: _pack.isFailed
                        ? (_errorMessage ?? 'Gagal mengunduh')
                        : _errorMessage,
                    prism: prism,
                    onDownload: () => unawaited(_handleDownload()),
                    onPauseResume: () => unawaited(_handlePauseResume()),
                    onCancel: () => unawaited(_handleCancel()),
                    onOpenMap: () => _openTrailMap(null),
                  )
                else
                  for (var i = 0; i < trails.length; i++) ...<Widget>[
                    _TrailActionCard(
                      trailName: trails[i].name,
                      trailId: trails[i].id,
                      subtitle: (_pack.isDownloaded || _pack.isUpdateAvailable)
                          ? 'Peta offline & GPX siap'
                          : '${_formatKm(trails[i].effectiveDistanceM)} · ${_pack.sizeMb} MB',
                      isDownloaded:
                          _pack.isDownloaded || _pack.isUpdateAvailable,
                      isDownloading: _isDownloading,
                      isPaused: _isPaused,
                      progressFraction: _progressFraction,
                      progressPct: pct,
                      completedMb: completedMb,
                      totalMb: totalMb,
                      errorMessage: _pack.isFailed
                          ? (_errorMessage ??
                              _pack.failureReason ??
                              'Unduhan gagal')
                          : _errorMessage,
                      prism: prism,
                      onDownload: () =>
                          unawaited(_handleDownload(trailId: trails[i].id)),
                      onPauseResume: () => unawaited(_handlePauseResume()),
                      onCancel: () => unawaited(_handleCancel()),
                      onOpenMap: () => _openTrailMap(trails[i]),
                    ),
                    if (i < trails.length - 1) const SizedBox(height: 10),
                  ],

                const SizedBox(height: 14),

                // Dua Kartu Aksi Bawah: Cuaca Rute & Estimasi
                Row(
                  children: <Widget>[
                    Expanded(
                      child: HiqeoTelemetrySurface(
                        key: const ValueKey<String>('mountain-weather-card'),
                        borderRadius: 22,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 16,
                        ),
                        onTap: () {
                          unawaited(HapticFeedback.selectionClick());
                          final routeCtx = _buildRouteContext(activeTrail);
                          openPlusWeather(
                            context,
                            routeCtx.name,
                            route: routeCtx,
                          );
                        },
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'Cuaca Rute',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: prism.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Per pos & puncak',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                color: prism.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: HiqeoTelemetrySurface(
                        key: const ValueKey<String>('mountain-estimate-card'),
                        borderRadius: 22,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 16,
                        ),
                        onTap: () {
                          unawaited(HapticFeedback.selectionClick());
                          openPlusEstimate(
                            context,
                            _buildRouteContext(activeTrail),
                          );
                        },
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'Estimasi',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: prism.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Waktu & logistik',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                color: prism.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 20),

                MountainTrailGuideCard(
                  guide: activeGuide,
                  isLoading: _loadingTrailGuide,
                  availableTrails: trails,
                  selectedTrailId: activeTrail?.id,
                  onSelectTrail: _selectTrailForGuide,
                ),

                if (_pack.isDownloaded || _pack.isUpdateAvailable) ...<Widget>[
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      if (_pack.isUpdateAvailable)
                        TextButton.icon(
                          onPressed: () => unawaited(_handleDownload()),
                          icon: Icon(
                            LucideIcons.refreshCw,
                            size: 15,
                            color: prism.accentTeal,
                          ),
                          label: Text(
                            'Perbarui peta',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: prism.accentTeal,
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
      return HiqeoTelemetrySurface(
        borderRadius: 24,
        padding: const EdgeInsets.all(18),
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
                          fontSize: 16.5,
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
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  '$progressPct%',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: prism.accentTeal,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: progressFraction.clamp(0.0, 1.0),
                minHeight: 7,
                backgroundColor: prism.cardBorderSubtle,
                valueColor: AlwaysStoppedAnimation<Color>(prism.accentTeal),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton.icon(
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

    return HiqeoTelemetrySurface(
      borderRadius: 24,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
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
                    fontSize: 16.5,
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
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (isDownloaded)
            FilledButton(
              key: ValueKey<String>('mountain-open-map-$trailId'),
              onPressed: onOpenMap,
              style: FilledButton.styleFrom(
                backgroundColor: prism.ctaBackground,
                foregroundColor: prism.ctaForeground,
                elevation: 0,
                minimumSize: const Size(98, 42),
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
                minimumSize: const Size(86, 42),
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
