package id.nama.hiqeo.feature.tracking.domain

import java.time.Instant

// Port 1:1 dari app/lib/features/tracking/domain/tracking_session.dart.

enum class TrackingSessionStatus { Active, Completed }

data class TrackingSession(
    val id: String,
    val startedAtUtc: Instant,
    val endedAtUtc: Instant? = null,
    val groupId: String? = null,
    val trailId: String? = null,
    val distanceM: Double = 0.0,
    val movingSeconds: Int = 0,
    val elevationGainM: Double = 0.0,
    val elevationLossM: Double = 0.0,
    val status: TrackingSessionStatus = TrackingSessionStatus.Active,
    val reachedSummit: Boolean = false,
    val mountainName: String? = null,
    val trailName: String? = null,
    val activityType: String = ACTIVITY_HIKING,
    val source: String = SOURCE_HIQEO,
    val ownerUserId: String? = null,
    val localUuid: String? = null,
    val syncStatus: String = SYNC_PENDING,
    val mountainId: String? = null,
    val maxElevationM: Double? = null,
    val caloriesKcal: Double? = null,
    val steps: Int? = null,
    val trailDistanceM: Double? = null,
    val startDistanceM: Double? = null,
    val summitDistanceM: Double? = null,
    val startToleranceM: Double? = null,
    val summitToleranceM: Double? = null,
    val leaderboardEligible: Boolean = false,
    val offlineMapDownloaded: Boolean = false,
    val offlineDurationSeconds: Int = 0,
    val backtrackingSeconds: Int = 0,
    val monotonicMovingSeconds: Int? = null,
) {
    val isJogging: Boolean get() = activityType == ACTIVITY_JOGGING
    val isStravaImport: Boolean get() = source == SOURCE_STRAVA

    /** `localUuid` bila terisi, selain itu `id`. */
    val effectiveLocalUuid: String get() = localUuid?.trim()?.takeIf { it.isNotEmpty() } ?: id

    companion object {
        const val ACTIVITY_HIKING = "hiking"
        const val ACTIVITY_JOGGING = "jogging"
        const val SOURCE_HIQEO = "hiqeo"
        const val SOURCE_STRAVA = "strava"
        const val SYNC_PENDING = "pending"
        const val SYNC_SYNCED = "synced"
        const val SYNC_FAILED = "failed"

        fun normalizeActivityType(value: String?) = if (value == ACTIVITY_JOGGING) ACTIVITY_JOGGING else ACTIVITY_HIKING
        fun normalizeSource(value: String?) = if (value?.trim()?.lowercase() == SOURCE_STRAVA) SOURCE_STRAVA else SOURCE_HIQEO
    }
}
