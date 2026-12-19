import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/ui/prism/prism.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/hiqeo_button.dart';
import '../../../design/widgets/line_icons.dart';
import '../../../infrastructure/auth/active_account_scope.dart';
import '../../../infrastructure/database/app_database.dart';
import '../../../infrastructure/database/database_connection.dart';
import '../../../infrastructure/database/repositories/drift_tracking_repository.dart';
import '../../analytics/domain/sport_science_analytics.dart';
import '../../analytics/presentation/widgets/sport_science_charts.dart';
import '../../profile/application/body_metrics_store.dart';
import '../../profile/domain/profile_summary.dart';
import '../../tracking/domain/track_point.dart';
import '../../tracking/domain/tracking_repository.dart';
import '../../trails/data/gpx_loader.dart';
import '../../trails/domain/track_route.dart';
import '../domain/hike_analytics.dart';
import '../domain/plus_format.dart';
import '../domain/trail_segment_comparison.dart';
import 'widgets/plus_widgets.dart';

enum _AnalyticsNoteModule {
  acwr,
  fatigue,
  eccentric,
  slope,
  vam,
  cadence,
  paceZones,
}

/// D4 Analitik Lanjutan (Open Canvas, 2-Column Editorial Grid, dukungan Jogging).
///
/// Semua angka berasal dari sesi selesai dan titik GPS di perangkat.
class AdvancedAnalyticsPage extends StatefulWidget {
  const AdvancedAnalyticsPage({
    super.key,
    this.repository,
    this.nowLocal,
  });

  final TrackingRepository? repository;
  final DateTime? nowLocal;

  @override
  State<AdvancedAnalyticsPage> createState() => _AdvancedAnalyticsPageState();
}

class _AdvancedAnalyticsPageState extends State<AdvancedAnalyticsPage> {
  AppDatabase? _database;
  bool _loading = true;
  String? _error;
  List<HikeSample> _samples = const <HikeSample>[];
  PlusAnalyticsRange _range = PlusAnalyticsRange.recent;
  PlusAnalyticsActivityFilter _activity = PlusAnalyticsActivityFilter.all;
  _AnalyticsNoteModule _selectedModule = _AnalyticsNoteModule.acwr;
  final Map<String, List<TrackWaypoint>> _waypointCache =
      <String, List<TrackWaypoint>>{};

  @override
  void initState() {
    super.initState();
    ActiveAccountScope.activeUserId.addListener(_onAccountChanged);
    unawaited(_load());
  }

  @override
  void dispose() {
    ActiveAccountScope.activeUserId.removeListener(_onAccountChanged);
    final database = _database;
    if (database != null) {
      DriftTrackingRepository.unregisterDatabase(database);
      unawaited(database.close());
    }
    super.dispose();
  }

  void _onAccountChanged() {
    if (!mounted) return;
    setState(() {
      _samples = const <HikeSample>[];
      _loading = true;
      _error = null;
    });
    unawaited(_load());
  }

  Future<TrackingRepository?> _openRepository() async {
    final injected = widget.repository;
    if (injected != null) return injected;
    final existing = _database;
    if (existing != null) return DriftTrackingRepository(existing);
    try {
      final file = await defaultAppDatabaseFile();
      final database = openAppDatabase(file);
      if (!mounted) {
        await database.close();
        return null;
      }
      _database = database;
      return DriftTrackingRepository(database);
    } catch (_) {
      return null;
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final repository = await _openRepository();
    if (!mounted) return;
    if (repository == null) {
      setState(() {
        _loading = false;
        _error = 'Data aktivitas lokal belum dapat dibuka.';
      });
      return;
    }
    try {
      final sessions = await repository.watchSessions().first;
      final completed = sessions.where(isMeaningfulCompletedSession).toList()
        ..sort((a, b) => b.startedAtUtc.compareTo(a.startedAtUtc));
      final samples = <HikeSample>[];
      for (final session in completed) {
        List<TrackPoint> points = const <TrackPoint>[];
        try {
          points = await repository.points(session.id);
        } catch (_) {
          points = const <TrackPoint>[];
        }
        samples.add(HikeSample(session: session, points: points));
      }
      if (!mounted) return;
      setState(() {
        _samples = samples;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Riwayat aktivitas belum dapat dibaca.';
      });
    }
  }

  List<HikeSample> _activityScopedSamples() {
    return switch (_activity) {
      PlusAnalyticsActivityFilter.all => _samples,
      PlusAnalyticsActivityFilter.hiking =>
        _samples.where((s) => !s.session.isJogging).toList(growable: false),
      PlusAnalyticsActivityFilter.jogging =>
        _samples.where((s) => s.session.isJogging).toList(growable: false),
    };
  }

  List<HikeSample> _filtered(List<HikeSample> scoped, PlusAnalyticsRange range) {
    switch (range) {
      case PlusAnalyticsRange.recent:
        return scoped.take(5).toList();
      case PlusAnalyticsRange.year:
        final year = (widget.nowLocal ?? DateTime.now()).year;
        return scoped
            .where(
              (sample) => sample.session.startedAtUtc.toLocal().year == year,
            )
            .toList();
      case PlusAnalyticsRange.all:
        return scoped;
    }
  }

  void _openModuleNote(
    _AnalyticsNoteModule module,
    HikeAnalytics analytics,
    CrossSessionSportScienceReport sportScience,
  ) {
    if (_selectedModule != module) {
      setState(() => _selectedModule = module);
    }
    final note = _resolveModuleNote(module, analytics, sportScience);
    unawaited(_showModuleNoteSheet(title: note.title, body: note.body));
  }

  Future<void> _showModuleNoteSheet({
    required String title,
    required String body,
  }) async {
    final prism = HiqeoPrismTheme.of(context);
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: prism.canvasColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetCtx) {
        final safeBottom = MediaQuery.paddingOf(sheetCtx).bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(22, 12, 22, 20 + safeBottom),
          child: Column(
            key: const ValueKey<String>('analytics-module-note-sheet'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.textSecondary.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: <Widget>[
                  Icon(
                    LucideIcons.bookOpen,
                    size: 14,
                    color: colors.textSecondary,
                  ),
                  const SizedBox(width: 7),
                  Text(
                    'CATATAN MODUL',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.0,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.25,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                body,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.textSecondary,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 20),
              HiqeoButton(
                label: 'Mengerti',
                variant: HiqeoButtonVariant.secondary,
                onPressed: () => Navigator.of(sheetCtx).maybePop(),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showSegmentComparisonSheet() async {
    final hikingOnly =
        _samples.where((s) => !s.session.isJogging).toList(growable: false);
    final baseGroups = TrailSegmentComparisonBuilder.buildGroups(hikingOnly);
    for (final g in baseGroups) {
      final path = g.gpxAssetPath;
      if (path == null || path.isEmpty) continue;
      if (_waypointCache.containsKey(g.routeKey)) continue;
      try {
        final route = await GpxLoader.loadAsset(path);
        _waypointCache[g.routeKey] = route.waypoints;
      } catch (_) {
        _waypointCache[g.routeKey] = const <TrackWaypoint>[];
      }
    }
    if (!mounted) return;
    final groups = TrailSegmentComparisonBuilder.buildGroups(
      hikingOnly,
      waypointsByRouteKey: _waypointCache,
    );
    final prism = HiqeoPrismTheme.of(context);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: prism.canvasColor,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) {
        return _SegmentComparisonSheet(
          groups: groups,
          waypointsByRouteKey: _waypointCache,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = HiqeoColors.of(context);
    final scoped = _activityScopedSamples();
    final rangeSamples = _filtered(scoped, _range);
    final analytics = HikeAnalytics.build(
      rangeSamples,
      heightCm: BodyMetricsStore.instance.effectiveHeightCm,
    );

    return PlusScrollPage(
      topBar: PlusTopBar(
        title: 'Analitik lanjutan',
        subtitle: 'Dari sesi selesai di HP ini',
        onBack: () => Navigator.of(context).maybePop(),
      ),
      children: <Widget>[
        _RangeTabs(
          selected: _range,
          onChanged: (range) {
            unawaited(HapticFeedback.selectionClick());
            setState(() => _range = range);
          },
        ),
        const SizedBox(height: 12),
        _ActivityFilterStrip(
          selected: _activity,
          onChanged: (next) {
            unawaited(HapticFeedback.selectionClick());
            setState(() {
              _activity = next;
              if (next == PlusAnalyticsActivityFilter.jogging &&
                  (_selectedModule == _AnalyticsNoteModule.eccentric ||
                      _selectedModule == _AnalyticsNoteModule.vam)) {
                _selectedModule = _AnalyticsNoteModule.cadence;
              } else if (next != PlusAnalyticsActivityFilter.jogging &&
                  (_selectedModule == _AnalyticsNoteModule.cadence ||
                      _selectedModule == _AnalyticsNoteModule.paceZones)) {
                _selectedModule = _AnalyticsNoteModule.acwr;
              }
            });
          },
        ),
        const SizedBox(height: 8),
        Text(
          '${_range.description} · ${_activity.label}',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(height: HiqeoSpacing.lg),
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: HiqeoSpacing.xxl),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_error != null)
          PlusEmptyState(
            icon: HiqeoIcons.warning,
            title: 'Analitik belum bisa dibuka',
            message: _error!,
            action: HiqeoButton(
              label: 'Coba lagi',
              variant: HiqeoButtonVariant.secondary,
              onPressed: _load,
            ),
          )
        else
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeIn,
            child: KeyedSubtree(
              key: ValueKey<String>('${_range.name}_${_activity.name}'),
              child: _rangeContent(
                scoped,
                rangeSamples,
                analytics,
                theme,
                colors,
              ),
            ),
          ),
        const HiqeoOpenCanvasDivider(verticalSpacing: 22),
        const SportScienceDisclaimerBanner(),
      ],
    );
  }

  ({String title, String body}) _resolveModuleNote(
    _AnalyticsNoteModule module,
    HikeAnalytics analytics,
    CrossSessionSportScienceReport sportScience,
  ) {
    return switch (module) {
      _AnalyticsNoteModule.acwr => (
          title: 'ACWR (7 hr vs 28 hr)',
          body: sportScience.acwr.explanation,
        ),
      _AnalyticsNoteModule.fatigue => (
          title: 'Indeks Penurunan Ritme (Fatigue Drift GAP)',
          body: sportScience.fatigueDrift.guidance,
        ),
      _AnalyticsNoteModule.eccentric => (
          title: 'Beban Turun Jalur (Eksentrik)',
          body: sportScience.eccentricDownhill.guidance,
        ),
      _AnalyticsNoteModule.slope => (
          title: 'Pace per Kemiringan',
          body:
              'Dihitung dari segmen GPS yang punya data ketinggian. Jeda berhenti di atas 60 detik dikeluarkan agar pace tidak terlihat lambat.',
        ),
      _AnalyticsNoteModule.vam => (
          title: 'Kecepatan Vertikal (VAM) & Zona Ketinggian',
          body: sportScience.altitudeVam.vamNote,
        ),
      _AnalyticsNoteModule.cadence => (
          title: 'Langkah & Kadens Jogging (spm)',
          body: analytics.jogging.usedStepEstimate
              ? 'Sebagian sesi tidak memiliki data pedometer sehingga langkah diperkirakan dari jarak, kemiringan, dan tinggi badan. Kadens (langkah/menit) membantu menjaga efisiensi ritme lari.'
              : 'Dihitung langsung dari sensor langkah perangkat dan waktu bergerak. Kadens stabil mengurangi hentakan berlebih pada lutut.',
        ),
      _AnalyticsNoteModule.paceZones => (
          title: 'Zona Pace Jogging',
          body:
              'Memecah durasi lari menjadi tiga rentang ritme (Santai >7:00/km, Sedang 5:30-7:00/km, Cepat <5:30/km) untuk menyeimbangkan porsi latihan aerobik dan tempo.',
        ),
    };
  }

  Widget _rangeContent(
    List<HikeSample> scopedSamples,
    List<HikeSample> rangeSamples,
    HikeAnalytics analytics,
    ThemeData theme,
    HiqeoColors colors,
  ) {
    final isJoggingMode = _activity == PlusAnalyticsActivityFilter.jogging;
    if (analytics.isEmpty) {
      return PlusEmptyState(
        icon: HiqeoIcons.activity,
        title: isJoggingMode
            ? 'Belum ada sesi jogging'
            : 'Belum ada aktivitas tercatat',
        message: isJoggingMode
            ? 'Selesaikan minimal satu sesi jogging agar metrik langkah, kadens spm, dan zona pace terisi.'
            : 'Analitik terisi setelah ada sesi selesai yang tersimpan di HP ini.',
        action: HiqeoButton(
          label: isJoggingMode ? 'Mulai jogging' : 'Mulai aktivitas',
          variant: HiqeoButtonVariant.secondary,
          onPressed: () => context.go('/lacak'),
        ),
      );
    }

    final sportScience = CrossSessionSportScienceReport.build(
      allSamples: scopedSamples,
      rangeSamples: rangeSamples,
      nowLocal: widget.nowLocal,
    );
    final availableModules = isJoggingMode
        ? const <_AnalyticsNoteModule>[
            _AnalyticsNoteModule.acwr,
            _AnalyticsNoteModule.fatigue,
            _AnalyticsNoteModule.cadence,
            _AnalyticsNoteModule.paceZones,
            _AnalyticsNoteModule.slope,
          ]
        : const <_AnalyticsNoteModule>[
            _AnalyticsNoteModule.acwr,
            _AnalyticsNoteModule.fatigue,
            _AnalyticsNoteModule.eccentric,
            _AnalyticsNoteModule.slope,
            _AnalyticsNoteModule.vam,
          ];
    final activeModule = availableModules.contains(_selectedModule)
        ? _selectedModule
        : availableModules.first;
    final activeNote = _resolveModuleNote(activeModule, analytics, sportScience);
    final hasHikingSamples = _samples.any((s) => !s.session.isJogging);

    final heroSessionLabel = switch (_activity) {
      PlusAnalyticsActivityFilter.all => '${analytics.sampleCount} sesi aktivitas',
      PlusAnalyticsActivityFilter.hiking => '${analytics.sampleCount} pendakian',
      PlusAnalyticsActivityFilter.jogging =>
        '${analytics.sampleCount} sesi jogging',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Hero Gradien Dot-Matrix
        HiqeoGradientCard(
          key: const ValueKey<String>('analytics-summary-hero'),
          palette: HiqeoMeshPaletteId.veridianLagoon,
          borderRadius: 26,
          padding: const EdgeInsets.all(20),
          child: Builder(
            builder: (cardCtx) {
              final fg = HiqeoGradientCard.foregroundFor(cardCtx);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    heroSessionLabel,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: fg,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: HiqeoSpacing.md),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: _AnalyticsHeroMetric(
                          valueDigits:
                              (analytics.distanceM / 1000).toStringAsFixed(1),
                          unit: 'km',
                          label: 'Jarak',
                          semanticValue: formatKm(analytics.distanceM),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: isJoggingMode
                            ? _AnalyticsHeroMetric(
                                valueDigits: analytics.jogging.cadenceSpm == null
                                    ? '--'
                                    : '${analytics.jogging.cadenceSpm!.round()}',
                                unit: 'spm',
                                label: 'Kadens',
                                semanticValue:
                                    analytics.jogging.cadenceSpm == null
                                        ? 'Belum ada'
                                        : '${analytics.jogging.cadenceSpm!.round()} spm',
                              )
                            : _AnalyticsHeroMetric(
                                valueDigits:
                                    '${analytics.elevationGainM.round()}',
                                unit: 'm',
                                label: 'Elevasi naik',
                                semanticValue:
                                    formatMeters(analytics.elevationGainM),
                              ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _AnalyticsHeroMetric(
                          valueDigits: _hhMmDigits(analytics.movingSeconds),
                          unit: 'jam',
                          label: 'Waktu gerak',
                          semanticValue:
                              formatDuration(analytics.movingSeconds),
                        ),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 24),

        // ACWR (7 hr vs 28 hr) - Susun horizontal (ketuk langsung untuk catatan modul)
        AcwrLoadCard(
          report: sportScience.acwr,
          selected: activeModule == _AnalyticsNoteModule.acwr,
          showExplanation: false,
          onTap: () => _openModuleNote(
            _AnalyticsNoteModule.acwr,
            analytics,
            sportScience,
          ),
        ),

        const HiqeoOpenCanvasDivider(verticalSpacing: 26),

        // Baris 2 Kolom #1: Fatigue Drift GAP | Beban Turun (atau Langkah & Kadens saat Jogging)
        IntrinsicHeight(
          key: const ValueKey<String>('analytics-grid-row-1'),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(
                child: FatigueDriftCard(
                  report: sportScience.fatigueDrift,
                  compact: true,
                  selected: activeModule == _AnalyticsNoteModule.fatigue,
                  showExplanation: false,
                  onTap: () => _openModuleNote(
                    _AnalyticsNoteModule.fatigue,
                    analytics,
                    sportScience,
                  ),
                ),
              ),
              VerticalDivider(
                width: 22,
                thickness: 0.75,
                color: colors.hairline,
              ),
              Expanded(
                child: isJoggingMode
                    ? _JoggingCadenceModule(
                        summary: analytics.jogging,
                        selected: activeModule == _AnalyticsNoteModule.cadence,
                        onTap: () => _openModuleNote(
                          _AnalyticsNoteModule.cadence,
                          analytics,
                          sportScience,
                        ),
                      )
                    : EccentricDownhillCard(
                        report: sportScience.eccentricDownhill,
                        compact: true,
                        selected:
                            activeModule == _AnalyticsNoteModule.eccentric,
                        showExplanation: false,
                        onTap: () => _openModuleNote(
                          _AnalyticsNoteModule.eccentric,
                          analytics,
                          sportScience,
                        ),
                      ),
              ),
            ],
          ),
        ),

        const HiqeoOpenCanvasDivider(verticalSpacing: 26),

        // Baris 2 Kolom #2: Pace per Kemiringan | VAM & Zona Ketinggian (atau Zona Pace saat Jogging)
        IntrinsicHeight(
          key: const ValueKey<String>('analytics-grid-row-2'),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(
                child: isJoggingMode
                    ? _JoggingPaceZonesModule(
                        summary: analytics.jogging,
                        selected:
                            activeModule == _AnalyticsNoteModule.paceZones,
                        onTap: () => _openModuleNote(
                          _AnalyticsNoteModule.paceZones,
                          analytics,
                          sportScience,
                        ),
                      )
                    : _SlopePaceModule(
                        slopePaces: analytics.slopePaces,
                        selected: activeModule == _AnalyticsNoteModule.slope,
                        onTap: () => _openModuleNote(
                          _AnalyticsNoteModule.slope,
                          analytics,
                          sportScience,
                        ),
                      ),
              ),
              VerticalDivider(
                width: 22,
                thickness: 0.75,
                color: colors.hairline,
              ),
              Expanded(
                child: isJoggingMode
                    ? _SlopePaceModule(
                        slopePaces: analytics.slopePaces,
                        selected: activeModule == _AnalyticsNoteModule.slope,
                        onTap: () => _openModuleNote(
                          _AnalyticsNoteModule.slope,
                          analytics,
                          sportScience,
                        ),
                      )
                    : AltitudeVamCard(
                        report: sportScience.altitudeVam,
                        fallbackVamMPerHour: analytics.verticalSpeedMPerHour,
                        compact: true,
                        selected: activeModule == _AnalyticsNoteModule.vam,
                        showExplanation: false,
                        onTap: () => _openModuleNote(
                          _AnalyticsNoteModule.vam,
                          analytics,
                          sportScience,
                        ),
                      ),
              ),
            ],
          ),
        ),

        const HiqeoOpenCanvasDivider(verticalSpacing: 26),

        // CATATAN MODUL (tanpa baris tombol modul; ketuk kartu modul di atas)
        _InteractiveModuleNoteBlock(
          key: const ValueKey<String>('analytics-module-notes-block'),
          selected: activeModule,
          title: activeNote.title,
          body: activeNote.body,
        ),

        const HiqeoOpenCanvasDivider(verticalSpacing: 26),

        // REKOR PRIBADI: Strip horizontal 3 kolom (Jarak terjauh, Elevasi terbesar, Durasi bergerak)
        _PersonalRecordsStrip(
          key: const ValueKey<String>('analytics-personal-records-strip'),
          records: analytics.records,
        ),

        if (!isJoggingMode && hasHikingSamples) ...<Widget>[
          const HiqeoOpenCanvasDivider(verticalSpacing: 24),
          Material(
            color: Colors.transparent,
            child: InkWell(
              key: const ValueKey<String>('analytics-segment-compare-btn'),
              borderRadius: BorderRadius.circular(14),
              onTap: _showSegmentComparisonSheet,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 52),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: <Widget>[
                      HiqeoIcon(
                        HiqeoIcons.map,
                        size: 18,
                        color: colors.primary,
                      ),
                      const SizedBox(width: HiqeoSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              'Bandingkan segmen jalur',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: colors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Bandingkan waktu, pace/GAP, elevasi, dan delta per pos',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 12,
                                color: colors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      HiqeoIcon(
                        HiqeoIcons.chevronRight,
                        size: 18,
                        color: colors.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Segmented control kompak (bobot sekunder) untuk filter jenis aktivitas.
class _ActivityFilterStrip extends StatelessWidget {
  const _ActivityFilterStrip({
    required this.selected,
    required this.onChanged,
  });

  final PlusAnalyticsActivityFilter selected;
  final ValueChanged<PlusAnalyticsActivityFilter> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final isDark = colors.brightness == Brightness.dark;
    final trackColor = isDark
        ? Colors.white.withValues(alpha: 0.05)
        : colors.textPrimary.withValues(alpha: 0.05);
    final thumbColor = colors.surface;

    return Container(
      key: const ValueKey<String>('analytics-activity-filter'),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: trackColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.hairline, width: 0.75),
      ),
      child: Row(
        children: <Widget>[
          for (final item in PlusAnalyticsActivityFilter.values)
            Expanded(
              child: Semantics(
                button: true,
                selected: selected == item,
                label: item.label,
                child: Material(
                  color: selected == item ? thumbColor : Colors.transparent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(7.5),
                    side: selected == item
                        ? BorderSide(color: colors.hairline, width: 0.75)
                        : BorderSide.none,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: ValueKey<String>('analytics-activity-${item.name}'),
                    onTap: () => onChanged(item),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 40),
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Text(
                            item.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: selected == item
                                  ? FontWeight.w800
                                  : FontWeight.w500,
                              color: selected == item
                                  ? colors.textPrimary
                                  : colors.textSecondary,
                            ),
                          ),
                        ),
                      ),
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

class _SlopePaceModule extends StatelessWidget {
  const _SlopePaceModule({
    required this.slopePaces,
    required this.selected,
    required this.onTap,
  });

  final List<SlopePace> slopePaces;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      label: 'Pace per kemiringan, ketuk untuk melihat catatan modul',
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          unawaited(HapticFeedback.selectionClick());
          onTap();
        },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (selected)
            Container(
              height: 2,
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: colors.primary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          Text(
            'Pace per kemiringan',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < slopePaces.length; i++) ...<Widget>[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Divider(
                  height: 0.75,
                  thickness: 0.75,
                  color: colors.hairline,
                ),
              ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  slopePaces[i].kind.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 11,
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  slopePaces[i].secondsPerKm == null
                      ? 'Belum cukup'
                      : formatPace(slopePaces[i].secondsPerKm!),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: slopePaces[i].secondsPerKm == null
                        ? colors.textSecondary
                        : colors.textPrimary,
                    fontFeatures: kHiqeoTabularFigures,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
      ),
    );
  }
}

class _JoggingCadenceModule extends StatelessWidget {
  const _JoggingCadenceModule({
    required this.summary,
    required this.selected,
    required this.onTap,
  });

  final JoggingAnalyticsSummary summary;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      label: 'Langkah & Kadens, ketuk untuk melihat catatan modul',
      child: InkWell(
        key: const ValueKey<String>('analytics-jogging-cadence-module'),
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          unawaited(HapticFeedback.selectionClick());
          onTap();
        },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (selected)
            Container(
              height: 2,
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: colors.primary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          Text(
            'Langkah & Kadens',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          if (summary.cadenceSpm == null)
            Text(
              '- spm',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontSize: 22,
                color: colors.textSecondary,
                fontFeatures: kHiqeoTabularFigures,
              ),
            )
          else
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                DotMatrixText(
                  '${summary.cadenceSpm!.round()}',
                  dotSize: 1.9,
                  dotGap: 0.7,
                  letterSpacing: 1.6,
                  color: colors.primary,
                  semanticLabel: '${summary.cadenceSpm!.round()} spm',
                ),
                const SizedBox(width: 4),
                Text(
                  'spm',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.textSecondary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          const SizedBox(height: 10),
          Text(
            'Total langkah',
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 10.5,
              color: colors.textSecondary,
            ),
          ),
          Text(
            groupDigits(summary.totalSteps),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium?.copyWith(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: colors.textPrimary,
              fontFeatures: kHiqeoTabularFigures,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Rata-rata / sesi',
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 10.5,
              color: colors.textSecondary,
            ),
          ),
          Text(
            '${groupDigits(summary.averageStepsPerSession)} langkah',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
              fontFeatures: kHiqeoTabularFigures,
            ),
          ),
        ],
      ),
      ),
    );
  }
}

class _JoggingPaceZonesModule extends StatelessWidget {
  const _JoggingPaceZonesModule({
    required this.summary,
    required this.selected,
    required this.onTap,
  });

  final JoggingAnalyticsSummary summary;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final analytics = HiqeoAnalyticsColors.of(context);
    final theme = Theme.of(context);
    final totalSec = math.max(1, summary.totalZoneSeconds);
    final zoneColors = <Color>[
      analytics.paceEasy,
      analytics.paceModerate,
      analytics.paceFast,
    ];

    return Semantics(
      button: true,
      label: 'Zona pace, ketuk untuk melihat catatan modul',
      child: InkWell(
        key: const ValueKey<String>('analytics-jogging-pace-zones-module'),
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          unawaited(HapticFeedback.selectionClick());
          onTap();
        },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (selected)
            Container(
              height: 2,
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: colors.primary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          Text(
            'Zona pace',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: colors.textPrimary,
            ),
          ),
          if (summary.averagePaceSecPerKm != null) ...<Widget>[
            const SizedBox(height: 3),
            Text(
              'Rata-rata ${formatPace(summary.averagePaceSecPerKm!)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: colors.textSecondary,
                fontFeatures: kHiqeoTabularFigures,
              ),
            ),
          ],
          const SizedBox(height: 12),
          for (var i = 0; i < summary.paceZones.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: 10),
            Builder(
              builder: (_) {
                final z = summary.paceZones[i];
                final frac = summary.hasPaceZones
                    ? (z.seconds / totalSec).clamp(0.0, 1.0)
                    : 0.0;
                final pct = (frac * 100).round();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            '${z.label} (${z.rangeHint})',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 10.5,
                              color: colors.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          '$pct%',
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 10.5,
                            color: colors.textSecondary,
                            fontFeatures: kHiqeoTabularFigures,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: SizedBox(
                        height: 6,
                        child: Stack(
                          fit: StackFit.expand,
                          children: <Widget>[
                            ColoredBox(color: colors.hairline),
                            FractionallySizedBox(
                              alignment: Alignment.centerLeft,
                              widthFactor: frac > 0 ? math.max(0.06, frac) : 0,
                              child: ColoredBox(
                                color: zoneColors[i % zoneColors.length],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
      ),
    );
  }
}

/// Blok Catatan Modul ringkas tepat di atas Rekor Pribadi.
/// Penjelasan tiap modul dibuka langsung saat mengetuk kartu modul di atas.
class _InteractiveModuleNoteBlock extends StatelessWidget {
  const _InteractiveModuleNoteBlock({
    super.key,
    required this.selected,
    required this.title,
    required this.body,
  });

  final _AnalyticsNoteModule selected;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(LucideIcons.bookOpen, size: 14, color: colors.textSecondary),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                'CATATAN MODUL',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.0,
                  color: colors.textSecondary,
                ),
              ),
            ),
            Text(
              'Ketuk modul di atas',
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 11,
                color: colors.textSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 160),
          child: Column(
            key: ValueKey<_AnalyticsNoteModule>(selected),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                body,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.textSecondary,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Strip horizontal 3 kolom Rekor Pribadi tanpa rekor kecepatan.
class _PersonalRecordsStrip extends StatelessWidget {
  const _PersonalRecordsStrip({
    super.key,
    required this.records,
  });

  final List<PersonalRecord> records;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          'Rekor pribadi',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
            color: colors.textPrimary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'Tanpa rekor kecepatan; keselamatan di atas persaingan.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(height: 14),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (var i = 0; i < records.length; i++) ...<Widget>[
                if (i > 0)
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
                        records[i].label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 11,
                          color: colors.textSecondary,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        records[i].value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: colors.textPrimary,
                          fontFeatures: kHiqeoTabularFigures,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        formatDate(records[i].occurredAtUtc),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 10.5,
                          color: colors.textSecondary,
                          fontFeatures: kHiqeoTabularFigures,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Underline tab ramping (hierarki primer) untuk periode analitik.
class _RangeTabs extends StatelessWidget {
  const _RangeTabs({required this.selected, required this.onChanged});

  final PlusAnalyticsRange selected;
  final ValueChanged<PlusAnalyticsRange> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    return Container(
      key: const ValueKey('analytics-range-tabs'),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: colors.hairline, width: 0.75),
        ),
      ),
      child: Row(
        children: <Widget>[
          for (final range in PlusAnalyticsRange.values)
            Expanded(
              child: Semantics(
                button: true,
                selected: selected == range,
                label: range.label,
                child: InkWell(
                  onTap: () => onChanged(range),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: <Widget>[
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 11,
                          ),
                          child: Text(
                            range.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: selected == range
                                  ? FontWeight.w800
                                  : FontWeight.w500,
                              color: selected == range
                                  ? colors.textPrimary
                                  : colors.textSecondary,
                            ),
                          ),
                        ),
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          curve: Curves.easeOutCubic,
                          height: 2,
                          color: selected == range
                              ? colors.primary
                              : Colors.transparent,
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

class _SegmentComparisonSheet extends StatefulWidget {
  const _SegmentComparisonSheet({
    required this.groups,
    required this.waypointsByRouteKey,
  });

  final List<TrailComparisonGroup> groups;
  final Map<String, List<TrackWaypoint>> waypointsByRouteKey;

  @override
  State<_SegmentComparisonSheet> createState() =>
      _SegmentComparisonSheetState();
}

class _SegmentComparisonSheetState extends State<_SegmentComparisonSheet> {
  int _selectedGroupIndex = 0;
  int _primarySessionIndex = 0;
  int _baselineSessionIndex = 1;

  void _selectGroup(int index) {
    if (_selectedGroupIndex == index) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _selectedGroupIndex = index;
      _primarySessionIndex = 0;
      _baselineSessionIndex = 1;
    });
  }

  void _swapSessions(int count) {
    if (count < 2) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      final tmp = _primarySessionIndex;
      _primarySessionIndex = _baselineSessionIndex;
      _baselineSessionIndex = tmp;
    });
  }

  Future<void> _pickSession({
    required TrailComparisonGroup group,
    required bool isPrimary,
  }) async {
    final samples = group.samples;
    if (samples.length < 2) return;
    final colors = HiqeoColors.of(context);
    final prism = HiqeoPrismTheme.of(context);
    final currentIdx =
        isPrimary ? _primarySessionIndex : _baselineSessionIndex;

    final picked = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: prism.canvasColor,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (pickerCtx) {
        final safeBottom = MediaQuery.paddingOf(pickerCtx).bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 12, 20, 16 + safeBottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.textSecondary.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                isPrimary ? 'Pilih Sesi A (utama)' : 'Pilih Sesi B (pembanding)',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: samples.length,
                  separatorBuilder: (_, __) => Divider(
                    height: 1,
                    thickness: 0.75,
                    color: colors.hairline,
                  ),
                  itemBuilder: (_, idx) {
                    final s = samples[idx].session;
                    final isCurrent = idx == currentIdx;
                    return InkWell(
                      onTap: () => Navigator.of(pickerCtx).pop(idx),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 52),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            children: <Widget>[
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      formatDate(s.startedAtUtc),
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: colors.textPrimary,
                                        fontFeatures: kHiqeoTabularFigures,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${formatKm(s.distanceM)} · ${formatDuration(s.movingSeconds)} · +${s.elevationGainM.round()} m',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: colors.textSecondary,
                                        fontFeatures: kHiqeoTabularFigures,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (isCurrent)
                                Icon(
                                  LucideIcons.check,
                                  size: 16,
                                  color: colors.primary,
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );

    if (picked == null || !mounted) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      if (isPrimary) {
        if (picked == _baselineSessionIndex) {
          _baselineSessionIndex = _primarySessionIndex;
        }
        _primarySessionIndex = picked;
      } else {
        if (picked == _primarySessionIndex) {
          _primarySessionIndex = _baselineSessionIndex;
        }
        _baselineSessionIndex = picked;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final groups = widget.groups;
    final active = groups.isNotEmpty
        ? groups[_selectedGroupIndex.clamp(0, groups.length - 1)]
        : null;

    List<SegmentDeltaRow> rows = const <SegmentDeltaRow>[];
    int? totalDeltaSec;
    int? hardestIdx;
    int? mostStableIdx;
    HikeSample? primarySample;
    HikeSample? baselineSample;
    bool hasTwoSessions = false;

    if (active != null) {
      if (active.samples.length >= 2) {
        final pIdx = _primarySessionIndex.clamp(0, active.samples.length - 1);
        var bIdx = _baselineSessionIndex.clamp(0, active.samples.length - 1);
        if (bIdx == pIdx) {
          bIdx = pIdx == 0 ? 1 : 0;
        }
        primarySample = active.samples[pIdx];
        baselineSample = active.samples[bIdx];
        hasTwoSessions = true;
        final pair = TrailSegmentComparisonBuilder.comparePair(
          primary: primarySample,
          baseline: baselineSample,
          waypoints:
              widget.waypointsByRouteKey[active.routeKey] ??
              const <TrackWaypoint>[],
        );
        rows = pair.segments;
        totalDeltaSec = pair.totalDeltaSeconds;
        hardestIdx = pair.hardestSegmentIndex;
        mostStableIdx = pair.mostStableSegmentIndex;
      } else {
        primarySample = active.samples.isNotEmpty ? active.samples.first : null;
        rows = active.segments;
        totalDeltaSec = active.totalDeltaSeconds;
        hardestIdx = active.hardestSegmentIndex;
        mostStableIdx = active.mostStableSegmentIndex;
        hasTwoSessions = active.hasMultiSessionComparison;
      }
    }

    return ConstrainedBox(
      key: const ValueKey<String>('segment-comparison-sheet'),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.86,
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 12, 20, 16 + safeBottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.textSecondary.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'Bandingkan segmen jalur',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                Semantics(
                  button: true,
                  label: 'Tutup perbandingan segmen',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(22),
                    onTap: () => Navigator.of(context).maybePop(),
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: Center(
                        child: Icon(
                          LucideIcons.x,
                          size: 18,
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (active == null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                'Selesaikan minimal satu sesi pendakian agar segmen rute dan tanjakannya dapat dibandingkan.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.textSecondary,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 20),
              HiqeoButton(
                label: 'Tutup',
                variant: HiqeoButtonVariant.secondary,
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ] else ...<Widget>[
              if (groups.length > 1) ...<Widget>[
                const SizedBox(height: 4),
                Container(
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: colors.hairline, width: 0.75),
                    ),
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: <Widget>[
                        for (var i = 0; i < groups.length; i++) ...<Widget>[
                          if (i > 0) const SizedBox(width: 16),
                          InkWell(
                            onTap: () => _selectGroup(i),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 44),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: <Widget>[
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 10,
                                    ),
                                    child: Text(
                                      groups[i].routeTitle,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: i == _selectedGroupIndex
                                            ? FontWeight.w800
                                            : FontWeight.w500,
                                        color: i == _selectedGroupIndex
                                            ? colors.textPrimary
                                            : colors.textSecondary,
                                      ),
                                    ),
                                  ),
                                  AnimatedContainer(
                                    duration: const Duration(milliseconds: 160),
                                    height: 2,
                                    width: i == _selectedGroupIndex ? 28 : 0,
                                    color: colors.primary,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ] else ...<Widget>[
                Text(
                  active.routeTitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colors.textSecondary,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      // Pemilih 2 sesi dibandingkan (Open Canvas hairline split)
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          border: Border(
                            top: BorderSide(
                              color: colors.hairline,
                              width: 0.75,
                            ),
                            bottom: BorderSide(
                              color: colors.hairline,
                              width: 0.75,
                            ),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: <Widget>[
                            Expanded(
                              child: _SessionSlotPicker(
                                tag: 'SESI A',
                                dateLabel: formatDate(
                                  (primarySample?.session ??
                                          active.latestSession)
                                      .startedAtUtc,
                                ),
                                metaLabel:
                                    '${formatDuration((primarySample?.session ?? active.latestSession).movingSeconds)} · ${formatKm((primarySample?.session ?? active.latestSession).distanceM)}',
                                selectable: active.samples.length >= 2,
                                onTap: active.samples.length >= 2
                                    ? () => unawaited(
                                          _pickSession(
                                            group: active,
                                            isPrimary: true,
                                          ),
                                        )
                                    : null,
                              ),
                            ),
                            if (hasTwoSessions)
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 4),
                                child: Tooltip(
                                  message: 'Tukar Sesi A dan Sesi B',
                                  child: InkWell(
                                    key: const ValueKey<String>(
                                      'segment-compare-swap-btn',
                                    ),
                                    borderRadius: BorderRadius.circular(20),
                                    onTap: () =>
                                        _swapSessions(active.samples.length),
                                    child: SizedBox(
                                      width: 40,
                                      height: 40,
                                      child: Center(
                                        child: Icon(
                                          LucideIcons.arrowLeftRight,
                                          size: 15,
                                          color: colors.textSecondary,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            else
                              Container(
                                width: 0.75,
                                height: 34,
                                margin:
                                    const EdgeInsets.symmetric(horizontal: 12),
                                color: colors.hairline,
                              ),
                            Expanded(
                              child: _SessionSlotPicker(
                                tag: 'SESI B',
                                alignEnd: true,
                                dateLabel: baselineSample != null
                                    ? formatDate(
                                        baselineSample.session.startedAtUtc,
                                      )
                                    : (active.previousSession != null
                                        ? formatDate(
                                            active.previousSession!
                                                .startedAtUtc,
                                          )
                                        : 'Belum ada'),
                                metaLabel: baselineSample != null
                                    ? '${formatDuration(baselineSample.session.movingSeconds)} · ${formatKm(baselineSample.session.distanceM)}'
                                    : (active.previousSession != null
                                        ? '${formatDuration(active.previousSession!.movingSeconds)} · ${formatKm(active.previousSession!.distanceM)}'
                                        : 'Butuh sesi ke-2'),
                                selectable: active.samples.length >= 2,
                                muted: !hasTwoSessions,
                                onTap: active.samples.length >= 2
                                    ? () => unawaited(
                                          _pickSession(
                                            group: active,
                                            isPrimary: false,
                                          ),
                                        )
                                    : null,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Ringkasan delta total
                      _ComparisonSummaryStrip(
                        group: active,
                        hasTwoSessions: hasTwoSessions,
                        totalDeltaSeconds: totalDeltaSec,
                        hardestLabel: _segmentLabelByIndex(rows, hardestIdx),
                        stableLabel: _segmentLabelByIndex(rows, mostStableIdx),
                      ),
                      const SizedBox(height: 14),

                      // Header kolom tabel presisi
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: <Widget>[
                            const Expanded(
                              flex: 10,
                              child: _LedgerColHeader('WAKTU'),
                            ),
                            const Expanded(
                              flex: 11,
                              child: _LedgerColHeader('PACE / GAP'),
                            ),
                            const Expanded(
                              flex: 10,
                              child: _LedgerColHeader('ELEVASI'),
                            ),
                            Expanded(
                              flex: 9,
                              child: _LedgerColHeader(
                                hasTwoSessions ? 'DELTA' : 'VAM',
                                alignEnd: true,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Divider(
                        height: 0.75,
                        thickness: 0.75,
                        color: colors.hairline,
                      ),
                      for (var i = 0; i < rows.length; i++) ...<Widget>[
                        if (i > 0)
                          Divider(
                            height: 1,
                            thickness: 0.75,
                            color: colors.hairline,
                          ),
                        _SegmentLedgerRow(
                          row: rows[i],
                          hasTwoSessions: hasTwoSessions,
                          isHardest: !hasTwoSessions &&
                              hardestIdx == rows[i].index,
                          isMostStable: !hasTwoSessions &&
                              mostStableIdx == rows[i].index,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              HiqeoButton(
                label: 'Tutup',
                variant: HiqeoButtonVariant.secondary,
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String? _segmentLabelByIndex(List<SegmentDeltaRow> rows, int? idx) {
    if (idx == null) return null;
    for (final r in rows) {
      if (r.index == idx) return r.label;
    }
    return null;
  }
}

class _SessionSlotPicker extends StatelessWidget {
  const _SessionSlotPicker({
    required this.tag,
    required this.dateLabel,
    required this.metaLabel,
    required this.selectable,
    this.alignEnd = false,
    this.muted = false,
    this.onTap,
  });

  final String tag;
  final String dateLabel;
  final String metaLabel;
  final bool selectable;
  final bool alignEnd;
  final bool muted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final align = alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start;
    final body = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
        child: Column(
          crossAxisAlignment: align,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  tag,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.85,
                    color: colors.textSecondary,
                  ),
                ),
                if (selectable) ...<Widget>[
                  const SizedBox(width: 3),
                  Icon(
                    LucideIcons.chevronDown,
                    size: 12,
                    color: colors.textSecondary,
                  ),
                ],
              ],
            ),
            const SizedBox(height: 2),
            Text(
              dateLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: alignEnd ? TextAlign.right : TextAlign.left,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: muted ? colors.textSecondary : colors.textPrimary,
                fontFeatures: kHiqeoTabularFigures,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              metaLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: alignEnd ? TextAlign.right : TextAlign.left,
              style: TextStyle(
                fontSize: 11,
                color: colors.textSecondary,
                fontFeatures: kHiqeoTabularFigures,
              ),
            ),
          ],
        ),
      ),
    );
    if (onTap == null) return body;
    return Semantics(
      button: true,
      label: '$tag: $dateLabel, $metaLabel',
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: body,
      ),
    );
  }
}

class _ComparisonSummaryStrip extends StatelessWidget {
  const _ComparisonSummaryStrip({
    required this.group,
    required this.hasTwoSessions,
    required this.totalDeltaSeconds,
    required this.hardestLabel,
    required this.stableLabel,
  });

  final TrailComparisonGroup group;
  final bool hasTwoSessions;
  final int? totalDeltaSeconds;
  final String? hardestLabel;
  final String? stableLabel;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final analytics = HiqeoAnalyticsColors.of(context);
    final theme = Theme.of(context);

    if (!hasTwoSessions) {
      final text = (hardestLabel != null && stableLabel != null)
          ? 'Baru 1 sesi di jalur ini. Terberat di $hardestLabel, paling stabil di $stableLabel.'
          : 'Baru 1 sesi di jalur ini. Selesaikan pendakian ke-2 di jalur yang sama untuk membandingkan delta waktu.';
      return Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(
          color: colors.textSecondary,
          height: 1.4,
        ),
      );
    }

    final delta = totalDeltaSeconds ?? 0;
    final Color deltaColor;
    final String verdict;
    if (delta.abs() < 60) {
      deltaColor = colors.textSecondary;
      verdict = 'Durasi total Sesi A nyaris sama dengan Sesi B.';
    } else if (delta < 0) {
      deltaColor = analytics.statPositive;
      verdict = 'Sesi A lebih cepat ${(delta.abs() / 60).round()} mnt dibanding Sesi B.';
    } else {
      deltaColor = analytics.statCaution;
      verdict = 'Sesi A lebih lambat ${(delta.abs() / 60).round()} mnt dibanding Sesi B.';
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Expanded(
          child: Text(
            verdict,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w600,
              height: 1.35,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: deltaColor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            _formatSignedDeltaCompact(delta),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: deltaColor,
              fontFeatures: kHiqeoTabularFigures,
            ),
          ),
        ),
      ],
    );
  }
}

class _LedgerColHeader extends StatelessWidget {
  const _LedgerColHeader(this.label, {this.alignEnd = false});

  final String label;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    return Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: alignEnd ? TextAlign.right : TextAlign.left,
      style: TextStyle(
        fontSize: 9.5,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.7,
        color: colors.textSecondary,
      ),
    );
  }
}

class _SegmentLedgerRow extends StatelessWidget {
  const _SegmentLedgerRow({
    required this.row,
    required this.hasTwoSessions,
    required this.isHardest,
    required this.isMostStable,
  });

  final SegmentDeltaRow row;
  final bool hasTwoSessions;
  final bool isHardest;
  final bool isMostStable;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final analytics = HiqeoAnalyticsColors.of(context);
    final m = row.latest;
    final prev = row.previous;
    final delta = row.deltaSeconds;

    final double? gapSec = m.paceSecondsPerKm == null
        ? null
        : gradeAdjustedPace(m.paceSecondsPerKm!, m.avgGradePercent / 100.0);

    String? tagText;
    Color tagColor = colors.textSecondary;
    if (delta != null) {
      if (delta.abs() < 30) {
        tagText = 'Sama';
        tagColor = colors.textSecondary;
      } else if (delta < 0) {
        tagText = 'Lebih cepat';
        tagColor = analytics.statPositive;
      } else {
        tagText = 'Lebih lambat';
        tagColor = analytics.statCaution;
      }
    } else if (isHardest) {
      tagText = 'Terberat';
      tagColor = analytics.statCaution;
    } else if (isMostStable) {
      tagText = 'Stabil';
      tagColor = analytics.statPositive;
    }

    final deltaValueText = delta == null ? '-' : _formatSignedDeltaCompact(delta);
    final Color deltaValueColor = delta == null || delta.abs() < 30
        ? colors.textSecondary
        : (delta < 0 ? analytics.statPositive : analytics.statCaution);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  row.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                formatKm(m.distanceM),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: colors.textSecondary,
                  fontFeatures: kHiqeoTabularFigures,
                ),
              ),
              if (tagText != null) ...<Widget>[
                const SizedBox(width: 8),
                Text(
                  tagText,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: tagColor,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                flex: 10,
                child: _LedgerMetricCell(
                  primary: formatDuration(m.durationSeconds),
                  secondary: prev != null
                      ? 'B: ${formatDuration(prev.durationSeconds)}'
                      : null,
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                flex: 11,
                child: _LedgerMetricCell(
                  primary: m.paceSecondsPerKm == null
                      ? '-'
                      : _formatPaceCompact(m.paceSecondsPerKm!),
                  secondary:
                      gapSec == null ? null : 'GAP ${_formatPaceCompact(gapSec)}',
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                flex: 10,
                child: _LedgerMetricCell(
                  primary: '+${m.elevationGainM.round()} m',
                  secondary:
                      '${m.avgGradePercent >= 0 ? '+' : '-'}${formatDecimal(m.avgGradePercent.abs())}%',
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                flex: 9,
                child: hasTwoSessions
                    ? _LedgerMetricCell(
                        primary: deltaValueText,
                        primaryColor: deltaValueColor,
                        alignEnd: true,
                      )
                    : _LedgerMetricCell(
                        primary: m.vamMPerHour == null
                            ? '-'
                            : '${m.vamMPerHour!.round()}',
                        secondary: m.vamMPerHour == null ? null : 'm/jam',
                        alignEnd: true,
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LedgerMetricCell extends StatelessWidget {
  const _LedgerMetricCell({
    required this.primary,
    this.secondary,
    this.primaryColor,
    this.alignEnd = false,
  });

  final String primary;
  final String? secondary;
  final Color? primaryColor;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    return Column(
      crossAxisAlignment:
          alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: alignEnd ? Alignment.centerRight : Alignment.centerLeft,
          child: Text(
            primary,
            maxLines: 1,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: primaryColor ?? colors.textPrimary,
              fontFeatures: kHiqeoTabularFigures,
            ),
          ),
        ),
        if (secondary != null) ...<Widget>[
          const SizedBox(height: 1),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: alignEnd ? Alignment.centerRight : Alignment.centerLeft,
            child: Text(
              secondary!,
              maxLines: 1,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: colors.textSecondary,
                fontFeatures: kHiqeoTabularFigures,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

String _formatPaceCompact(double secondsPerKm) {
  final total = secondsPerKm.round();
  final min = total ~/ 60;
  final sec = (total % 60).toString().padLeft(2, '0');
  return '$min:$sec';
}

String _formatSignedDeltaCompact(int deltaSeconds) {
  if (deltaSeconds.abs() < 30) return '0 mnt';
  final sign = deltaSeconds < 0 ? '-' : '+';
  final absSec = deltaSeconds.abs();
  final hours = absSec ~/ 3600;
  final mins = (absSec % 3600) ~/ 60;
  final secs = absSec % 60;
  if (hours > 0) {
    return '$sign${hours}j ${mins.toString().padLeft(2, '0')}m';
  }
  if (mins >= 10) {
    return '$sign$mins mnt';
  }
  return '$sign$mins:${secs.toString().padLeft(2, '0')}';
}

class _AnalyticsHeroMetric extends StatelessWidget {
  const _AnalyticsHeroMetric({
    required this.valueDigits,
    required this.unit,
    required this.label,
    required this.semanticValue,
  });

  final String valueDigits;
  final String unit;
  final String label;
  final String semanticValue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fg = HiqeoGradientCard.foregroundFor(context);
    final fgSub = HiqeoGradientCard.secondaryForegroundFor(context);
    return Semantics(
      label: '$semanticValue $label',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SizedBox(
            height: 24,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  DotMatrixText(
                    valueDigits,
                    dotSize: 2.15,
                    dotGap: 0.8,
                    letterSpacing: 1.8,
                    color: fg,
                  ),
                  if (unit.isNotEmpty) ...<Widget>[
                    const SizedBox(width: 3),
                    Text(
                      unit,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: fgSub,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: fgSub,
            ),
          ),
        ],
      ),
    );
  }
}

String _hhMmDigits(int seconds) {
  final totalMinutes = (seconds <= 0 ? 0 : seconds) ~/ 60;
  final h = totalMinutes ~/ 60;
  final m = totalMinutes % 60;
  return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
}
