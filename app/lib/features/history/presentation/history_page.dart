import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/ui/prism/dot_matrix_text.dart';
import '../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../design/widgets/hiqeo_back_button.dart';
import '../../../design/widgets/hiqeo_state_view.dart';
import '../../../infrastructure/auth/active_account_scope.dart';
import '../../../infrastructure/database/app_database.dart';
import '../../../infrastructure/database/database_connection.dart';
import '../../../infrastructure/database/repositories/drift_tracking_repository.dart';
import '../../analytics/domain/sport_science_analytics.dart';
import '../../analytics/presentation/widgets/sport_science_charts.dart';
import '../../kartu/domain/kartu_data.dart';
import '../../profile/application/body_metrics_store.dart';
import '../../profile/domain/profile_summary.dart';
import '../../strava/presentation/strava_import_sheet.dart';
import '../../tracking/domain/calorie_estimator.dart';
import '../../tracking/domain/motion_estimators.dart';
import '../../tracking/domain/track_point.dart';
import '../../tracking/domain/tracking_repository.dart';
import '../../tracking/domain/tracking_session.dart';
import '../../tracking/presentation/tracking_view_data.dart';
import 'history_fullscreen_map_page.dart';
import 'widgets/history_route_tile_preview.dart';

/// Filter jenis aktivitas di halaman Riwayat.
enum _HistoryFilter {
  all('Semua'),
  hiking('Pendakian'),
  jogging('Jogging');

  const _HistoryFilter(this.label);
  final String label;
}

/// Halaman Riwayat (Hiking & Jogging offline SQLite) bergaya Prism.
class HistoryPage extends StatefulWidget {
  const HistoryPage({
    super.key,
    this.repository,
  });

  final TrackingRepository? repository;

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  AppDatabase? _database;
  TrackingRepository? _repo;
  StreamSubscription<List<TrackingSession>>? _sub;
  List<TrackingSession> _sessions = const <TrackingSession>[];
  _HistoryFilter _selectedFilter = _HistoryFilter.all;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    ActiveAccountScope.activeUserId.addListener(_onAccountChanged);
    DriftTrackingRepository.historyRevision.addListener(_onHistoryRevision);
    unawaited(_open());
  }

  @override
  void dispose() {
    DriftTrackingRepository.historyRevision.removeListener(_onHistoryRevision);
    ActiveAccountScope.activeUserId.removeListener(_onAccountChanged);
    unawaited(_sub?.cancel());
    final db = _database;
    if (db != null) {
      DriftTrackingRepository.unregisterDatabase(db);
      unawaited(db.close());
    }
    super.dispose();
  }

  void _onHistoryRevision() {
    if (!mounted) return;
    unawaited(_reloadOnce());
  }

  Future<void> _reloadOnce() async {
    final repo = _repo;
    if (repo == null) return;
    try {
      final list = await repo.watchSessions().first;
      final completed = list.where(isMeaningfulCompletedSession).toList()
        ..sort((a, b) => b.startedAtUtc.compareTo(a.startedAtUtc));
      if (!mounted) return;
      setState(() {
        _sessions = completed;
        _loading = false;
        _error = null;
      });
    } catch (_) {}
  }

  void _onAccountChanged() {
    if (!mounted) return;
    setState(() => _sessions = const <TrackingSession>[]);
    unawaited(_open());
  }

  Future<void> _open() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    await _sub?.cancel();
    _sub = null;
    try {
      TrackingRepository? repo = widget.repository ?? _repo;
      if (repo == null) {
        final file = await defaultAppDatabaseFile();
        final db = openAppDatabase(file);
        if (!mounted) {
          await db.close();
          return;
        }
        _database = db;
        repo = DriftTrackingRepository(db);
      }
      _repo = repo;
      _sub = repo.watchSessions().listen(
        (list) {
          final completed = list.where(isMeaningfulCompletedSession).toList()
            ..sort((a, b) => b.startedAtUtc.compareTo(a.startedAtUtc));
          if (!mounted) return;
          setState(() {
            _sessions = completed;
            _loading = false;
            _error = null;
          });
        },
        onError: (Object e) {
          if (kDebugMode) {
            debugPrint('HistoryPage watchSessions error: $e');
          }
          if (!mounted) return;
          setState(() {
            _loading = false;
            _error = 'Riwayat di perangkat ini belum bisa dimuat.';
          });
        },
      );
    } catch (e) {
      if (kDebugMode) {
        debugPrint('HistoryPage._open failed: $e');
      }
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Riwayat di HP ini belum dapat dibuka. Coba muat ulang.';
      });
    }
  }

  String _formatDate(DateTime utc) {
    const months = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'Mei',
      'Jun',
      'Jul',
      'Agu',
      'Sep',
      'Okt',
      'Nov',
      'Des',
    ];
    final local = utc.toLocal();
    return '${local.day} ${months[local.month - 1]} ${local.year}';
  }

  String _formatHms(int seconds) {
    final safe = seconds < 0 ? 0 : seconds;
    final h = safe ~/ 3600;
    final m = (safe % 3600) ~/ 60;
    final s = safe % 60;
    return '${h.toString().padLeft(2, '0')}:'
        '${m.toString().padLeft(2, '0')}:'
        '${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final visibleSessions = switch (_selectedFilter) {
      _HistoryFilter.all => _sessions,
      _HistoryFilter.hiking =>
        _sessions.where((s) => !s.isJogging).toList(growable: false),
      _HistoryFilter.jogging =>
        _sessions.where((s) => s.isJogging).toList(growable: false),
    };

    return Scaffold(
      backgroundColor: prism.canvasColor,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const Positioned.fill(child: HiqeoMicroDotGrid()),
          SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                  child: Row(
                    children: <Widget>[
                      const HiqeoBackButton(),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Riwayat',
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
                      const SizedBox(width: 8),
                      Flexible(
                        fit: FlexFit.loose,
                        child: Material(
                          color: prism.cardSurface,
                          shape: StadiumBorder(
                            side: BorderSide(color: prism.cardBorderSubtle),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            key: const ValueKey<String>(
                              'history-import-strava-btn',
                            ),
                            customBorder: const StadiumBorder(),
                            onTap: () => unawaited(
                              showStravaImportSheet(
                                context,
                                repository: _repo is DriftTrackingRepository
                                    ? _repo as DriftTrackingRepository
                                    : null,
                              ).then((_) {
                                if (mounted) unawaited(_reloadOnce());
                              }),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Icon(
                                    LucideIcons.upload,
                                    size: 14,
                                    color: prism.isDark
                                        ? const Color(0xFFFF8A5B)
                                        : const Color(0xFFC23800),
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      'Impor Strava',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: prism.textPrimary,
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
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: <Widget>[
                        for (final f in _HistoryFilter.values) ...<Widget>[
                          if (f != _HistoryFilter.values.first)
                            const SizedBox(width: 8),
                          Material(
                            color: _selectedFilter == f
                                ? prism.ctaBackground
                                : prism.cardSurface,
                            shape: StadiumBorder(
                              side: BorderSide(
                                color: _selectedFilter == f
                                    ? prism.ctaBackground
                                    : prism.cardBorderSubtle,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              key: ValueKey<String>('history-tab-${f.name}'),
                              customBorder: const StadiumBorder(),
                              onTap: () => setState(() => _selectedFilter = f),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minWidth: 44,
                                  minHeight: 40,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                  ),
                                  child: Center(
                                    widthFactor: 1.0,
                                    child: Text(
                                      f.label,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: _selectedFilter == f
                                            ? prism.ctaForeground
                                            : prism.textPrimary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _error != null
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(20),
                                child: HiqeoStateView(
                                  icon: LucideIcons.triangleAlert,
                                  title: 'Riwayat belum bisa dibuka',
                                  message: _error!,
                                  isError: true,
                                  actionLabel: 'Coba lagi',
                                  onAction: () => unawaited(_open()),
                                ),
                              ),
                            )
                          : visibleSessions.isEmpty
                              ? Center(
                                  child: Padding(
                                    padding: const EdgeInsets.all(28),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: <Widget>[
                                        Icon(
                                          _selectedFilter ==
                                                  _HistoryFilter.jogging
                                              ? LucideIcons.footprints
                                              : LucideIcons.mountain,
                                          size: 44,
                                          color: prism.textSecondary,
                                        ),
                                        const SizedBox(height: 12),
                                        Text(
                                          _selectedFilter ==
                                                  _HistoryFilter.jogging
                                              ? 'Belum ada riwayat jogging'
                                              : 'Belum ada riwayat aktivitas',
                                          style: TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                            color: prism.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          'Semua sesi tracking yang selesai tersimpan 100% offline di HP ini.',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: prism.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              : ListView.separated(
                                  padding: EdgeInsets.fromLTRB(
                                    20,
                                    4,
                                    20,
                                    24 + safeBottom,
                                  ),
                                  itemCount: visibleSessions.length,
                                  separatorBuilder: (_, __) =>
                                      const SizedBox(height: 12),
                                  itemBuilder: (context, index) {
                                    final session = visibleSessions[index];
                                    return _buildHistoryCard(
                                      context,
                                      session,
                                      prism,
                                    );
                                  },
                                ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHistoryCard(
    BuildContext context,
    TrackingSession session,
    HiqeoPrismTheme prism,
  ) {
    final isJogging = session.isJogging;
    final avgPaceSec = PaceEstimator.computeAveragePaceSecPerKm(
      distanceM: session.distanceM,
      movingSeconds: session.movingSeconds,
    );
    final paceText =
        avgPaceSec == null ? '- /km' : '${formatPaceValue(avgPaceSec)} /km';
    final distText =
        '${(session.distanceM / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
    final eleVal = session.maxElevationM != null && session.maxElevationM! > 0
        ? '${formatElevationValue(session.maxElevationM!)} mdpl'
        : '+${formatElevationValue(canonicalSessionElevationGain(session))} m';

    final isStrava = session.isStravaImport;
    final title = isStrava
        ? (session.trailName?.trim().isNotEmpty == true
            ? session.trailName!
            : (session.mountainName?.trim().isNotEmpty == true
                ? session.mountainName!
                : (isJogging ? 'Jogging Strava' : 'Aktivitas Strava')))
        : (isJogging
            ? 'Jogging'
            : (session.mountainName?.trim().isNotEmpty == true
                ? session.mountainName!
                : 'Pendakian'));
    final subtitle = isStrava
        ? 'Impor dari Strava'
        : (isJogging
            ? 'Lari & kebugaran'
            : (session.trailName?.trim().isNotEmpty == true
                ? session.trailName!
                : 'Jalur pendakian'));

    final pillBg = prism.isDark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFFF1F5F9);

    return HiqeoTelemetrySurface(
      key: ValueKey<String>('history-item-${session.id}'),
      borderRadius: 24,
      padding: const EdgeInsets.all(18),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => HistoryDetailPage(
            session: session,
            repository: _repo,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: pillBg,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        isJogging ? 'JOGGING' : 'HIKING',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.0,
                          color: prism.textSecondary,
                        ),
                      ),
                    ),
                    if (isStrava)
                      Container(
                        key: ValueKey<String>(
                          'history-strava-badge-${session.id}',
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: (prism.isDark
                                  ? const Color(0xFFFF8A5B)
                                  : const Color(0xFFC23800))
                              .withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: (prism.isDark
                                    ? const Color(0xFFFF8A5B)
                                    : const Color(0xFFC23800))
                                .withValues(alpha: 0.45),
                          ),
                        ),
                        child: Text(
                          'STRAVA',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                            color: prism.isDark
                                ? const Color(0xFFFF8A5B)
                                : const Color(0xFFC23800),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _formatDate(session.startedAtUtc),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: prism.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: prism.textPrimary,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              color: prism.textSecondary,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 16,
            runSpacing: 6,
            children: <Widget>[
              Text(
                distText,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: prism.textPrimary,
                ),
              ),
              Text(
                isJogging ? paceText : eleVal,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: prism.textPrimary,
                ),
              ),
              Text(
                _formatHms(session.movingSeconds),
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: prism.textPrimary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class HistoryDetailPage extends StatefulWidget {
  const HistoryDetailPage({
    super.key,
    required this.session,
    this.repository,
  });

  final TrackingSession session;
  final TrackingRepository? repository;

  @override
  State<HistoryDetailPage> createState() => _HistoryDetailPageState();
}

class _HistoryDetailPageState extends State<HistoryDetailPage> {
  List<TrackPoint> _points = const <TrackPoint>[];
  List<KartuGeoPoint> _fallbackGeoPoints = const <KartuGeoPoint>[];
  late SessionSportScienceReport _sportReport;
  bool _loading = true;
  bool _previewOffline = false;

  @override
  void initState() {
    super.initState();
    _sportReport = SessionSportScienceReport.fromSession(
      session: widget.session,
      points: _points,
      weightKg: BodyMetricsStore.instance.effectiveWeightKg,
    );
    unawaited(_loadPoints());
  }

  Future<void> _loadPoints() async {
    List<TrackPoint> pts = const <TrackPoint>[];
    List<KartuGeoPoint> fallbackGeo = const <KartuGeoPoint>[];
    try {
      final repo = widget.repository;
      if (repo != null) {
        pts = await repo.points(widget.session.id);
      }
      if (pts.length < 2 && !widget.session.isJogging) {
        final fb = await KartuData.resolveFallbackRoutePoints(widget.session);
        if (fb != null && fb.length >= 2) {
          fallbackGeo = <KartuGeoPoint>[
            for (final p in fb)
              KartuGeoPoint(
                lat: p.lat,
                lon: p.lon,
                altitudeM: p.ele,
              ),
          ];
        }
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _points = pts;
      _fallbackGeoPoints = fallbackGeo;
      _sportReport = SessionSportScienceReport.fromSession(
        session: widget.session,
        points: pts,
        weightKg: BodyMetricsStore.instance.effectiveWeightKg,
      );
      _loading = false;
    });
  }

  String _formatDuration(int seconds) {
    final safe = seconds < 0 ? 0 : seconds;
    final h = safe ~/ 3600;
    final m = (safe % 3600) ~/ 60;
    final s = safe % 60;
    return '${h.toString().padLeft(2, '0')}:'
        '${m.toString().padLeft(2, '0')}:'
        '${s.toString().padLeft(2, '0')}';
  }

  List<KartuGeoPoint> _resolveGeoPoints() {
    if (_points.length >= 2) {
      return <KartuGeoPoint>[
        for (final p in _points)
          KartuGeoPoint(
            lat: p.lat,
            lon: p.lon,
            altitudeM: p.altitudeM,
          ),
      ];
    }
    return _fallbackGeoPoints;
  }

  Future<void> _openFullscreenMap({
    required List<KartuGeoPoint> geoPoints,
    required double? maxElevationM,
    required double? avgPaceSecPerKm,
  }) async {
    if (_loading) return;
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => HistoryFullscreenMapPage(
          session: widget.session,
          points: geoPoints,
          maxElevationM: maxElevationM,
          avgPaceSecPerKm: avgPaceSecPerKm,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);
    final s = widget.session;
    final isJogging = s.isJogging;
    final kartu = KartuData.fromSession(s, _points, ensureFallback: true);
    final avgPaceSec = PaceEstimator.computeAveragePaceSecPerKm(
      distanceM: s.distanceM,
      movingSeconds: s.movingSeconds,
    );
    final body = BodyMetricsStore.instance;
    final estKcal = estimateKcal(
      weightKg: body.weightKg ?? 65.0,
      movingTime: Duration(seconds: s.movingSeconds),
    );
    double? maxEle = s.maxElevationM != null &&
            s.maxElevationM!.isFinite &&
            s.maxElevationM! > 0
        ? s.maxElevationM
        : null;
    for (final pt in _points) {
      final a = pt.altitudeM;
      if (a == null || !a.isFinite) continue;
      if (maxEle == null || a > maxEle) maxEle = a;
    }

    final distKm = (s.distanceM / 1000).clamp(0.0, 999.0);
    final dateUpper = (kartu?.dateLabel ?? '').toUpperCase();
    final headerTitle = s.isStravaImport
        ? (s.trailName?.trim().isNotEmpty == true
            ? s.trailName!
            : (isJogging ? 'Jogging Strava' : 'Aktivitas Strava'))
        : (isJogging
            ? 'Detail Jogging'
            : (s.mountainName?.trim().isNotEmpty == true
                ? s.mountainName!
                : 'Detail Pendakian'));
    final geoPoints = _resolveGeoPoints();

    return Scaffold(
      backgroundColor: prism.canvasColor,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const Positioned.fill(child: HiqeoMicroDotGrid()),
          SafeArea(
            bottom: false,
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                20,
                10,
                20,
                24 + MediaQuery.paddingOf(context).bottom,
              ),
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const HiqeoBackButton(),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        headerTitle,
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
                const SizedBox(height: 16),

                // Hero Card Gradien + Blooming Glow
                HiqeoGradientCard(
                  palette: isJogging
                      ? HiqeoMeshPaletteId.limeFjord
                      : HiqeoMeshPaletteId.amberMeadow,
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
                            s.isStravaImport
                                ? 'STRAVA IMPORT · ${(s.trailName ?? (isJogging ? 'Lari' : 'Pendakian')).toUpperCase()} · $dateUpper'
                                : (isJogging
                                    ? 'CATATAN JOGGING'
                                    : '${(s.trailName ?? 'Pendakian').toUpperCase()} · $dateUpper'),
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.3,
                              color: fgSub,
                            ),
                          ),
                          const SizedBox(height: 12),
                          DotMatrixText(
                            isJogging
                                ? distKm.toStringAsFixed(1)
                                : '${(maxEle ?? 0).round()}',
                            dotSize: 3.4,
                            dotGap: 1.2,
                            letterSpacing: 3.2,
                            color: fg,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            isJogging
                                ? 'Jarak tempuh (km)'
                                : (s.reachedSummit
                                    ? 'Elevasi maksimal (mdpl) · Puncak tercapai'
                                    : 'Elevasi maksimal (mdpl)'),
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                              color: fgSub,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(height: 16),

                // Peta 2D (pratinjau ringan -> ketuk untuk buka layar penuh)
                HiqeoTelemetrySurface(
                  key: const ValueKey<String>('history-detail-3d-card'),
                  borderRadius: 26,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(
                        'Peta',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: prism.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: ColoredBox(
                          color: prism.isDark
                              ? const Color(0xFF0E1624)
                              : const Color(0xFFE8EEF5),
                          child: SizedBox(
                            height: 235,
                            child: _loading
                                ? Center(
                                    child: CircularProgressIndicator(
                                      color: prism.isDark
                                          ? Colors.white
                                          : prism.textPrimary,
                                    ),
                                  )
                                : Stack(
                                    fit: StackFit.expand,
                                    children: <Widget>[
                                      IgnorePointer(
                                        child: HistoryRouteTilePreview(
                                          key: const ValueKey<String>(
                                            'history-detail-3d-map',
                                          ),
                                          points: geoPoints,
                                          isJogging: isJogging,
                                          onOfflineChanged: (offline) {
                                            if (mounted &&
                                                _previewOffline != offline) {
                                              setState(() =>
                                                  _previewOffline = offline);
                                            }
                                          },
                                        ),
                                      ),
                                      if (_previewOffline)
                                        Positioned(
                                          left: 10,
                                          top: 10,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 9,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: const Color(0xBF0F172A),
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                            child: const Text(
                                              'Offline · Memuat jalur lokal',
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w600,
                                                color: Colors.white,
                                              ),
                                            ),
                                          ),
                                        ),
                                      Positioned(
                                        right: 10,
                                        bottom: 10,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xBA0F172A),
                                            borderRadius:
                                                BorderRadius.circular(14),
                                            border: Border.all(
                                              color: Colors.white
                                                  .withValues(alpha: 0.18),
                                            ),
                                          ),
                                          child: const Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: <Widget>[
                                              Icon(
                                                LucideIcons.maximize2,
                                                size: 12.5,
                                                color: Colors.white,
                                              ),
                                              SizedBox(width: 5),
                                              Text(
                                                'Layar penuh',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w700,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      Positioned.fill(
                                        child: Material(
                                          color: Colors.transparent,
                                          child: InkWell(
                                            key: const ValueKey<String>(
                                              'history-detail-map-open-fullscreen',
                                            ),
                                            onTap: () => unawaited(
                                              _openFullscreenMap(
                                                geoPoints: geoPoints,
                                                maxElevationM: maxEle,
                                                avgPaceSecPerKm: avgPaceSec,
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
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Ringkasan Baris Telemetri
                HiqeoTelemetrySurface(
                  borderRadius: 24,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 14,
                  ),
                  child: Column(
                    children: <Widget>[
                      _SummaryRow(
                        label: 'Jarak tempuh',
                        value:
                            '${distKm.toStringAsFixed(1).replaceAll('.', ',')} km',
                        prism: prism,
                      ),
                      const Divider(height: 18),
                      if (isJogging)
                        _SummaryRow(
                          label: 'Pace rata-rata',
                          value: avgPaceSec == null
                              ? '- /km'
                              : '${formatPaceValue(avgPaceSec)} /km',
                          prism: prism,
                        )
                      else
                        _SummaryRow(
                          label: 'Elevasi maks',
                          value: maxEle != null
                              ? '${formatElevationValue(maxEle)} mdpl'
                              : '-',
                          prism: prism,
                        ),
                      const Divider(height: 18),
                      _SummaryRow(
                        label: 'Waktu bergerak',
                        value: _formatDuration(s.movingSeconds),
                        prism: prism,
                      ),
                      const Divider(height: 18),
                      _SummaryRow(
                        label: 'Tanjakan',
                        value:
                            '+${formatElevationValue(canonicalSessionElevationGain(s))} m',
                        prism: prism,
                      ),
                      const Divider(height: 18),
                      _SummaryRow(
                        label: 'Perkiraan kalori',
                        value: '${estKcal.round()} kkal',
                        prism: prism,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                TerrainDistributionCard(distribution: _sportReport.terrain),
                const SizedBox(height: 12),
                KmPaceSplitCard(splitReport: _sportReport.kmSplits),
                const SizedBox(height: 12),
                RecoveryHydrationCard(recovery: _sportReport.recovery),
                const SizedBox(height: 10),
                const SportScienceDisclaimerBanner(),
                const SizedBox(height: 18),

                SizedBox(
                  height: 54,
                  child: FilledButton(
                    key: const ValueKey<String>('history-detail-make-card'),
                    style: FilledButton.styleFrom(
                      backgroundColor: prism.ctaBackground,
                      foregroundColor: prism.ctaForeground,
                      elevation: 0,
                      shape: const StadiumBorder(),
                    ),
                    onPressed: () => context.push(
                      '/kartu?sesi=${Uri.encodeQueryComponent(s.id)}',
                    ),
                    child: const Text(
                      'Buat Kartu Bagikan',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    required this.value,
    required this.prism,
  });

  final String label;
  final String value;
  final HiqeoPrismTheme prism;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: <Widget>[
        Flexible(
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: prism.textSecondary,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: prism.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}
