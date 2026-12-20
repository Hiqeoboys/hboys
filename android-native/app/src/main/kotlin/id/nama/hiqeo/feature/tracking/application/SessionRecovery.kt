package id.nama.hiqeo.feature.tracking.application

import id.nama.hiqeo.feature.tracking.domain.CheckpointStore
import id.nama.hiqeo.feature.tracking.domain.TrackingEngine
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionCheckpoint
import id.nama.hiqeo.feature.tracking.domain.TrackingSnapshot
import id.nama.hiqeo.feature.trails.domain.TrackPoint

// Port 1:1 dari app/lib/features/tracking/application/session_recovery.dart.

class RecoveredTrackingSession(
    val session: TrackingSession,
    val engine: TrackingEngine,
    val points: List<TrackPoint>,
    val lastSnapshot: TrackingSnapshot?,
    val checkpoint: TrackingSessionCheckpoint,
)

/** Memutar ulang titik tersimpan ke engine baru, dengan jeda manual dari checkpoint memutus segmen. */
class SessionRecovery(
    private val repository: TrackingRepository,
    private val checkpointStore: CheckpointStore,
    private val engineFactory: () -> TrackingEngine = { TrackingEngine() },
) {
    suspend fun recoverActive(): RecoveredTrackingSession? {
        val session = repository.findActiveSession() ?: return null
        val points = repository.points(session.id)
        val checkpoint = checkpointStore.load(expectedSessionId = session.id)
            ?: TrackingSessionCheckpoint.start(session.id, session.activityType, session.startedAtUtc.toEpochMilli(), session.ownerUserId)
        val engine = engineFactory()
        engine.initializeClock(startedAtUtc = checkpoint.startedAtUtc)
        val intervals = checkpoint.pauseIntervals
        var intervalIdx = 0
        var lastSnapshot: TrackingSnapshot? = null
        for (point in points) {
            val ptMs = point.timestampUtc.toEpochMilli()
            while (intervalIdx < intervals.size && ptMs > intervals[intervalIdx].pausedAtMs) {
                val iv = intervals[intervalIdx]
                engine.pause(iv.pausedAtUtc)
                val resumed = iv.resumedAtMs
                if (resumed != null && ptMs >= resumed) {
                    engine.resume(iv.resumedAtUtc!!)
                    intervalIdx++
                } else {
                    break
                }
            }
            if (engine.isManuallyPaused) continue
            lastSnapshot = engine.onFix(point) ?: lastSnapshot
        }
        val rejectBefore = if (checkpoint.isRunning && checkpoint.pauseIntervals.isNotEmpty()) checkpoint.lastResumedAtUtc else null
        engine.initializeClock(
            startedAtUtc = checkpoint.startedAtUtc,
            activeDurationMs = checkpoint.activeDurationMs,
            lastResumedAtUtc = checkpoint.lastResumedAtUtc,
            pausedAtUtc = checkpoint.pausedAtUtc,
            totalPausedDurationMs = checkpoint.totalPausedDurationMs,
            rejectFixesBeforeUtc = rejectBefore,
        )
        lastSnapshot = engine.latestSnapshot ?: lastSnapshot
        return RecoveredTrackingSession(session, engine, points, lastSnapshot, checkpoint)
    }
}
