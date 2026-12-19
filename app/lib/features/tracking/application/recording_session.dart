import '../../../core/utils/clock.dart';
import '../domain/track_point.dart';
import '../domain/tracking_diagnostics.dart';
import '../domain/tracking_engine.dart';
import '../domain/tracking_repository.dart';
import '../domain/tracking_session.dart';
import 'session_recovery.dart';
import 'tracking_session_checkpoint.dart';

/// Sesi yang sedang direkam. Setiap titik diterima langsung ditulis ke DB
/// sebelum total sesi diperbarui, sehingga proses yang mati di tengah jalan
/// dapat dipulihkan dari titik-titik tersebut beserta status jedanya.
class RecordingSession {
  RecordingSession._({
    required TrackingRepository repository,
    required Clock clock,
    required TrackingSession session,
    required TrackingEngine engine,
    required int pointCount,
    required TrackingSessionCheckpoint checkpoint,
    required TrackingSessionCheckpointStore checkpointStore,
    TrackingSnapshot? snapshot,
  })  : _repository = repository,
        _clock = clock,
        _session = session,
        _engine = engine,
        _pointCount = pointCount,
        _checkpoint = checkpoint,
        _checkpointStore = checkpointStore,
        _snapshot = snapshot;

  final TrackingRepository _repository;
  final Clock _clock;
  final TrackingSessionCheckpointStore _checkpointStore;
  TrackingEngine _engine;

  TrackingSession _session;
  TrackingSessionCheckpoint _checkpoint;
  TrackingSnapshot? _snapshot;
  int _pointCount;

  TrackingSession get session => _session;
  TrackingSessionCheckpoint get checkpoint => _checkpoint;
  bool get isPaused => _checkpoint.isPaused;

  int currentActiveDurationMs(DateTime nowUtc) =>
      _checkpoint.currentActiveDurationMs(
        nowUtc.toUtc().millisecondsSinceEpoch,
      );

  /// Potret terbaru dari fix valid terakhir (termasuk fix goyangan yang tidak
  /// disimpan), supaya pace dan kecepatan vertikal tidak basi saat berhenti.
  TrackingSnapshot? get snapshot => _engine.latestSnapshot ?? _snapshot;
  int get pointCount => _pointCount;

  /// Hitungan diterima/ditolak beserta alasannya.
  TrackingDiagnostics get diagnostics => _engine.diagnostics;

  /// Mengosongkan titik di memori dan menginisialisasi ulang engine tracking.
  void clearPoints() {
    _pointCount = 0;
    _engine = TrackingEngine()
      ..initializeClock(
        startedAtUtc: _checkpoint.startedAtUtc,
        activeDurationMs: _checkpoint.activeDurationMs,
        lastResumedAtUtc: _checkpoint.lastResumedAtUtc,
        pausedAtUtc: _checkpoint.pausedAtUtc,
        totalPausedDurationMs: _checkpoint.totalPausedDurationMs,
      );
    _snapshot = null;
  }

  Future<TrackingSessionCheckpoint> pauseRecording(DateTime nowUtc) async {
    final utc = nowUtc.toUtc();
    _checkpoint = _checkpoint.pauseAt(utc.millisecondsSinceEpoch);
    _engine.pause(utc);
    _engine.initializeClock(
      startedAtUtc: _checkpoint.startedAtUtc,
      activeDurationMs: _checkpoint.activeDurationMs,
      lastResumedAtUtc: null,
      pausedAtUtc: _checkpoint.pausedAtUtc,
      totalPausedDurationMs: _checkpoint.totalPausedDurationMs,
    );
    final frozen = _engine.latestSnapshot;
    if (frozen != null) {
      _snapshot = frozen;
      _session = _session.copyWith(
        distanceM: frozen.distanceM,
        movingSeconds: frozen.movingTime.inSeconds,
        elevationGainM: frozen.gainM,
        elevationLossM: frozen.lossM,
      );
      await _repository.saveSession(_session);
    }
    await _checkpointStore.save(_checkpoint);
    return _checkpoint;
  }

  Future<TrackingSessionCheckpoint> resumeRecording(DateTime nowUtc) async {
    final utc = nowUtc.toUtc();
    _checkpoint = _checkpoint.resumeAt(utc.millisecondsSinceEpoch);
    _engine.resume(utc);
    _engine.initializeClock(
      startedAtUtc: _checkpoint.startedAtUtc,
      activeDurationMs: _checkpoint.activeDurationMs,
      lastResumedAtUtc: _checkpoint.lastResumedAtUtc,
      pausedAtUtc: null,
      totalPausedDurationMs: _checkpoint.totalPausedDurationMs,
      rejectFixesBeforeUtc: utc,
    );
    await _checkpointStore.save(_checkpoint);
    return _checkpoint;
  }

  /// Menyimpan checkpoint berkala saat sesi masih berjalan (tidak pernah mengubah saat jeda).
  Future<void> persistCheckpoint() async {
    await _checkpointStore.save(_checkpoint);
  }

  static Future<RecordingSession> startNew({
    required TrackingRepository repository,
    required Clock clock,
    String? groupId,
    String? trailId,
    String? id,
    String activityType = TrackingSession.activityHiking,
    String? ownerUserId,
    TrackingSessionCheckpointStore? checkpointStore,
  }) async {
    final now = clock.nowUtc();
    final normalizedType = TrackingSession.normalizeActivityType(activityType);
    final sessionId = id ?? 'sesi-${now.microsecondsSinceEpoch}';
    final session = TrackingSession(
      id: sessionId,
      startedAtUtc: now,
      groupId: groupId,
      trailId: trailId,
      activityType: normalizedType,
      ownerUserId: ownerUserId,
    );
    final store = checkpointStore ?? TrackingSessionCheckpointStore.instance;
    final checkpoint = TrackingSessionCheckpoint.start(
      sessionId: sessionId,
      activityType: normalizedType,
      startedAtMs: now.millisecondsSinceEpoch,
      ownerUserId: ownerUserId,
    );
    final engine = TrackingEngine()
      ..initializeClock(startedAtUtc: checkpoint.startedAtUtc);
    await repository.saveSession(session);
    await store.save(checkpoint);
    return RecordingSession._(
      repository: repository,
      clock: clock,
      session: session,
      engine: engine,
      pointCount: 0,
      checkpoint: checkpoint,
      checkpointStore: store,
    );
  }

  static Future<RecordingSession> resume({
    required TrackingRepository repository,
    required Clock clock,
    required RecoveredTrackingSession recovered,
    TrackingSessionCheckpointStore? checkpointStore,
  }) async {
    var session = recovered.session;
    final snapshot = recovered.lastSnapshot;
    if (snapshot != null) {
      session = session.copyWith(
        distanceM: snapshot.distanceM,
        movingSeconds: snapshot.movingTime.inSeconds,
        elevationGainM: snapshot.gainM,
        elevationLossM: snapshot.lossM,
      );
      await repository.saveSession(session);
    }
    final store = checkpointStore ?? TrackingSessionCheckpointStore.instance;
    await store.save(recovered.checkpoint);
    return RecordingSession._(
      repository: repository,
      clock: clock,
      session: session,
      engine: recovered.engine,
      pointCount: recovered.points.length,
      checkpoint: recovered.checkpoint,
      checkpointStore: store,
      snapshot: snapshot,
    );
  }

  /// Memproses satu fix. Mengembalikan potret bila titik DITERIMA dan disimpan,
  /// `null` bila ditolak, sesi sedang dijeda, atau hanya goyangan GPS.
  Future<TrackingSnapshot?> onFix(TrackPoint raw) async {
    if (_checkpoint.isPaused || _engine.isManuallyPaused) return null;
    final snapshot = _engine.onFix(raw);
    if (snapshot == null) {
      final latest = _engine.latestSnapshot;
      if (latest != null &&
          latest.movingTime.inSeconds != _session.movingSeconds) {
        _session = _session.copyWith(
          movingSeconds: latest.movingTime.inSeconds,
        );
        await _repository.saveSession(_session);
      }
      return null;
    }

    await _repository.addPoint(_session.id, snapshot.lastPoint);
    _pointCount++;
    _snapshot = snapshot;
    _session = _session.copyWith(
      distanceM: snapshot.distanceM,
      movingSeconds: snapshot.movingTime.inSeconds,
      elevationGainM: snapshot.gainM,
      elevationLossM: snapshot.lossM,
    );
    await _repository.saveSession(_session);
    return snapshot;
  }

  Future<TrackingSession> finish() async {
    if (_session.status == TrackingSessionStatus.completed) return _session;
    final latest = snapshot;
    _session = _session.copyWith(
      distanceM: latest?.distanceM ?? _session.distanceM,
      movingSeconds: latest?.movingTime.inSeconds ?? _session.movingSeconds,
      elevationGainM: latest?.gainM ?? _session.elevationGainM,
      elevationLossM: latest?.lossM ?? _session.elevationLossM,
      endedAtUtc: _clock.nowUtc(),
      status: TrackingSessionStatus.completed,
    );
    await _repository.saveSession(_session);
    await _checkpointStore.clear(onlyIfSessionId: _session.id);
    return _session;
  }
}

/// Melanjutkan sesi aktif bila ada, atau memulai sesi baru. Dipakai baik oleh
/// layanan latar Android maupun pengendali iOS sehingga semantiknya sama.
Future<RecordingSession> openOrStartRecordingSession({
  required TrackingRepository repository,
  required Clock clock,
  String? groupId,
  String? trailId,
  String activityType = TrackingSession.activityHiking,
  String? ownerUserId,
  TrackingSessionCheckpointStore? checkpointStore,
}) async {
  final store = checkpointStore ?? TrackingSessionCheckpointStore.instance;
  final recovered = await SessionRecovery(
    repository,
    checkpointStore: store,
  ).recoverActive();
  if (recovered != null) {
    return RecordingSession.resume(
      repository: repository,
      clock: clock,
      recovered: recovered,
      checkpointStore: store,
    );
  }
  return RecordingSession.startNew(
    repository: repository,
    clock: clock,
    groupId: groupId,
    trailId: trailId,
    activityType: activityType,
    ownerUserId: ownerUserId,
    checkpointStore: store,
  );
}
