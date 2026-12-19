import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geo_utils/geo_utils.dart' show LatLng;
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/ui/prism/dot_matrix_text.dart';
import '../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../core/ui/prism/swipe_to_start_slider.dart';
import '../../../design/background/page_background.dart';
import '../../../design/glass/glass_surface.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/hiqeo_back_button.dart';
import '../../../infrastructure/api/hiqeo_backend_services.dart';
import '../../map/application/offline_map_access_guard.dart';
import '../../map/application/offline_pack_service.dart';
import '../../map/data/mountain_catalog_repository.dart';
import '../../map/domain/map_package.dart';
import '../../map/domain/mountain_pack.dart';
import '../../map/domain/mountain_pack_data.dart';
import '../../map/presentation/mountain_detail_page.dart';
import '../../onboarding/permission_service.dart';
import '../../plus/application/plus_navigation.dart';
import '../../plus/application/plus_scope.dart';
import '../../plus/domain/hike_analytics.dart';
import '../../plus/domain/plus_format.dart';
import '../../plus/domain/route_estimate.dart';
import '../../plus/domain/route_weather.dart';
import '../../plus/infrastructure/open_meteo_route_weather.dart';
import '../../plus/plus_content_dependencies.dart';
import '../../plus/presentation/widgets/piko_plus_gateway_sheet.dart';
import '../../safety/domain/emergency_contact.dart';
import '../../tracking/application/active_hike_session_store.dart';
import '../application/packing_list_store.dart';

// Helper domain yang tetap diekspor untuk kompatibilitas pengujian & modul lain.
class ReadinessCheck {
  const ReadinessCheck({required this.label, required this.ready});

  final String label;
  final bool ready;
}

List<ReadinessCheck> readinessChecks({
  required bool groupKeyReady,
  required bool mapReady,
  required bool permissionReady,
}) =>
    <ReadinessCheck>[
      ReadinessCheck(label: 'Kunci grup', ready: groupKeyReady),
      ReadinessCheck(label: 'Peta', ready: mapReady),
      ReadinessCheck(label: 'Izin', ready: permissionReady),
    ];

int readyCheckCount(List<ReadinessCheck> checks) =>
    checks.where((check) => check.ready).length;

String readinessHeadline({
  required int readyMembers,
  required int totalMembers,
}) =>
    totalMembers <= 0
        ? 'Kesiapan belum bisa dihitung'
        : '$readyMembers dari $totalMembers anggota melapor siap';

int readinessPercent({
  required int readyMembers,
  required int totalMembers,
}) {
  if (totalMembers <= 0) return 0;
  return ((readyMembers / totalMembers) * 100).round();
}

String contactConsentText(EmergencyContactConsentStatus status) =>
    switch (status) {
      EmergencyContactConsentStatus.granted => 'sudah menyetujui',
      EmergencyContactConsentStatus.pending => 'menunggu persetujuan',
      EmergencyContactConsentStatus.revoked => 'persetujuan dicabut',
    };

EmergencyContact? primaryContact(List<EmergencyContact> contacts) {
  for (final contact in contacts) {
    if (contact.consentStatus == EmergencyContactConsentStatus.granted) {
      return contact;
    }
  }
  return contacts.isEmpty ? null : contacts.first;
}

String contactSubtitle(EmergencyContact? contact, int total) {
  if (contact == null) return 'Belum ada kontak darurat';
  final extra = total > 1 ? ' · +${total - 1} lainnya' : '';
  return '${contact.name} · ${contactConsentText(contact.consentStatus)}$extra';
}

typedef ContactLoader = Future<List<EmergencyContact>> Function(String userId);
typedef OfflineMapCheck = Future<bool> Function(String? mountain);
typedef PermissionCheck = Future<PermissionReport> Function();
typedef StartHike = Future<bool> Function();

const List<String> _kTektokPresetIds = <String>[
  'carrier',
  'hardshell',
  'raincoat',
  'pants',
  'hiking_boots',
  'water',
  'food',
  'electrolyte',
  'headlamp',
  'powerbank',
  'first_aid',
  'whistle',
  'trash_bag',
  'id_permit',
];

const List<String> _kCampPresetIds = <String>[
  ..._kTektokPresetIds,
  'tenda',
  'sleeping_bag',
  'matras',
  'base_layer',
  'fleece',
  'down_jacket',
  'extra_clothes',
  'insulated_gloves',
  'beanie_buff',
  'stove_gas',
  'nesting',
  'thermal_blanket',
];

/// Halaman Persiapan Pendakian ("Siapkan Pendakian") dengan 2 bagian utama:
/// 1. Gunung & Jalur yang Dipilih + pintasan Cuaca rute / Estimasi (Plus-aware)
/// 2. Packing List 2 tahap bergaya Open Canvas (otomatis reset setelah pendakian)
class SiapNaikPage extends StatefulWidget {
  const SiapNaikPage({
    super.key,
    this.groupHikePlanStore,
    this.contactLoader,
    this.offlineMapCheck,
    this.permissionCheck,
    this.onStartHike,
    this.startFailureMessage,
    this.hikeActive,
  });

  final GroupHikePlanStore? groupHikePlanStore;
  final ContactLoader? contactLoader;
  final OfflineMapCheck? offlineMapCheck;
  final PermissionCheck? permissionCheck;
  final StartHike? onStartHike;
  final String? Function()? startFailureMessage;
  final bool Function()? hikeActive;

  @override
  State<SiapNaikPage> createState() => _SiapNaikPageState();
}

class _SiapNaikPageState extends State<SiapNaikPage> {
  final PackingListStore _packing = PackingListStore.instance;
  late final GroupHikePlanStore _planStore;
  final TextEditingController _customItemCtrl = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  List<MountainPack> _mountains = MountainPackData.createDefaultPacks();
  Set<String> _downloadedMountainIds = <String>{};
  MountainPack? _selectedMountain;
  MapTrail? _selectedTrail;

  String _packingCategory = 'Semua';
  bool _starting = false;
  bool _refreshingDownloadStatus = false;
  bool _pendingCatalogRefresh = false;
  bool _requestedInitialRepoLoad = false;
  bool _syncedFromPlan = false;
  bool _highlightMountainRequired = false;
  Timer? _snackBarTimer;

  // Live Glance khusus pengguna Hiqeo Plus (tidak pernah diisi untuk akun Gratis).
  bool _lastKnownPlus = false;
  String? _weatherLoadedKey;
  RouteWeatherForecast? _glanceWeather;
  bool _loadingGlanceWeather = false;
  String? _estimateCachedKey;
  HikingPlanEstimate? _glanceEstimate;
  StreamSubscription<RouteWeatherForecast>? _weatherSub;

  @override
  void initState() {
    super.initState();
    final catalogPacks = MountainCatalogRepository.instance.packs;
    if (catalogPacks.isNotEmpty) {
      _mountains = catalogPacks;
    }
    _downloadedMountainIds = <String>{
      for (final p in _mountains)
        if (p.isDownloaded || p.isUpdateAvailable) p.id,
    };
    _planStore = widget.groupHikePlanStore ?? GroupHikePlanStore.instance;

    _packing.addListener(_onStateChanged);
    _planStore.addListener(_onPlanChanged);
    MountainCatalogRepository.instance.addListener(_onCatalogChanged);
    OfflinePackService.instance.addListener(_onCatalogChanged);
    _weatherSub = PlusContentDependencies.weatherUpdates.listen((fresh) {
      if (!mounted || !_lastKnownPlus || _selectedMountain == null) return;
      final ctx = _buildSelectedRouteContext();
      if (fresh.effectiveCacheKey == ctx.weatherCacheKey ||
          fresh.routeName == ctx.name) {
        setState(() {
          _glanceWeather = fresh;
          _loadingGlanceWeather = false;
        });
      }
    });
    unawaited(_packing.load());
    unawaited(_refreshDownloadedStatus());
    unawaited(_initSyncedState());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isPlus = PlusScope.maybeOf(context)?.hasPlus ?? false;
    if (isPlus != _lastKnownPlus) {
      _lastKnownPlus = isPlus;
      if (!isPlus) {
        _weatherLoadedKey = null;
        _glanceWeather = null;
        _loadingGlanceWeather = false;
        _estimateCachedKey = null;
        _glanceEstimate = null;
      } else {
        _syncPlusGlances();
      }
    } else if (isPlus && _selectedMountain != null) {
      _syncPlusGlances();
    }
  }

  @override
  void dispose() {
    _snackBarTimer?.cancel();
    unawaited(_weatherSub?.cancel());
    _customItemCtrl.dispose();
    _scrollController.dispose();
    _packing.removeListener(_onStateChanged);
    _planStore.removeListener(_onPlanChanged);
    MountainCatalogRepository.instance.removeListener(_onCatalogChanged);
    OfflinePackService.instance.removeListener(_onCatalogChanged);
    super.dispose();
  }

  void _syncPlusGlances() {
    if (!_lastKnownPlus || _selectedMountain == null) {
      _weatherLoadedKey = null;
      _glanceWeather = null;
      _loadingGlanceWeather = false;
      _estimateCachedKey = null;
      _glanceEstimate = null;
      return;
    }
    final routeCtx = _buildSelectedRouteContext();
    final key = routeCtx.weatherCacheKey;

    if (_estimateCachedKey != key) {
      _estimateCachedKey = key;
      final now = DateTime.now();
      final ptsDist =
          routeCtx.points.length >= 2 ? routeDistanceM(routeCtx.points) : 0.0;
      final distM = routeCtx.distanceM ?? (ptsDist >= 100 ? ptsDist : 5500.0);
      final summitM =
          routeCtx.summitElevationM ?? _selectedMountain!.elevationM.toDouble();
      final gainM =
          routeCtx.elevationGainM ?? (summitM * 0.45).clamp(400.0, 2200.0);
      final baseM = routeCtx.basecampElevationM ??
          (summitM - gainM).clamp(300.0, 3500.0);
      _glanceEstimate = HikingPlanEstimate.calculate(
        routeName: routeCtx.name,
        trailName: routeCtx.trailName,
        distanceM: distM,
        elevationGainM: gainM,
        basecampElevationM: baseM,
        summitElevationM: summitM,
        startLocal: DateTime(now.year, now.month, now.day, 6, 0),
        pace: HikingPace.normal,
        load: CarrierLoad.sedang,
        centerCoord: routeCtx.summitCoord,
      );
    }

    if (_weatherLoadedKey != key) {
      _weatherLoadedKey = key;
      _glanceWeather = null;
      unawaited(_loadPlusWeatherGlance(routeCtx));
    }
  }

  Future<void> _loadPlusWeatherGlance(PlusRouteContext routeCtx) async {
    if (!_lastKnownPlus) return;
    final targetKey = routeCtx.weatherCacheKey;
    if (mounted) {
      setState(() => _loadingGlanceWeather = true);
    }
    final cache = PlusContentDependencies.weatherCache;
    RouteWeatherForecast? cached;
    try {
      cached = await cache.read(targetKey);
      cached ??= await cache.read(routeCtx.name);
    } catch (_) {
      cached = null;
    }
    if (!mounted || !_lastKnownPlus || _weatherLoadedKey != targetKey) return;
    final nowUtc = DateTime.now().toUtc();
    if (cached != null) {
      setState(() => _glanceWeather = cached);
      final age = nowUtc.difference(cached.fetchedAtUtc);
      if (age >= Duration.zero && age < RouteWeatherForecast.cacheTtl) {
        setState(() => _loadingGlanceWeather = false);
        return;
      }
    }
    try {
      final repo = PlusContentDependencies.routeWeather;
      final nowLocal = nowUtc.toLocal();
      final fresh = repo is OpenMeteoRouteWeatherRepository
          ? await repo.fetchForContext(route: routeCtx, nowLocal: nowLocal)
          : await repo.fetch(routeName: routeCtx.name, nowLocal: nowLocal);
      try {
        await cache.write(fresh);
      } catch (_) {}
      if (!mounted || !_lastKnownPlus || _weatherLoadedKey != targetKey) return;
      setState(() {
        _glanceWeather = fresh;
        _loadingGlanceWeather = false;
      });
    } catch (_) {
      if (!mounted || _weatherLoadedKey != targetKey) return;
      setState(() => _loadingGlanceWeather = false);
    }
  }

  void _onCatalogChanged() {
    if (!mounted) return;
    unawaited(_refreshDownloadedStatus());
  }

  Future<void> _refreshDownloadedStatus() async {
    if (_refreshingDownloadStatus) {
      _pendingCatalogRefresh = true;
      return;
    }
    _refreshingDownloadStatus = true;
    try {
      do {
        _pendingCatalogRefresh = false;
        final repo = MountainCatalogRepository.instance;
        if (repo.packs.isNotEmpty) {
          _mountains = repo.packs;
        } else if (!_requestedInitialRepoLoad && !repo.isLoading) {
          _requestedInitialRepoLoad = true;
          unawaited(repo.loadPacks());
        }
        final nextIds = <String>{};
        for (final pack in _mountains) {
          if (await _isMountainMapDownloaded(pack)) {
            nextIds.add(pack.id);
          }
        }
        if (!mounted) return;
        setState(() {
          _downloadedMountainIds = nextIds;
          if (_selectedMountain != null) {
            _applyMountainId(_selectedMountain!.id, _selectedTrail?.id);
          }
        });
      } while (_pendingCatalogRefresh && mounted);
    } finally {
      _refreshingDownloadStatus = false;
    }
  }

  bool _isPackMarkedDownloadedSync(MountainPack pack) =>
      _downloadedMountainIds.contains(pack.id) ||
      pack.isDownloaded ||
      pack.isUpdateAvailable;

  Future<bool> _isMountainMapDownloaded(
    MountainPack pack, {
    String? trailId,
  }) async {
    if (widget.offlineMapCheck != null) {
      return widget.offlineMapCheck!(pack.id);
    }
    try {
      if (trailId != null && trailId.trim().isNotEmpty) {
        final status = await OfflinePackService.instance.getTrailStatus(
          mountainId: pack.id,
          trailId: trailId,
          remoteVersion: pack.version,
        );
        return status == MountainDownloadStatus.downloaded ||
            status == MountainDownloadStatus.updateAvailable;
      }
      if (await OfflinePackService.instance.hasAnyDownloadedTrail(pack)) {
        return true;
      }
    } catch (_) {}
    for (final repoPack in MountainCatalogRepository.instance.packs) {
      if (repoPack.id == pack.id &&
          (repoPack.isDownloaded || repoPack.isUpdateAvailable)) {
        return true;
      }
    }
    return pack.isDownloaded || pack.isUpdateAvailable;
  }

  MountainPack _resolveLatestPack(MountainPack pack) {
    for (final repoPack in MountainCatalogRepository.instance.packs) {
      if (repoPack.id == pack.id) return repoPack;
    }
    for (final localPack in _mountains) {
      if (localPack.id == pack.id) return localPack;
    }
    return pack;
  }

  Future<void> _showDownloadMapRequiredDialog(MountainPack pack) async {
    final resolved = _resolveLatestPack(pack);
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        final colors = HiqeoColors.of(dialogCtx);
        return AlertDialog(
          key: const ValueKey<String>('siap-naik-download-required-dialog'),
          backgroundColor: colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          title: Row(
            children: <Widget>[
              Icon(
                LucideIcons.download,
                color: colors.warning,
                size: 24,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Unduh peta gunung dulu',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            'Peta offline ${resolved.name} belum tersimpan di perangkat ini. '
            'Unduh petanya terlebih dahulu supaya jalur tetap aman dipakai '
            'meski sinyal hilang di gunung.',
            style: TextStyle(
              fontSize: 13.5,
              height: 1.4,
              color: colors.textSecondary,
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('Nanti'),
            ),
            FilledButton.icon(
              key: const ValueKey<String>('siap-naik-go-download'),
              onPressed: () async {
                Navigator.of(dialogCtx).pop();
                if (!mounted) return;
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => MountainDetailPage(
                      pack: resolved,
                      repository: MountainCatalogRepository.instance,
                    ),
                  ),
                );
                if (mounted) {
                  await _refreshDownloadedStatus();
                }
              },
              icon: const Icon(LucideIcons.download, size: 18),
              label: const Text('Unduh peta'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _initSyncedState() async {
    await _planStore.load();
    _syncSelectionFromPlan();
    if (mounted) {
      setState(() {});
      _syncPlusGlances();
    }
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  void _onPlanChanged() {
    _syncSelectionFromPlan();
    if (mounted) {
      setState(() {});
      _syncPlusGlances();
    }
  }

  void _syncSelectionFromPlan() {
    final solo = _planStore.soloPlan;
    if (solo != null) {
      _syncedFromPlan = true;
      if (_selectedMountain == null) {
        _applyMountainId(solo.mountainId, solo.trailId);
      }
      return;
    }
    if (_syncedFromPlan) {
      _syncedFromPlan = false;
      _selectedMountain = null;
      _selectedTrail = null;
      _packingCategory = 'Semua';
    }
  }

  void _applyMountainId(String mountainId, String? trailId) {
    for (final pack in _mountains) {
      if (pack.id == mountainId) {
        _selectedMountain = pack;
        _highlightMountainRequired = false;
        MapTrail? matchedTrail;
        if (trailId != null) {
          for (final t in pack.package.trails) {
            if (t.id == trailId) {
              matchedTrail = t;
              break;
            }
          }
        }
        _selectedTrail = matchedTrail ??
            (pack.package.trails.isNotEmpty ? pack.package.trails.first : null);
        break;
      }
    }
  }

  List<String> _routeRecommendedPresetIds() {
    final mountain = _selectedMountain;
    final trail = _selectedTrail;
    if (mountain == null) {
      return <String>[
        ..._kTektokPresetIds,
        'base_layer',
        'beanie_buff',
        'thermal_blanket',
      ];
    }
    final summitM = (trail?.maxElevationM ?? mountain.elevationM).toDouble();
    final distM = trail?.distanceM ?? 5500.0;
    final isCamp = summitM >= 2700 || distM >= 7000;
    if (isCamp) {
      return <String>[
        ..._kCampPresetIds,
        'trekking_pole',
        'gaiters',
        if (summitM >= 3100) 'bivvy',
        if (summitM >= 3600) 'snow_goggles',
      ];
    }
    return <String>[
      ..._kTektokPresetIds,
      'base_layer',
      if (summitM >= 2000) 'fleece',
      'beanie_buff',
      'thermal_blanket',
    ];
  }

  bool _isPresetActive(List<String> presetIds) {
    final selected = _packing.selectedIds;
    if (selected.length != presetIds.length) return false;
    return presetIds.every(selected.contains);
  }

  Future<void> _pickMountainSheet() async {
    final picked =
        await showModalBottomSheet<({MountainPack pack, MapTrail trail})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final colors = HiqeoColors.of(ctx);
        final safeBottom = MediaQuery.paddingOf(ctx).bottom;
        return SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.72,
          child: GlassSurface(
            tier: GlassTier.panel,
            borderRadius: 28,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const SizedBox(height: 10),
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
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          'Pilih gunung & jalur',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                      if (_selectedMountain != null)
                        TextButton(
                          onPressed: () {
                            setState(() {
                              _selectedMountain = null;
                              _selectedTrail = null;
                              _weatherLoadedKey = null;
                              _glanceWeather = null;
                              _estimateCachedKey = null;
                              _glanceEstimate = null;
                            });
                            unawaited(_planStore.clearSoloPlan());
                            Navigator.of(ctx).pop();
                          },
                          child: const Text('Hapus pilihan'),
                        ),
                    ],
                  ),
                ),
                Divider(height: 1, color: colors.hairline),
                Expanded(
                  child: ListenableBuilder(
                    listenable: MountainCatalogRepository.instance,
                    builder: (ctx, _) {
                      final repoPacks = MountainCatalogRepository.instance.packs;
                      final list =
                          repoPacks.isNotEmpty ? repoPacks : _mountains;
                      return ListView.separated(
                        padding:
                            EdgeInsets.fromLTRB(20, 8, 20, 20 + safeBottom),
                        itemCount: list.length,
                        separatorBuilder: (_, __) => Divider(
                          height: 1,
                          thickness: 0.75,
                          color: colors.hairline,
                        ),
                        itemBuilder: (_, index) {
                          final pack = list[index];
                          final isOfflineReady =
                              _isPackMarkedDownloadedSync(pack);
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Row(
                                  children: <Widget>[
                                    Expanded(
                                      child: Text(
                                        pack.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800,
                                          color: colors.textPrimary,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '${groupDigits(pack.elevationM)} mdpl',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: colors.textSecondary,
                                        fontFeatures: kHiqeoTabularFigures,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Builder(
                                  builder: (rowCtx) {
                                    final isLocked = OfflineMapAccessGuard
                                        .instance
                                        .isMountainLockedSync(
                                          pack: pack,
                                          identity: OfflineMapAccessGuard
                                              .resolveIdentity(context: rowCtx),
                                        );
                                    return Row(
                                      children: <Widget>[
                                        Icon(
                                          isLocked
                                              ? LucideIcons.lock
                                              : (isOfflineReady
                                                  ? LucideIcons.circleCheck
                                                  : LucideIcons.download),
                                          size: 13,
                                          color: colors.textSecondary,
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          isLocked
                                              ? 'Terkunci · ${pack.province}'
                                              : (isOfflineReady
                                                  ? 'Peta offline siap · ${pack.province}'
                                                  : 'Belum diunduh · ${pack.province}'),
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: colors.textSecondary,
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                                const SizedBox(height: 4),
                                for (final trail in pack.package.trails)
                                  ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    leading: Icon(
                                      LucideIcons.mountain,
                                      size: 17,
                                      color: colors.primary,
                                    ),
                                    title: Text(
                                      trail.name,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: colors.textPrimary,
                                      ),
                                    ),
                                    trailing: _selectedTrail?.id == trail.id
                                        ? Icon(
                                            LucideIcons.circleCheck,
                                            size: 18,
                                            color: colors.primary,
                                          )
                                        : Icon(
                                            LucideIcons.chevronRight,
                                            size: 18,
                                            color: colors.textSecondary,
                                          ),
                                    onTap: () => Navigator.of(ctx).pop(
                                      (pack: pack, trail: trail),
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedMountain = picked.pack;
        _selectedTrail = picked.trail;
        _highlightMountainRequired = false;
      });
      _syncPlusGlances();
      unawaited(
        _planStore.setSoloPlan(
          SoloHikePlan(
            mountainId: picked.pack.id,
            mountainName: picked.pack.name,
            trailId: picked.trail.id,
            trailName: picked.trail.name,
          ),
        ),
      );
      final ready = await _isMountainMapDownloaded(picked.pack);
      if (!ready && mounted) {
        await _showDownloadMapRequiredDialog(picked.pack);
      }
    }
  }

  void _showAutoDismissSnackBar(
    SnackBar snackBar, {
    Duration duration = const Duration(seconds: 4),
  }) {
    if (!mounted) return;
    _snackBarTimer?.cancel();
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    final controller = messenger.showSnackBar(snackBar);
    _snackBarTimer = Timer(duration, () {
      if (!mounted) return;
      controller.close();
    });
  }

  Future<void> _onStartHike() async {
    final pack = _selectedMountain;
    final resolvedPack = pack != null ? _resolveLatestPack(pack) : null;
    final trail = _selectedTrail ??
        (resolvedPack != null && resolvedPack.package.trails.isNotEmpty
            ? resolvedPack.package.trails.first
            : null);

    if (resolvedPack == null || trail == null) {
      unawaited(HapticFeedback.heavyImpact());
      setState(() => _highlightMountainRequired = true);
      if (_scrollController.hasClients) {
        unawaited(
          _scrollController.animateTo(
            0,
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
          ),
        );
      }
      _showAutoDismissSnackBar(
        const SnackBar(
          duration: Duration(seconds: 4),
          content: Text(
            'Pilih gunung dan jalur terlebih dahulu untuk memulai pendakian.',
          ),
        ),
      );
      return;
    }

    final downloaded = await _isMountainMapDownloaded(
      resolvedPack,
      trailId: trail.id,
    );
    if (!mounted) return;
    if (!downloaded) {
      await _showDownloadMapRequiredDialog(resolvedPack);
      return;
    }

    if (widget.offlineMapCheck == null) {
      final downloadKey = OfflinePackService.downloadKeyFor(
        mountainId: resolvedPack.id,
        trailId: trail.id,
      );
      final identity = OfflineMapAccessGuard.resolveIdentity(context: context);
      final downloadedIds =
          await OfflinePackService.instance.getDownloadedPackIds();
      final decision = await OfflineMapAccessGuard.instance.evaluateOpen(
        routeId: downloadKey,
        routeName: OfflineMapAccessGuard.formatRouteDisplayName(
          mountainName: resolvedPack.name,
          trailName: trail.name,
        ),
        identity: identity,
        downloadedIdsOverride: <String>{...downloadedIds, downloadKey},
      );
      if (!mounted) return;
      if (!decision.allowed) {
        await showOfflineMapAccessGateway(context, decision: decision);
        return;
      }
    }

    await _packing.load();
    if (!mounted) return;
    final packingReady =
        _packing.hasPackingList && _packing.stage1Done && _packing.allPacked;
    if (!packingReady) {
      final proceed = await _showPackingConfirmationDialog();
      if (!proceed || !mounted) return;
    }

    await _planStore.setSoloPlan(
      SoloHikePlan(
        mountainId: resolvedPack.id,
        mountainName: resolvedPack.name,
        trailId: trail.id,
        trailName: trail.name,
        isStarted: true,
      ),
    );
    if (!mounted) return;

    if (widget.onStartHike != null) {
      setState(() => _starting = true);
      var started = false;
      try {
        started = await widget.onStartHike!();
      } catch (_) {
        started = false;
      }
      if (!mounted) return;
      setState(() => _starting = false);
      if (started) {
        context.go('/peta');
        return;
      }
      final msg = widget.startFailureMessage?.call() ??
          'Rekaman belum bisa dimulai. Periksa izin di layar Peta.';
      _showAutoDismissSnackBar(
        SnackBar(
          duration: const Duration(seconds: 4),
          content: Text(msg),
          action: SnackBarAction(
            label: 'Buka Peta',
            onPressed: () => context.go('/peta'),
          ),
        ),
      );
      return;
    }

    context.go(
      '/peta/jalur',
      extra: <String, dynamic>{
        'package': resolvedPack.package,
        'trail': trail,
        'allowStartAscent': true,
        'autoStartTracking': true,
        'initialDirection': ActiveHikeMode.ascent,
        'startButtonLabel': 'Mulai pendakian',
      },
    );
  }

  Future<bool> _showPackingConfirmationDialog() async {
    final bool hasList = _packing.hasPackingList;
    final int uncheckedCount = _packing.stage1Done
        ? _packing.missingItems.length
        : _packing.selectedIds.length;
    final String title;
    final String body;
    if (!hasList) {
      title = 'Daftar perlengkapan masih kosong';
      body = 'Kamu bisa memakai Paket Cepat 1-ketuk dulu supaya tidak ada '
          'barang penting yang tertinggal, atau langsung lanjut mulai pendakian.';
    } else if (!_packing.stage1Done) {
      title = 'Lanjut ceklis barang masuk tas?';
      body = '$uncheckedCount barang sudah dipilih di Tahap 1, tetapi belum '
          'diceklis masuk tas. Mau cek cepat sebentar atau langsung berangkat?';
    } else {
      title = '$uncheckedCount barang belum diceklis';
      body = 'Masih ada $uncheckedCount barang yang belum ditandai masuk tas. '
          'Periksa sebentar biar tenang di jalur, atau langsung lanjut?';
    }
    final res = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colors = HiqeoColors.of(dialogContext);
        return AlertDialog(
          backgroundColor: colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          title: Text(
            title,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
          content: Text(
            body,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.45,
              color: colors.textSecondary,
            ),
          ),
          actions: <Widget>[
            TextButton(
              key: const ValueKey<String>('siap-naik-packing-ok'),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cek dulu'),
            ),
            FilledButton(
              key: const ValueKey<String>('siap-naik-packing-continue'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Tetap lanjut'),
            ),
          ],
        );
      },
    );
    return res == true;
  }

  List<String> get _packingCategories {
    final cats = <String>{'Semua'};
    for (final item in _packing.catalog) {
      cats.add(item.category);
    }
    return cats.toList(growable: false);
  }

  List<PackingItem> get _filteredCatalog {
    if (_packingCategory == 'Semua') return _packing.catalog;
    return _packing.catalog
        .where((item) => item.category == _packingCategory)
        .toList(growable: false);
  }

  PlusRouteContext _buildSelectedRouteContext() {
    final mountain = _selectedMountain!;
    final trail = _selectedTrail;
    final summitM = (trail?.maxElevationM ?? mountain.elevationM).toDouble();
    final gainM =
        trail?.elevationGainM ?? (summitM * 0.45).clamp(400.0, 2200.0);
    final basecampM = (summitM - gainM).clamp(300.0, 3500.0).toDouble();
    final center = mountain.package.offline.bounds.center;
    final pts = trail?.points ?? const <LatLng>[];
    final label =
        trail != null ? '${mountain.name} · ${trail.name}' : mountain.name;
    return PlusRouteContext(
      name: label,
      points: pts,
      trailId: trail?.id,
      mountainId: mountain.id,
      trailName: trail?.name,
      gpxAssetPath: trail?.gpxAssetPath ?? mountain.gpxAssetPath,
      distanceM: trail?.distanceM,
      elevationGainM: gainM,
      basecampElevationM: basecampM,
      summitElevationM: summitM,
      basecampCoord: pts.isNotEmpty ? pts.first : center,
      summitCoord: pts.isNotEmpty ? pts.last : center,
    );
  }

  void _openWeatherShortcut(bool isPlus) {
    unawaited(HapticFeedback.selectionClick());
    if (!isPlus) {
      unawaited(
        showPikoPlusFeatureGateway(
          context,
          isSignedIn: HiqeoBackendServices.isSignedIn,
          featureName: 'Cuaca rute',
          featureSummary:
              'Buka prakiraan suhu puncak, sinyal bahaya, dan cuaca tiap pos secara offline dengan Hiqeo Plus.',
        ),
      );
      return;
    }
    final routeCtx = _buildSelectedRouteContext();
    openPlusWeather(context, routeCtx.name, route: routeCtx);
  }

  void _openEstimateShortcut(bool isPlus) {
    unawaited(HapticFeedback.selectionClick());
    if (!isPlus) {
      unawaited(
        showPikoPlusFeatureGateway(
          context,
          isSignedIn: HiqeoBackendServices.isSignedIn,
          featureName: 'Estimasi & itinerary',
          featureSummary:
              'Hitung durasi tiap pos, margin sebelum gelap, serta kebutuhan air dan kalori jalurmu dengan Hiqeo Plus.',
        ),
      );
      return;
    }
    openPlusEstimate(context, _buildSelectedRouteContext());
  }

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);
    final topSafe = MediaQuery.paddingOf(context).top;
    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    final isPlus = PlusScope.maybeOf(context)?.hasPlus ?? false;

    String? weatherGlance;
    String? estimateGlance;
    if (isPlus && _selectedMountain != null) {
      if (_glanceWeather != null && _glanceWeather!.days.isNotEmpty) {
        final summary = _glanceWeather!.currentSummaryAt(DateTime.now());
        weatherGlance =
            '${summary.summitTemperatureC.round()}°C · ${summary.rainPercent}% hujan';
      } else if (_loadingGlanceWeather) {
        weatherGlance = 'Memuat cuaca...';
      } else {
        weatherGlance = 'Buka prakiraan';
      }
      final est = _glanceEstimate;
      if (est != null) {
        estimateGlance =
            '${formatDuration(est.totalRoundTrip.inSeconds)} · ${formatDecimal(est.waterLiters)} L';
      }
    }

    final selectedCount = _packing.selectedIds.length;
    final packedCount = _packing.packedIds.length;
    final totalCatalog = _packing.catalog.length;
    final ringProgress = _packing.stage1Done
        ? (selectedCount == 0 ? 0.0 : packedCount / selectedCount)
        : (totalCatalog == 0 ? 0.0 : (selectedCount / 16.0).clamp(0.0, 1.0));

    return PageBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        extendBodyBehindAppBar: true,
        body: Column(
          children: <Widget>[
            Expanded(
              child: ListView(
                controller: _scrollController,
                padding: EdgeInsets.fromLTRB(
                  16,
                  topSafe + 12,
                  16,
                  28,
                ),
                children: <Widget>[
                  // Header bersih
                  Row(
                    children: <Widget>[
                      const HiqeoBackButton(),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Siapkan Pendakian',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                            color: prism.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // BAGIAN 1: HERO GUNUNG & JALUR
                  if (_selectedMountain == null)
                    _buildEmptyMountainPrompt(colors, prism)
                  else
                    _buildMountainHeroCard(context, _selectedMountain!),

                  if (_highlightMountainRequired &&
                      _selectedMountain == null) ...<Widget>[
                    const SizedBox(height: 10),
                    Semantics(
                      liveRegion: true,
                      child: Row(
                        key: const ValueKey<String>(
                          'siap-naik-mountain-required-warning',
                        ),
                        children: <Widget>[
                          Icon(
                            LucideIcons.triangleAlert,
                            size: 15,
                            color: colors.warningText,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Pilih gunung dan jalur terlebih dahulu untuk memulai pendakian.',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: colors.warningText,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  // PINTASAN CUACA RUTE & ESTIMASI (PLUS LIVE GLANCE vs FREE PIKO GATEWAY)
                  if (_selectedMountain != null) ...<Widget>[
                    const SizedBox(height: 16),
                    _PrepShortcutsStrip(
                      isPlus: isPlus,
                      weatherGlance: weatherGlance,
                      estimateGlance: estimateGlance,
                      onWeatherTap: () => _openWeatherShortcut(isPlus),
                      onEstimateTap: () => _openEstimateShortcut(isPlus),
                    ),
                  ],

                  // BAGIAN 2: DAFTAR PERLENGKAPAN 2 TAHAP (OPEN CANVAS)
                  const HiqeoOpenCanvasDivider(verticalSpacing: 26),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      _ReadinessProgressRing(
                        progress: ringProgress,
                        completed: _packing.stage1Done && _packing.allPacked,
                        label: _packing.stage1Done
                            ? '$packedCount'
                            : '$selectedCount',
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'Daftar perlengkapan',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: prism.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _packing.stage1Done
                                  ? '$packedCount / $selectedCount barang masuk tas'
                                  : '$selectedCount / $totalCatalog barang dipilih',
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: (_packing.stage1Done &&
                                        _packing.allPacked)
                                    ? prism.textPrimary
                                    : prism.textSecondary,
                                fontFeatures: kHiqeoTabularFigures,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_packing.stage1Done)
                        ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 44),
                          child: TextButton(
                            key: const ValueKey('packing-edit-stage1'),
                            onPressed: () {
                              unawaited(HapticFeedback.selectionClick());
                              unawaited(_packing.editStage1());
                            },
                            child: const Text('Ubah daftar'),
                          ),
                        )
                      else if (selectedCount > 0)
                        ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 44),
                          child: TextButton(
                            onPressed: () {
                              unawaited(HapticFeedback.selectionClick());
                              unawaited(_packing.clearAll());
                            },
                            child: Text(
                              'Reset',
                              style: TextStyle(color: prism.textSecondary),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (_packing.stage1Done)
                    _buildPackingStage2(colors, theme)
                  else
                    _buildPackingStage1(colors, theme),
                ],
              ),
            ),

            // STICKY BOTTOM BAR: SLIDER TAKTIL GESER UNTUK MULAI PENDAKIAN
            DecoratedBox(
              key: const ValueKey<String>('siap-naik-sticky-bar'),
              decoration: BoxDecoration(
                color: colors.background.withValues(alpha: 0.96),
                border: Border(
                  top: BorderSide(color: colors.hairline, width: 0.75),
                ),
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  12,
                  16,
                  math.max(12.0, bottomSafe + 8),
                ),
                child: SwipeToStartSlider(
                  key: const ValueKey('siap-naik-mulai'),
                  label: _starting
                      ? 'Memulai pendakian...'
                      : 'Geser untuk mulai pendakian',
                  enabled: !_starting,
                  onCompleted: () => unawaited(_onStartHike()),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyMountainPrompt(HiqeoColors colors, HiqeoPrismTheme prism) {
    final borderColor =
        _highlightMountainRequired ? colors.warning : colors.hairline;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: const ValueKey('siap-naik-pick-mountain'),
        borderRadius: BorderRadius.circular(22),
        onTap: () {
          unawaited(HapticFeedback.selectionClick());
          unawaited(_pickMountainSheet());
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: borderColor,
              width: _highlightMountainRequired ? 1.2 : 0.85,
            ),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Pilih gunung yang ingin didaki',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: prism.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Tentukan gunung tujuan dan jalur pendakiannya',
                      style: TextStyle(
                        fontSize: 13,
                        color: prism.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Icon(
                LucideIcons.chevronRight,
                size: 18,
                color: prism.textPrimary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMountainHeroCard(BuildContext context, MountainPack mountain) {
    final isOfflineReady = _isPackMarkedDownloadedSync(mountain);
    return HiqeoGradientCard(
      key: const ValueKey('siap-naik-pick-mountain'),
      palette: HiqeoMeshPaletteId.periwinkleCrest,
      borderRadius: 26,
      padding: const EdgeInsets.all(20),
      semanticLabel:
          '${mountain.name}, ${_selectedTrail?.name ?? ''}, ${mountain.elevationM} mdpl, '
          '${isOfflineReady ? 'peta offline siap' : 'peta belum diunduh'}',
      onTap: () {
        unawaited(HapticFeedback.selectionClick());
        unawaited(_pickMountainSheet());
      },
      child: Builder(
        builder: (cardCtx) {
          final fg = HiqeoGradientCard.foregroundFor(cardCtx);
          final fgSub = HiqeoGradientCard.secondaryForegroundFor(cardCtx);
          final chipFill = HiqeoGradientCard.chipFillFor(cardCtx);
          final chipBorder = HiqeoGradientCard.chipBorderFor(cardCtx);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Flexible(
                    child: Container(
                      key: const ValueKey<String>('siap-naik-offline-badge'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: chipFill,
                        borderRadius: BorderRadius.circular(HiqeoRadius.pill),
                        border: Border.all(color: chipBorder),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            isOfflineReady
                                ? LucideIcons.circleCheck
                                : LucideIcons.download,
                            size: 13,
                            color: fg,
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              isOfflineReady
                                  ? 'Peta offline siap'
                                  : 'Belum diunduh',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: fg,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: chipFill,
                      borderRadius: BorderRadius.circular(HiqeoRadius.pill),
                      border: Border.all(color: chipBorder),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          'Ganti',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: fg,
                          ),
                        ),
                        const SizedBox(width: 3),
                        Icon(
                          LucideIcons.chevronRight,
                          size: 14,
                          color: fg,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          mountain.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                            color: fg,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _selectedTrail != null
                              ? '${_selectedTrail!.name} · ${mountain.province}'
                              : mountain.province,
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
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      DotMatrixText(
                        '${mountain.elevationM}',
                        dotSize: 2.9,
                        dotGap: 0.9,
                        letterSpacing: 2.5,
                        color: fg,
                        semanticLabel: '${mountain.elevationM} mdpl',
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'mdpl',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: fgSub,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildPackingStage1(HiqeoColors colors, ThemeData theme) {
    final categories = _packingCategories;
    final items = _filteredCatalog;
    final routePreset = _routeRecommendedPresetIds();

    final presets = <({Key key, String label, List<String> ids})>[
      (
        key: const ValueKey<String>('packing-preset-route'),
        label: 'Rekomendasi jalur ini',
        ids: routePreset,
      ),
      (
        key: const ValueKey<String>('packing-preset-tektok'),
        label: 'Tek-tok Ringan',
        ids: _kTektokPresetIds,
      ),
      (
        key: const ValueKey<String>('packing-preset-camp'),
        label: 'Camp 2H1M',
        ids: _kCampPresetIds,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Paket Cepat 1-Ketuk
        Text(
          'Paket cepat',
          style: theme.textTheme.labelMedium?.copyWith(
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 44,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: presets.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, idx) {
              final preset = presets[idx];
              final active = _isPresetActive(preset.ids);
              return _OpenCanvasChip(
                key: preset.key,
                label: preset.label,
                selected: active,
                onTap: () {
                  unawaited(HapticFeedback.selectionClick());
                  unawaited(_packing.applyPreset(preset.ids));
                },
              );
            },
          ),
        ),
        const SizedBox(height: 10),

        // Tambah barang sendiri (Open Canvas minimal underline)
        Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                key: const ValueKey('packing-custom-input'),
                controller: _customItemCtrl,
                maxLength: 80,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _addCustomItem(),
                decoration: InputDecoration(
                  isDense: true,
                  counterText: '',
                  hintText: 'Tambah barang sendiri...',
                  hintStyle: TextStyle(color: colors.textSecondary),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 2,
                    vertical: 12,
                  ),
                  border: UnderlineInputBorder(
                    borderSide: BorderSide(color: colors.hairline, width: 0.9),
                  ),
                  enabledBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: colors.hairline, width: 0.9),
                  ),
                  focusedBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: colors.primary, width: 1.4),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 44,
              height: 44,
              child: FilledButton(
                key: const ValueKey('packing-custom-add'),
                style: FilledButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(44, 44),
                  shape: const CircleBorder(),
                ),
                onPressed: () {
                  unawaited(HapticFeedback.selectionClick());
                  unawaited(_addCustomItem());
                },
                child: const Icon(LucideIcons.plus, size: 18),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // Filter kategori pill
        SizedBox(
          height: 44,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: categories.length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (_, idx) {
              final cat = categories[idx];
              final selected = cat == _packingCategory;
              return _OpenCanvasChip(
                label: cat,
                selected: selected,
                onTap: () {
                  unawaited(HapticFeedback.selectionClick());
                  setState(() => _packingCategory = cat);
                },
              );
            },
          ),
        ),
        const SizedBox(height: 10),

        // Baris status & tombol Selesai (selalu mudah dijangkau)
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                '${_packing.selectedIds.length} barang dipilih',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: colors.textSecondary,
                  fontFeatures: kHiqeoTabularFigures,
                ),
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: FilledButton(
                key: const ValueKey('packing-stage1-done'),
                onPressed: _packing.selectedIds.isEmpty
                    ? null
                    : () {
                        unawaited(HapticFeedback.selectionClick());
                        unawaited(_packing.finishStage1());
                      },
                child: const Text('Selesai'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Divider(height: 1, thickness: 0.75, color: colors.hairline),

        // Daftar barang Open Canvas (hairline dividers, tanpa kotak pembungkus)
        for (var i = 0; i < items.length; i++) ...<Widget>[
          if (i > 0)
            Divider(height: 1, thickness: 0.75, color: colors.hairline),
          _OpenCanvasPackingRow(
            key: ValueKey('packing-s1-${items[i].id}'),
            title: items[i].name,
            subtitle: _packingCategory == 'Semua' ? items[i].category : null,
            checked: _packing.selectedIds.contains(items[i].id),
            strikeWhenChecked: false,
            onTap: () {
              unawaited(HapticFeedback.selectionClick());
              unawaited(_packing.toggleSelectItem(items[i].id));
            },
          ),
        ],
      ],
    );
  }

  Widget _buildPackingStage2(HiqeoColors colors, ThemeData theme) {
    final selected = _packing.selectedItems;
    final packedCount = _packing.packedIds.length;
    final allChecked = _packing.allPacked;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: selected.isEmpty ? 0 : packedCount / selected.length,
                  minHeight: 5,
                  backgroundColor: colors.hairline,
                  color: colors.primary,
                ),
              ),
            ),
            const SizedBox(width: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: TextButton(
                key: const ValueKey<String>('packing-check-all'),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(44, 44),
                ),
                onPressed: selected.isEmpty
                    ? null
                    : () {
                        unawaited(HapticFeedback.selectionClick());
                        unawaited(_packing.setAllPacked(!allChecked));
                      },
                child: Text(allChecked ? 'Batal semua' : 'Ceklis semua'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Divider(height: 1, thickness: 0.75, color: colors.hairline),
        for (var i = 0; i < selected.length; i++) ...<Widget>[
          if (i > 0)
            Divider(height: 1, thickness: 0.75, color: colors.hairline),
          _OpenCanvasPackingRow(
            key: ValueKey('packing-s2-${selected[i].id}'),
            title: selected[i].name,
            checked: _packing.packedIds.contains(selected[i].id),
            strikeWhenChecked: true,
            onTap: () {
              unawaited(HapticFeedback.selectionClick());
              unawaited(_packing.togglePackedItem(selected[i].id));
            },
          ),
        ],
      ],
    );
  }

  Future<void> _addCustomItem() async {
    final text = _customItemCtrl.text.trim();
    if (text.isEmpty) return;
    _customItemCtrl.clear();
    await _packing.addCustomItem(text);
  }
}

class _PrepShortcutsStrip extends StatelessWidget {
  const _PrepShortcutsStrip({
    required this.isPlus,
    required this.weatherGlance,
    required this.estimateGlance,
    required this.onWeatherTap,
    required this.onEstimateTap,
  });

  final bool isPlus;
  final String? weatherGlance;
  final String? estimateGlance;
  final VoidCallback onWeatherTap;
  final VoidCallback onEstimateTap;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            child: _PrepShortcutItem(
              key: const ValueKey('siap-naik-cuaca'),
              icon: LucideIcons.cloud,
              label: 'Cuaca rute',
              liveGlance: isPlus ? weatherGlance : null,
              glanceKey: const ValueKey<String>('siap-naik-cuaca-glance'),
              onTap: onWeatherTap,
            ),
          ),
          VerticalDivider(
            width: 20,
            thickness: 0.75,
            color: colors.hairline,
          ),
          Expanded(
            child: _PrepShortcutItem(
              key: const ValueKey('siap-naik-estimasi'),
              icon: LucideIcons.clock,
              label: 'Estimasi',
              liveGlance: isPlus ? estimateGlance : null,
              glanceKey: const ValueKey<String>('siap-naik-estimasi-glance'),
              onTap: onEstimateTap,
            ),
          ),
        ],
      ),
    );
  }
}

class _PrepShortcutItem extends StatelessWidget {
  const _PrepShortcutItem({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.liveGlance,
    this.glanceKey,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final String? liveGlance;
  final Key? glanceKey;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      label: liveGlance != null ? '$label, $liveGlance' : label,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(icon, size: 17, color: colors.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                      Icon(
                        LucideIcons.chevronRight,
                        size: 15,
                        color: colors.textSecondary,
                      ),
                    ],
                  ),
                  if (liveGlance != null) ...<Widget>[
                    const SizedBox(height: 4),
                    Padding(
                      padding: const EdgeInsets.only(left: 25),
                      child: Text(
                        liveGlance!,
                        key: glanceKey,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colors.textSecondary,
                          fontFeatures: kHiqeoTabularFigures,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ReadinessProgressRing extends StatelessWidget {
  const _ReadinessProgressRing({
    required this.progress,
    required this.completed,
    required this.label,
  });

  final double progress;
  final bool completed;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final activeColor = colors.primary;
    return SizedBox(
      width: 38,
      height: 38,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          CustomPaint(
            size: const Size(38, 38),
            painter: _RingPainter(
              progress: progress.clamp(0.0, 1.0),
              trackColor: colors.hairline.withValues(alpha: 0.9),
              activeColor: activeColor,
            ),
          ),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: activeColor,
              fontFeatures: kHiqeoTabularFigures,
            ),
          ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.progress,
    required this.trackColor,
    required this.activeColor,
  });

  final double progress;
  final Color trackColor;
  final Color activeColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.5);
    final radius = (math.min(size.width, size.height) * 0.5) - 2.5;
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4;
    canvas.drawCircle(center, radius, trackPaint);

    if (progress > 0) {
      final arcPaint = Paint()
        ..color = activeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi * 0.5,
        math.pi * 2 * progress,
        false,
        arcPaint,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.activeColor != activeColor;
}

class _OpenCanvasChip extends StatelessWidget {
  const _OpenCanvasChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        child: Center(
          child: Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? colors.primary : Colors.transparent,
              borderRadius: BorderRadius.circular(HiqeoRadius.pill),
              border: Border.all(
                color: selected ? colors.primary : colors.hairline,
                width: selected ? 1.0 : 0.85,
              ),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: selected ? colors.onPrimary : colors.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OpenCanvasPackingRow extends StatelessWidget {
  const _OpenCanvasPackingRow({
    super.key,
    required this.title,
    required this.checked,
    required this.strikeWhenChecked,
    required this.onTap,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final bool checked;
  final bool strikeWhenChecked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    return Semantics(
      button: true,
      checked: checked,
      label: subtitle != null ? '$title, $subtitle' : title,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 11),
              child: Row(
                children: <Widget>[
                  AnimatedContainer(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 140),
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: checked ? colors.primary : Colors.transparent,
                      border: Border.all(
                        color: checked ? colors.primary : colors.textSecondary,
                        width: 1.5,
                      ),
                    ),
                    child: checked
                        ? Icon(
                            LucideIcons.check,
                            size: 12,
                            color: colors.onPrimary,
                          )
                        : null,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: checked && !strikeWhenChecked
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: checked && strikeWhenChecked
                                ? colors.textSecondary
                                : colors.textPrimary,
                            decoration: checked && strikeWhenChecked
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                        if (subtitle != null) ...<Widget>[
                          const SizedBox(height: 1),
                          Text(
                            subtitle!,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ],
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
