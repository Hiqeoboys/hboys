package id.nama.hiqeo.feature.tracking.domain

import id.nama.hiqeo.core.geo.distanceMeters
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import id.nama.hiqeo.feature.trails.domain.TrackRoute
import kotlin.math.max
import kotlin.math.roundToLong

// Port 1:1 dari app/lib/features/tracking/domain/leaderboard_eligibility.dart.
// Hasilnya disimpan lokal di session_metadata; tidak dikirim ke /v1/hikes/sync (server menghitung sendiri).

/** Radius auto-complete di puncak (naik) dan basecamp (turun). */
const val HIKE_FINISH_AUTO_COMPLETE_RADIUS_M = 10.0

data class LeaderboardTolerance(val trailDistanceM: Double, val startToleranceM: Double, val summitToleranceM: Double)

data class LeaderboardEligibilityResult(
    val isEligible: Boolean,
    val startedNearTrailhead: Boolean,
    val reachedFinalSummit: Boolean,
    val minimumDistanceSatisfied: Boolean,
    val trailDistanceM: Double?,
    val startToleranceM: Double?,
    val summitToleranceM: Double?,
    val startDistanceM: Double? = null,
    val summitDistanceM: Double? = null,
    val reason: String,
)

/** Toleransi titik awal 150..1000 m (12%) dan puncak 100..350 m (8%) dari panjang jalur. */
fun computeLeaderboardTolerance(trailDistanceM: Double): LeaderboardTolerance {
    val safe = if (trailDistanceM.isFinite() && trailDistanceM > 0) trailDistanceM else 0.0
    return LeaderboardTolerance(safe, (safe * 0.12).coerceIn(150.0, 1000.0), (safe * 0.08).coerceIn(100.0, 350.0))
}

fun evaluateLeaderboardEligibility(route: TrackRoute?, recordedPoints: List<TrackPoint>, trackedDistanceM: Double? = null): LeaderboardEligibilityResult {
    if (route == null || route.isEmpty || route.totalDistanceM <= 0) {
        return LeaderboardEligibilityResult(false, false, false, false, null, null, null, reason = "Rute jalur GPX gunung tidak tersedia.")
    }
    val trailDist = route.totalDistanceM
    val tol = computeLeaderboardTolerance(trailDist)
    val startTarget = route.startPoint?.position
    val summitTarget = (route.summitPoint ?: route.endPoint)?.position
    if (startTarget == null || summitTarget == null || recordedPoints.size < 2) {
        return LeaderboardEligibilityResult(
            false, false, false, false, trailDist, tol.startToleranceM, tol.summitToleranceM,
            reason = "Titik GPS terekam belum cukup untuk memverifikasi start-to-summit.",
        )
    }
    val startDistanceM = distanceMeters(recordedPoints.first().position, startTarget)
    var bestSummitDist = Double.POSITIVE_INFINITY
    var bestSummitIdx = -1
    var computedPathM = 0.0
    recordedPoints.forEachIndexed { i, pt ->
        if (i > 0) computedPathM += distanceMeters(recordedPoints[i - 1].position, pt.position)
        val d = distanceMeters(pt.position, summitTarget)
        if (d < bestSummitDist) {
            bestSummitDist = d
            bestSummitIdx = i
        }
    }
    val effectiveDistanceM = trackedDistanceM?.takeIf { it.isFinite() && it > 0 } ?: computedPathM
    val requiredMinDistanceM = max(250.0, trailDist * 0.40)
    val meetsGlobalMinDistance = isValidSessionDistance(TrackingSession.ACTIVITY_HIKING, effectiveDistanceM)
    val startedNearTrailhead = startDistanceM <= tol.startToleranceM
    val reachedFinalSummit = bestSummitDist <= tol.summitToleranceM && bestSummitIdx > 0
    val minimumDistanceSatisfied = meetsGlobalMinDistance && effectiveDistanceM >= requiredMinDistanceM
    val reason = when {
        !meetsGlobalMinDistance -> "Jarak tempuh pendakian belum melebihi batas minimum 1 km (${effectiveDistanceM.r()} m)."
        !startedNearTrailhead -> "Tracking dimulai ${startDistanceM.r()} m dari titik awal (batas ${tol.startToleranceM.r()} m)."
        !reachedFinalSummit -> "Belum mencapai puncak akhir jalur (jarak terdekat ${bestSummitDist.r()} m, batas ${tol.summitToleranceM.r()} m)."
        !minimumDistanceSatisfied -> "Jarak tempuh terlalu singkat dibanding panjang rute gunung (${effectiveDistanceM.r()} m < ${requiredMinDistanceM.r()} m)."
        else -> "Memenuhi syarat Start-to-Summit untuk papan Leaderboard."
    }
    return LeaderboardEligibilityResult(
        isEligible = startedNearTrailhead && reachedFinalSummit && minimumDistanceSatisfied,
        startedNearTrailhead = startedNearTrailhead,
        reachedFinalSummit = reachedFinalSummit,
        minimumDistanceSatisfied = minimumDistanceSatisfied,
        trailDistanceM = trailDist,
        startToleranceM = tol.startToleranceM,
        summitToleranceM = tol.summitToleranceM,
        startDistanceM = startDistanceM,
        summitDistanceM = bestSummitDist.takeIf { it.isFinite() },
        reason = reason,
    )
}

private fun Double.r() = roundToLong()
