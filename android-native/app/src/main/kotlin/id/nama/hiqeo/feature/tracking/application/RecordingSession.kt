package id.nama.hiqeo.feature.tracking.application

import id.nama.hiqeo.feature.tracking.domain.CheckpointStore
import id.nama.hiqeo.feature.tracking.domain.TrackingDiagnostics
import id.nama.hiqeo.feature.tracking.domain.TrackingEngine
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionCheckpoint
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionStatus
import id.nama.hiqeo.feature.tracking.domain.TrackingSnapshot
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import java.time.Instant

// Port 1:1 dari app/lib/features/tracking/application/recording_session.dart.

/** Satu sesi rekaman: setiap titik diterima ditulis ke DB sebelum total sesi diperbarui. */
class RecordingSession private constructor(
    private val repository: TrackingRepository,
    private val clock: () -> Instant,
    session: TrackingSession,
    private var engine: TrackingEngine,
    pointCount: Int,
    checkpoint: TrackingSessionCheckpoint,
    private val checkpointStore: CheckpointStore,
    private var lastSnapshot: TrackingSnapshot? = null,
) {
    var session: TrackingSession = session
        private set
    var checkpoint: TrackingSessionCheckpoint = checkpoint
        private set
    var pointCount: Int = pointCount
        private set

    val isPaused: Boolean get() = checkpoint.isPaused
    val snapshot: TrackingSnapshot? get() = engine.latestSnapshot ?: lastSnapshot
    val diagnostics: TrackingDiagnostics get() = engine.diagnostics

    fun currentActiveDurationMs(nowUtc: Instant): Long = checkpoint.currentActiveDurationMs(nowUtc.toEpochMilli())

    private fun withTotals(s: TrackingSnapshot) = session.copy(
        distanceM = s.distanceM,
        movingSeconds = s.movingTime.seconds.toInt(),
        elevationGainM = s.gainM,
        elevationLossM = s.lossM,
    )

    suspend fun pauseRecording(nowUtc: Instant): TrackingSessionCheckpoint {
        checkpoint = checkpoint.pauseAt(nowUtc.toEpochMilli())
        engine.pause(nowUtc)
        engine.initializeClock(
            startedAtUtc = checkpoint.startedAtUtc,
            activeDurationMs = checkpoint.activeDurationMs,
            lastResumedAtUtc = null,
            pausedAtUtc = checkpoint.pausedAtUtc,
            totalPausedDurationMs = checkpoint.totalPausedDurationMs,
        )
        engine.latestSnapshot?.let { frozen ->
            lastSnapshot = frozen
            session = withTotals(frozen)
            repository.saveSession(session)
        }
        checkpointStore.save(checkpoint)
        return checkpoint
    }

    suspend fun resumeRecording(nowUtc: Instant): TrackingSessionCheckpoint {
        checkpoint = checkpoint.resumeAt(nowUtc.toEpochMilli())
        engine.resume(nowUtc)
        engine.initializeClock(
            startedAtUtc = checkpoint.startedAtUtc,
            activeDurationMs = checkpoint.activeDurationMs,
            lastResumedAtUtc = checkpoint.lastResumedAtUtc,
            pausedAtUtc = null,
            totalPausedDurationMs = checkpoint.totalPausedDurationMs,
            rejectFixesBeforeUtc = nowUtc,
        )
        checkpointStore.save(checkpoint)
        return checkpoint
    }

    suspend fun persistCheckpoint() = checkpointStore.save(checkpoint)

    suspend fun onFix(raw: TrackPoint): TrackingSnapshot? {
        if (checkpoint.isPaused || engine.isManuallyPaused) return null
        val snapshot = engine.onFix(raw)
        if (snapshot == null) {
            val latest = engine.latestSnapshot
            if (latest != null && latest.movingTime.seconds.toInt() != session.movingSeconds) {
                session = session.copy(movingSeconds = latest.movingTime.seconds.toInt())
                repository.saveSession(session)
            }
            return null
        }
        repository.addPoint(session.id, snapshot.lastPoint)
        pointCount++
        lastSnapshot = snapshot
        session = withTotals(snapshot)
        repository.saveSession(session)
        return snapshot
    }

    suspend fun finish(): TrackingSession {
        if (session.status == TrackingSessionStatus.Completed) return session
        val latest = snapshot
        session = (latest?.let(::withTotals) ?: session).copy(endedAtUtc = clock(), status = TrackingSessionStatus.Completed)
        repository.saveSession(session)
        checkpointStore.clear(onlyIfSessionId = session.id)
        return session
    }

    companion object {
        suspend fun startNew(
            repository: TrackingRepository,
            checkpointStore: CheckpointStore,
            clock: () -> Instant = Instant::now,
            trailId: String? = null,
            id: String? = null,
            activityType: String = TrackingSession.ACTIVITY_HIKING,
            ownerUserId: String? = null,
        ): RecordingSession {
            val now = clock()
            val type = TrackingSession.normalizeActivityType(activityType)
            val sessionId = id ?: "sesi-${now.epochSecond * 1_000_000 + now.nano / 1_000}"
            val session = TrackingSession(id = sessionId, startedAtUtc = now, trailId = trailId, activityType = type, ownerUserId = ownerUserId)
            val checkpoint = TrackingSessionCheckpoint.start(sessionId, type, now.toEpochMilli(), ownerUserId)
            val engine = TrackingEngine().apply { initializeClock(startedAtUtc = checkpoint.startedAtUtc) }
            repository.saveSession(session)
            checkpointStore.save(checkpoint)
            return RecordingSession(repository, clock, session, engine, 0, checkpoint, checkpointStore)
        }

        suspend fun resume(
            repository: TrackingRepository,
            checkpointStore: CheckpointStore,
            recovered: RecoveredTrackingSession,
            clock: () -> Instant = Instant::now,
        ): RecordingSession {
            var session = recovered.session
            val snapshot = recovered.lastSnapshot
            if (snapshot != null) {
                session = session.copy(
                    distanceM = snapshot.distanceM,
                    movingSeconds = snapshot.movingTime.seconds.toInt(),
                    elevationGainM = snapshot.gainM,
                    elevationLossM = snapshot.lossM,
                )
                repository.saveSession(session)
            }
            checkpointStore.save(recovered.checkpoint)
            return RecordingSession(repository, clock, session, recovered.engine, recovered.points.size, recovered.checkpoint, checkpointStore, snapshot)
        }
    }
}
