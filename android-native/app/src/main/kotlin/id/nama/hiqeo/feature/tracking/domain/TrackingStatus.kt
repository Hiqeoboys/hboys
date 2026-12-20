package id.nama.hiqeo.feature.tracking.domain

import id.nama.hiqeo.feature.trails.domain.TrackPoint
import id.nama.hiqeo.ui.glass.PowerProfile
import java.time.Instant

// Port dari app/lib/features/tracking/application/tracking_status.dart dan TrackingRuntimeUpdate
// (tracking_runtime.dart). toMap/fromMap tidak di-port: service dan UI satu proses.

data class TrackingRuntimeUpdate(
    val session: TrackingSession,
    val snapshot: TrackingSnapshot?,
    val pointCount: Int,
    val profile: PowerProfile,
    val batteryPercent: Int?,
    val isPaused: Boolean,
    val checkpoint: TrackingSessionCheckpoint? = null,
    val activeDurationMs: Long? = null,
)

data class TrackingStatus(
    val sessionId: String,
    val sessionStatus: TrackingSessionStatus,
    val startedAtUtc: Instant,
    val distanceM: Double,
    val movingSeconds: Int,
    val elapsedSeconds: Int,
    val elevationGainM: Double,
    val elevationLossM: Double,
    val isMoving: Boolean,
    val pointCount: Int,
    val profile: PowerProfile,
    val paceSecPerKm: Double? = null,
    val verticalSpeedMph: Double? = null,
    val batteryPercent: Int? = null,
    val isPaused: Boolean = false,
    val stepCount: Int? = null,
    val kcalPerKg: Double = 0.0,
    val lastValidFixAtUtc: Instant? = null,
    val lastPoint: TrackPoint? = null,
    val activityType: String = TrackingSession.ACTIVITY_HIKING,
    val activeDurationMs: Long? = null,
) {
    val isJogging: Boolean get() = activityType == TrackingSession.ACTIVITY_JOGGING
    val hasValidFix: Boolean get() = lastValidFixAtUtc != null

    companion object {
        fun fromRuntimeUpdate(update: TrackingRuntimeUpdate): TrackingStatus {
            val snapshot = update.snapshot
            val point = snapshot?.lastPoint
            val activeMs = update.activeDurationMs ?: snapshot?.elapsed?.toMillis() ?: 0
            return TrackingStatus(
                sessionId = update.session.id,
                sessionStatus = update.session.status,
                startedAtUtc = update.session.startedAtUtc,
                distanceM = snapshot?.distanceM ?: update.session.distanceM,
                movingSeconds = snapshot?.movingTime?.seconds?.toInt() ?: update.session.movingSeconds,
                elapsedSeconds = (activeMs / 1000).toInt(),
                elevationGainM = snapshot?.gainM ?: update.session.elevationGainM,
                elevationLossM = snapshot?.lossM ?: update.session.elevationLossM,
                isMoving = !update.isPaused && snapshot?.isMoving == true,
                pointCount = update.pointCount,
                profile = update.profile,
                paceSecPerKm = if (update.isPaused) null else snapshot?.paceSecPerKm,
                verticalSpeedMph = if (update.isPaused) 0.0 else snapshot?.verticalSpeedMph,
                batteryPercent = update.batteryPercent,
                isPaused = update.isPaused,
                kcalPerKg = snapshot?.kcalPerKg ?: 0.0,
                lastValidFixAtUtc = point?.let { it.receivedAtUtc ?: it.timestampUtc },
                lastPoint = point,
                activityType = update.session.activityType,
                activeDurationMs = activeMs,
            )
        }
    }
}
