import '../domain/track_point.dart';
import '../domain/tracking_engine.dart';
import '../domain/tracking_repository.dart';
import '../domain/tracking_session.dart';
import 'tracking_session_checkpoint.dart';

class RecoveredTrackingSession {
  const RecoveredTrackingSession({
    required this.session,
    required this.engine,
    required this.points,
    required this.lastSnapshot,
    required this.checkpoint,
  });

  final TrackingSession session;
  final TrackingEngine engine;
  final List<TrackPoint> points;
  final TrackingSnapshot? lastSnapshot;
  final TrackingSessionCheckpoint checkpoint;
}

/// Memulihkan sesi aktif setelah proses aplikasi berhenti.
///
/// Titik yang tersimpan hanya titik yang sudah lolos filter, jadi memutarnya
/// ulang lewat [TrackingEngine] yang sama membangun kembali jarak, elevasi,
/// auto-pause, dan jendela pace/vertical speed sambil menghormati status jeda
/// dan batas segmen dari [TrackingSessionCheckpoint].
class SessionRecovery {
  SessionRecovery(
    this._repository, {
    TrackingEngine Function()? engineFactory,
    TrackingSessionCheckpointStore? checkpointStore,
  })  : _engineFactory = engineFactory ?? TrackingEngine.new,
        _checkpointStore =
            checkpointStore ?? TrackingSessionCheckpointStore.instance;

  final TrackingRepository _repository;
  final TrackingEngine Function() _engineFactory;
  final TrackingSessionCheckpointStore _checkpointStore;

  Future<RecoveredTrackingSession?> recoverActive() async {
    final session = await _repository.findActiveSession();
    if (session == null) return null;

    final points = await _repository.points(session.id);
    final storedCheckpoint =
        await _checkpointStore.load(expectedSessionId: session.id);
    final checkpoint = storedCheckpoint ??
        TrackingSessionCheckpoint.start(
          sessionId: session.id,
          activityType: session.activityType,
          startedAtMs: session.startedAtUtc.toUtc().millisecondsSinceEpoch,
          ownerUserId: session.ownerUserId,
        );

    final engine = _engineFactory();
    engine.initializeClock(startedAtUtc: checkpoint.startedAtUtc);
    final intervals = checkpoint.pauseIntervals;
    var intervalIdx = 0;
    TrackingSnapshot? lastSnapshot;

    for (final point in points) {
      final ptMs = point.timestampUtc.toUtc().millisecondsSinceEpoch;
      while (intervalIdx < intervals.length &&
          ptMs > intervals[intervalIdx].pausedAtMs) {
        final iv = intervals[intervalIdx];
        engine.pause(iv.pausedAtUtc);
        if (iv.resumedAtMs != null && ptMs >= iv.resumedAtMs!) {
          engine.resume(iv.resumedAtUtc!);
          intervalIdx++;
        } else {
          break;
        }
      }
      if (engine.isManuallyPaused) continue;
      lastSnapshot = engine.onFix(point) ?? lastSnapshot;
    }

    final rejectBefore =
        checkpoint.isRunning && checkpoint.pauseIntervals.isNotEmpty
            ? checkpoint.lastResumedAtUtc
            : null;
    engine.initializeClock(
      startedAtUtc: checkpoint.startedAtUtc,
      activeDurationMs: checkpoint.activeDurationMs,
      lastResumedAtUtc: checkpoint.lastResumedAtUtc,
      pausedAtUtc: checkpoint.pausedAtUtc,
      totalPausedDurationMs: checkpoint.totalPausedDurationMs,
      rejectFixesBeforeUtc: rejectBefore,
    );
    lastSnapshot = engine.latestSnapshot ?? lastSnapshot;

    return RecoveredTrackingSession(
      session: session,
      engine: engine,
      points: points,
      lastSnapshot: lastSnapshot,
      checkpoint: checkpoint,
    );
  }
}
