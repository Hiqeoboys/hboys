package id.nama.hiqeo.feature.tracking.domain

import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.core.geo.distanceMeters
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import java.time.Duration
import java.time.Instant
import kotlin.math.max

// Port 1:1 dari app/lib/features/tracking/domain/finish_arrival_guard.dart.

enum class FinishArrivalRejectionReason {
    MissingInput, AlreadyCompleted, Paused, Mocked, InvalidCoordinate, PoorAccuracy,
    StaleFix, OutsideRadius, InsufficientTravel, IntervalTooShort, AwaitingConfirmation,
}

data class FinishArrivalDecision(
    val shouldComplete: Boolean,
    val reason: FinishArrivalRejectionReason? = null,
    val distanceToTargetM: Double? = null,
    val consecutiveHits: Int = 0,
)

/** Penjaga anti-false-trigger untuk auto-complete di puncak (naik) dan basecamp (turun). */
class FinishArrivalGuard(
    val radiusM: Double = HIKE_FINISH_AUTO_COMPLETE_RADIUS_M,
    val maxAccuracyM: Double = 20.0,
    val maxFixAge: Duration = Duration.ofSeconds(15),
    val exitRadiusM: Double = 25.0,
    val minTraveledDistanceM: Double = 20.0,
    val requiredConsecutiveFixes: Int = 2,
    val minSpacing: Duration = Duration.ofSeconds(1),
) {
    init {
        require(radiusM > 0 && maxAccuracyM > 0 && exitRadiusM >= radiusM && minTraveledDistanceM >= 0 && requiredConsecutiveFixes >= 1)
    }

    var isCompleted = false
        private set
    var consecutiveHits = 0
        private set
    private var hasExitedTargetZone = false
    private var lastHitAtUtc: Instant? = null
    private var lastValidPosition: LatLng? = null
    private var internalTraveledM = 0.0

    fun reset() {
        isCompleted = false
        hasExitedTargetZone = false
        consecutiveHits = 0
        lastHitAtUtc = null
        lastValidPosition = null
        internalTraveledM = 0.0
    }

    private fun miss(reason: FinishArrivalRejectionReason, distance: Double? = null): FinishArrivalDecision {
        consecutiveHits = 0
        lastHitAtUtc = null
        return FinishArrivalDecision(false, reason, distance)
    }

    fun evaluate(
        fix: TrackPoint?,
        target: LatLng?,
        nowUtc: Instant,
        isPaused: Boolean = false,
        allowMocked: Boolean = false,
        traveledDistanceM: Double? = null,
    ): FinishArrivalDecision {
        if (isCompleted) return FinishArrivalDecision(false, FinishArrivalRejectionReason.AlreadyCompleted, consecutiveHits = consecutiveHits)
        if (fix == null || target == null) return FinishArrivalDecision(false, FinishArrivalRejectionReason.MissingInput)
        if (isPaused) return miss(FinishArrivalRejectionReason.Paused)
        if (fix.isMocked && !allowMocked) return miss(FinishArrivalRejectionReason.Mocked)
        if (!isValidCoordinate(fix.lat, fix.lon) || !isValidCoordinate(target.lat, target.lon)) return miss(FinishArrivalRejectionReason.InvalidCoordinate)
        if (!fix.accuracyM.isFinite() || fix.accuracyM < 0 || fix.accuracyM > maxAccuracyM) return miss(FinishArrivalRejectionReason.PoorAccuracy)
        val age = Duration.between(fix.receivedAtUtc ?: fix.timestampUtc, nowUtc)
        if (age > maxFixAge || age < Duration.ofSeconds(-30)) return miss(FinishArrivalRejectionReason.StaleFix)

        lastValidPosition?.let { internalTraveledM += distanceMeters(it, fix.position) }
        lastValidPosition = fix.position
        val distM = distanceMeters(fix.position, target)
        if (!distM.isFinite()) return miss(FinishArrivalRejectionReason.InvalidCoordinate)
        if (distM > exitRadiusM) hasExitedTargetZone = true
        if (distM > radiusM) return miss(FinishArrivalRejectionReason.OutsideRadius, distM)

        val external = traveledDistanceM?.takeIf { it.isFinite() }?.let { max(0.0, it) }
        val hasLeftStart = (external ?: internalTraveledM) >= minTraveledDistanceM || (hasExitedTargetZone && external == null)
        if (!hasLeftStart) return miss(FinishArrivalRejectionReason.InsufficientTravel, distM)

        val sampleTime = fix.timestampUtc
        val lastHitAt = lastHitAtUtc
        if (lastHitAt != null && Duration.between(lastHitAt, sampleTime) < minSpacing) {
            return FinishArrivalDecision(false, FinishArrivalRejectionReason.IntervalTooShort, distM, consecutiveHits)
        }
        consecutiveHits++
        lastHitAtUtc = sampleTime
        if (consecutiveHits >= requiredConsecutiveFixes) {
            isCompleted = true
            return FinishArrivalDecision(true, distanceToTargetM = distM, consecutiveHits = consecutiveHits)
        }
        return FinishArrivalDecision(false, FinishArrivalRejectionReason.AwaitingConfirmation, distM, consecutiveHits)
    }

    private fun isValidCoordinate(lat: Double, lon: Double): Boolean {
        if (!lat.isFinite() || !lon.isFinite()) return false
        if (lat < -90.0 || lat > 90.0 || lon < -180.0 || lon > 180.0) return false
        return !(lat == 0.0 && lon == 0.0)
    }
}
