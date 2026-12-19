import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/ui/prism/dot_matrix_text.dart';
import '../../../core/ui/prism/double_helix_wave.dart';
import '../../../core/ui/prism/hiqeo_prism_theme.dart';
import '../../../core/ui/prism/live_pace_tick_gauge.dart';
import '../../../design/background/app_background.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/hiqeo_back_button.dart';
import '../../../infrastructure/location/location_source.dart';
import '../../../infrastructure/location/pedometer_step_counter.dart';
import '../../../infrastructure/power/power_profile_controller.dart';
import '../../../infrastructure/power/power_profile_manager.dart';
import '../../onboarding/permission_onboarding_page.dart';
import '../../onboarding/permission_service.dart';
import '../../preparation/presentation/siap_naik_page.dart';
import '../../profile/application/body_metrics_store.dart';
import '../../trails/data/gpx_loader.dart';
import '../application/tracking_controller.dart';
import '../application/tracking_status.dart';
import '../domain/session_distance_validator.dart';
import '../domain/tracking_diagnostics.dart';
import '../domain/tracking_session.dart';
import 'tracking_view_data.dart';
import 'widgets/debug_simulation_panel.dart';
import 'widgets/short_session_confirm_sheet.dart';

/// Layar rekam Hiking atau Jogging dengan gaya Hiqeo Prism (Alpine Frost / Obsidian).
class TrackingPage extends StatefulWidget {
  const TrackingPage({
    super.key,
    this.initialActivityType = TrackingSession.activityHiking,
    this.powerController,
    this.bodyMetricsStore,
    this.stepCounter,
  });

  final String initialActivityType;

  /// Disuntikkan untuk uji; produksi membaca baterai perangkat.
  final PowerProfileController? powerController;
  final BodyMetricsStore? bodyMetricsStore;
  final PedometerStepCounter? stepCounter;

  @override
  State<TrackingPage> createState() => _TrackingPageState();
}

class _TrackingPageState extends State<TrackingPage>
    with WidgetsBindingObserver {
  TrackingController get _controller => TrackingController.instance;

  late final PowerProfileController _power;
  late final bool _ownsPower;
  late final BodyMetricsStore _bodyMetrics;
  late final PedometerStepCounter _steps;
  late final bool _ownsSteps;

  List<double> _elevation = const <double>[];
  int _loadedPointCount = -1;
  DateTime? _lastPointsLoad;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ownsPower = widget.powerController == null;
    _power = widget.powerController ?? PowerProfileController();
    if (_ownsPower) unawaited(_power.refresh());
    _bodyMetrics = widget.bodyMetricsStore ?? BodyMetricsStore.instance;
    unawaited(_bodyMetrics.load());
    _ownsSteps = widget.stepCounter == null;
    _steps = widget.stepCounter ?? PedometerStepCounter();
    _controller.addListener(_onTrackingChanged);
    _onTrackingChanged(force: true);
    unawaited(_controller.refreshPermissionsAndResume());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_power.refresh());
      unawaited(_controller.refreshPermissionsAndResume());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_onTrackingChanged);
    if (_ownsSteps) _steps.dispose();
    if (_ownsPower) _power.dispose();
    super.dispose();
  }

  void _onTrackingChanged({bool force = false}) {
    final status = _controller.status;
    final permission = _controller.permission;
    final phase = _controller.phase;
    final sessionId =
        (_controller.isRecording || phase == TrackingPhase.finished)
            ? status?.sessionId
            : null;
    _steps.syncSession(
      sessionId: sessionId,
      activityPermissionGranted: permission?.activityRecognitionGranted ?? true,
      isPaused: _controller.isPaused,
      isFinished: phase == TrackingPhase.finished,
      isGpsMoving: status?.isMoving ?? false,
    );
    final count = status?.pointCount ?? 0;
    if (sessionId == null || count == 0) {
      if (_loadedPointCount != 0 || _elevation.isNotEmpty) {
        _loadedPointCount = count;
        if (mounted) {
          setState(() => _elevation = const <double>[]);
        }
      }
      return;
    }
    if (count == _loadedPointCount) return;
    final refreshInterval = _controller.isJoggingSession
        ? const Duration(seconds: 2)
        : const Duration(seconds: 5);
    if (!force) {
      final last = _lastPointsLoad;
      if (last != null && DateTime.now().difference(last) < refreshInterval) {
        return;
      }
    }
    unawaited(_loadPoints(count));
  }

  Future<void> _loadPoints(int count) async {
    _lastPointsLoad = DateTime.now();
    _loadedPointCount = count;
    final points = await _controller.currentTrackPoints();
    if (!mounted) return;
    setState(() {
      _elevation = elevationSeries(points);
    });
  }

  Future<void> _openOnboarding() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const PermissionOnboardingPage(),
      ),
    );
    if (!mounted) return;
    await _controller.refreshPermissionsAndResume();
    await _power.refresh();
  }

  Future<void> _requestStepPermission() async {
    final granted =
        await const PermissionService().requestActivityRecognition();
    if (!mounted) return;
    await _controller.refreshPermissionsAndResume();
    _steps.syncSession(
      sessionId: _controller.status?.sessionId,
      activityPermissionGranted: granted,
      isPaused: _controller.isPaused,
    );
  }

  Future<void> _startActivity(String activityType) async {
    final started = await _controller.start(
      activityType: activityType,
      allowForegroundOnly: true,
    );
    if (!mounted) return;
    final perm = _controller.permission;
    final hasForegroundLocation = perm != null &&
        perm.locationServiceEnabled &&
        (perm.locationWhileInUse || perm.locationAlways);
    if (!started && !hasForegroundLocation) {
      await _openOnboarding();
    }
  }

  Future<void> _start() async {
    if (widget.initialActivityType == TrackingSession.activityHiking &&
        !_controller.isRecording &&
        !_controller.isPaused) {
      final router = GoRouter.maybeOf(context);
      if (router != null) {
        unawaited(router.push('/siap-naik'));
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const SiapNaikPage()),
      );
      return;
    }
    await _startActivity(widget.initialActivityType);
  }

  Future<void> _cancelJoggingGpsSearch() async {
    await _controller.cancelPendingSession();
    if (!mounted) return;
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      await nav.maybePop();
    } else {
      GoRouter.maybeOf(context)?.go('/lacak');
    }
  }

  Future<void> _exitAfterShortSessionDiscard(
    ScaffoldMessengerState? messenger,
  ) async {
    if (mounted) {
      final nav = Navigator.of(context);
      if (nav.canPop()) {
        await nav.maybePop();
      } else {
        GoRouter.maybeOf(context)?.go('/lacak');
      }
    }
    messenger?.showSnackBar(
      const SnackBar(
        content: Text(kShortSessionDiscardedSnackMessage),
      ),
    );
  }

  Future<void> _finish() async {
    final activityType = _controller.activeActivityType;
    final distanceM = await _controller.resolveCurrentDistanceM();
    if (!mounted) return;

    if (!isValidSessionDistance(
      activityType: activityType,
      distanceM: distanceM,
    )) {
      final shouldDiscard = await showShortSessionConfirmSheet(
        context,
        activityType: activityType,
        distanceM: distanceM,
      );
      if (!shouldDiscard || !mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      await _controller.discardActiveSession();
      await _exitAfterShortSessionDiscard(messenger);
      return;
    }

    final isJogging = _controller.isJoggingSession;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(isJogging ? 'Selesaikan jogging?' : 'Belum sampai puncak'),
        content: Text(
          isJogging
              ? 'Yakin ingin menghentikan sesi jogging sekarang? Statistik dan rute GPS akan disimpan ke Riwayat Jogging.'
              : 'Pendakian belum mencapai titik puncak. Yakin ingin menghentikan tracking sekarang? Sesi akan disimpan dengan status belum sampai puncak.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(isJogging ? 'Selesai' : 'Hentikan'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final outcome = await _controller.stop(
      reachedSummit: false,
      steps: _steps.sensorSteps,
    );
    if (outcome == TrackingStopOutcome.discardedTooShort) {
      await _exitAfterShortSessionDiscard(messenger);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[
        _controller,
        _controller.liveMovingSecondsNotifier,
        _controller.liveElapsedSecondsNotifier,
        _power,
        _bodyMetrics,
        _steps,
      ]),
      builder: (context, _) {
        final status = _controller.status;
        final permission = _controller.permission;
        final permissionReady = (permission != null &&
                permission.locationServiceEnabled &&
                (permission.locationWhileInUse || permission.locationAlways)) ||
            _controller.simulationEnabled;

        TrackingStatus? liveStatus = status;
        final nowUtc = DateTime.now().toUtc();
        if (_controller.phase == TrackingPhase.recording ||
            _controller.phase == TrackingPhase.paused ||
            _controller.phase == TrackingPhase.preparing) {
          if (status != null) {
            final paused = _controller.isPaused || status.isPaused;
            final elapsed = paused
                ? _controller.liveElapsedSeconds
                : math.max(
                    status.elapsedSeconds,
                    _controller.liveElapsedSeconds,
                  );
            final moving = paused
                ? _controller.liveMovingSeconds
                : math.max(
                    status.movingSeconds,
                    _controller.liveMovingSeconds,
                  );
            liveStatus = status.copyWith(
              elapsedSeconds: elapsed,
              movingSeconds: moving,
              isPaused: paused,
              stepCount: _steps.sensorSteps ?? status.stepCount,
            );
          } else if (_controller.sessionStartedAtUtc != null) {
            liveStatus = TrackingStatus(
              sessionId: _controller.currentSessionId ?? 'pending',
              sessionStatus: TrackingSessionStatus.active,
              startedAtUtc: _controller.sessionStartedAtUtc!,
              distanceM: 0,
              movingSeconds: _controller.liveMovingSeconds,
              elapsedSeconds: _controller.liveElapsedSeconds,
              elevationGainM: 0,
              elevationLossM: 0,
              isMoving: false,
              pointCount: 0,
              profile: _power.profile,
              isPaused: _controller.isPaused,
              activityType: _controller.activeActivityType,
            );
          }
        }

        final isSessionActive = _controller.phase == TrackingPhase.recording ||
            _controller.phase == TrackingPhase.paused ||
            _controller.phase == TrackingPhase.preparing;
        final resolvedActivity = isSessionActive
            ? _controller.activeActivityType
            : widget.initialActivityType;

        return TrackingView(
          phase: _controller.phase,
          status: liveStatus,
          permission: permission,
          permissionReady: permissionReady || _controller.simulationEnabled,
          permissionSummary:
              permission == null ? null : permissionSummaryText(permission),
          recoveryPending: _controller.recoveryPending,
          profile: status?.profile ?? _power.profile,
          isPowerSaveMode: _power.isOsPowerSaveMode,
          activityType: resolvedActivity,
          initialActivityType: widget.initialActivityType,
          elevation: _elevation,
          nowUtc: nowUtc,
          error: _controller.error,
          notice: _controller.notice,
          simulationEnabled: _controller.simulationEnabled,
          simulationRouteAsset: _controller.simulationRouteAsset,
          simulatedLocationSource: _controller.simulatedLocationSource,
          onRetryInitialize: () =>
              unawaited(_controller.refreshPermissionsAndResume()),
          onToggleSimulation: (enabled) =>
              unawaited(_controller.setSimulationEnabled(enabled)),
          onSelectSimulationRoute: (asset) =>
              unawaited(_controller.setSimulationRouteAsset(asset)),
          onStart: () => unawaited(_start()),
          onResumeRecovery: () =>
              unawaited(_startActivity(resolvedActivity)),
          onPause: () => unawaited(_controller.pause()),
          onResume: () => unawaited(_controller.resume()),
          onFinish: () => unawaited(_finish()),
          onCancelGpsSearch: () => unawaited(_cancelJoggingGpsSearch()),
          onOpenPermissions: () => unawaited(_openOnboarding()),
          onRequestStepPermission: () => unawaited(_requestStepPermission()),
        );
      },
    );
  }
}

/// Tampilan murni pelacakan Hiking / Jogging yang dapat diuji terisolasi.
class TrackingView extends StatefulWidget {
  const TrackingView({
    super.key,
    required this.phase,
    required this.profile,
    this.isPowerSaveMode = false,
    this.activityType = TrackingSession.activityHiking,
    this.initialActivityType = TrackingSession.activityHiking,
    this.status,
    this.permission,
    this.permissionReady = false,
    this.permissionSummary,
    this.recoveryPending = false,
    this.elevation = const <double>[],
    this.routePoints = const <Offset>[],
    this.caloriesKcal,
    this.weightKg = 65,
    this.isWeightEstimated = true,
    this.stepCount,
    this.stepsEstimated = false,
    this.stepPermissionNeeded = false,
    this.nowUtc,
    this.error,
    this.notice,
    this.simulationEnabled = false,
    this.simulationRouteAsset = GpxLoader.defaultGpxAssetPath,
    this.simulatedLocationSource,
    this.onToggleSimulation,
    this.onSelectSimulationRoute,
    this.onStart,
    this.onResumeRecovery,
    this.onPause,
    this.onResume,
    this.onFinish,
    this.onCancelGpsSearch,
    this.onOpenPermissions,
    this.onRetryInitialize,
    this.onRequestStepPermission,
    this.onEditBodyMetrics,
  });

  final TrackingPhase phase;
  final TrackingStatus? status;
  final PermissionReport? permission;
  final bool permissionReady;
  final String? permissionSummary;
  final bool recoveryPending;
  final PowerProfile profile;
  final bool isPowerSaveMode;
  final String activityType;
  final String initialActivityType;
  final List<double> elevation;
  final List<Offset> routePoints;
  final double? caloriesKcal;
  final double weightKg;
  final bool isWeightEstimated;
  final int? stepCount;
  final bool stepsEstimated;
  final bool stepPermissionNeeded;
  final DateTime? nowUtc;
  final String? error;
  final String? notice;
  final bool simulationEnabled;
  final String simulationRouteAsset;
  final SimulatedLocationSource? simulatedLocationSource;
  final ValueChanged<bool>? onToggleSimulation;
  final ValueChanged<String>? onSelectSimulationRoute;
  final VoidCallback? onStart;
  final VoidCallback? onResumeRecovery;
  final VoidCallback? onPause;
  final VoidCallback? onResume;
  final VoidCallback? onFinish;
  final VoidCallback? onCancelGpsSearch;
  final VoidCallback? onOpenPermissions;
  final VoidCallback? onRetryInitialize;
  final VoidCallback? onRequestStepPermission;
  final VoidCallback? onEditBodyMetrics;

  @override
  State<TrackingView> createState() => _TrackingViewState();
}

class _TrackingViewState extends State<TrackingView>
    with SingleTickerProviderStateMixin {
  bool _debugExpanded = false;
  bool _simExpanded = false;

  late final AnimationController _gaugeLerpController;
  final ValueNotifier<double> _gaugeValueNotifier = ValueNotifier<double>(0.0);
  double _gaugeStart = 0.0;
  double _gaugeTarget = 0.0;
  bool _isRisingTrend = true;

  @override
  void initState() {
    super.initState();
    _gaugeLerpController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    )..addListener(() {
        final t = Curves.easeOutCubic.transform(_gaugeLerpController.value);
        _gaugeValueNotifier.value =
            _gaugeStart + (_gaugeTarget - _gaugeStart) * t;
      });
    _gaugeTarget = _computeNormalizedGauge();
    _gaugeValueNotifier.value = _gaugeTarget;
  }

  @override
  void didUpdateWidget(covariant TrackingView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextTarget = _computeNormalizedGauge();
    if ((nextTarget - _gaugeTarget).abs() > 0.001) {
      _isRisingTrend = nextTarget >= _gaugeTarget;
      _gaugeStart = _gaugeValueNotifier.value;
      _gaugeTarget = nextTarget;
      _gaugeLerpController.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _gaugeLerpController.dispose();
    _gaugeValueNotifier.dispose();
    super.dispose();
  }

  bool get _isJogging {
    final active = widget.phase == TrackingPhase.recording ||
        widget.phase == TrackingPhase.paused ||
        widget.phase == TrackingPhase.preparing;
    final resolved = active
        ? (widget.status?.activityType ?? widget.activityType)
        : (widget.activityType != TrackingSession.activityHiking
            ? widget.activityType
            : widget.initialActivityType);
    return resolved == TrackingSession.activityJogging;
  }

  TrackingGaugeScale _computeGaugeScale() {
    final status = widget.status;
    if (status == null || (!status.hasValidFix && status.pointCount <= 0)) {
      return _isJogging
          ? computeJoggingPaceGaugeScale(null, active: false)
          : computeHikingVerticalGaugeScale(null, active: false);
    }
    final now = widget.nowUtc ?? DateTime.now().toUtc();
    final active = !isFixStale(status.lastValidFixAtUtc, now);

    if (_isJogging) {
      return computeJoggingPaceGaugeScale(
        status.paceSecPerKm,
        active: active && status.isMoving,
      );
    }
    return computeHikingVerticalGaugeScale(
      status.verticalSpeedMph,
      active: active,
    );
  }

  double _computeNormalizedGauge() => _computeGaugeScale().normalizedValue;

  String _maxElevationDigits(TrackingStatus? status) {
    double? maxEle = status?.lastAltitudeM;
    for (final sample in widget.elevation) {
      if (sample.isFinite && (maxEle == null || sample > maxEle)) {
        maxEle = sample;
      }
    }
    if (maxEle == null || !maxEle.isFinite || maxEle <= 0) return '0';
    return maxEle.round().toString();
  }

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    final theme = Theme.of(context);
    final hasBackdrop = AppBackgroundScope.maybeOf(context) != null;
    final status = widget.status;
    final phase = widget.phase;
    final profile = widget.profile;

    final recording =
        phase == TrackingPhase.recording || phase == TrackingPhase.preparing;
    final paused = phase == TrackingPhase.paused;
    final finishing = phase == TrackingPhase.stopping;
    final loading = phase == TrackingPhase.uninitialized ||
        phase == TrackingPhase.initializing;
    final showPermission = !widget.permissionReady &&
        widget.permissionSummary != null &&
        !recording &&
        !paused;

    final now = widget.nowUtc ?? DateTime.now().toUtc();
    final joggingMetrics =
        JoggingDisplayMetrics.fromStatus(status, nowUtc: now);
    final hasValidFix = joggingMetrics.hasValidFix;
    final searchingGps = recording && !paused && !hasValidFix;
    final fixStale = joggingMetrics.isFixStaleNow;

    final pace = joggingMetrics.paceText;
    final vertical = (hasValidFix && !fixStale && status?.verticalSpeedMph != null)
        ? status!.verticalSpeedMph!.round().clamp(-3000, 3000).toString()
        : '0';

    final timer = joggingMetrics.timerText;
    final isJogging = _isJogging;
    final showJoggingGpsOverlay = isJogging && recording && !hasValidFix;
    final maxElevDigits = _maxElevationDigits(status);
    final distDotText = joggingMetrics.distanceKmText;

    final String heroCaption;
    if (paused) {
      heroCaption = 'Rekaman dijeda · Siap dilanjutkan';
    } else if (searchingGps) {
      heroCaption = 'Mencari sinyal GPS...';
    } else if (finishing) {
      heroCaption = 'Menyimpan sesi tracking...';
    } else if (recording) {
      heroCaption = 'GPS Terkunci · Perekaman aktif';
    } else if (!widget.permissionReady) {
      heroCaption = 'Izin lokasi diperlukan';
    } else {
      heroCaption = 'GPS Terkunci · Siap memulai perekaman';
    }

    final mainBody = SafeArea(
      top: true,
      bottom: true,
      child: Stack(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                // Header: Back + Judul Aktivitas + Debug toggle opsional
                Row(
                  children: <Widget>[
                    HiqeoBackButton(
                      key: const ValueKey<String>('tracking-back-button'),
                      onTap: () {
                        unawaited(HapticFeedback.lightImpact());
                        Navigator.of(context).maybePop();
                      },
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        isJogging ? 'Tracking Jogging' : 'Tracking Hiking',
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
                    if (kDebugMode) ...<Widget>[
                      GestureDetector(
                        key: const ValueKey('track-debug-toggle'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() {
                          _debugExpanded = !_debugExpanded;
                          if (_debugExpanded) _simExpanded = false;
                        }),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: prism.cardSurface,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: prism.cardBorderSubtle),
                          ),
                          child: Text(
                            _debugExpanded ? 'Tutup' : 'GPS',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: prism.textSecondary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      GestureDetector(
                        key: const ValueKey('track-sim-toggle'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() {
                          _simExpanded = !_simExpanded;
                          if (_simExpanded) _debugExpanded = false;
                        }),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: widget.simulationEnabled
                                ? prism.accentTeal.withValues(alpha: 0.16)
                                : prism.cardSurface,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: prism.cardBorderSubtle),
                          ),
                          child: Text(
                            widget.simulationEnabled ? 'Sim' : 'GPX',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: prism.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),

                if (loading) ...<Widget>[
                  const SizedBox(height: 8),
                  const LinearProgressIndicator(minHeight: 2),
                ],

                if (widget.error != null &&
                    !recording &&
                    !paused &&
                    !loading) ...<Widget>[
                  const SizedBox(height: 10),
                  _NoticeCard(
                    title: 'Rekaman tidak tersedia',
                    body: widget.error!,
                    isError: true,
                    actionLabel: !widget.permissionReady
                        ? (widget.onOpenPermissions != null
                            ? 'Buka panduan izin'
                            : null)
                        : (widget.onRetryInitialize != null
                            ? 'Muat ulang'
                            : null),
                    onAction: !widget.permissionReady
                        ? widget.onOpenPermissions
                        : widget.onRetryInitialize,
                  ),
                ] else if (widget.notice != null) ...<Widget>[
                  const SizedBox(height: 10),
                  _NoticeCard(title: 'Catatan', body: widget.notice!),
                ] else if (showPermission) ...<Widget>[
                  const SizedBox(height: 10),
                  _NoticeCard(
                    title: 'Izin belum lengkap',
                    body: widget.permissionSummary!,
                    actionLabel:
                        widget.onOpenPermissions == null ? null : 'Buka izin',
                    onAction: widget.onOpenPermissions,
                  ),
                ] else if (widget.recoveryPending &&
                    !recording &&
                    !paused) ...<Widget>[
                  const SizedBox(height: 10),
                  _NoticeCard(
                    title: 'Sesi aktif ditemukan',
                    body:
                        'Sesi terakhir belum selesai. Lanjutkan tanpa membuat sesi baru.',
                    actionLabel:
                        widget.permissionReady ? 'Lanjutkan sesi' : 'Buka izin',
                    onAction: widget.permissionReady
                        ? (widget.onResumeRecovery ?? widget.onStart)
                        : widget.onOpenPermissions,
                  ),
                ],

                const SizedBox(height: 12),

                // 1. Hero Card: WAKTU BERGERAK + Dot-Matrix Timer + Blooming Glow
                Expanded(
                  flex: 34,
                  child: HiqeoGradientCard(
                    key: const ValueKey<String>('tracking-timer-hero'),
                    palette: isJogging
                        ? HiqeoMeshPaletteId.jadePulse
                        : HiqeoMeshPaletteId.rosewoodSummit,
                    borderRadius: 28,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 14,
                    ),
                    semanticLabel: 'Waktu bergerak $timer',
                    child: Builder(
                      builder: (cardCtx) {
                        final fg = HiqeoGradientCard.foregroundFor(cardCtx);
                        final fgSub =
                            HiqeoGradientCard.secondaryForegroundFor(cardCtx);
                        return Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Text(
                                  'WAKTU BERGERAK',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 1.8,
                                    color: fgSub,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                DotMatrixText(
                                  timer,
                                  dotSize: 3.3,
                                  dotGap: 1.15,
                                  letterSpacing: 3.2,
                                  color: fg,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  heroCaption,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: fgSub,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // 2. Kartu Tengah: Kecepatan Vertikal / Ritme Pace + LivePaceTickGauge
                HiqeoTelemetrySurface(
                  key: const ValueKey<String>('tracking-pace-gauge-card'),
                  borderRadius: 26,
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              isJogging ? 'Ritme Pace' : 'Kecepatan Vertikal',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: prism.textPrimary,
                              ),
                            ),
                          ),
                          Text.rich(
                            TextSpan(
                              text: isJogging ? pace : vertical,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: prism.textPrimary,
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                              children: <InlineSpan>[
                                TextSpan(
                                  text: isJogging ? ' /km' : ' m/jam',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: prism.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      LivePaceTickGauge(
                        valueListenable: _gaugeValueNotifier,
                        minValue: 0.0,
                        maxValue: 1.0,
                        height: 32,
                        activeColor: const Color(0xFF10B981),
                        inactiveColor:
                            prism.textSecondary.withValues(alpha: 0.25),
                        semanticLabel: isJogging
                            ? 'Pengukur ritme pace $pace per kilometer'
                            : 'Pengukur kecepatan vertikal $vertical meter per jam',
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        key: const ValueKey<String>(
                          'tracking-gauge-indicator-track',
                        ),
                        height: 22,
                        width: double.infinity,
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            const dotSize = 20.0;
                            final width = constraints.maxWidth;
                            final centerX =
                                LivePaceTickGauge.activeIndicatorCenterX(
                              normalizedValue: _gaugeTarget,
                              width: width,
                            );
                            final left = (centerX - dotSize / 2.0)
                                .clamp(
                                  0.0,
                                  math.max(0.0, width - dotSize),
                                )
                                .toDouble();
                            return Stack(
                              clipBehavior: Clip.none,
                              children: <Widget>[
                                AnimatedPositioned(
                                  key: const ValueKey<String>(
                                    'tracking-gauge-active-indicator',
                                  ),
                                  duration: const Duration(milliseconds: 280),
                                  curve: Curves.easeOutCubic,
                                  left: left,
                                  top: 1,
                                  child: Container(
                                    width: dotSize,
                                    height: dotSize,
                                    decoration: const BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Color(0xFF10B981),
                                    ),
                                    child: Center(
                                      child: Icon(
                                        _isRisingTrend
                                            ? LucideIcons.arrowUp
                                            : LucideIcons.arrowDown,
                                        size: 12,
                                        color: const Color(0xFF052E16),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 4),
                      Builder(
                        builder: (context) {
                          final scale = _computeGaugeScale();
                          return Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: <Widget>[
                              Text(
                                scale.leftLabel,
                                key: const ValueKey<String>(
                                  'tracking-gauge-left-label',
                                ),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: prism.textSecondary,
                                ),
                              ),
                              Text(
                                scale.rightLabel,
                                key: const ValueKey<String>(
                                  'tracking-gauge-right-label',
                                ),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: prism.textSecondary,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // 3. Baris Bawah 2 Kolom (mengisi sisa layar tanpa scroll)
                Expanded(
                  flex: 38,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Expanded(
                        flex: 6,
                        child: HiqeoTelemetrySurface(
                          key: ValueKey<String>(
                            isJogging
                                ? 'tracking-metric-distance'
                                : 'tracking-metric-elevation',
                          ),
                          borderRadius: 28,
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                          semanticLabel: isJogging
                              ? 'Jarak $distDotText kilometer'
                              : 'Elevasi maksimal $maxElevDigits mdpl',
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: <Widget>[
                              Text(
                                isJogging ? 'Jarak' : 'Elevasi Maks',
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600,
                                  color: prism.textSecondary,
                                ),
                              ),
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: DotMatrixText(
                                    isJogging ? distDotText : maxElevDigits,
                                    dotSize: 3.6,
                                    dotGap: 1.25,
                                    letterSpacing: 3.0,
                                    color: prism.textPrimary,
                                  ),
                                ),
                              ),
                              Text(
                                isJogging ? 'km' : 'mdpl',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: prism.textSecondary,
                                ),
                              ),
                              DoubleHelixWave(
                                height: 28,
                                color: isJogging
                                    ? const Color(0xFF2DD4BF)
                                    : const Color(0xFFE07A4B),
                                secondaryColor: isJogging
                                    ? const Color(0xFF1E564F)
                                    : const Color(0xFF9E3D52),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        flex: 4,
                        child: _TrackingControlColumn(
                          prism: prism,
                          recording: recording,
                          paused: paused,
                          finishing: finishing,
                          onStart: widget.onStart,
                          onPause: widget.onPause,
                          onResume: widget.onResume,
                          onFinish: widget.onFinish,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          if (kDebugMode && _debugExpanded)
            Positioned(
              top: 56,
              left: 16,
              right: 16,
              child: _DebugDiagnosticsOverlay(
                diagnostics: status?.diagnostics,
                permission: widget.permission,
                profile: profile,
                isPowerSaveMode: widget.isPowerSaveMode,
                nowUtc: now,
                onClose: () => setState(() => _debugExpanded = false),
              ),
            ),

          if (kDebugMode && _simExpanded)
            Positioned(
              top: 56,
              left: 16,
              right: 16,
              child: DebugSimulationPanel(
                onClose: () => setState(() => _simExpanded = false),
              ),
            ),
        ],
      ),
    );

    void handleOverlayBack() {
      unawaited(HapticFeedback.lightImpact());
      final cancel = widget.onCancelGpsSearch;
      if (cancel != null) {
        cancel();
      } else {
        Navigator.of(context).maybePop();
      }
    }

    final safeTop = MediaQuery.paddingOf(context).top;

    return PopScope(
      canPop: !showJoggingGpsOverlay,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && showJoggingGpsOverlay) {
          handleOverlayBack();
        }
      },
      child: Scaffold(
        extendBody: true,
        extendBodyBehindAppBar: true,
        backgroundColor: hasBackdrop ? Colors.transparent : prism.canvasColor,
        body: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            if (!hasBackdrop) const Positioned.fill(child: HiqeoMicroDotGrid()),
            mainBody,
            if (showJoggingGpsOverlay) ...<Widget>[
              const Positioned.fill(
                child: ModalBarrier(
                  key: ValueKey<String>('tracking-jogging-gps-barrier'),
                  dismissible: false,
                  color: Color(0xC2080B12),
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 28),
                      child: HiqeoTelemetrySurface(
                        key: const ValueKey<String>(
                          'tracking-jogging-gps-overlay',
                        ),
                        borderRadius: 26,
                        padding: const EdgeInsets.fromLTRB(24, 24, 24, 22),
                        backgroundColor: const Color(0xEE111622),
                        borderColor: Colors.white.withValues(alpha: 0.14),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            const SizedBox(
                              width: 38,
                              height: 38,
                              child: CircularProgressIndicator(
                                strokeWidth: 3.0,
                                color: Color(0xFF10B981),
                              ),
                            ),
                            const SizedBox(height: 16),
                            const Text(
                              'Mencari sinyal GPS...',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Tunggu hingga lokasi GPS terkunci sebelum '
                              'jogging dimulai.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                height: 1.4,
                                color: Colors.white.withValues(alpha: 0.78),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: safeTop + 10,
                left: 20,
                child: HiqeoBackButton(
                  key: const ValueKey<String>('tracking-gps-overlay-back'),
                  onTap: handleOverlayBack,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TrackingControlColumn extends StatelessWidget {
  const _TrackingControlColumn({
    required this.prism,
    required this.recording,
    required this.paused,
    required this.finishing,
    required this.onStart,
    required this.onPause,
    required this.onResume,
    required this.onFinish,
  });

  final HiqeoPrismTheme prism;
  final bool recording;
  final bool paused;
  final bool finishing;
  final VoidCallback? onStart;
  final VoidCallback? onPause;
  final VoidCallback? onResume;
  final VoidCallback? onFinish;

  @override
  Widget build(BuildContext context) {
    final isActive = recording || paused || finishing;
    if (!isActive) {
      // Belum mulai: HANYA 1 tombol Mulai (tanpa tombol Jeda), teks horizontal tegak
      return Semantics(
        button: true,
        enabled: onStart != null,
        label: 'Mulai tracking',
        child: Material(
          color: prism.ctaBackground,
          borderRadius: BorderRadius.circular(28),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const ValueKey<String>('tracking-start-button'),
            onTap: onStart == null
                ? null
                : () {
                    unawaited(HapticFeedback.lightImpact());
                    onStart!();
                  },
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: prism.ctaForeground.withValues(alpha: 0.14),
                  ),
                  child: Center(
                    child: Icon(
                      LucideIcons.play,
                      size: 20,
                      color: prism.ctaForeground,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Mulai',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: prism.ctaForeground,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // Sedang tracking: 2 tombol pill bertumpuk vertikal dengan teks horizontal tegak
    final toggleTap = finishing ? null : (paused ? onResume : onPause);
    final finishTap = finishing ? null : onFinish;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          child: Semantics(
            button: true,
            enabled: toggleTap != null,
            label: paused ? 'Lanjutkan rekaman' : 'Jeda rekaman',
            child: Material(
              color: prism.cardSurface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(26),
                side: BorderSide(color: prism.cardBorderSubtle, width: 1.2),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const ValueKey<String>('tracking-pause-resume-button'),
                onTap: toggleTap == null
                    ? null
                    : () {
                        unawaited(HapticFeedback.selectionClick());
                        toggleTap();
                      },
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Icon(
                      paused ? LucideIcons.play : LucideIcons.pause,
                      size: 18,
                      color: prism.textPrimary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      paused ? 'Lanjut' : 'Jeda',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: prism.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: Semantics(
            button: true,
            enabled: finishTap != null,
            label: 'Selesai dan simpan sesi',
            child: Material(
              color: const Color(0xFFB82934),
              borderRadius: BorderRadius.circular(26),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const ValueKey<String>('tracking-finish-button'),
                onTap: finishTap == null
                    ? null
                    : () {
                        unawaited(HapticFeedback.lightImpact());
                        finishTap();
                      },
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    const Icon(
                      LucideIcons.square,
                      size: 16,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      finishing ? 'Menyimpan' : 'Selesai',
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DebugDiagnosticsOverlay extends StatelessWidget {
  const _DebugDiagnosticsOverlay({
    required this.diagnostics,
    required this.permission,
    required this.profile,
    required this.isPowerSaveMode,
    required this.nowUtc,
    required this.onClose,
  });

  final TrackingDiagnostics? diagnostics;
  final PermissionReport? permission;
  final PowerProfile profile;
  final bool isPowerSaveMode;
  final DateTime nowUtc;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colors = HiqeoColors.of(context);
    final theme = Theme.of(context);
    final d = diagnostics ?? TrackingDiagnostics();
    final p = permission;
    final ageSec = d.lastFixAgeSeconds(nowUtc);

    String fmt(double? v, [int digits = 1]) =>
        v == null ? '-' : v.toStringAsFixed(digits);

    return Material(
      color: Colors.transparent,
      child: Container(
        constraints: const BoxConstraints(maxHeight: 290),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colors.surface.withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(HiqeoRadius.card),
          border: Border.all(color: colors.hairline),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: SingleChildScrollView(
          child: DefaultTextStyle(
            style: (theme.textTheme.bodySmall ?? const TextStyle()).copyWith(
              fontSize: 11,
              color: colors.textPrimary,
              height: 1.35,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Expanded(
                      child: Text(
                        'Diagnosa pipeline lokasi (kDebugMode)',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    GestureDetector(
                      onTap: onClose,
                      child: const Icon(LucideIcons.x, size: 16),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Fix diterima: ${d.received} | Lolos: ${d.accepted} | Ditolak: ${d.rejected}',
                ),
                Text(
                  'Alasan tolak -> akurasi: ${d.rejectedAccuracy}, '
                  'loncatan: ${d.rejectedJump}, '
                  'jitter: ${d.rejectedJitter}, '
                  'timestamp duplikat: ${d.rejectedDuplicateTime}',
                ),
                const Divider(height: 10),
                Text(
                  'Provider: ${d.provider} | Umur fix: ${ageSec?.toStringAsFixed(1) ?? "-"} dtk | '
                  'Mock: ${d.lastIsMocked ? "ya" : "tidak"}',
                ),
                Text(
                  'Lat/Lon: ${fmt(d.lastLat, 6)}, ${fmt(d.lastLon, 6)}',
                ),
                Text(
                  'Akurasi: ${fmt(d.lastAccuracyM)} m (rata2 ${fmt(d.avgAccuracyM)} m) | '
                  'Speed: ${fmt(d.lastSpeedMps, 2)} m/s (±${fmt(d.lastSpeedAccuracyMps, 2)})',
                ),
                Text(
                  'Altitud: ${fmt(d.lastAltitudeM)} m (±${fmt(d.lastAltitudeAccuracyM)} m)',
                ),
                const Divider(height: 10),
                Text(
                  'Izin -> fine: ${_yn(p?.preciseLocation)}, '
                  'coarse: ${_yn(p?.locationWhileInUse)}, '
                  'background: ${_yn(p?.locationAlways)}, '
                  'activity: ${_yn(p?.activityRecognitionGranted)}, '
                  'notifikasi: ${_yn(p?.notificationGranted)}, '
                  'ignore battery opt: ${_yn(p?.ignoringBatteryOptimizations)}, '
                  'mode hemat baterai OS: ${isPowerSaveMode ? "aktif" : "mati"} (${profileLabel(profile)})',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _yn(bool? v) => v == null ? '?' : (v ? 'ya' : 'tidak');
}

class _NoticeCard extends StatelessWidget {
  const _NoticeCard({
    required this.title,
    required this.body,
    this.actionLabel,
    this.onAction,
    this.isError = false,
  });

  final String title;
  final String body;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final prism = HiqeoPrismTheme.of(context);
    return HiqeoTelemetrySurface(
      borderRadius: 18,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: isError ? prism.crimson : prism.textPrimary,
                  ),
                ),
              ),
              if (actionLabel != null && onAction != null)
                GestureDetector(
                  onTap: onAction,
                  child: Text(
                    actionLabel!,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: prism.textPrimary,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            body,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              color: prism.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

String permissionSummaryText(PermissionReport permission) {
  final missing = <String>[
    if (!permission.locationServiceEnabled) 'layanan lokasi',
    if (!permission.locationWhileInUse) 'izin lokasi',
    if (!permission.locationAlways) 'izin "Selalu"',
    if (!permission.preciseLocation) 'lokasi presisi',
  ];
  final parts = missing.isEmpty
      ? <String>[]
      : <String>['Belum aktif: ${missing.join(', ')}.'];
  if (defaultTargetPlatform == TargetPlatform.android &&
      !permission.notificationGranted) {
    parts.add('Izin notifikasi diperlukan untuk layanan latar Android.');
  }
  return parts.isEmpty
      ? 'Periksa status izin di halaman panduan.'
      : parts.join(' ');
}
