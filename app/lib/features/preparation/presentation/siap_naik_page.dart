import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geo_utils/geo_utils.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/ui/prism/dot_matrix_text.dart';
import '../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../core/ui/prism/swipe_to_start_slider.dart';
import '../../../design/background/page_background.dart';
import '../../../design/glass/glass_surface.dart';

import '../../../design/tokens.dart';
import '../../../design/widgets/hiqeo_back_button.dart';

import '../../map/application/offline_pack_service.dart';
import '../../map/data/mountain_catalog_repository.dart';
import '../../map/domain/map_package.dart';
import '../../map/domain/mountain_pack.dart';
import '../../map/domain/mountain_pack_data.dart';
import '../../map/presentation/mountain_detail_page.dart';
import '../../onboarding/permission_service.dart';
import '../../plus/application/plus_navigation.dart';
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

/// Halaman Persiapan Pendakian ("Siapkan Pendakian") dengan 2 bagian utama:
/// 1. Gunung & Jalur yang Dipilih
/// 2. Packing List 2 tahap (otomatis reset setelah sesi pendakian berakhir)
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
    unawaited(_packing.load());
    unawaited(_refreshDownloadedStatus());
    unawaited(_initSyncedState());
  }

  @override
  void dispose() {
    _snackBarTimer?.cancel();
    _customItemCtrl.dispose();
    _scrollController.dispose();
    _packing.removeListener(_onStateChanged);
    _planStore.removeListener(_onPlanChanged);
    MountainCatalogRepository.instance.removeListener(_onCatalogChanged);
    OfflinePackService.instance.removeListener(_onCatalogChanged);
    super.dispose();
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

  Future<bool> _isMountainMapDownloaded(MountainPack pack) async {
    if (widget.offlineMapCheck != null) {
      return widget.offlineMapCheck!(pack.id);
    }
    for (final repoPack in MountainCatalogRepository.instance.packs) {
      if (repoPack.id == pack.id &&
          (repoPack.isDownloaded || repoPack.isUpdateAvailable)) {
        return true;
      }
    }
    try {
      final status = await OfflinePackService.instance.getStatus(
        pack.id,
        remoteVersion: pack.version,
      );
      return status == MountainDownloadStatus.downloaded ||
          status == MountainDownloadStatus.updateAvailable;
    } catch (_) {
      return pack.isDownloaded || pack.isUpdateAvailable;
    }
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
    if (mounted) setState(() {});
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  void _onPlanChanged() {
    _syncSelectionFromPlan();
    if (mounted) setState(() {});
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
                      return ListView.builder(
                        padding:
                            EdgeInsets.fromLTRB(16, 16, 16, 16 + safeBottom),
                        itemCount: list.length,
                        itemBuilder: (_, index) {
                          final pack = list[index];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Container(
                              decoration: BoxDecoration(
                                color: colors.background,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: colors.hairline),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Padding(
                                    padding:
                                        const EdgeInsets.fromLTRB(14, 12, 14, 6),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Text(
                                          pack.name,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                            color: colors.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Wrap(
                                          spacing: 8,
                                          runSpacing: 4,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: <Widget>[
                                            if (_isPackMarkedDownloadedSync(pack))
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 8,
                                                  vertical: 3,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: colors.primary
                                                      .withValues(alpha: 0.12),
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                          999),
                                                ),
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: <Widget>[
                                                    Icon(
                                                      LucideIcons.circleCheck,
                                                      size: 13,
                                                      color: colors.primary,
                                                    ),
                                                    const SizedBox(width: 4),
                                                    Text(
                                                      'Siap offline',
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: colors.primary,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              )
                                            else
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 8,
                                                  vertical: 3,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: colors.warning
                                                      .withValues(alpha: 0.14),
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                          999),
                                                ),
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: <Widget>[
                                                    Icon(
                                                      LucideIcons.download,
                                                      size: 13,
                                                      color: colors.warningText,
                                                    ),
                                                    const SizedBox(width: 4),
                                                    Text(
                                                      'Belum diunduh',
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color:
                                                            colors.warningText,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            Text(
                                              '${pack.elevationM} mdpl',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: colors.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  for (final trail in pack.package.trails)
                                    ListTile(
                                      dense: true,
                                      leading: Icon(
                                        LucideIcons.mountain,
                                        size: 18,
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
                                      subtitle: Text(
                                        pack.province,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: colors.textSecondary,
                                        ),
                                      ),
                                      trailing: _selectedTrail?.id == trail.id
                                          ? Icon(
                                              LucideIcons.circleCheck,
                                              color: colors.primary,
                                            )
                                          : Icon(
                                              LucideIcons.chevronRight,
                                              color: colors.textSecondary,
                                            ),
                                      onTap: () => Navigator.of(ctx).pop(
                                        (pack: pack, trail: trail),
                                      ),
                                    ),
                                ],
                              ),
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

    final downloaded = await _isMountainMapDownloaded(resolvedPack);
    if (!mounted) return;
    if (!downloaded) {
      await _showDownloadMapRequiredDialog(resolvedPack);
      return;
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
      title = 'Daftar perlengkapan belum diisi';
      body = 'Kamu belum mengisi daftar perlengkapan pendakian. '
          'Siapkan perlengkapan dulu atau tetap lanjut memulai pendakian?';
    } else if (!_packing.stage1Done) {
      title = 'Perlengkapan belum diceklis ulang';
      body = 'Daftar perlengkapan masih di tahap pemilihan barang '
          '($uncheckedCount dipilih) dan belum diceklis masuk tas. '
          'Selesaikan pengecekan dulu atau tetap lanjut?';
    } else {
      title = 'Perlengkapan belum diceklis semua';
      body = 'Masih ada $uncheckedCount barang di daftar perlengkapan yang '
          'belum diceklis. Periksa kembali dulu atau tetap lanjut?';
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
              child: const Text('Oke'),
            ),
            FilledButton(
              key: const ValueKey<String>('siap-naik-packing-continue'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Tetap Lanjut'),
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

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);
    final topSafe = MediaQuery.paddingOf(context).top;
    final bottomSafe = MediaQuery.paddingOf(context).bottom;

    return PageBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        extendBodyBehindAppBar: true,
        extendBody: true,
        body: ListView(
          controller: _scrollController,
          padding: EdgeInsets.fromLTRB(
            16,
            topSafe + 12,
            16,
            bottomSafe + 24,
          ),
          children: <Widget>[
                // Header bersih tanpa eyebrow "Persiapan Jalur" dan tanpa tombol "Grup" kanan atas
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

                // BAGIAN 1: GUNUNG & JALUR
                if (_selectedMountain == null)
                  HiqeoTelemetrySurface(
                    key: const ValueKey('siap-naik-pick-mountain'),
                    borderRadius: 26,
                    padding: const EdgeInsets.all(18),
                    borderColor:
                        _highlightMountainRequired ? colors.warning : null,
                    backgroundColor: _highlightMountainRequired
                        ? colors.warning.withValues(
                            alpha: prism.isDark ? 0.14 : 0.08,
                          )
                        : null,
                    semanticLabel: 'Pilih gunung yang ingin didaki',
                    onTap: _pickMountainSheet,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                '1 · GUNUNG & JALUR',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.0,
                                  color: prism.textSecondary,
                                ),
                              ),
                            ),
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: prism.cardBorderSubtle.withValues(
                                    alpha: prism.isDark ? 0.35 : 0.25,
                                  ),
                                ),
                              ),
                              child: Center(
                                child: Icon(
                                  LucideIcons.chevronRight,
                                  size: 16,
                                  color: prism.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Pilih gunung yang ingin didaki',
                          style: TextStyle(
                            fontSize: 19,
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
                  )
                else
                  HiqeoGradientCard(
                    key: const ValueKey('siap-naik-pick-mountain'),
                    palette: HiqeoMeshPaletteId.periwinkleCrest,
                    borderRadius: 26,
                    padding: const EdgeInsets.all(18),
                    semanticLabel:
                        '${_selectedMountain!.name}, ${_selectedTrail?.name ?? ''}, ${_selectedMountain!.elevationM} mdpl',
                    onTap: _pickMountainSheet,
                    child: Builder(
                      builder: (cardCtx) {
                        final fg = HiqeoGradientCard.foregroundFor(cardCtx);
                        final fgSub =
                            HiqeoGradientCard.secondaryForegroundFor(cardCtx);
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Expanded(
                                  child: Text(
                                    '1 · GUNUNG & JALUR',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 1.0,
                                      color: fgSub,
                                    ),
                                  ),
                                ),
                                Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: HiqeoGradientCard.chipFillFor(cardCtx),
                                    border: Border.all(
                                      color: HiqeoGradientCard.chipBorderFor(
                                        cardCtx,
                                      ),
                                    ),
                                  ),
                                  child: Center(
                                    child: Icon(
                                      LucideIcons.chevronRight,
                                      size: 16,
                                      color: fg,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: <Widget>[
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      Text(
                                        _selectedMountain!.name,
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
                                            ? '${_selectedTrail!.name} · ${_selectedMountain!.province}'
                                            : _selectedMountain!.province,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: fgSub,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                DotMatrixText(
                                  '${_selectedMountain!.elevationM}',
                                  dotSize: 2.9,
                                  dotGap: 0.9,
                                  letterSpacing: 2.5,
                                  color: fg,
                                ),
                              ],
                            ),
                          ],
                        );
                      },
                    ),
                  ),

                if (_highlightMountainRequired &&
                    _selectedMountain == null) ...<Widget>[
                  const SizedBox(height: 8),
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

                if (_selectedMountain != null) ...<Widget>[
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: _PrepQuickActionButton(
                          key: const ValueKey('siap-naik-cuaca'),
                          icon: LucideIcons.cloud,
                          label: 'Cuaca rute',
                          onTap: () {
                            final routeCtx = _buildSelectedRouteContext();
                            openPlusWeather(
                              context,
                              routeCtx.name,
                              route: routeCtx,
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _PrepQuickActionButton(
                          key: const ValueKey('siap-naik-estimasi'),
                          icon: LucideIcons.clock,
                          label: 'Estimasi',
                          onTap: () => openPlusEstimate(
                            context,
                            _buildSelectedRouteContext(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],

                const SizedBox(height: 14),

                // BAGIAN 2: PACKING LIST (2 TAHAP)
                _SectionCard(
                  stepNumber: '2',
                  title: 'Daftar perlengkapan',
                  subtitle: _packing.stage1Done
                      ? 'Tahap 2: Ceklis ulang barang yang sudah masuk tas'
                      : 'Tahap 1: Pilih barang yang akan dibawa (termasuk gunung tinggi / bersalju)',
                  trailing: _packing.stage1Done
                      ? TextButton(
                          key: const ValueKey('packing-edit-stage1'),
                          onPressed: _packing.editStage1,
                          child: const Text('Ubah daftar'),
                        )
                      : (_packing.selectedIds.isNotEmpty
                          ? TextButton(
                              onPressed: _packing.clearAll,
                              child: Text(
                                'Reset',
                                style: TextStyle(color: prism.textSecondary),
                              ),
                            )
                          : null),
                  child: _packing.stage1Done
                      ? _buildPackingStage2(colors)
                      : _buildPackingStage1(colors),
                ),

                const SizedBox(height: 20),

                SwipeToStartSlider(
                  key: const ValueKey('siap-naik-mulai'),
                  label: _starting
                      ? 'Memulai pendakian...'
                      : 'Geser untuk mulai pendakian',
                  enabled: !_starting,
                  onCompleted: () => unawaited(_onStartHike()),
                ),
              ],
            ),
      ),
    );
  }

  Widget _buildPackingStage1(HiqeoColors colors) {
    final categories = _packingCategories;
    final items = _filteredCatalog;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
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
                  filled: true,
                  fillColor: colors.surface,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: colors.hairline),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: colors.hairline),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 44,
              child: FilledButton(
                key: const ValueKey('packing-custom-add'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                onPressed: () {
                  unawaited(HapticFeedback.selectionClick());
                  _addCustomItem();
                },
                child: const Icon(LucideIcons.plus, size: 18),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 44,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.zero,
            itemCount: categories.length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (_, idx) {
              final cat = categories[idx];
              final selected = cat == _packingCategory;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  unawaited(HapticFeedback.selectionClick());
                  setState(() => _packingCategory = cat);
                },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: 44,
                    minHeight: 44,
                  ),
                  child: Center(
                    child: Container(
                      height: 34,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: selected ? colors.primary : colors.surface,
                        borderRadius: BorderRadius.circular(17),
                        border: Border.all(
                          color: selected ? colors.primary : colors.hairline,
                        ),
                      ),
                      child: Text(
                        cat,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color:
                              selected ? colors.onPrimary : colors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 270),
          child: Material(
            color: colors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: colors.hairline),
            ),
            clipBehavior: Clip.antiAlias,
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              removeBottom: true,
              child: ListView.separated(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: items.length,
                separatorBuilder: (_, __) => Divider(
                  height: 1,
                  color: colors.hairline.withValues(alpha: 0.6),
                ),
                itemBuilder: (_, idx) {
                  final item = items[idx];
                  final checked = _packing.selectedIds.contains(item.id);
                  return CheckboxListTile(
                    key: ValueKey('packing-s1-${item.id}'),
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: checked,
                    onChanged: (_) =>
                        unawaited(_packing.toggleSelectItem(item.id)),
                    title: Text(
                      item.name,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: colors.textPrimary,
                        fontWeight: checked ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                    subtitle: Text(
                      item.category,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.textSecondary,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                '${_packing.selectedIds.length} barang dipilih',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.textSecondary,
                ),
              ),
            ),
            FilledButton(
              key: const ValueKey('packing-stage1-done'),
              onPressed: _packing.selectedIds.isEmpty
                  ? null
                  : () => unawaited(_packing.finishStage1()),
              child: const Text('Selesai'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPackingStage2(HiqeoColors colors) {
    final selected = _packing.selectedItems;
    final packedCount = _packing.packedIds.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                '$packedCount / ${selected.length} barang sudah diceklis masuk tas',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: _packing.allPacked
                      ? colors.successText
                      : colors.textPrimary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: selected.isEmpty ? 0 : packedCount / selected.length,
            minHeight: 7,
            backgroundColor: colors.hairline,
            color: colors.primary,
          ),
        ),
        const SizedBox(height: 10),
        Material(
          color: colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: colors.hairline),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: <Widget>[
              for (var i = 0; i < selected.length; i++) ...<Widget>[
                if (i > 0)
                  Divider(
                    height: 1,
                    color: colors.hairline.withValues(alpha: 0.6),
                  ),
                CheckboxListTile(
                  key: ValueKey('packing-s2-${selected[i].id}'),
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _packing.packedIds.contains(selected[i].id),
                  onChanged: (_) =>
                      unawaited(_packing.togglePackedItem(selected[i].id)),
                  title: Text(
                    selected[i].name,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: colors.textPrimary,
                      decoration: _packing.packedIds.contains(selected[i].id)
                          ? TextDecoration.lineThrough
                          : null,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Pastikan seluruh barang di atas sudah diceklis sebelum menggeser '
          'mulai pendakian.',
          style: TextStyle(fontSize: 12, color: colors.textSecondary),
        ),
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

class _PrepQuickActionButton extends StatelessWidget {
  const _PrepQuickActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: HiqeoTelemetrySurface(
        borderRadius: 18,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        semanticLabel: label,
        onTap: onTap,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(icon, size: 17, color: prism.textPrimary),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: prism.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.stepNumber,
    required this.title,
    required this.subtitle,
    required this.child,
    this.trailing,
  });

  final String stepNumber;
  final String title;
  final String subtitle;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    return HiqeoTelemetrySurface(
      borderRadius: 24,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: prism.ctaBackground,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  stepNumber,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: prism.ctaForeground,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: prism.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: prism.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}
