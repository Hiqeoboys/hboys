import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../design/background/app_background.dart';
import '../../../design/layout.dart';
import '../data/mountain_catalog_repository.dart';
import '../data/mountain_trail_guide_repository.dart';
import '../domain/mountain_pack.dart';
import 'mountain_detail_page.dart';

/// Halaman daftar gunung (akar tab Peta) dengan gaya Prism Alpine Frost / Obsidian.
class MountainListPage extends StatefulWidget {
  const MountainListPage({
    super.key,
    this.repository,
    this.trailGuideRepository,
    this.onOpenMountain,
    this.initialFilter,
  });

  final MountainCatalogRepository? repository;
  final MountainTrailGuideRepository? trailGuideRepository;
  final void Function(MountainPack pack)? onOpenMountain;
  final String? initialFilter;

  @override
  State<MountainListPage> createState() => _MountainListPageState();
}

class _MountainListPageState extends State<MountainListPage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  late final MountainCatalogRepository _repository;
  late final MountainTrailGuideRepository _guideRepository;
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  String _searchQuery = '';
  String _selectedProvince = 'Semua';
  bool _isOnline = true;

  @override
  void initState() {
    super.initState();
    _selectedProvince = _normalizeProvinceFilter(widget.initialFilter);
    _repository = widget.repository ?? MountainCatalogRepository.instance;
    _guideRepository =
        widget.trailGuideRepository ?? MountainTrailGuideRepository.instance;
    _repository.addListener(_onRepoChanged);
    _searchController.addListener(_onSearchChanged);
    unawaited(_initData());
  }

  @override
  void didUpdateWidget(MountainListPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialFilter != oldWidget.initialFilter) {
      final normalized = _normalizeProvinceFilter(widget.initialFilter);
      if (normalized != _selectedProvince) {
        setState(() => _selectedProvince = normalized);
      }
    }
  }

  static String _normalizeProvinceFilter(String? raw) {
    if (raw == null || raw.trim().isEmpty) return 'Semua';
    final lower = raw.trim().toLowerCase();
    if (lower == 'semua' || lower == 'terunduh' || lower == 'offline') {
      return 'Semua';
    }
    return raw.trim();
  }

  Future<void> _initData() async {
    final online = await _repository.isOnline();
    if (mounted) setState(() => _isOnline = online);
    if (online) {
      unawaited(_guideRepository.syncDelta());
    }
    await _repository.loadPacks();
  }

  void _onRepoChanged() {
    if (!mounted) return;
    setState(() {});
  }

  void _onSearchChanged() {
    final text = _searchController.text.trim();
    if (text != _searchQuery) {
      setState(() => _searchQuery = text);
    }
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    _scrollController.dispose();
    _repository.removeListener(_onRepoChanged);
    super.dispose();
  }

  void _openDetail(MountainPack pack) {
    unawaited(HapticFeedback.selectionClick());
    if (widget.onOpenMountain != null) {
      widget.onOpenMountain!(pack);
      return;
    }
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      unawaited(router.push('/peta/detail', extra: pack));
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MountainDetailPage(
          pack: pack,
          repository: _repository,
        ),
      ),
    );
  }

  List<String> _extractProvinces(List<MountainPack> packs) {
    final set = <String>{};
    for (final p in packs) {
      final province = p.province.trim();
      if (province.isNotEmpty) set.add(province);
    }
    final list = set.toList()..sort();
    return list;
  }

  List<MountainPack> _filterPacks(
    List<MountainPack> packs,
    List<String> validProvinces,
  ) {
    final activeProvince = _selectedProvince == 'Semua' ||
            validProvinces.contains(_selectedProvince)
        ? _selectedProvince
        : 'Semua';
    return packs.where((pack) {
      if (activeProvince != 'Semua' && pack.province != activeProvince) {
        return false;
      }
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final matchName = pack.name.toLowerCase().contains(q);
        final matchProv = pack.province.toLowerCase().contains(q);
        final matchTrail = pack.package.trails.any(
          (t) => t.name.toLowerCase().contains(q),
        );
        if (!matchName && !matchProv && !matchTrail) return false;
      }
      return true;
    }).toList();
  }

  String _distanceLabelForPack(MountainPack pack) {
    if (pack.package.trails.isEmpty) return '${pack.sizeMb} MB';
    final distM = pack.package.trails.first.effectiveDistanceM;
    if (distM <= 0) return '${pack.sizeMb} MB';
    final km = distM / 1000.0;
    return '${km.toStringAsFixed(1).replaceAll('.', ',')} km';
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);
    final hasBackdrop = AppBackgroundScope.maybeOf(context) != null;
    final safeTop = MediaQuery.paddingOf(context).top;
    final bottomInset = AppLayout.bottomInset(context);

    final allPacks = _repository.packs;
    final provinces = _extractProvinces(allPacks);
    final filterChips = <String>['Semua', ...provinces];
    final effectiveSelected =
        filterChips.contains(_selectedProvince) ? _selectedProvince : 'Semua';
    final filtered = _filterPacks(allPacks, provinces);

    final Widget scrollBody = RefreshIndicator(
      onRefresh: () async {
        final online = await _repository.isOnline();
        if (mounted) setState(() => _isOnline = online);
        await Future.wait<void>(<Future<void>>[
          _repository.loadPacks(forceRefresh: true),
          if (online) _guideRepository.syncDelta(force: true),
        ]);
      },
      child: CustomScrollView(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: <Widget>[
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, safeTop + 14, 20, 14),
              child: Text(
                'Peta Gunung',
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                  color: prism.textPrimary,
                ),
              ),
            ),
          ),

          // Bilah Pencarian
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: HiqeoTelemetrySurface(
                borderRadius: 999,
                padding: EdgeInsets.only(
                  left: 16,
                  right: _searchQuery.isNotEmpty ? 4 : 16,
                  top: 4,
                  bottom: 4,
                ),
                child: SizedBox(
                  height: 40,
                  child: Row(
                    children: <Widget>[
                      Icon(
                        LucideIcons.search,
                        size: 18,
                        color: prism.textSecondary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          key: const ValueKey<String>('mountain-search-input'),
                          controller: _searchController,
                          maxLength: 80,
                          style: TextStyle(
                            fontSize: 14.5,
                            color: prism.textPrimary,
                          ),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            counterText: '',
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                            hintText: 'Cari gunung atau provinsi...',
                            hintStyle: TextStyle(
                              fontSize: 14.5,
                              color: prism.textSecondary,
                            ),
                          ),
                        ),
                      ),
                      if (_searchQuery.isNotEmpty)
                        Semantics(
                          button: true,
                          label: 'Hapus pencarian',
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              unawaited(HapticFeedback.selectionClick());
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                            child: SizedBox(
                              width: 40,
                              height: 40,
                              child: Center(
                                child: Icon(
                                  LucideIcons.x,
                                  size: 17,
                                  color: prism.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          const SliverToBoxAdapter(child: SizedBox(height: 14)),

          // Chip Filter Provinsi Saja
          SliverToBoxAdapter(
            child: SizedBox(
              height: 44,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: filterChips.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final chip = filterChips[index];
                  final active = chip == effectiveSelected;
                  return Semantics(
                    button: true,
                    selected: active,
                    label: 'Filter $chip',
                    child: Material(
                      color: active ? prism.ctaBackground : prism.cardSurface,
                      shape: StadiumBorder(
                        side: BorderSide(
                          color: active
                              ? prism.ctaBackground
                              : prism.cardBorderSubtle,
                          width: 1.0,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        key: ValueKey<String>('mountain-filter-$chip'),
                        customBorder: const StadiumBorder(),
                        onTap: () {
                          unawaited(HapticFeedback.selectionClick());
                          setState(() => _selectedProvince = chip);
                        },
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minWidth: 44,
                            minHeight: 44,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Center(
                              widthFactor: 1.0,
                              child: Text(
                                chip,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: active
                                      ? prism.ctaForeground
                                      : prism.textPrimary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),

          if (!_isOnline)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                child: HiqeoTelemetrySurface(
                  borderRadius: 16,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    children: <Widget>[
                      Icon(
                        LucideIcons.wifiOff,
                        size: 16,
                        color: prism.crimson,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Mode offline: hanya gunung terunduh yang bisa dibuka',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: prism.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          if (_repository.isLoading && allPacks.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _SkeletonCard(prism: prism),
                  ),
                  childCount: 4,
                ),
              ),
            )
          else if (_repository.error != null && allPacks.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  children: <Widget>[
                    Icon(
                      LucideIcons.wifiOff,
                      size: 40,
                      color: prism.textSecondary,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Daftar gunung tidak bisa dimuat',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: prism.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: prism.ctaBackground,
                        foregroundColor: prism.ctaForeground,
                      ),
                      onPressed: () =>
                          _repository.loadPacks(forceRefresh: true),
                      child: const Text('Coba lagi'),
                    ),
                  ],
                ),
              ),
            )
          else if (filtered.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(28, 42, 28, 28),
                child: Column(
                  children: <Widget>[
                    Icon(
                      _searchQuery.isNotEmpty
                          ? LucideIcons.search
                          : LucideIcons.mountain,
                      size: 38,
                      color: prism.textSecondary,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _searchQuery.isNotEmpty
                          ? 'Tidak ada gunung yang cocok'
                          : effectiveSelected == 'Semua'
                              ? 'Belum ada data gunung tersedia'
                              : 'Belum ada gunung di $effectiveSelected',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: prism.textPrimary,
                      ),
                    ),
                    if (_searchQuery.isNotEmpty ||
                        effectiveSelected != 'Semua') ...<Widget>[
                      const SizedBox(height: 14),
                      OutlinedButton(
                        onPressed: () {
                          _searchController.clear();
                          setState(() {
                            _searchQuery = '';
                            _selectedProvince = 'Semua';
                          });
                        },
                        child: Text(
                          _searchQuery.isNotEmpty
                              ? 'Hapus pencarian'
                              : 'Tampilkan semua',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final pack = filtered[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _MountainPrismCard(
                        key: ValueKey<String>('mountain-card-${pack.id}'),
                        pack: pack,
                        distanceLabel: _distanceLabelForPack(pack),
                        prism: prism,
                        onTap: () => _openDetail(pack),
                      ),
                    );
                  },
                  childCount: filtered.length,
                ),
              ),
            ),

          SliverToBoxAdapter(
            child: SizedBox(height: bottomInset + 20),
          ),
        ],
      ),
    );

    return Scaffold(
      extendBody: true,
      extendBodyBehindAppBar: true,
      backgroundColor: hasBackdrop ? Colors.transparent : prism.canvasColor,
      body: hasBackdrop
          ? scrollBody
          : Stack(
              fit: StackFit.expand,
              children: <Widget>[
                const Positioned.fill(child: HiqeoMicroDotGrid()),
                scrollBody,
              ],
            ),
    );
  }
}

class _MountainPrismCard extends StatelessWidget {
  const _MountainPrismCard({
    super.key,
    required this.pack,
    required this.distanceLabel,
    required this.prism,
    required this.onTap,
  });

  final MountainPack pack;
  final String distanceLabel;
  final HiqeoPrismTheme prism;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final offlineBg =
        prism.isDark ? const Color(0xFF0F2F28) : const Color(0xFFDCFCE7);
    final offlineFg =
        prism.isDark ? const Color(0xFF6EE7B7) : const Color(0xFF065F46);
    final chevronBg = prism.isDark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFFF1F5F9);

    return HiqeoTelemetrySurface(
      borderRadius: 24,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      semanticLabel: '${pack.name}, ${pack.province}, ${pack.trailCount} jalur',
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        pack.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 17.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                          color: prism.textPrimary,
                        ),
                      ),
                    ),
                    if (pack.isDownloaded ||
                        pack.isUpdateAvailable) ...<Widget>[
                      const SizedBox(width: 8),
                      Container(
                        key: ValueKey<String>(
                            'mountain-offline-pill-${pack.id}'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: offlineBg,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'Offline',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: offlineFg,
                          ),
                        ),
                      ),
                    ] else if (pack.isDownloading) ...<Widget>[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: prism.accentTeal.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${(pack.progress * 100).round()}%',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: prism.accentTeal,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${pack.province} · ${pack.trailCount} jalur',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: prism.textSecondary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${pack.formattedElevation} · $distanceLabel',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: prism.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: chevronBg,
              shape: BoxShape.circle,
              border: Border.all(color: prism.cardBorderSubtle),
            ),
            child: Center(
              child: Icon(
                LucideIcons.chevronRight,
                size: 18,
                color: prism.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard({required this.prism});

  final HiqeoPrismTheme prism;

  @override
  Widget build(BuildContext context) {
    final barColor = prism.isDark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFFE2E8F0);
    return HiqeoTelemetrySurface(
      borderRadius: 24,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  height: 16,
                  width: 150,
                  decoration: BoxDecoration(
                    color: barColor,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  height: 12,
                  width: 190,
                  decoration: BoxDecoration(
                    color: barColor,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  height: 12,
                  width: 110,
                  decoration: BoxDecoration(
                    color: barColor,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ],
            ),
          ),
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: barColor,
              shape: BoxShape.circle,
            ),
          ),
        ],
      ),
    );
  }
}
