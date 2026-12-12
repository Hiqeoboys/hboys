import 'dart:async';

import 'package:geo_utils/geo_utils.dart';

import '../../../core/utils/clock.dart';
import '../../../infrastructure/location/shared_location_service.dart';
import '../../tracking/application/tracking_controller.dart';
import '../../tracking/domain/track_point.dart';
import '../domain/guidance_config.dart';
import '../domain/guidance_state.dart';
import '../domain/heading_provider.dart';
import '../domain/recovery_guidance_engine.dart';
import '../domain/track_route.dart';

typedef TrailPointsProvider = Future<List<TrackPoint>> Function();

/// Layanan pemandu rute kembali ke jalur utama.
///
/// Mengintegrasikan [RecoveryGuidanceEngine] dengan [SharedLocationService]
/// dan titik rekaman jejak dari [TrackingController].
class RecoveryGuidanceService {
  RecoveryGuidanceService({
    SharedLocationService? locationService,
    TrackingController? trackingController,
    TrailPointsProvider? trailPointsProvider,
    RecoveryGuidanceEngine? engine,
    HeadingProvider? headingProvider,
    Clock? clock,
    GuidanceConfig config = const GuidanceConfig(),
    Duration checkingTimeout = const Duration(seconds: 3),
  })  : _locationService = locationService ?? SharedLocationService.instance,
        _trackingController = trackingController ?? TrackingController.instance,
        _trailPointsProvider = trailPointsProvider,
        _engine = engine ?? RecoveryGuidanceEngine(config: config),
        _headingProvider = headingProvider,
        _clock = clock ?? locationService?.clock ?? const SystemClock(),
        _checkingTimeout = checkingTimeout;

  final SharedLocationService _locationService;
  final TrackingController _trackingController;
  final TrailPointsProvider? _trailPointsProvider;
  final RecoveryGuidanceEngine _engine;
  final HeadingProvider? _headingProvider;
  final Clock _clock;
  final Duration _checkingTimeout;

  LocationLease? _lease;
  TrackRoute? _activeRoute;
  bool _running = false;
  List<TrackPoint> _cachedTrail = const <TrackPoint>[];
  TrackPoint? _lastValidFix;
  Timer? _checkingPositionTimer;

  GuidanceState _currentState =
      const GuidanceUnavailable(GuidanceUnavailableReason.noRoute);

  final StreamController<GuidanceState> _statesController =
      StreamController<GuidanceState>.broadcast();

  Stream<GuidanceState> get states => _statesController.stream;
  GuidanceState get currentState => _currentState;
  bool get isRunning => _running;
  TrackRoute? get activeRoute => _activeRoute;
  HeadingProvider? get headingProvider => _headingProvider;
  RecoveryGuidanceEngine get engine => _engine;

  /// Menyimpan fix GPS awal yang valid agar Rute Jalur langsung siap dipakai
  /// meski pendaki belum berpindah setelah tombol Mulai ditekan.
  void seedInitialFix(TrackPoint fix) {
    final prev = _lastValidFix;
    if (prev == null || !fix.timestampUtc.isBefore(prev.timestampUtc)) {
      _lastValidFix = fix;
    }
    _headingProvider?.updateGpsFix(fix);
    if (_running) {
      _onLocationChanged();
    }
  }

  /// Memulai layanan pemanduan untuk rute acuan [route].
  ///
  /// Dapat menerima [initialTrail] dalam memori agar tidak perlu membaca ulang database
  /// serta [initialFix] agar Rute Jalur tidak perlu menunggu stream baru saat diam.
  void start(
    TrackRoute route, {
    List<TrackPoint>? initialTrail,
    TrackPoint? initialFix,
  }) {
    _activeRoute = route;
    _engine.setRoute(route);
    _running = true;
    _checkingPositionTimer?.cancel();
    _checkingPositionTimer = null;

    if (initialFix != null) {
      _lastValidFix = initialFix;
    } else {
      _lastValidFix ??= _locationService.freshPoint ??
          _locationService.lastValidPoint ??
          _locationService.state.point;
    }

    if (initialTrail != null) {
      _cachedTrail = _sanitizeTrail(<TrackPoint>[...initialTrail]);
    } else {
      _cachedTrail = const <TrackPoint>[];
    }

    // Pinjam lease lokasi agar stream GPS latar depan aktif
    _lease?.release();
    _lease = _locationService.acquire();

    _locationService.removeListener(_onLocationChanged);
    _locationService.addListener(_onLocationChanged);

    // Sinkronisasi jejak dari database/provider di latar belakang
    unawaited(_refreshTrailCache());

    // Evaluasi awal segera (eksplisit)
    _evaluateExplicitRequest();
  }

  /// Menghentikan layanan pemanduan.
  void stop() {
    _running = false;
    _checkingPositionTimer?.cancel();
    _checkingPositionTimer = null;
    _locationService.removeListener(_onLocationChanged);
    _lease?.release();
    _lease = null;
    _activeRoute = null;
    _cachedTrail = const <TrackPoint>[];
    _engine.reset();

    _emitState(const GuidanceUnavailable(GuidanceUnavailableReason.noRoute));
  }

  void _evaluateExplicitRequest() {
    final locState = _locationService.state;
    switch (locState.status) {
      case LiveLocationStatus.serviceDisabled:
        _lastValidFix = null;
        _emitState(
          const GuidanceUnavailable(GuidanceUnavailableReason.needsLocation),
        );
        return;
      case LiveLocationStatus.permissionDenied:
      case LiveLocationStatus.permissionDeniedForever:
        _lastValidFix = null;
        _emitState(
          const GuidanceUnavailable(GuidanceUnavailableReason.needsPermission),
        );
        return;
      case LiveLocationStatus.idle:
      case LiveLocationStatus.searching:
      case LiveLocationStatus.error:
      case LiveLocationStatus.active:
        break;
    }

    final fix = _locationService.freshPoint ??
        _locationService.lastValidPoint ??
        locState.point ??
        _lastValidFix;
    final now = _clock.nowUtc();

    if (fix != null) {
      _lastValidFix = fix;
      _headingProvider?.updateGpsFix(fix);
      final nextState = _engine.update(
        fix: fix,
        recordedTrail: _cachedTrail,
        nowUtc: now,
        isExplicitRequest: true,
        allowStaleFix: true,
      );
      _emitState(nextState);
    } else {
      // Benar-benar belum ada fix awal sama sekali: tunggu maksimal [_checkingTimeout].
      _emitState(const GuidanceCheckingPosition());
      _startCheckingPositionTimer();
    }
  }

  void _startCheckingPositionTimer() {
    _checkingPositionTimer?.cancel();
    _checkingPositionTimer = Timer(_checkingTimeout, () {
      if (!_running) return;
      if (_currentState is GuidanceCheckingPosition) {
        _emitState(
          const GuidanceUnavailable(GuidanceUnavailableReason.waitingGps),
        );
      }
    });
  }

  void _onLocationChanged() {
    if (!_running) return;

    final locState = _locationService.state;
    switch (locState.status) {
      case LiveLocationStatus.serviceDisabled:
        _checkingPositionTimer?.cancel();
        _lastValidFix = null;
        _emitState(
          const GuidanceUnavailable(GuidanceUnavailableReason.needsLocation),
        );
        return;
      case LiveLocationStatus.permissionDenied:
      case LiveLocationStatus.permissionDeniedForever:
        _checkingPositionTimer?.cancel();
        _lastValidFix = null;
        _emitState(
          const GuidanceUnavailable(GuidanceUnavailableReason.needsPermission),
        );
        return;
      case LiveLocationStatus.idle:
      case LiveLocationStatus.searching:
      case LiveLocationStatus.error:
        break;
      case LiveLocationStatus.active:
        break;
    }

    // Pertahankan posisi valid terakhir selama GPS & izin aktif, termasuk saat diam
    // atau stream sementara tidak mengirim titik baru (filter jarak / pause stream).
    final fix = _locationService.freshPoint ??
        _locationService.lastValidPoint ??
        locState.point ??
        _lastValidFix;
    if (fix == null) {
      if (_currentState is! GuidanceCheckingPosition) {
        _emitState(
          const GuidanceUnavailable(GuidanceUnavailableReason.waitingGps),
        );
      }
      return;
    }

    _lastValidFix = fix;
    final now = _clock.nowUtc();

    _checkingPositionTimer?.cancel();
    _headingProvider?.updateGpsFix(fix);

    if (fix.accuracyM <= _engine.config.trailMaxAccuracyM &&
        !_isSpikeAgainstLast(fix, _cachedTrail)) {
      if (_cachedTrail.isEmpty ||
          _cachedTrail.last.timestampUtc != fix.timestampUtc) {
        _cachedTrail = [..._cachedTrail, fix];
      }
    }

    final isFirstResolution = _currentState is GuidanceCheckingPosition ||
        _currentState is GuidanceUnavailable;

    final nextState = _engine.update(
      fix: fix,
      recordedTrail: _cachedTrail,
      nowUtc: now,
      isExplicitRequest: isFirstResolution,
      allowStaleFix: true,
    );

    _emitState(nextState);
  }

  /// Menggabungkan titik rekaman lokal (termasuk hasil background/layar mati)
  /// yang sudah lolos filter akurasi & anti-lonjakan ke dalam jejak backtrack.
  void syncRecordedTrail(List<TrackPoint> recordedPoints) {
    if (!_running || recordedPoints.isEmpty) return;
    final merged = _sanitizeTrail(<TrackPoint>[
      ...recordedPoints,
      ..._cachedTrail,
    ]);
    if (merged.length == _cachedTrail.length && _cachedTrail.isNotEmpty) {
      final sameTail =
          merged.last.timestampUtc == _cachedTrail.last.timestampUtc;
      if (sameTail) return;
    }
    _cachedTrail = merged;
    if (_engine.isOffRoute || _currentState is GuidanceStraightLine) {
      final fix = _locationService.freshPoint ??
          _locationService.lastValidPoint ??
          _locationService.state.point ??
          _lastValidFix;
      if (fix != null) {
        final nextState = _engine.update(
          fix: fix,
          recordedTrail: _cachedTrail,
          nowUtc: _clock.nowUtc(),
          allowStaleFix: true,
        );
        _emitState(nextState);
      }
    }
  }

  List<TrackPoint> _sanitizeTrail(List<TrackPoint> raw) {
    if (raw.isEmpty) return const <TrackPoint>[];
    final sorted = List<TrackPoint>.from(raw)
      ..sort((a, b) => a.timestampUtc.compareTo(b.timestampUtc));
    final maxAcc = _engine.config.trailMaxAccuracyM;
    final out = <TrackPoint>[];
    for (final pt in sorted) {
      if (!pt.lat.isFinite || !pt.lon.isFinite) continue;
      if (pt.accuracyM > maxAcc) continue;
      if (out.isNotEmpty) {
        final prev = out.last;
        if (prev.timestampUtc == pt.timestampUtc &&
            (prev.lat - pt.lat).abs() < 1e-7 &&
            (prev.lon - pt.lon).abs() < 1e-7) {
          continue;
        }
        if (_isSpikeAgainstLast(pt, out)) continue;
      }
      out.add(pt);
    }
    return out;
  }

  bool _isSpikeAgainstLast(TrackPoint candidate, List<TrackPoint> trail) {
    if (trail.isEmpty) return false;
    final prev = trail.last;
    final distM = distanceMeters(prev.position, candidate.position);
    final dtSec =
        candidate.timestampUtc.difference(prev.timestampUtc).inMilliseconds /
            1000.0;
    if (dtSec > 0 && dtSec <= 10.0 && distM > 80.0 && (distM / dtSec) > 15.0) {
      return true;
    }
    return false;
  }

  Future<void> _refreshTrailCache() async {
    try {
      final points = _trailPointsProvider != null
          ? await _trailPointsProvider()
          : await _trackingController.currentTrackPoints();
      if (!_running || points.isEmpty) return;
      syncRecordedTrail(points);
    } catch (_) {}
  }

  void _emitState(GuidanceState state) {
    _currentState = state;
    if (!_statesController.isClosed) {
      _statesController.add(state);
    }
  }

  void dispose() {
    stop();
    _headingProvider?.dispose();
    _statesController.close();
  }
}
