import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geo_utils/geo_utils.dart' show LatLng;
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/ui/prism/prism.dart';
import '../../../design/gooey/gooey_selector.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/hiqeo_button.dart';
import '../../../design/widgets/line_icons.dart';
import '../../../infrastructure/database/app_database.dart';
import '../../../infrastructure/database/database_connection.dart';
import '../../../infrastructure/database/repositories/drift_tracking_repository.dart';
import '../../map/domain/map_package.dart';
import '../../map/domain/mountain_pack.dart';
import '../../map/domain/mountain_pack_data.dart';
import '../../tracking/domain/tracking_repository.dart';
import '../../tracking/domain/tracking_session.dart';
import '../../trails/data/gpx_loader.dart';
import '../../trails/domain/track_route.dart';
import '../application/plus_navigation.dart';
import '../domain/hike_analytics.dart';
import '../domain/plus_format.dart';
import '../domain/route_estimate.dart';
import '../infrastructure/device_sharing.dart';
import '../plus_content_dependencies.dart';
import 'widgets/plus_widgets.dart';

/// D3 Estimasi & Kalkulator Pendakian Lokal.
///
/// Jika dibuka dengan data gunung/jalur nyata (mis. dari Siap Naik atau katalog
/// gunung), menghitung durasi naik/turun, logistik air/kalori, dan ETA tiap pos
/// secara real-time di perangkat memakai Naismith's Rule + Tobler dengan 0 beban DB.
class RouteEstimatePage extends StatefulWidget {
  const RouteEstimatePage({
    super.key,
    required this.route,
    this.repository,
    this.sharer,
    this.nowLocal,
    this.assetBundle,
  });

  final PlusRouteContext route;
  final TrackingRepository? repository;
  final PlusTextSharer? sharer;
  final DateTime? nowLocal;
  final AssetBundle? assetBundle;

  @override
  State<RouteEstimatePage> createState() => _RouteEstimatePageState();
}

class _RouteEstimatePageState extends State<RouteEstimatePage> {
  // Mode kalkulator interaktif (0 beban database)
  bool _calculatorMode = false;
  late double _distanceM;
  late double _elevationGainM;
  late double _basecampElevM;
  late double _summitElevM;
  String? _trailLabel;
  LatLng? _centerCoord;
  List<TrackWaypoint> _waypoints = const <TrackWaypoint>[];
  HikingPace _pace = HikingPace.normal;
  CarrierLoad _load = CarrierLoad.sedang;
  late TimeOfDay _startTime;
  final Set<String> _checkedGearIds = <String>{};

  // Mode legacy berbasis kecepatan pribadi
  AppDatabase? _database;
  bool _loading = true;
  String? _error;
  double? _paceKmh;
  RouteEstimate? _estimate;

  PlusTextSharer get _sharer =>
      widget.sharer ?? PlusContentDependencies.textSharer;

  @override
  void initState() {
    super.initState();
    final refNow = widget.nowLocal ?? DateTime(2026, 6, 1, 6, 0);
    _startTime = widget.nowLocal != null
        ? TimeOfDay(hour: refNow.hour, minute: refNow.minute)
        : const TimeOfDay(hour: 6, minute: 0);

    final matched = _matchCatalogTarget();
    final useCalculator = widget.route.hasCalculatorMetadata ||
        (widget.repository == null && matched.pack != null);

    if (useCalculator) {
      _calculatorMode = true;
      _loading = false;
      _seedCalculatorMetrics(matched.pack, matched.trail);
      if (matched.gpxAssetPath != null) {
        unawaited(_hydrateWaypointsFromGpx(matched.gpxAssetPath!));
      }
    } else {
      _distanceM = 0;
      _elevationGainM = 0;
      _basecampElevM = 0;
      _summitElevM = 0;
      unawaited(_loadLegacy());
    }
  }

  ({MountainPack? pack, MapTrail? trail, String? gpxAssetPath})
      _matchCatalogTarget() {
    final packs = MountainPackData.createDefaultPacks();
    final needleId = widget.route.mountainId?.trim().toLowerCase();
    final lowerName = widget.route.name.trim().toLowerCase();

    MountainPack? pack;
    for (final candidate in packs) {
      if (needleId != null && candidate.id.toLowerCase() == needleId) {
        pack = candidate;
        break;
      }
      if (lowerName.contains(candidate.name.toLowerCase()) ||
          candidate.name.toLowerCase().contains(lowerName) ||
          lowerName.contains(candidate.id.toLowerCase())) {
        pack = candidate;
        break;
      }
    }

    MapTrail? trail;
    if (pack != null && pack.package.trails.isNotEmpty) {
      final tId = widget.route.trailId?.trim().toLowerCase();
      final tName = widget.route.trailName?.trim().toLowerCase();
      for (final t in pack.package.trails) {
        if ((tId != null && t.id.toLowerCase() == tId) ||
            (tName != null && t.name.toLowerCase() == tName) ||
            lowerName.contains(t.name.toLowerCase())) {
          trail = t;
          break;
        }
      }
      trail ??= pack.package.trails.first;
    }

    final gpxAssetPath =
        widget.route.gpxAssetPath ?? trail?.gpxAssetPath ?? pack?.gpxAssetPath;
    return (pack: pack, trail: trail, gpxAssetPath: gpxAssetPath);
  }

  void _seedCalculatorMetrics(MountainPack? pack, MapTrail? trail) {
    _trailLabel = widget.route.trailName ?? trail?.name;
    final pts = widget.route.points.isNotEmpty
        ? widget.route.points
        : (trail?.points ?? const <LatLng>[]);
    final ptsDistance = pts.length >= 2 ? routeDistanceM(pts) : 0.0;
    _distanceM = widget.route.distanceM ??
        trail?.distanceM ??
        (ptsDistance >= 100 ? ptsDistance : 6000.0);

    _summitElevM = widget.route.summitElevationM ??
        trail?.maxElevationM ??
        (pack?.elevationM.toDouble() ?? 2800.0);
    _elevationGainM = widget.route.elevationGainM ??
        trail?.elevationGainM ??
        (_summitElevM * 0.45).clamp(400.0, 2200.0);
    _basecampElevM = widget.route.basecampElevationM ??
        (_summitElevM - _elevationGainM).clamp(300.0, 3500.0);
    _centerCoord = widget.route.summitCoord ??
        (pts.isNotEmpty
            ? routeCenter(pts)
            : pack?.package.offline.bounds.center);
  }

  Future<void> _hydrateWaypointsFromGpx(String assetPath) async {
    try {
      final loaded = await GpxLoader.loadAsset(
        assetPath,
        bundle: widget.assetBundle,
      );
      if (!mounted) return;
      setState(() {
        if (loaded.totalDistanceM >= 100) {
          _distanceM = loaded.totalDistanceM;
        }
        if (loaded.totalElevationGainM >= 50) {
          _elevationGainM = loaded.totalElevationGainM;
        }
        if (loaded.points.isNotEmpty && loaded.points.first.ele != null) {
          _basecampElevM = loaded.points.first.ele!;
        } else if (loaded.minElevationM != null) {
          _basecampElevM = loaded.minElevationM!;
        }
        if (loaded.summitPoint?.ele != null) {
          _summitElevM = loaded.summitPoint!.ele!;
        } else if (loaded.maxElevationM != null) {
          _summitElevM = loaded.maxElevationM!;
        }
        if (loaded.points.isNotEmpty) {
          _centerCoord ??= routeCenter(loaded.positions);
        }
        if (loaded.waypoints.isNotEmpty) {
          _waypoints = loaded.waypoints;
        }
      });
    } catch (_) {
      // Asset GPX opsional jika tidak dibundel di test runner.
    }
  }

  @override
  void dispose() {
    final database = _database;
    if (database != null) unawaited(database.close());
    super.dispose();
  }

  Future<TrackingRepository?> _openRepository() async {
    final injected = widget.repository;
    if (injected != null) return injected;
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

  Future<void> _loadLegacy() async {
    if (!widget.route.hasPath) {
      setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final repository = await _openRepository();
    if (!mounted) return;
    if (repository == null) {
      setState(() {
        _loading = false;
        _error = 'Data pendakian lokal belum dapat dibuka.';
      });
      return;
    }
    try {
      final sessions = await repository.watchSessions().first;
      final completed = sessions
          .where((session) => session.status == TrackingSessionStatus.completed)
          .toList();
      final pace = personalPaceKmh(completed);
      final estimate = RouteEstimate.build(
        routeName: widget.route.name,
        points: widget.route.points,
        nowLocal: widget.nowLocal ?? DateTime.now(),
        paceKmh: pace,
      );
      if (!mounted) return;
      setState(() {
        _paceKmh = pace;
        _estimate = estimate;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Riwayat pendakian belum dapat dibaca.';
      });
    }
  }

  HikingPlanEstimate _calculateForStart(DateTime startLocal) {
    return HikingPlanEstimate.calculate(
      routeName: widget.route.name,
      trailName: _trailLabel,
      distanceM: _distanceM,
      elevationGainM: _elevationGainM,
      basecampElevationM: _basecampElevM,
      summitElevationM: _summitElevM,
      startLocal: startLocal,
      pace: _pace,
      load: _load,
      centerCoord: _centerCoord,
      waypoints: _waypoints,
    );
  }

  HikingPlanEstimate _buildPlanEstimate() {
    final baseDay = widget.nowLocal ?? DateTime.now();
    final startLocal = DateTime(
      baseDay.year,
      baseDay.month,
      baseDay.day,
      _startTime.hour,
      _startTime.minute,
    );
    return _calculateForStart(startLocal);
  }

  /// Menghitung jam mulai otomatis (kelipatan 15 menit) agar estimasi kembali
  /// ke basecamp masuk sebelum matahari terbenam.
  DateTime? _computeRecommendedEarlierStart(HikingPlanEstimate plan) {
    final sunset = plan.sunsetLocal;
    if (sunset == null || plan.fitsBeforeSunset != false) return null;
    final dayZero = DateTime(
      plan.startLocal.year,
      plan.startLocal.month,
      plan.startLocal.day,
    );
    final rawTarget = sunset
        .subtract(const Duration(minutes: 15))
        .subtract(plan.totalRoundTrip);
    final rawMins = rawTarget.difference(dayZero).inMinutes;
    final flooredMins = (rawMins ~/ 15) * 15;
    final startMins = plan.startLocal.difference(dayZero).inMinutes;

    // Cari slot paling siang (kelipatan 15 menit) yang memastikan turun sebelum gelap.
    final upperMins = math.min(startMins - 15, flooredMins + 30);
    for (var mins = upperMins; mins >= 0; mins -= 15) {
      final candidate = dayZero.add(Duration(minutes: mins));
      final probe = _calculateForStart(candidate);
      if (probe.fitsBeforeSunset == true) {
        return candidate;
      }
    }
    return null;
  }

  Future<void> _pickStartTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _startTime,
    );
    if (picked != null && mounted) {
      setState(() => _startTime = picked);
    }
  }

  Future<void> _shareSummary(String text, String routeName) async {
    final ok = await _sharer.share(text, subject: 'Estimasi $routeName');
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Ringkasan itinerary siap dibagikan.'
                : 'Lembar berbagi tidak tersedia di perangkat ini.',
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);

    if (_calculatorMode) {
      final plan = _buildPlanEstimate();
      return PlusScrollPage(
        topBar: PlusTopBar(
          title: 'Estimasi & itinerary',
          subtitle: widget.route.name,
          onBack: () => Navigator.of(context).maybePop(),
        ),
        bottomBar: HiqeoButton(
          label: 'Bagikan itinerary',
          leading: HiqeoIcon(
            HiqeoIcons.share,
            size: 18,
            color: colors.onPrimary,
          ),
          onPressed: () =>
              unawaited(_shareSummary(plan.summaryText, plan.routeName)),
        ),
        children: _calculatorContent(theme, colors, plan),
      );
    }

    return PlusScrollPage(
      topBar: PlusTopBar(
        title: 'Estimasi & itinerary',
        subtitle: widget.route.name,
        onBack: () => Navigator.of(context).maybePop(),
      ),
      bottomBar: _estimate == null
          ? null
          : HiqeoButton(
              label: 'Bagikan itinerary',
              leading: HiqeoIcon(
                HiqeoIcons.share,
                size: 18,
                color: colors.onPrimary,
              ),
              onPressed: () => unawaited(
                _shareSummary(_estimate!.summaryText, _estimate!.routeName),
              ),
            ),
      children: <Widget>[
        if (_loading)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const SizedBox(height: 8),
              Container(
                height: 120,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: colors.secondary.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(26),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Container(
                      height: 12,
                      width: 120,
                      decoration: BoxDecoration(
                        color: colors.hairline.withValues(alpha: 0.75),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      height: 28,
                      width: 170,
                      decoration: BoxDecoration(
                        color: colors.hairline.withValues(alpha: 0.75),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: HiqeoSpacing.lg),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Menghitung estimasi pendakian...',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ],
          )
        else if (!widget.route.hasPath)
          PlusEmptyState(
            icon: HiqeoIcons.trail,
            title: 'Rute belum punya jalur',
            message: 'Rute ${widget.route.name} belum punya titik jalur yang '
                'terunduh. Pilih dan unduh rutenya di Peta agar estimasi bisa '
                'dihitung.',
            action: HiqeoButton(
              label: 'Buka Peta',
              variant: HiqeoButtonVariant.secondary,
              onPressed: () => context.go('/peta'),
            ),
          )
        else if (_error != null)
          PlusEmptyState(
            icon: HiqeoIcons.warning,
            title: 'Estimasi belum bisa dibuat',
            message: _error!,
            action: HiqeoButton(
              label: 'Coba lagi',
              variant: HiqeoButtonVariant.secondary,
              onPressed: _loadLegacy,
            ),
          )
        else if (_estimate == null)
          PlusEmptyState(
            icon: HiqeoIcons.clock,
            title: 'Belum ada kecepatan pribadi',
            message: _paceKmh == null
                ? 'Selesaikan minimal satu pendakian agar Hiqeo tahu kecepatan '
                    'jelajahmu. Estimasi tidak memakai kecepatan pendaki lain.'
                : 'Rute ini terlalu pendek untuk diestimasi.',
            action: _paceKmh == null
                ? HiqeoButton(
                    label: 'Mulai pendakian',
                    variant: HiqeoButtonVariant.secondary,
                    onPressed: () => context.go('/lacak'),
                  )
                : null,
          )
        else
          ..._legacyEstimateContent(theme, colors, _estimate!),
      ],
    );
  }

  List<Widget> _calculatorContent(
    ThemeData theme,
    HiqeoColors colors,
    HikingPlanEstimate plan,
  ) {
    final recommendedStart = _computeRecommendedEarlierStart(plan);
    final gearItems = _buildCompactGearItems(plan);
    final checkedCount = gearItems
        .where((g) => _checkedGearIds.contains(g.id))
        .length;

    final modeSummary = <String>[
      plan.campRest > Duration.zero
          ? 'Mode Camp & Sunrise (${plan.timeZoneLabel})'
          : (plan.isCampMountain
              ? 'Lintas Gunung (${plan.timeZoneLabel})'
              : 'Mode Tektok (${plan.timeZoneLabel})'),
      if (plan.intermediatePostCount > 0)
        '${plan.intermediatePostCount} pos · 20 mnt jeda',
    ].join(' · ');

    return <Widget>[
      // 1. Kontrol Rencana Pendakian (Open Canvas, tanpa bingkai kotak luar)
      Text(
        '${formatKm(plan.distanceM)} naik · '
        '+${groupDigits(plan.elevationGainM.round())} m · '
        'Puncak ${groupDigits(plan.summitElevationM.round())} mdpl',
        style: theme.textTheme.bodySmall?.copyWith(
          color: colors.textSecondary,
          fontWeight: FontWeight.w600,
          fontFeatures: kHiqeoTabularFigures,
        ),
      ),
      const SizedBox(height: HiqeoSpacing.md),
      Text('Kecepatan tim', style: theme.textTheme.labelMedium),
      const SizedBox(height: 6),
      _buildGooeySelector<HikingPace>(
        selectorKey: const ValueKey<String>('estimate-pace-gooey'),
        theme: theme,
        colors: colors,
        values: HikingPace.values,
        selected: _pace,
        labelOf: (pace) => pace.label,
        itemKeyOf: (pace) => ValueKey<String>('estimate-pace-${pace.name}'),
        onChanged: (pace) => setState(() => _pace = pace),
      ),
      const SizedBox(height: HiqeoSpacing.md),
      Text('Beban carrier', style: theme.textTheme.labelMedium),
      const SizedBox(height: 6),
      _buildGooeySelector<CarrierLoad>(
        selectorKey: const ValueKey<String>('estimate-load-gooey'),
        theme: theme,
        colors: colors,
        values: CarrierLoad.values,
        selected: _load,
        labelOf: (load) => load.label,
        itemKeyOf: (load) => ValueKey<String>('estimate-load-${load.name}'),
        onChanged: (load) => setState(() => _load = load),
      ),
      const SizedBox(height: HiqeoSpacing.md),
      Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Rencana jam mulai',
                  style: theme.textTheme.labelMedium,
                ),
                const SizedBox(height: 2),
                Text(
                  'Ketuk tombol jam untuk menyesuaikan waktu',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 11.5,
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: const ValueKey<String>('estimate-start-time-picker'),
              borderRadius: BorderRadius.circular(HiqeoRadius.pill),
              onTap: () {
                unawaited(HapticFeedback.selectionClick());
                unawaited(_pickStartTime());
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                child: Center(
                  widthFactor: 1.0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: colors.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(HiqeoRadius.pill),
                      border: Border.all(
                        color: colors.primary.withValues(alpha: 0.65),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          LucideIcons.clock,
                          size: 15,
                          color: colors.primary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          formatClock(plan.startLocal),
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: colors.primary,
                            fontWeight: FontWeight.w800,
                            fontFeatures: kHiqeoTabularFigures,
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
      const SizedBox(height: 20),

      // 2. Hero Total Pulang-Pergi + Pita Margin Siang vs Gelap
      _buildEstimateHeroCard(context, theme, plan),

      // 3. Sinyal Gelap Adaptif + Aksi 1-Ketuk
      if (plan.fitsBeforeSunset == false && plan.sunsetLocal != null) ...<Widget>[
        const SizedBox(height: 16),
        _DarknessAdaptiveStrip(
          plan: plan,
          recommendedStart: recommendedStart,
          onApplyStart: (dt) {
            unawaited(HapticFeedback.selectionClick());
            setState(() {
              _startTime = TimeOfDay(hour: dt.hour, minute: dt.minute);
            });
          },
        ),
      ],

      // 4. Grid Waktu & Logistik 2 Kolom Open Canvas (Anti Box-in-Box)
      const HiqeoOpenCanvasDivider(verticalSpacing: 26),
      Row(
        children: <Widget>[
          Expanded(
            child: Text(
              'Waktu & logistik',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Flexible(
            child: Text(
              modeSummary,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 11,
                color: colors.textSecondary,
                fontFeatures: kHiqeoTabularFigures,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),
      _TwoColHairlineRow(
        left: _EstimateMetricCell(
          key: const ValueKey<String>('estimate-ascent-value'),
          label: 'Estimasi naik',
          value: formatDuration(plan.ascentTotal.inSeconds),
          detail:
              'Jalan ${formatDuration(plan.ascentMoving.inSeconds)} · Jeda ${formatDuration(plan.ascentBreaks.inSeconds)}',
        ),
        right: _EstimateMetricCell(
          key: const ValueKey<String>('estimate-descent-value'),
          label: 'Estimasi turun',
          value: formatDuration(plan.descent.inSeconds),
          detail: plan.descentBreaks > Duration.zero
              ? 'Termasuk jeda ${formatDuration(plan.descentBreaks.inSeconds)}'
              : 'Tanpa istirahat panjang',
        ),
      ),
      Divider(height: 24, thickness: 0.75, color: colors.hairline),
      _TwoColHairlineRow(
        left: _EstimateMetricCell(
          key: const ValueKey<String>('estimate-total-value'),
          label: 'Total pulang-pergi',
          value: formatDuration(plan.totalRoundTrip.inSeconds),
          detail:
              'Kembali ${formatClock(plan.returnBasecampLocal)} ${plan.timeZoneLabel}',
        ),
        right: _EstimateMetricCell(
          label: 'Istirahat puncak',
          value: formatDuration(plan.summitRest.inSeconds),
          detail: plan.sunsetLocal == null
              ? 'Foto & isi energi'
              : 'Terbenam ${formatClock(plan.sunsetLocal!)}',
        ),
      ),
      Divider(height: 24, thickness: 0.75, color: colors.hairline),
      _TwoColHairlineRow(
        left: _EstimateMetricCell(
          key: const ValueKey<String>('estimate-water-value'),
          label: 'Kebutuhan air minum',
          value: '${formatDecimal(plan.waterLiters)} liter',
          detail: 'Rekomendasi per orang',
        ),
        right: _EstimateMetricCell(
          key: const ValueKey<String>('estimate-calories-value'),
          label: 'Kebutuhan kalori',
          value: '${groupDigits(plan.caloriesKcal)} kkal',
          detail: 'Sesuai beban & elevasi',
        ),
      ),
      if (plan.campRest > Duration.zero &&
          plan.summitAttackDepartLocal != null) ...<Widget>[
        const SizedBox(height: 14),
        PlusNotice(
          icon: HiqeoIcons.clock,
          text:
              'Istirahat camp ${formatDuration(plan.campRest.inSeconds)} · '
              'Summit attack ${formatClock(plan.summitAttackDepartLocal!)} ${plan.timeZoneLabel} '
              'agar tiba puncak menjelang sunrise ${formatClock(plan.summitArrivalLocal)} ${plan.timeZoneLabel}.',
        ),
      ],

      // 5. Timeline Estimasi Waktu Per Pos (Open Canvas)
      const HiqeoOpenCanvasDivider(verticalSpacing: 26),
      Text(
        'Estimasi waktu per pos',
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: 14),
      Column(
        key: const ValueKey<String>('estimate-post-timeline'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (var i = 0; i < plan.postEtas.length; i++)
            _PostEtaRow(
              item: plan.postEtas[i],
              last: i == plan.postEtas.length - 1,
            ),
        ],
      ),

      // 6. Matriks Perlengkapan Disarankan 2 Kolom (Ceklis Cepat Open Canvas)
      const HiqeoOpenCanvasDivider(verticalSpacing: 26),
      Row(
        children: <Widget>[
          Expanded(
            child: Text(
              'Perlengkapan disarankan',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Text(
            '$checkedCount/${gearItems.length} siap',
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: checkedCount == gearItems.length && gearItems.isNotEmpty
                  ? colors.textPrimary
                  : colors.textSecondary,
              fontFeatures: kHiqeoTabularFigures,
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      _GearMatrixGrid(
        items: gearItems,
        checkedIds: _checkedGearIds,
        onToggle: (id) {
          unawaited(HapticFeedback.selectionClick());
          setState(() {
            if (_checkedGearIds.contains(id)) {
              _checkedGearIds.remove(id);
            } else {
              _checkedGearIds.add(id);
            }
          });
        },
      ),

      // 7. Disclaimer singkat
      const HiqeoOpenCanvasDivider(verticalSpacing: 24),
      PlusNotice(
        icon: HiqeoIcons.clock,
        text: 'Perkiraan dihitung langsung di HP berdasarkan jarak dan tanjakan '
            'jalur. Cuaca serta kondisi fisik dapat memengaruhi waktu tempuh.',
      ),
    ];
  }

  List<_CompactGearItem> _buildCompactGearItems(HikingPlanEstimate plan) {
    final isCamp = plan.campRest > Duration.zero || plan.isCampMountain;
    return <_CompactGearItem>[
      _CompactGearItem(
        id: 'water',
        title: 'Air & Elektrolit',
        value: '${formatDecimal(plan.waterLiters)} L',
      ),
      _CompactGearItem(
        id: 'food',
        title: 'Logistik',
        value: '±${groupDigits(plan.caloriesKcal)} kkal',
      ),
      const _CompactGearItem(
        id: 'headlamp',
        title: 'Headlamp',
        value: '+ Baterai cadangan',
      ),
      if (isCamp) ...const <_CompactGearItem>[
        _CompactGearItem(
          id: 'tent',
          title: 'Tenda & Tidur',
          value: 'SB & matras',
        ),
        _CompactGearItem(
          id: 'stove',
          title: 'Kompor & Masak',
          value: 'Camp & sarapan',
        ),
        _CompactGearItem(
          id: 'jacket',
          title: 'Jaket Insulasi',
          value: 'Suhu dini hari',
        ),
      ] else
        const _CompactGearItem(
          id: 'jacket',
          title: 'Jaket Insulasi',
          value: '& Jas hujan',
        ),
      const _CompactGearItem(
        id: 'first_aid',
        title: 'P3K & Peluit',
        value: 'Darurat pribadi',
      ),
      if (plan.distanceM >= 7000)
        const _CompactGearItem(
          id: 'pole',
          title: 'Trekking Pole',
          value: 'Jaga lutut turun',
        ),
      if (plan.fitsBeforeSunset == false)
        const _CompactGearItem(
          id: 'spare_light',
          title: 'Senter Cadangan',
          value: 'Turun saat gelap',
        ),
    ];
  }

  List<Widget> _legacyEstimateContent(
    ThemeData theme,
    HiqeoColors colors,
    RouteEstimate estimate,
  ) {
    final fits = estimate.fitsBeforeSunset;
    return <Widget>[
      const PlusOverline('Perkiraan tiba di puncak'),
      const SizedBox(height: HiqeoSpacing.xs),
      Text(
        formatClock(estimate.arrivalLocal),
        style: theme.textTheme.displayMedium?.copyWith(
          fontFeatures: kHiqeoTabularFigures,
        ),
      ),
      const SizedBox(height: HiqeoSpacing.xs),
      Text(
        '${formatKm(estimate.distanceM)} · mulai '
        '${formatClock(estimate.startLocal)} · kecepatan pribadi '
        '${formatDecimal(estimate.paceKmh)} km/jam',
        style: theme.textTheme.bodySmall?.copyWith(
          color: colors.textSecondary,
          fontFeatures: kHiqeoTabularFigures,
        ),
      ),
      const SizedBox(height: HiqeoSpacing.md),
      _TwoColHairlineRow(
        left: PlusStatTile(
          stat: PlusStat(
            value: estimate.turnAroundLocal == null
                ? '-'
                : formatClock(estimate.turnAroundLocal!),
            label: 'Batas putar balik',
          ),
        ),
        right: PlusStatTile(
          stat: PlusStat(
            value: estimate.sunsetLocal == null
                ? '-'
                : formatClock(estimate.sunsetLocal!),
            label: 'Matahari terbenam',
          ),
        ),
      ),
      if (fits == false) ...<Widget>[
        const SizedBox(height: HiqeoSpacing.md),
        PlusNotice(
          icon: HiqeoIcons.warning,
          warning: true,
          text: 'Dengan kecepatan ini, perjalanan tidak muat sebelum gelap. '
              'Mulai lebih pagi atau pilih target yang lebih dekat.',
        ),
      ],
      const HiqeoOpenCanvasDivider(verticalSpacing: 26),
      const PlusOverline('Garis waktu'),
      const SizedBox(height: HiqeoSpacing.md),
      Column(
        children: <Widget>[
          for (var index = 0; index < estimate.timeline.length; index++)
            _TimelineRow(
              point: estimate.timeline[index],
              last: index == estimate.timeline.length - 1,
            ),
        ],
      ),
      const HiqeoOpenCanvasDivider(verticalSpacing: 26),
      const PlusOverline('Itinerary'),
      const SizedBox(height: HiqeoSpacing.md),
      Column(
        children: <Widget>[
          _ItineraryRow(
            label: 'Naik ke puncak',
            detail: 'Termasuk istirahat ${estimate.breaks.inMinutes} menit',
            duration: estimate.ascent + estimate.breaks,
          ),
          Divider(color: colors.hairline, height: HiqeoSpacing.xl),
          _ItineraryRow(
            label: 'Istirahat di puncak',
            detail: 'Makan, foto, dan periksa cuaca',
            duration: estimate.summitRest,
          ),
          Divider(color: colors.hairline, height: HiqeoSpacing.xl),
          _ItineraryRow(
            label: 'Turun ke titik awal',
            detail: 'Tanpa istirahat panjang',
            duration: estimate.descent,
          ),
        ],
      ),
      const HiqeoOpenCanvasDivider(verticalSpacing: 26),
      const PlusOverline('Perlengkapan'),
      const SizedBox(height: HiqeoSpacing.md),
      Column(
        children: <Widget>[
          for (var i = 0; i < estimate.gear.length; i++) ...<Widget>[
            if (i > 0)
              Divider(
                height: 16,
                thickness: 0.75,
                color: colors.hairline,
              ),
            Row(
              children: <Widget>[
                HiqeoIcon(
                  HiqeoIcons.check,
                  size: 16,
                  color: colors.primary,
                ),
                const SizedBox(width: HiqeoSpacing.sm),
                Expanded(
                  child: Text(
                    estimate.gear[i],
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
      const HiqeoOpenCanvasDivider(verticalSpacing: 24),
      PlusNotice(
        icon: HiqeoIcons.clock,
        text: 'Estimasi dihitung di HP ini dari kecepatan pribadi dan jarak '
            'rute. Bukan jadwal resmi; cuaca dan kondisi jalur dapat mengubah '
            'waktu.',
      ),
    ];
  }

  Widget _buildEstimateHeroCard(
    BuildContext context,
    ThemeData theme,
    HikingPlanEstimate plan,
  ) {
    final totalMinutes = plan.totalRoundTrip.inMinutes;
    final hours = totalMinutes ~/ 60;
    final mins = totalMinutes % 60;
    final durationDigits = '$hours:${mins.toString().padLeft(2, '0')}';
    final animDuration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220);

    final fg = HiqeoGradientCard.foregroundFor(context);
    final fgSub = HiqeoGradientCard.secondaryForegroundFor(context);
    final daylightProfile = _DaylightMarginProfile.fromPlan(plan);

    return HiqeoGradientCard(
      key: const ValueKey<String>('estimate-hero-card'),
      palette: HiqeoMeshPaletteId.twilightCitrus,
      borderRadius: 26,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Total pulang-pergi',
            style: theme.textTheme.labelMedium?.copyWith(
              color: fgSub,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          AnimatedSwitcher(
            duration: animDuration,
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, anim) =>
                FadeTransition(opacity: anim, child: child),
            child: Row(
              key: ValueKey<String>('estimate-hero-dot-$durationDigits'),
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                DotMatrixText(
                  durationDigits,
                  dotSize: 3.3,
                  dotGap: 1.1,
                  letterSpacing: 2.8,
                  color: fg,
                  semanticLabel:
                      formatDuration(plan.totalRoundTrip.inSeconds),
                ),
                const SizedBox(width: 6),
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    'jam',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: fgSub,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Tiba puncak ${formatClock(plan.summitArrivalLocal)}',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: fg,
                        fontWeight: FontWeight.w700,
                        fontFeatures: kHiqeoTabularFigures,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Kembali ${formatClock(plan.returnBasecampLocal)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: fgSub,
                        fontWeight: FontWeight.w600,
                        fontFeatures: kHiqeoTabularFigures,
                      ),
                    ),
                  ],
                ),
              ),
              if (plan.sunsetLocal != null)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      LucideIcons.sunset,
                      size: 15,
                      color: fgSub,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'Terbenam ${formatClock(plan.sunsetLocal!)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: fgSub,
                        fontWeight: FontWeight.w600,
                        fontFeatures: kHiqeoTabularFigures,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          if (daylightProfile != null) ...<Widget>[
            const SizedBox(height: 14),
            _DaylightMarginBar(
              profile: daylightProfile,
              fg: fg,
              fgSub: fgSub,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildGooeySelector<T>({
    required Key selectorKey,
    required ThemeData theme,
    required HiqeoColors colors,
    required List<T> values,
    required T selected,
    required String Function(T value) labelOf,
    required Key Function(T value) itemKeyOf,
    required ValueChanged<T> onChanged,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const double outer = 4;
        const double gap = 4;
        final count = values.length;
        final width =
            (constraints.maxWidth - outer * 2 - gap * (count - 1)) / count;
        return HiqeoTelemetrySurface(
          borderRadius: HiqeoRadius.pill,
          padding: EdgeInsets.zero,
          child: GooeySelector<T>(
            key: selectorKey,
            axis: Axis.horizontal,
            padding: const EdgeInsets.all(outer),
            gap: gap,
            itemPadding: EdgeInsets.zero,
            borderRadius: HiqeoRadius.pill,
            items: <GooeySelectorItem<T>>[
              for (final item in values)
                GooeySelectorItem<T>(
                  value: item,
                  semanticsLabel: labelOf(item),
                  builder: (context, state) => SizedBox(
                    key: itemKeyOf(item),
                    width: width,
                    height: 40,
                    child: Center(
                      child: Text(
                        labelOf(item),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: Color.lerp(
                            colors.textSecondary,
                            colors.onPrimary,
                            state.coverage,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
            selected: selected,
            onChanged: (value) {
              unawaited(HapticFeedback.selectionClick());
              onChanged(value);
            },
          ),
        );
      },
    );
  }
}

class _DaylightSegment {
  const _DaylightSegment({required this.minutes, required this.isDaylight});

  final int minutes;
  final bool isDaylight;
}

class _DaylightMarginProfile {
  const _DaylightMarginProfile({
    required this.segments,
    required this.daylightMinutes,
    required this.darkMinutes,
  });

  final List<_DaylightSegment> segments;
  final int daylightMinutes;
  final int darkMinutes;

  static _DaylightMarginProfile? fromPlan(HikingPlanEstimate plan) {
    final sunset = plan.sunsetLocal;
    if (sunset == null) return null;
    final start = plan.startLocal;
    final end = plan.returnBasecampLocal;
    final totalMin = end.difference(start).inMinutes;
    if (totalMin <= 0) return null;

    final sunriseHour = plan.sunriseLocal?.hour ?? 5;
    final sunriseMin = plan.sunriseLocal?.minute ?? 45;
    final sunsetHour = sunset.hour;
    final sunsetMin = sunset.minute;

    final segments = <_DaylightSegment>[];
    var dayTotal = 0;
    var darkTotal = 0;

    bool isDayAt(DateTime t) {
      final rise = DateTime(t.year, t.month, t.day, sunriseHour, sunriseMin);
      final set = DateTime(t.year, t.month, t.day, sunsetHour, sunsetMin);
      return !t.isBefore(rise) && t.isBefore(set);
    }

    // Potong perjalanan pada batas terbit/terbenam agar akurat per menit.
    final boundaries = <DateTime>[start, end];
    final startDay = DateTime(start.year, start.month, start.day);
    final endDay = DateTime(end.year, end.month, end.day);
    for (var d = startDay;
        !d.isAfter(endDay);
        d = d.add(const Duration(days: 1))) {
      final rise = DateTime(d.year, d.month, d.day, sunriseHour, sunriseMin);
      final set = DateTime(d.year, d.month, d.day, sunsetHour, sunsetMin);
      if (rise.isAfter(start) && rise.isBefore(end)) boundaries.add(rise);
      if (set.isAfter(start) && set.isBefore(end)) boundaries.add(set);
    }
    boundaries.sort();

    for (var i = 0; i < boundaries.length - 1; i++) {
      final a = boundaries[i];
      final b = boundaries[i + 1];
      final mins = b.difference(a).inMinutes;
      if (mins <= 0) continue;
      final mid = a.add(Duration(minutes: mins ~/ 2));
      final day = isDayAt(mid);
      if (day) {
        dayTotal += mins;
      } else {
        darkTotal += mins;
      }
      if (segments.isNotEmpty && segments.last.isDaylight == day) {
        final prev = segments.removeLast();
        segments.add(
          _DaylightSegment(minutes: prev.minutes + mins, isDaylight: day),
        );
      } else {
        segments.add(_DaylightSegment(minutes: mins, isDaylight: day));
      }
    }

    if (segments.isEmpty) return null;
    return _DaylightMarginProfile(
      segments: segments,
      daylightMinutes: dayTotal,
      darkMinutes: darkTotal,
    );
  }
}

class _DaylightMarginBar extends StatelessWidget {
  const _DaylightMarginBar({
    required this.profile,
    required this.fg,
    required this.fgSub,
  });

  final _DaylightMarginProfile profile;
  final Color fg;
  final Color fgSub;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final summary = profile.darkMinutes == 0
        ? 'Seluruh jalur di waktu siang'
        : 'Siang ${formatDuration(profile.daylightMinutes * 60)} · '
            'Gelap ${formatDuration(profile.darkMinutes * 60)}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: SizedBox(
            height: 6,
            child: Row(
              children: <Widget>[
                for (var i = 0; i < profile.segments.length; i++) ...<Widget>[
                  if (i > 0)
                    Container(
                      width: 1.5,
                      color: fg.withValues(alpha: 0.45),
                    ),
                  Expanded(
                    flex: math.max(1, profile.segments[i].minutes),
                    child: Container(
                      color: profile.segments[i].isDaylight
                          ? fg.withValues(alpha: 0.88)
                          : fg.withValues(alpha: 0.24),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                summary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: fgSub,
                  fontFeatures: kHiqeoTabularFigures,
                ),
              ),
            ),
            const SizedBox(width: 8),
            _MiniDayKey(color: fg.withValues(alpha: 0.88), label: 'Siang', textColor: fgSub),
            const SizedBox(width: 8),
            _MiniDayKey(color: fg.withValues(alpha: 0.24), label: 'Gelap', textColor: fgSub),
          ],
        ),
      ],
    );
  }
}

class _MiniDayKey extends StatelessWidget {
  const _MiniDayKey({
    required this.color,
    required this.label,
    required this.textColor,
  });

  final Color color;
  final String label;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 7,
          height: 5,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: textColor,
          ),
        ),
      ],
    );
  }
}

class _DarknessAdaptiveStrip extends StatelessWidget {
  const _DarknessAdaptiveStrip({
    required this.plan,
    required this.recommendedStart,
    required this.onApplyStart,
  });

  final HikingPlanEstimate plan;
  final DateTime? recommendedStart;
  final ValueChanged<DateTime> onApplyStart;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    final isDark = colors.brightness == Brightness.dark;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Container(
          width: 3,
          height: 38,
          decoration: BoxDecoration(
            color: colors.warning,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            'Turun ${formatClock(plan.returnBasecampLocal)} lewat terbenam '
            '(${formatClock(plan.sunsetLocal!)}). Siapkan headlamp atau maju lebih pagi.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.warningText,
              height: 1.35,
              fontFeatures: kHiqeoTabularFigures,
            ),
          ),
        ),
        if (recommendedStart != null) ...<Widget>[
          const SizedBox(width: 10),
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: const ValueKey<String>('estimate-auto-start-btn'),
              borderRadius: BorderRadius.circular(HiqeoRadius.pill),
              onTap: () => onApplyStart(recommendedStart!),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
                child: Center(
                  widthFactor: 1.0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: colors.warning.withValues(
                        alpha: isDark ? 0.22 : 0.12,
                      ),
                      borderRadius: BorderRadius.circular(HiqeoRadius.pill),
                      border: Border.all(
                        color: colors.warning.withValues(alpha: 0.7),
                      ),
                    ),
                    child: Text(
                      'Mulai ${formatClock(recommendedStart!)}',
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: colors.warningText,
                        fontFeatures: kHiqeoTabularFigures,
                      ),
                    ),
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

class _TwoColHairlineRow extends StatelessWidget {
  const _TwoColHairlineRow({
    required this.left,
    required this.right,
  });

  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(child: left),
          VerticalDivider(
            width: 24,
            thickness: 0.75,
            color: colors.hairline,
          ),
          Expanded(child: right),
        ],
      ),
    );
  }
}

class _EstimateMetricCell extends StatelessWidget {
  const _EstimateMetricCell({
    super.key,
    required this.label,
    required this.value,
    required this.detail,
  });

  final String label;
  final String value;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.textSecondary,
            fontSize: 11.5,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
            color: colors.textPrimary,
            fontFeatures: kHiqeoTabularFigures,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          detail,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.textSecondary,
            fontSize: 10.5,
            fontFeatures: kHiqeoTabularFigures,
          ),
        ),
      ],
    );
  }
}

class _CompactGearItem {
  const _CompactGearItem({
    required this.id,
    required this.title,
    required this.value,
  });

  final String id;
  final String title;
  final String value;
}

class _GearMatrixGrid extends StatelessWidget {
  const _GearMatrixGrid({
    required this.items,
    required this.checkedIds,
    required this.onToggle,
  });

  final List<_CompactGearItem> items;
  final Set<String> checkedIds;
  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final rows = <Widget>[];
    for (var i = 0; i < items.length; i += 2) {
      if (i > 0) {
        rows.add(
          Divider(height: 1, thickness: 0.75, color: colors.hairline),
        );
      }
      final left = items[i];
      final right = i + 1 < items.length ? items[i + 1] : null;
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(
                child: _GearMatrixCell(
                  item: left,
                  checked: checkedIds.contains(left.id),
                  onTap: () => onToggle(left.id),
                ),
              ),
              VerticalDivider(
                width: 16,
                thickness: 0.75,
                color: colors.hairline,
              ),
              Expanded(
                child: right == null
                    ? const SizedBox.shrink()
                    : _GearMatrixCell(
                        item: right,
                        checked: checkedIds.contains(right.id),
                        onTap: () => onToggle(right.id),
                      ),
              ),
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }
}

class _GearMatrixCell extends StatelessWidget {
  const _GearMatrixCell({
    required this.item,
    required this.checked,
    required this.onTap,
  });

  final _CompactGearItem item;
  final bool checked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      checked: checked,
      label: '${item.title}, ${item.value}',
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: ValueKey<String>('estimate-gear-${item.id}'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 54),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: AnimatedContainer(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 140),
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: checked ? colors.primary : Colors.transparent,
                        border: Border.all(
                          color: checked ? colors.primary : colors.textSecondary,
                          width: 1.4,
                        ),
                      ),
                      child: checked
                          ? Icon(
                              LucideIcons.check,
                              size: 11,
                              color: colors.onPrimary,
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: checked
                                ? colors.textSecondary
                                : colors.textPrimary,
                            decoration:
                                checked ? TextDecoration.lineThrough : null,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          item.value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 11.5,
                            color: colors.textSecondary,
                            fontFeatures: kHiqeoTabularFigures,
                          ),
                        ),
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

class _PostEtaRow extends StatelessWidget {
  const _PostEtaRow({required this.item, required this.last});

  final PostEtaItem item;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    final tint = item.isReturn ? colors.textSecondary : colors.primary;
    final details = <String>[
      if (item.elevationM != null)
        '${groupDigits(item.elevationM!.round())} mdpl',
      if (!item.isReturn && item.distanceFromStartM > 0)
        formatKm(item.distanceFromStartM),
      if (item.note != null && item.note!.isNotEmpty) item.note!,
    ];

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(
            width: 54,
            child: Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Text(
                formatClock(item.etaLocal),
                style: theme.textTheme.titleSmall?.copyWith(
                  color: tint,
                  fontWeight: FontWeight.w800,
                  fontFeatures: kHiqeoTabularFigures,
                ),
              ),
            ),
          ),
          SizedBox(
            width: 22,
            child: Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: item.isSummit
                      ? Container(
                          width: 13,
                          height: 13,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: tint.withValues(alpha: 0.2),
                            border: Border.all(color: tint, width: 2.2),
                          ),
                        )
                      : Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: item.isReturn ? Colors.transparent : tint,
                            border: item.isReturn
                                ? Border.all(color: tint, width: 1.6)
                                : null,
                          ),
                        ),
                ),
                if (!last)
                  Expanded(
                    child: Container(width: 1.2, color: colors.hairline),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 0 : 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight:
                          item.isSummit ? FontWeight.w800 : FontWeight.w700,
                      color: item.isSummit ? tint : colors.textPrimary,
                    ),
                  ),
                  if (details.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 2),
                    Text(
                      details.join(' · '),
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 12,
                        color: colors.textSecondary,
                        fontFeatures: kHiqeoTabularFigures,
                      ),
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

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({required this.point, required this.last});

  final ItineraryPoint point;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    final tint = point.warning ? colors.warningText : colors.primary;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(
            width: 52,
            child: Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Text(
                formatClock(point.timeLocal),
                style: theme.textTheme.titleSmall?.copyWith(
                  color: tint,
                  fontFeatures: kHiqeoTabularFigures,
                ),
              ),
            ),
          ),
          SizedBox(
            width: 20,
            child: Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: tint,
                    ),
                  ),
                ),
                if (!last)
                  Expanded(
                    child: Container(width: 1.2, color: colors.hairline),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 0 : 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(point.label, style: theme.textTheme.titleSmall),
                  const SizedBox(height: 1),
                  Text(
                    point.detail,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                      fontFeatures: kHiqeoTabularFigures,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ItineraryRow extends StatelessWidget {
  const _ItineraryRow({
    required this.label,
    required this.detail,
    required this.duration,
  });

  final String label;
  final String detail;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    return Row(
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(label, style: theme.textTheme.titleSmall),
              const SizedBox(height: 1),
              Text(
                detail,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        Text(
          formatDuration(duration.inSeconds),
          style: theme.textTheme.titleMedium?.copyWith(
            fontFeatures: kHiqeoTabularFigures,
          ),
        ),
      ],
    );
  }
}
