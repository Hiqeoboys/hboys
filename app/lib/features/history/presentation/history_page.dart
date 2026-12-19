import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geo_utils/geo_utils.dart' show LatLng, distanceMeters;
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/ui/prism/dot_matrix_text.dart';
import '../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/hiqeo_back_button.dart';
import '../../../design/widgets/hiqeo_state_view.dart';
import '../../../infrastructure/auth/active_account_scope.dart';
import '../../../infrastructure/database/app_database.dart';
import '../../../infrastructure/database/database_connection.dart';
import '../../../infrastructure/database/repositories/drift_tracking_repository.dart';
import '../../analytics/domain/sport_science_analytics.dart';
import '../../analytics/presentation/widgets/sport_science_charts.dart';
import '../../kartu/domain/kartu_data.dart';
import '../../map/presentation/widgets/hiqeo_route_3d_map_view.dart';
import '../../plus/domain/hike_analytics.dart';
import '../../plus/domain/plus_format.dart';
import '../../plus/domain/trail_segment_comparison.dart';
import '../../profile/application/body_metrics_store.dart';
import '../../profile/domain/profile_summary.dart';
import '../../strava/presentation/strava_import_sheet.dart';
import '../../tracking/domain/calorie_estimator.dart';
import '../../tracking/domain/motion_estimators.dart';
import '../../tracking/domain/track_point.dart';
import '../../tracking/domain/tracking_repository.dart';
import '../../tracking/domain/tracking_session.dart';
import '../../tracking/presentation/tracking_view_data.dart';
import '../../trails/data/gpx_loader.dart';
import '../../trails/domain/track_route.dart';
import 'history_fullscreen_map_page.dart';

/// Filter jenis aktivitas di halaman Riwayat.
enum _HistoryFilter {
  all('Semua'),
  hiking('Pendakian'),
  jogging('Jogging');

  const _HistoryFilter(this.label);
  final String label;
}

/// Menghitung jumlah langkah sesi: memakai pedometer tersimpan bila ada,
/// atau estimasi berbasis jarak, elevasi naik, jenis aktivitas, & tinggi badan.
({int steps, bool isEstimated}) resolveSessionSteps(
  TrackingSession session, {
  double heightCm = 170.0,
}) {
  final recorded = session.steps;
  if (recorded != null && recorded > 0) {
    return (steps: recorded, isEstimated: false);
  }
  final distM = session.distanceM;
  if (!distM.isFinite || distM <= 0) {
    return (steps: 0, isEstimated: true);
  }
  final heightM = (heightCm > 50 ? heightCm : 170.0) / 100.0;
  final avgUpGrade =
      (canonicalSessionElevationGain(session) / math.max(distM, 1.0))
          .clamp(0.0, 0.35);
  final baseStrideFactor = session.isJogging ? 0.50 : 0.415;
  final strideM = (baseStrideFactor * heightM) / (1.0 + 0.65 * avgUpGrade);
  final estimated = strideM > 0 ? (distM / strideM).round() : 0;
  return (steps: estimated, isEstimated: true);
}

/// Halaman Riwayat (Hiking & Jogging offline SQLite) bergaya Open Canvas.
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
                          color: Colors.transparent,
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
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 40),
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
                                : Colors.transparent,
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
                                  minHeight: 44,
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
                                          'Semua sesi selesai tersimpan langsung di HP ini tanpa butuh internet.',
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
                                    28 + safeBottom,
                                  ),
                                  itemCount: visibleSessions.length,
                                  separatorBuilder: (_, __) => Divider(
                                    height: 1,
                                    thickness: 0.75,
                                    color: prism.cardBorderSubtle,
                                  ),
                                  itemBuilder: (context, index) {
                                    final session = visibleSessions[index];
                                    return _buildHistoryRow(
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

  Widget _buildHistoryRow(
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

    final stepsResolved = resolveSessionSteps(
      session,
      heightCm: BodyMetricsStore.instance.effectiveHeightCm,
    );
    final stepsText = stepsResolved.steps > 0
        ? '${stepsResolved.steps.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.')} langkah'
        : null;

    return Material(
      key: ValueKey<String>('history-item-${session.id}'),
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => HistoryDetailPage(
              session: session,
              repository: _repo,
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          isJogging ? 'JOGGING' : 'PENDAKIAN',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.1,
                            color: prism.textSecondary,
                          ),
                        ),
                        if (isStrava)
                          Text(
                            '· STRAVA',
                            key: ValueKey<String>(
                              'history-strava-badge-${session.id}',
                            ),
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                              color: prism.textSecondary,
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
                      fontFeatures: kHiqeoTabularFigures,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 17.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.25,
                            color: prism.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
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
                  const SizedBox(width: 8),
                  Icon(
                    LucideIcons.chevronRight,
                    size: 18,
                    color: prism.textSecondary,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 18,
                runSpacing: 6,
                children: <Widget>[
                  Text(
                    distText,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: prism.textPrimary,
                      fontFeatures: kHiqeoTabularFigures,
                    ),
                  ),
                  Text(
                    isJogging ? paceText : eleVal,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: prism.textPrimary,
                      fontFeatures: kHiqeoTabularFigures,
                    ),
                  ),
                  Text(
                    _formatHms(session.movingSeconds),
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: prism.textPrimary,
                      fontFeatures: kHiqeoTabularFigures,
                    ),
                  ),
                  if (stepsText != null)
                    Text(
                      stepsText,
                      key: ValueKey<String>('history-steps-${session.id}'),
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: prism.textSecondary,
                        fontFeatures: kHiqeoTabularFigures,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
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

class _HistoryDetailPageState extends State<HistoryDetailPage>
    with TickerProviderStateMixin {
  final GlobalKey<HiqeoRoute3DMapViewState> _mapKey =
      GlobalKey<HiqeoRoute3DMapViewState>();

  late final AnimationController _playbackController;
  late final AnimationController _entryController;
  List<TrackPoint> _points = const <TrackPoint>[];
  List<KartuGeoPoint> _fallbackGeoPoints = const <KartuGeoPoint>[];
  List<SegmentDeltaRow> _hikingSegments = const <SegmentDeltaRow>[];
  late SessionSportScienceReport _sportReport;
  bool _loading = true;
  bool _previewOffline = false;
  bool _isSatellite = false;
  bool _splitsExpanded = false;
  int? _selectedSegmentIndex; // Hanya aktif pada mode Hiking (null = Semua)
  double? _scrubProgress; // 0.0..1.0 saat memutar atau menggeser grafik elevasi

  @override
  void initState() {
    super.initState();
    _playbackController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 9),
    )
      ..addListener(_onPlaybackTick)
      ..addStatusListener(_onPlaybackStatus);
    _entryController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 820),
    );
    _sportReport = SessionSportScienceReport.fromSession(
      session: widget.session,
      points: _points,
      weightKg: BodyMetricsStore.instance.effectiveWeightKg,
    );
    unawaited(_loadPoints());
  }

  @override
  void dispose() {
    _playbackController.removeListener(_onPlaybackTick);
    _playbackController.removeStatusListener(_onPlaybackStatus);
    _playbackController.dispose();
    _entryController.dispose();
    super.dispose();
  }

  void _onPlaybackTick() {
    if (!mounted) return;
    setState(() {
      _scrubProgress = _playbackController.value;
    });
  }

  void _onPlaybackStatus(AnimationStatus status) {
    if (!mounted) return;
    if (status == AnimationStatus.completed) {
      setState(() {
        _scrubProgress = 1.0;
      });
    }
  }

  Future<void> _loadPoints() async {
    List<TrackPoint> pts = const <TrackPoint>[];
    List<KartuGeoPoint> fallbackGeo = const <KartuGeoPoint>[];
    List<SegmentDeltaRow> segments = const <SegmentDeltaRow>[];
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
      if (!widget.session.isJogging) {
        final sample = HikeSample(session: widget.session, points: pts);
        final routeKey =
            TrailSegmentComparisonBuilder.routeKeyForSession(widget.session);
        final gpxPath =
            TrailSegmentComparisonBuilder.resolveGpxAssetPath(widget.session);
        Map<String, List<TrackWaypoint>> waypointsByRoute =
            const <String, List<TrackWaypoint>>{};
        if (gpxPath != null && gpxPath.isNotEmpty) {
          try {
            final route = await GpxLoader.loadAsset(gpxPath);
            waypointsByRoute = <String, List<TrackWaypoint>>{
              routeKey: route.waypoints,
            };
          } catch (_) {}
        }
        final groups = TrailSegmentComparisonBuilder.buildGroups(
          <HikeSample>[sample],
          waypointsByRouteKey: waypointsByRoute,
        );
        if (groups.isNotEmpty) {
          segments = groups.first.segments;
        }
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _points = pts;
      _fallbackGeoPoints = fallbackGeo;
      _hikingSegments = segments;
      _sportReport = SessionSportScienceReport.fromSession(
        session: widget.session,
        points: pts,
        weightKg: BodyMetricsStore.instance.effectiveWeightKg,
      );
      _loading = false;
    });
    if (MediaQuery.disableAnimationsOf(context)) {
      _entryController.value = 1.0;
    } else {
      unawaited(_entryController.forward(from: 0.0));
    }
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

  List<KartuGeoPoint> _allGeoPoints() {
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

  /// Rentang fraksi [0..1] tiap segmen pos pendakian di sepanjang profil elevasi.
  List<_ElevationSegmentBand> _segmentBands() {
    if (widget.session.isJogging || _hikingSegments.isEmpty) {
      return const <_ElevationSegmentBand>[];
    }
    final totalDist = _hikingSegments.fold<double>(
      0.0,
      (sum, row) => sum + math.max(0.0, row.latest.distanceM),
    );
    final bands = <_ElevationSegmentBand>[];
    var cursor = 0.0;
    for (var i = 0; i < _hikingSegments.length; i++) {
      final row = _hikingSegments[i];
      final span = totalDist > 1.0
          ? (math.max(0.0, row.latest.distanceM) / totalDist)
          : (1.0 / _hikingSegments.length);
      final end = (i == _hikingSegments.length - 1)
          ? 1.0
          : (cursor + span).clamp(cursor + 0.02, 1.0);
      bands.add(
        _ElevationSegmentBand(
          index: i,
          label: row.label,
          startFrac: cursor,
          endFrac: end,
          elevationGainM: row.latest.elevationGainM,
          avgGradePercent: row.latest.avgGradePercent,
        ),
      );
      cursor = end;
    }
    return bands;
  }

  /// Indeks titik awal dan akhir pada rute penuh untuk menyorot segmen terpilih.
  ({int start, int end})? _highlightIndexRange(
    List<KartuGeoPoint> all,
    List<_ElevationSegmentBand> bands,
  ) {
    final segIdx = _selectedSegmentIndex;
    if (segIdx == null ||
        segIdx < 0 ||
        segIdx >= bands.length ||
        all.length < 4) {
      return null;
    }
    final band = bands[segIdx];
    final start =
        (band.startFrac * (all.length - 1)).floor().clamp(0, all.length - 2);
    final end = (band.endFrac * (all.length - 1))
        .ceil()
        .clamp(start + 1, all.length - 1);
    return (start: start, end: end);
  }

  double? _gradeAtProgress(List<KartuGeoPoint> pts, double? progress) {
    if (progress == null || pts.length < 3) return null;
    final idx = (progress.clamp(0.0, 1.0) * (pts.length - 1)).round();
    final halfWin = math.max(1, (pts.length * 0.025).round());
    final aIdx = (idx - halfWin).clamp(0, pts.length - 2);
    final bIdx = (idx + halfWin).clamp(aIdx + 1, pts.length - 1);
    final aAlt = pts[aIdx].altitudeM;
    final bAlt = pts[bIdx].altitudeM;
    if (aAlt == null || bAlt == null || !aAlt.isFinite || !bAlt.isFinite) {
      return null;
    }
    var horiz = 0.0;
    for (var i = aIdx + 1; i <= bIdx; i++) {
      horiz += distanceMeters(
        LatLng(pts[i - 1].lat, pts[i - 1].lon),
        LatLng(pts[i].lat, pts[i].lon),
      );
    }
    if (horiz < 8.0) return null;
    return (((bAlt - aAlt) / horiz) * 100.0).clamp(-45.0, 45.0);
  }

  double? _maxGradePercent(List<KartuGeoPoint> pts) {
    if (pts.length >= 4) {
      double? best;
      final step = math.max(1, pts.length ~/ 36);
      for (var i = 0; i < pts.length - step; i += step) {
        final aAlt = pts[i].altitudeM;
        final bAlt = pts[i + step].altitudeM;
        if (aAlt == null || bAlt == null) continue;
        var horiz = 0.0;
        for (var j = i + 1; j <= i + step; j++) {
          horiz += distanceMeters(
            LatLng(pts[j - 1].lat, pts[j - 1].lon),
            LatLng(pts[j].lat, pts[j].lon),
          );
        }
        if (horiz < 12.0) continue;
        final g = (((bAlt - aAlt) / horiz) * 100.0).clamp(-45.0, 45.0);
        if (best == null || g > best) best = g;
      }
      if (best != null) return best;
    }
    if (widget.session.distanceM > 50) {
      final gain = canonicalSessionElevationGain(widget.session);
      if (gain > 0) {
        return ((gain / widget.session.distanceM) * 100.0).clamp(0.0, 45.0);
      }
    }
    return null;
  }

  double? _localPaceAtProgress(double? progress, double? fallbackAvgPace) {
    if (progress == null || _points.length < 4) return fallbackAvgPace;
    final idx = (progress.clamp(0.0, 1.0) * (_points.length - 1)).round();
    final halfWin = math.max(2, (_points.length * 0.04).round());
    final aIdx = (idx - halfWin).clamp(0, _points.length - 2);
    final bIdx = (idx + halfWin).clamp(aIdx + 1, _points.length - 1);
    final dt = _points[bIdx]
            .timestampUtc
            .difference(_points[aIdx].timestampUtc)
            .inMilliseconds /
        1000.0;
    if (dt < 4.0) return fallbackAvgPace;
    var dist = 0.0;
    for (var i = aIdx + 1; i <= bIdx; i++) {
      dist += distanceMeters(_points[i - 1].position, _points[i].position);
    }
    if (dist < 15.0) return fallbackAvgPace;
    return (dt / (dist / 1000.0)).clamp(150.0, 3600.0);
  }

  List<double> _elevationSamplesFor(List<KartuGeoPoint> pts) {
    final raw = <double>[];
    for (final p in pts) {
      final alt = p.altitudeM;
      if (alt != null && alt.isFinite) {
        raw.add(alt);
      }
    }
    if (raw.length >= 2) {
      if (raw.length <= 72) return raw;
      final out = <double>[];
      final step = (raw.length - 1) / 71.0;
      for (var i = 0; i < 72; i++) {
        out.add(raw[(i * step).round().clamp(0, raw.length - 1)]);
      }
      return out;
    }
    return const <double>[];
  }

  KartuGeoPoint? _pointAtProgress(List<KartuGeoPoint> pts, double? progress) {
    if (progress == null || pts.length < 2) return null;
    final t = progress.clamp(0.0, 1.0);
    final scaled = t * (pts.length - 1);
    final idx = scaled.floor().clamp(0, pts.length - 2);
    final frac = (scaled - idx).clamp(0.0, 1.0);
    final a = pts[idx];
    final b = pts[idx + 1];
    final alt = (a.altitudeM != null && b.altitudeM != null)
        ? a.altitudeM! + (b.altitudeM! - a.altitudeM!) * frac
        : (a.altitudeM ?? b.altitudeM);
    return KartuGeoPoint(
      lat: a.lat + (b.lat - a.lat) * frac,
      lon: a.lon + (b.lon - a.lon) * frac,
      altitudeM: alt,
    );
  }

  double _distanceAtProgress(List<KartuGeoPoint> pts, double progress) {
    if (pts.length < 2) return widget.session.distanceM * progress;
    final t = progress.clamp(0.0, 1.0);
    final targetIdx = (t * (pts.length - 1)).round().clamp(0, pts.length - 1);
    var sum = 0.0;
    for (var i = 1; i <= targetIdx; i++) {
      sum += distanceMeters(
        LatLng(pts[i - 1].lat, pts[i - 1].lon),
        LatLng(pts[i].lat, pts[i].lon),
      );
    }
    return sum;
  }

  void _togglePlayback(List<KartuGeoPoint> scopedPts) {
    if (scopedPts.length < 2) return;
    unawaited(HapticFeedback.selectionClick());
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(() {
        _scrubProgress = (_scrubProgress == null || _scrubProgress! >= 1.0)
            ? 0.5
            : 1.0;
      });
      return;
    }
    if (_playbackController.isAnimating) {
      _playbackController.stop();
      setState(() {});
      return;
    }
    if (_playbackController.value >= 0.99 || _scrubProgress == null) {
      _playbackController.value = 0.0;
    }
    unawaited(_playbackController.forward());
    setState(() {});
  }

  void _resetPlayback() {
    unawaited(HapticFeedback.selectionClick());
    _playbackController.stop();
    _playbackController.value = 0.0;
    setState(() => _scrubProgress = null);
  }

  void _selectSegment(int? index) {
    unawaited(HapticFeedback.selectionClick());
    _playbackController.stop();
    _playbackController.value = 0.0;
    setState(() {
      _selectedSegmentIndex = _selectedSegmentIndex == index ? null : index;
      _scrubProgress = null;
    });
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
          initialSatellite: _isSatellite,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    final s = widget.session;
    final isJogging = s.isJogging;
    final kartu = KartuData.fromSession(s, _points, ensureFallback: true);
    final avgPaceSec = PaceEstimator.computeAveragePaceSecPerKm(
      distanceM: s.distanceM,
      movingSeconds: s.movingSeconds,
    );
    final body = BodyMetricsStore.instance;
    final estKcal = _sportReport.recovery.totalKcal > 0
        ? _sportReport.recovery.totalKcal
        : estimateKcal(
            weightKg: body.effectiveWeightKg,
            movingTime: Duration(seconds: s.movingSeconds),
          );
    final stepResult = resolveSessionSteps(s, heightCm: body.effectiveHeightCm);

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

    final allGeo = _allGeoPoints();
    final segmentBands = _segmentBands();
    final highlightRange = _highlightIndexRange(allGeo, segmentBands);
    final elevationSamples = _elevationSamplesFor(allGeo);
    final activePoint = _pointAtProgress(allGeo, _scrubProgress);
    final isPlaying = _playbackController.isAnimating;
    final activeSegment = (!isJogging &&
            _selectedSegmentIndex != null &&
            _selectedSegmentIndex! < _hikingSegments.length)
        ? _hikingSegments[_selectedSegmentIndex!]
        : null;
    final isScrubbing = _scrubProgress != null;

    final analytics = HiqeoAnalyticsColors.of(context);
    final routeAccent =
        isJogging ? analytics.seriesJogging : analytics.seriesHiking;
    final activeTelemetryAccent = routeAccent;

    final liveDistM = isScrubbing
        ? _distanceAtProgress(allGeo, _scrubProgress!)
        : (activeSegment?.latest.distanceM ?? s.distanceM);
    final liveDurationSec = isScrubbing
        ? (s.movingSeconds * _scrubProgress!).round()
        : (activeSegment?.latest.durationSeconds ?? s.movingSeconds);
    final liveEleM = activePoint?.altitudeM ?? maxEle;
    final liveGradePct = isScrubbing
        ? _gradeAtProgress(allGeo, _scrubProgress)
        : (activeSegment?.latest.avgGradePercent ?? _maxGradePercent(allGeo));
    final livePaceSec = isScrubbing
        ? _localPaceAtProgress(_scrubProgress, avgPaceSec)
        : (activeSegment?.latest.paceSecondsPerKm ?? avgPaceSec);
    final totalGainM = canonicalSessionElevationGain(s);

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
                28 + MediaQuery.paddingOf(context).bottom,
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

                // Hero Gradien Dot-Matrix: tata letak kiri-kanan ringkas
                HiqeoGradientCard(
                  palette: isJogging
                      ? HiqeoMeshPaletteId.limeFjord
                      : HiqeoMeshPaletteId.amberMeadow,
                  borderRadius: 26,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 16,
                  ),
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
                                ? 'STRAVA · ${(s.trailName ?? (isJogging ? 'Lari' : 'Pendakian')).toUpperCase()} · $dateUpper'
                                : (isJogging
                                    ? 'CATATAN JOGGING · $dateUpper'
                                    : '${(s.trailName ?? 'Pendakian').toUpperCase()} · $dateUpper'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.2,
                              color: fgSub,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: <Widget>[
                              Expanded(
                                flex: 6,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.centerLeft,
                                      child: DotMatrixText(
                                        isJogging
                                            ? distKm.toStringAsFixed(1)
                                            : '${(maxEle ?? 0).round()}',
                                        dotSize: 3.1,
                                        dotGap: 1.1,
                                        letterSpacing: 2.8,
                                        color: fg,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      isJogging
                                          ? 'Jarak tempuh (km)'
                                          : (s.reachedSummit
                                              ? 'Elevasi maks (mdpl) · Puncak'
                                              : 'Elevasi maks (mdpl)'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: fgSub,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                flex: 4,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    Text(
                                      isJogging
                                          ? (avgPaceSec == null
                                              ? '- /km'
                                              : '${formatPaceValue(avgPaceSec)} /km')
                                          : '${formatDecimal(distKm)} km',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                        color: fg,
                                        fontFeatures: kHiqeoTabularFigures,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      _formatDuration(s.movingSeconds),
                                      maxLines: 1,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: fgSub,
                                        fontFeatures: kHiqeoTabularFigures,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      '${groupDigits(stepResult.steps)} langkah',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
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
                const SizedBox(height: 24),

                // Seksi Peta Rute & Profil Elevasi Interaktif (mengikuti proporsi & interaksi ref.mp4)
                Column(
                  key: const ValueKey<String>('history-detail-3d-card'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            'Peta rute & profil elevasi',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: prism.textPrimary,
                            ),
                          ),
                        ),
                        if (_previewOffline)
                          Text(
                            'Offline',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: prism.textSecondary,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: SizedBox(
                        height: 232,
                        child: _loading
                            ? ColoredBox(
                                color: prism.isDark
                                    ? const Color(0xFF0E1624)
                                    : const Color(0xFFD6DFEB),
                                child: Center(
                                  child: CircularProgressIndicator(
                                    color: colors.primary,
                                  ),
                                ),
                              )
                            : HiqeoRoute3DMapView(
                                key: _mapKey,
                                points: allGeo,
                                height: 232,
                                showEndpoints: !isJogging,
                                interactive: true,
                                showControls: true,
                                hideMapWatermark: true,
                                showStyleLabelToggle: true,
                                show2D3DToggle: false,
                                allow3D: false,
                                keepAlive: true,
                                showResetButton: false,
                                initialSatellite: _isSatellite,
                                initial3D: false,
                                initialPitchDeg: 0.0,
                                initialBearingDeg: 0.0,
                                isJogging: isJogging,
                                activePoint: activePoint,
                                activeProgress: _scrubProgress,
                                highlightStartIndex: highlightRange?.start,
                                highlightEndIndex: highlightRange?.end,
                                routeColor: routeAccent,
                                fallbackMountainSeed: (maxEle ?? 3145).round(),
                                onStyleChanged: (sat) {
                                  if (mounted && _isSatellite != sat) {
                                    setState(() => _isSatellite = sat);
                                  }
                                },
                                onOfflineChanged: (offline) {
                                  if (mounted && _previewOffline != offline) {
                                    setState(() => _previewOffline = offline);
                                  }
                                },
                                onFullscreenTap: () => unawaited(
                                  _openFullscreenMap(
                                    geoPoints: allGeo,
                                    maxElevationM: maxEle,
                                    avgPaceSecPerKm: avgPaceSec,
                                  ),
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Strip status telemetri hairline + kontrol putar rute
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: prism.cardBorderSubtle,
                            width: 0.75,
                          ),
                        ),
                      ),
                      child: Row(
                        children: <Widget>[
                          Material(
                            color: Colors.transparent,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                              side: BorderSide(
                                color: isPlaying
                                    ? routeAccent
                                    : prism.cardBorderSubtle,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              key: const ValueKey<String>(
                                'history-detail-replay-btn',
                              ),
                              onTap: allGeo.length >= 2
                                  ? () => _togglePlayback(allGeo)
                                  : null,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minHeight: 40,
                                  minWidth: 44,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      Icon(
                                        isPlaying
                                            ? LucideIcons.pause
                                            : LucideIcons.play,
                                        size: 13,
                                        color: isPlaying
                                            ? activeTelemetryAccent
                                            : prism.textPrimary,
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        isPlaying ? 'Jeda' : 'Putar',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: isPlaying
                                              ? activeTelemetryAccent
                                              : prism.textPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              activeSegment != null && !isScrubbing
                                  ? '${activeSegment.label.toUpperCase()} · ${formatKm(activeSegment.latest.distanceM)}'
                                  : isScrubbing
                                      ? '${formatKm(liveDistM)} · ${_formatDuration(liveDurationSec)}'
                                      : '${_formatDuration(s.movingSeconds)} GERAK',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.45,
                                color: prism.textSecondary,
                                fontFeatures: kHiqeoTabularFigures,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (isScrubbing)
                            Semantics(
                              button: true,
                              label: 'Ulang posisi rute',
                              child: InkWell(
                                key: const ValueKey<String>(
                                  'history-detail-replay-reset',
                                ),
                                borderRadius: BorderRadius.circular(8),
                                onTap: _resetPlayback,
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minHeight: 40,
                                    minWidth: 44,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                    ),
                                    child: Center(
                                      child: Text(
                                        'Reset',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: activeTelemetryAccent,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            )
                          else
                            Text(
                              activeSegment != null
                                  ? formatDuration(
                                      activeSegment.latest.durationSeconds,
                                    )
                                  : '↑ ${groupDigits(totalGainM.round())} m',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.4,
                                color: prism.textSecondary,
                                fontFeatures: kHiqeoTabularFigures,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // 4 kolom telemetri tersinkronisasi di atas profil elevasi (gaya ref.mp4)
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: _RefTelemetryCell(
                            label: 'ELEVASI',
                            value: liveEleM == null
                                ? '-'
                                : groupDigits(liveEleM.round()),
                            unit: liveEleM == null
                                ? ''
                                : (isScrubbing ? 'm' : 'm maks'),
                            valueColor: isScrubbing
                                ? activeTelemetryAccent
                                : prism.textPrimary,
                            prism: prism,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _RefTelemetryCell(
                            label: 'GRADIEN',
                            value: liveGradePct == null
                                ? '-'
                                : '${liveGradePct >= 0 && isScrubbing ? '+' : (liveGradePct < 0 ? '-' : '')}${formatDecimal(liveGradePct.abs())}%',
                            unit: liveGradePct == null
                                ? ''
                                : (isScrubbing
                                    ? ''
                                    : (activeSegment != null ? 'rata' : 'maks')),
                            valueColor: isScrubbing
                                ? activeTelemetryAccent
                                : prism.textPrimary,
                            prism: prism,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _RefTelemetryCell(
                            label: 'PACE',
                            value: livePaceSec == null
                                ? '-'
                                : formatPaceValue(livePaceSec),
                            unit: livePaceSec == null ? '' : '/km',
                            valueColor: isScrubbing
                                ? activeTelemetryAccent
                                : prism.textPrimary,
                            prism: prism,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _RefTelemetryCell(
                            label: 'JARAK',
                            value: formatDecimal(
                              (liveDistM / 1000.0).clamp(0.0, 999.0),
                            ),
                            unit: 'km',
                            valueColor: isScrubbing
                                ? activeTelemetryAccent
                                : prism.textPrimary,
                            prism: prism,
                          ),
                        ),
                      ],
                    ),

                    if (elevationSamples.length >= 2) ...<Widget>[
                      const SizedBox(height: 12),
                      AnimatedBuilder(
                        animation: _entryController,
                        builder: (context, _) {
                          final reveal = Curves.easeOutCubic.transform(
                            _entryController.value.clamp(0.0, 1.0),
                          );
                          return _SyncedElevationScrubber(
                            key: const ValueKey<String>(
                              'history-detail-elevation-scrubber',
                            ),
                            samples: elevationSamples,
                            totalDistanceM: s.distanceM,
                            progress: _scrubProgress,
                            revealProgress: reveal,
                            segmentBands: segmentBands,
                            selectedSegmentIndex: _selectedSegmentIndex,
                            accentColor: routeAccent,
                            accentTextColor: activeTelemetryAccent,
                            prism: prism,
                            onScrub: (nextProgress) {
                              if (_playbackController.isAnimating) {
                                _playbackController.stop();
                              }
                              _playbackController.value = nextProgress;
                              setState(() => _scrubProgress = nextProgress);
                            },
                          );
                        },
                      ),
                    ],

                    // Baris pemilih segmen kompak di bawah grafik (gaya ref.mp4: ketuk lagi untuk lepas)
                    if (!isJogging && _hikingSegments.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 12),
                      SingleChildScrollView(
                        key: const ValueKey<String>(
                          'history-hiking-segment-pills',
                        ),
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: <Widget>[
                            for (var i = 0;
                                i < _hikingSegments.length;
                                i++) ...<Widget>[
                              if (i > 0) const SizedBox(width: 8),
                              _SegmentSelectorTile(
                                key: ValueKey<String>('history-segment-pill-$i'),
                                label: _hikingSegments[i].label,
                                gradePercent:
                                    _hikingSegments[i].latest.avgGradePercent,
                                selected: _selectedSegmentIndex == i,
                                accentColor: routeAccent,
                                accentTextColor: activeTelemetryAccent,
                                prism: prism,
                                onTap: () => _selectSegment(i),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                ),

                const HiqeoOpenCanvasDivider(verticalSpacing: 26),

                // Ringkasan Telemetri Open Canvas (2 kolom editorial + Langkah)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Ringkasan telemetri',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: prism.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    _TelemetryPairRow(
                      leftLabel: 'Jarak tempuh',
                      leftValue: '${formatDecimal(distKm)} km',
                      rightLabel: isJogging ? 'Pace rata-rata' : 'Elevasi maks',
                      rightValue: isJogging
                          ? (avgPaceSec == null
                              ? '- /km'
                              : '${formatPaceValue(avgPaceSec)} /km')
                          : (maxEle != null
                              ? '${formatElevationValue(maxEle)} mdpl'
                              : '-'),
                      prism: prism,
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Divider(
                        height: 0.75,
                        thickness: 0.75,
                        color: prism.cardBorderSubtle,
                      ),
                    ),
                    _TelemetryPairRow(
                      leftLabel: 'Waktu bergerak',
                      leftValue: _formatDuration(s.movingSeconds),
                      rightLabel: 'Tanjakan',
                      rightValue:
                          '+${formatElevationValue(canonicalSessionElevationGain(s))} m',
                      prism: prism,
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Divider(
                        height: 0.75,
                        thickness: 0.75,
                        color: prism.cardBorderSubtle,
                      ),
                    ),
                    _TelemetryPairRow(
                      key: const ValueKey<String>('history-detail-steps-row'),
                      leftLabel: 'Langkah',
                      leftValue: groupDigits(stepResult.steps),
                      rightLabel: 'Perkiraan kalori',
                      rightValue: '${groupDigits(estKcal.round())} kkal',
                      prism: prism,
                    ),
                  ],
                ),

                const HiqeoOpenCanvasDivider(verticalSpacing: 26),

                // Grafik Radial Kelopak Membulat (4 sektor interaktif + medali Hiqeo)
                TerrainDistributionCard(distribution: _sportReport.terrain),

                const HiqeoOpenCanvasDivider(verticalSpacing: 26),

                // Bagian Bawah: Split Pace & GAP serta Energi & Hidrasi (stacked lega di ponsel, 2 kolom di layar lebar)
                LayoutBuilder(
                  key: const ValueKey<String>('history-detail-bottom-2col'),
                  builder: (context, constraints) {
                    final useWideTwoCol =
                        constraints.maxWidth >= 560 && !_splitsExpanded;
                    if (useWideTwoCol) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Expanded(
                            flex: 12,
                            child: KmPaceSplitCard(
                              splitReport: _sportReport.kmSplits,
                              compact: false,
                              expanded: _splitsExpanded,
                              onToggleExpand: _sportReport.kmSplits.splits.length >
                                      6
                                  ? () => setState(
                                        () => _splitsExpanded = !_splitsExpanded,
                                      )
                                  : null,
                            ),
                          ),
                          const SizedBox(width: 24),
                          Expanded(
                            flex: 9,
                            child: RecoveryHydrationCard(
                              recovery: _sportReport.recovery,
                              compact: true,
                            ),
                          ),
                        ],
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        KmPaceSplitCard(
                          splitReport: _sportReport.kmSplits,
                          compact: false,
                          expanded: _splitsExpanded,
                          onToggleExpand: _sportReport.kmSplits.splits.length > 6
                              ? () => setState(
                                    () => _splitsExpanded = !_splitsExpanded,
                                  )
                              : null,
                        ),
                        const HiqeoOpenCanvasDivider(verticalSpacing: 26),
                        RecoveryHydrationCard(
                          recovery: _sportReport.recovery,
                          compact: false,
                        ),
                      ],
                    );
                  },
                ),

                const HiqeoOpenCanvasDivider(verticalSpacing: 22),
                const SportScienceDisclaimerBanner(),
                const SizedBox(height: 18),

                SizedBox(
                  height: 52,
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
                        fontSize: 15,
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

class _ElevationSegmentBand {
  const _ElevationSegmentBand({
    required this.index,
    required this.label,
    required this.startFrac,
    required this.endFrac,
    required this.elevationGainM,
    required this.avgGradePercent,
  });

  final int index;
  final String label;
  final double startFrac;
  final double endFrac;
  final double elevationGainM;
  final double avgGradePercent;
}

class _RefTelemetryCell extends StatelessWidget {
  const _RefTelemetryCell({
    required this.label,
    required this.value,
    required this.unit,
    required this.valueColor,
    required this.prism,
  });

  final String label;
  final String value;
  final String unit;
  final Color valueColor;
  final HiqeoPrismTheme prism;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.75,
            color: prism.textSecondary,
          ),
        ),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                value,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: valueColor,
                  fontFeatures: kHiqeoTabularFigures,
                ),
              ),
              if (unit.isNotEmpty) ...<Widget>[
                const SizedBox(width: 2.5),
                Text(
                  unit,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                    color: prism.textSecondary,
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

class _SegmentSelectorTile extends StatelessWidget {
  const _SegmentSelectorTile({
    super.key,
    required this.label,
    required this.gradePercent,
    required this.selected,
    required this.accentColor,
    required this.accentTextColor,
    required this.prism,
    required this.onTap,
  });

  final String label;
  final double gradePercent;
  final bool selected;
  final Color accentColor;
  final Color accentTextColor;
  final HiqeoPrismTheme prism;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final gradeText =
        '${gradePercent >= 0 ? '' : '-'}${formatDecimal(gradePercent.abs())}%';
    return Semantics(
      button: true,
      selected: selected,
      label: '$label, gradien $gradeText',
      child: Material(
        color: selected
            ? accentColor.withValues(alpha: prism.isDark ? 0.14 : 0.10)
            : (prism.isDark
                ? Colors.white.withValues(alpha: 0.03)
                : Colors.white.withValues(alpha: 0.65)),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: selected ? accentColor : prism.cardBorderSubtle,
            width: selected ? 1.4 : 0.9,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w700,
                      color: prism.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    gradeText,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: selected ? accentTextColor : prism.textSecondary,
                      fontFeatures: kHiqeoTabularFigures,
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

class _SyncedElevationScrubber extends StatelessWidget {
  const _SyncedElevationScrubber({
    super.key,
    required this.samples,
    required this.totalDistanceM,
    required this.progress,
    required this.revealProgress,
    required this.segmentBands,
    required this.selectedSegmentIndex,
    required this.accentColor,
    required this.accentTextColor,
    required this.prism,
    required this.onScrub,
  });

  final List<double> samples;
  final double totalDistanceM;
  final double? progress;
  final double revealProgress;
  final List<_ElevationSegmentBand> segmentBands;
  final int? selectedSegmentIndex;
  final Color accentColor;
  final Color accentTextColor;
  final HiqeoPrismTheme prism;
  final ValueChanged<double> onScrub;

  void _updateFromDx(double dx, double width) {
    if (width <= 0) return;
    onScrub((dx / width).clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    final totalKm = (totalDistanceM / 1000.0).clamp(0.0, 999.0);
    final tick1 = totalKm > 0 ? formatDecimal(totalKm / 3.0) : '';
    final tick2 = totalKm > 0 ? formatDecimal((totalKm * 2.0) / 3.0) : '';
    final tickEnd = totalKm > 0 ? '${formatDecimal(totalKm)} KM' : 'KM';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          height: 116,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => _updateFromDx(d.localPosition.dx, w),
                onHorizontalDragStart: (d) =>
                    _updateFromDx(d.localPosition.dx, w),
                onHorizontalDragUpdate: (d) =>
                    _updateFromDx(d.localPosition.dx, w),
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _SyncedElevationPainter(
                      samples: samples,
                      progress: progress,
                      revealProgress: revealProgress,
                      segmentBands: segmentBands,
                      selectedSegmentIndex: selectedSegmentIndex,
                      lineColor: accentColor,
                      accentTextColor: accentTextColor,
                      hairline: prism.cardBorderSubtle,
                      labelColor: prism.textSecondary,
                      isDark: prism.isDark,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Text(
              '0',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: prism.textSecondary,
                fontFeatures: kHiqeoTabularFigures,
              ),
            ),
            if (tick1.isNotEmpty)
              Text(
                tick1,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: prism.textSecondary,
                  fontFeatures: kHiqeoTabularFigures,
                ),
              ),
            if (tick2.isNotEmpty)
              Text(
                tick2,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: prism.textSecondary,
                  fontFeatures: kHiqeoTabularFigures,
                ),
              ),
            Text(
              tickEnd,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
                color: prism.textSecondary,
                fontFeatures: kHiqeoTabularFigures,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _SyncedElevationPainter extends CustomPainter {
  const _SyncedElevationPainter({
    required this.samples,
    required this.progress,
    required this.revealProgress,
    required this.segmentBands,
    required this.selectedSegmentIndex,
    required this.lineColor,
    required this.accentTextColor,
    required this.hairline,
    required this.labelColor,
    required this.isDark,
  });

  final List<double> samples;
  final double? progress;
  final double revealProgress;
  final List<_ElevationSegmentBand> segmentBands;
  final int? selectedSegmentIndex;
  final Color lineColor;
  final Color accentTextColor;
  final Color hairline;
  final Color labelColor;
  final bool isDark;

  void _drawDashedHorizontalLine(Canvas canvas, double y, double width) {
    final paint = Paint()
      ..color = hairline
      ..strokeWidth = 0.75;
    var x = 0.0;
    while (x < width) {
      canvas.drawLine(
        Offset(x, y),
        Offset(math.min(x + 3.5, width), y),
        paint,
      );
      x += 7.5;
    }
  }

  void _drawTinyLabel(
    Canvas canvas,
    String text,
    Offset offset, {
    required Color color,
    FontWeight weight = FontWeight.w600,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: weight,
          color: color,
          fontFeatures: kHiqeoTabularFigures,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, offset);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (samples.length < 2 || size.width <= 0 || size.height <= 0) return;

    final minVal = samples.reduce(math.min);
    final maxVal = samples.reduce(math.max);
    final span = math.max(maxVal - minVal, 20.0);
    final midVal = minVal + span * 0.5;
    const topPad = 20.0;
    const bottomPad = 6.0;
    final usableH = math.max(12.0, size.height - topPad - bottomPad);

    // Garis kisi horizontal putus-putus + label ketinggian halus (gaya ref.mp4)
    final topGridY = topPad + usableH * 0.14;
    final midGridY = topPad + usableH * 0.56;
    _drawDashedHorizontalLine(canvas, topGridY, size.width);
    _drawDashedHorizontalLine(canvas, midGridY, size.width);
    _drawTinyLabel(
      canvas,
      '${groupDigits(maxVal.round())} M',
      Offset(0, topGridY - 12),
      color: labelColor.withValues(alpha: 0.72),
    );
    _drawTinyLabel(
      canvas,
      '${groupDigits(midVal.round())} M',
      Offset(0, midGridY - 12),
      color: labelColor.withValues(alpha: 0.58),
    );

    // Garis dasar tipis
    canvas.drawLine(
      Offset(0, size.height - 0.5),
      Offset(size.width, size.height - 0.5),
      Paint()
        ..color = hairline
        ..strokeWidth = 0.75,
    );

    final pts = <Offset>[];
    for (var i = 0; i < samples.length; i++) {
      final x = (i / (samples.length - 1)) * size.width;
      final norm = (samples[i] - minVal) / span;
      final y = topPad + usableH * (1.0 - norm);
      pts.add(Offset(x, y));
    }

    final fullPath = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      final prev = pts[i - 1];
      final curr = pts[i];
      final midX = (prev.dx + curr.dx) * 0.5;
      fullPath.cubicTo(midX, prev.dy, midX, curr.dy, curr.dx, curr.dy);
    }

    final fillPath = Path.from(fullPath)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    final hasSelection = selectedSegmentIndex != null &&
        selectedSegmentIndex! >= 0 &&
        selectedSegmentIndex! < segmentBands.length;
    final revealW = size.width * revealProgress.clamp(0.0, 1.0);

    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, revealW, size.height));

    // Isi area dasar kurva
    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            lineColor.withValues(
              alpha: hasSelection ? 0.06 : (isDark ? 0.14 : 0.10),
            ),
            lineColor.withValues(alpha: 0.0),
          ],
        ).createShader(Offset.zero & size),
    );

    // Pita sorotan segmen tanjakan di bawah kurva (gaya ref.mp4)
    for (final band in segmentBands) {
      final isThisSelected = hasSelection && band.index == selectedSegmentIndex;
      if (hasSelection && !isThisSelected) continue;
      if (!hasSelection && band.elevationGainM < 20) continue;
      final bx0 = band.startFrac * size.width;
      final bx1 = band.endFrac * size.width;
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(bx0, 0, math.max(0.0, bx1 - bx0), size.height));
      canvas.drawPath(
        fillPath,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              lineColor.withValues(
                alpha: isThisSelected
                    ? (isDark ? 0.52 : 0.38)
                    : (isDark ? 0.30 : 0.22),
              ),
              lineColor.withValues(alpha: isThisSelected ? 0.12 : 0.04),
            ],
          ).createShader(Offset.zero & size),
      );
      canvas.restore();
    }

    // Garis kurva utama (redup saat segmen diisolasi atau sedang di-scrub)
    canvas.drawPath(
      fullPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = hasSelection ? 1.5 : 1.9
        ..strokeCap = StrokeCap.round
        ..color = hasSelection
            ? lineColor.withValues(alpha: 0.22)
            : (progress != null ? lineColor.withValues(alpha: 0.55) : lineColor),
    );

    // Sorotan kurva segmen terpilih + label elevasi +XXX M di puncak segmen
    if (hasSelection) {
      final band = segmentBands[selectedSegmentIndex!];
      final bx0 = band.startFrac * size.width;
      final bx1 = band.endFrac * size.width;
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(bx0, 0, math.max(0.0, bx1 - bx0), size.height));
      canvas.drawPath(
        fullPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round
          ..color = lineColor,
      );
      canvas.restore();

      final startIdx = (band.startFrac * (pts.length - 1))
          .floor()
          .clamp(0, pts.length - 1);
      final endIdx = (band.endFrac * (pts.length - 1))
          .ceil()
          .clamp(startIdx, pts.length - 1);
      var peakPt = pts[startIdx];
      for (var i = startIdx + 1; i <= endIdx; i++) {
        if (pts[i].dy < peakPt.dy) peakPt = pts[i];
      }
      final gainTag = '+${groupDigits(band.elevationGainM.round())} M';
      final tp = TextPainter(
        text: TextSpan(
          text: gainTag,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w800,
            color: accentTextColor,
            fontFeatures: kHiqeoTabularFigures,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final tagX = (peakPt.dx - tp.width / 2)
          .clamp(0.0, math.max(0.0, size.width - tp.width))
          .toDouble();
      final tagY = math.max(2.0, peakPt.dy - 16.0);
      tp.paint(canvas, Offset(tagX, tagY));
    }

    canvas.restore();

    final p = progress?.clamp(0.0, 1.0);
    if (p != null) {
      final scaled = p * (pts.length - 1);
      final idx = scaled.floor().clamp(0, pts.length - 2);
      final frac = (scaled - idx).clamp(0.0, 1.0);
      final cursorPt = Offset.lerp(pts[idx], pts[idx + 1], frac)!;

      if (!hasSelection) {
        canvas.save();
        canvas.clipRect(Rect.fromLTWH(0, 0, cursorPt.dx, size.height));
        canvas.drawPath(
          fullPath,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.3
            ..strokeCap = StrokeCap.round
            ..color = lineColor,
        );
        canvas.restore();
      }

      canvas.drawLine(
        Offset(cursorPt.dx, 0),
        Offset(cursorPt.dx, size.height),
        Paint()
          ..color = (isDark ? Colors.white : const Color(0xFF0F172A))
              .withValues(alpha: 0.42)
          ..strokeWidth = 1.0,
      );
      canvas.drawCircle(
        cursorPt,
        7.0,
        Paint()..color = lineColor.withValues(alpha: 0.28),
      );
      canvas.drawCircle(
        cursorPt,
        4.4,
        Paint()..color = isDark ? const Color(0xFF080B12) : Colors.white,
      );
      canvas.drawCircle(
        cursorPt,
        2.9,
        Paint()..color = lineColor,
      );
    }
  }

  @override
  bool shouldRepaint(_SyncedElevationPainter oldDelegate) =>
      oldDelegate.samples != samples ||
      oldDelegate.progress != progress ||
      oldDelegate.revealProgress != revealProgress ||
      oldDelegate.segmentBands != segmentBands ||
      oldDelegate.selectedSegmentIndex != selectedSegmentIndex ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.accentTextColor != accentTextColor ||
      oldDelegate.isDark != isDark;
}

class _TelemetryPairRow extends StatelessWidget {
  const _TelemetryPairRow({
    super.key,
    required this.leftLabel,
    required this.leftValue,
    required this.rightLabel,
    required this.rightValue,
    required this.prism,
  });

  final String leftLabel;
  final String leftValue;
  final String rightLabel;
  final String rightValue;
  final HiqeoPrismTheme prism;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  leftLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: prism.textSecondary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  leftValue,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                    color: prism.textPrimary,
                    fontFeatures: kHiqeoTabularFigures,
                  ),
                ),
              ],
            ),
          ),
          VerticalDivider(
            width: 24,
            thickness: 0.75,
            color: prism.cardBorderSubtle,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  rightLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: prism.textSecondary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  rightValue,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                    color: prism.textPrimary,
                    fontFeatures: kHiqeoTabularFigures,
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
