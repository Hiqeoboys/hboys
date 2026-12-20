package id.nama.hiqeo.feature.tracking.data

import id.nama.hiqeo.data.db.SessionEntity
import id.nama.hiqeo.data.db.SessionMetadataEntity
import id.nama.hiqeo.data.db.TrackPointEntity
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSession.Companion.ACTIVITY_JOGGING
import id.nama.hiqeo.feature.tracking.domain.TrackingSession.Companion.SOURCE_STRAVA
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionStatus
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import kotlin.math.max

// Port dari _upsertMetadata dan _toSession di app/lib/infrastructure/database/repositories/drift_tracking_repository.dart.

internal fun normalizeOwner(owner: String?): String? = owner?.trim()?.takeIf { it.isNotEmpty() }

internal fun TrackingSession.toSessionEntity() = SessionEntity(
    id = id,
    startedAtUtc = startedAtUtc,
    endedAtUtc = endedAtUtc,
    groupId = groupId,
    trailId = trailId,
    distanceM = distanceM,
    movingSeconds = movingSeconds,
    elevationGainM = elevationGainM,
    elevationLossM = elevationLossM,
    status = if (status == TrackingSessionStatus.Completed) "completed" else "active",
)

/** Baris metadata yang dinormalkan dari sesi, sebelum digabung dengan baris lama. */
internal fun TrackingSession.toIncomingMetadata(activeOwner: String?): SessionMetadataEntity {
    val type = TrackingSession.normalizeActivityType(activityType)
    val src = TrackingSession.normalizeSource(source)
    val jogging = type == ACTIVITY_JOGGING
    val strava = src == SOURCE_STRAVA
    fun hikingOnly(v: Double?) = v?.takeIf { !jogging && it.isFinite() && it >= 0 }
    return SessionMetadataEntity(
        sessionId = id,
        reachedSummit = !jogging && !strava && reachedSummit,
        mountainName = if (jogging) null else mountainName,
        trailName = if (!jogging || strava) trailName else null,
        activityType = type,
        ownerUserId = normalizeOwner(ownerUserId) ?: activeOwner,
        localUuid = localUuid?.trim()?.takeIf { it.isNotEmpty() },
        syncStatus = syncStatus.takeIf { it == TrackingSession.SYNC_SYNCED || it == TrackingSession.SYNC_FAILED } ?: TrackingSession.SYNC_PENDING,
        mountainId = mountainId?.trim()?.takeIf { it.isNotEmpty() },
        maxElevationM = maxElevationM?.takeIf { !jogging && it.isFinite() && it > 0 },
        caloriesKcal = caloriesKcal?.takeIf { it.isFinite() && it >= 0 },
        steps = steps?.takeIf { it >= 0 },
        trailDistanceM = hikingOnly(trailDistanceM),
        startDistanceM = hikingOnly(startDistanceM),
        summitDistanceM = hikingOnly(summitDistanceM),
        startToleranceM = hikingOnly(startToleranceM),
        summitToleranceM = hikingOnly(summitToleranceM),
        leaderboardEligible = !jogging && !strava && leaderboardEligible,
        source = src,
        offlineMapDownloaded = !jogging && offlineMapDownloaded,
        offlineDurationSeconds = max(0, offlineDurationSeconds),
        backtrackingSeconds = if (jogging) 0 else max(0, backtrackingSeconds),
        monotonicMovingSeconds = monotonicMovingSeconds?.takeIf { it > 0 },
    )
}

/** Aturan ON CONFLICT DO UPDATE drift, ditulis sebagai fungsi murni. */
internal fun mergeMetadata(existing: SessionMetadataEntity?, incoming: SessionMetadataEntity): SessionMetadataEntity {
    if (existing == null) return incoming
    val jogging = incoming.activityType == ACTIVITY_JOGGING
    val strava = incoming.source == SOURCE_STRAVA
    return existing.copy(
        reachedSummit = !(jogging || strava) && (incoming.reachedSummit || existing.reachedSummit),
        mountainName = if (jogging) null else incoming.mountainName ?: existing.mountainName,
        trailName = if (jogging && !strava) null else incoming.trailName ?: existing.trailName,
        activityType = if (jogging) ACTIVITY_JOGGING else existing.activityType,
        source = incoming.source.ifEmpty { existing.source },
        ownerUserId = incoming.ownerUserId ?: existing.ownerUserId,
        localUuid = existing.localUuid ?: incoming.localUuid,
        syncStatus = incoming.syncStatus,
        mountainId = incoming.mountainId ?: existing.mountainId,
        maxElevationM = when {
            jogging -> null
            incoming.maxElevationM != null && (existing.maxElevationM == null || incoming.maxElevationM > existing.maxElevationM) -> incoming.maxElevationM
            else -> existing.maxElevationM
        },
        caloriesKcal = incoming.caloriesKcal ?: existing.caloriesKcal,
        steps = incoming.steps ?: existing.steps,
        trailDistanceM = if (jogging) null else incoming.trailDistanceM ?: existing.trailDistanceM,
        startDistanceM = if (jogging) null else incoming.startDistanceM ?: existing.startDistanceM,
        summitDistanceM = if (jogging) null else incoming.summitDistanceM ?: existing.summitDistanceM,
        startToleranceM = if (jogging) null else incoming.startToleranceM ?: existing.startToleranceM,
        summitToleranceM = if (jogging) null else incoming.summitToleranceM ?: existing.summitToleranceM,
        leaderboardEligible = !(jogging || strava) && (incoming.leaderboardEligible || existing.leaderboardEligible),
        offlineMapDownloaded = incoming.offlineMapDownloaded || existing.offlineMapDownloaded,
        offlineDurationSeconds = max(existing.offlineDurationSeconds, incoming.offlineDurationSeconds),
        backtrackingSeconds = max(existing.backtrackingSeconds, incoming.backtrackingSeconds),
        monotonicMovingSeconds = incoming.monotonicMovingSeconds ?: existing.monotonicMovingSeconds,
    )
}

internal fun toSession(row: SessionEntity, meta: SessionMetadataEntity?) = TrackingSession(
    id = row.id,
    startedAtUtc = row.startedAtUtc,
    endedAtUtc = row.endedAtUtc,
    groupId = row.groupId,
    trailId = row.trailId,
    distanceM = row.distanceM,
    movingSeconds = row.movingSeconds,
    elevationGainM = row.elevationGainM,
    elevationLossM = row.elevationLossM,
    status = if (row.status == "completed") TrackingSessionStatus.Completed else TrackingSessionStatus.Active,
    reachedSummit = meta?.reachedSummit ?: false,
    mountainName = meta?.mountainName,
    trailName = meta?.trailName,
    activityType = TrackingSession.normalizeActivityType(meta?.activityType),
    source = TrackingSession.normalizeSource(meta?.source),
    ownerUserId = normalizeOwner(meta?.ownerUserId),
    localUuid = meta?.localUuid,
    syncStatus = meta?.syncStatus ?: TrackingSession.SYNC_PENDING,
    mountainId = meta?.mountainId,
    maxElevationM = meta?.maxElevationM,
    caloriesKcal = meta?.caloriesKcal,
    steps = meta?.steps,
    trailDistanceM = meta?.trailDistanceM,
    startDistanceM = meta?.startDistanceM,
    summitDistanceM = meta?.summitDistanceM,
    startToleranceM = meta?.startToleranceM,
    summitToleranceM = meta?.summitToleranceM,
    leaderboardEligible = meta?.leaderboardEligible ?: false,
    offlineMapDownloaded = meta?.offlineMapDownloaded ?: false,
    offlineDurationSeconds = meta?.offlineDurationSeconds ?: 0,
    backtrackingSeconds = meta?.backtrackingSeconds ?: 0,
    monotonicMovingSeconds = meta?.monotonicMovingSeconds,
)

internal fun TrackPoint.toEntity(sessionId: String) = TrackPointEntity(
    sessionId = sessionId,
    lat = lat,
    lon = lon,
    altitudeM = altitudeM,
    accuracyM = accuracyM,
    speedMps = speedMps,
    recordedAtUtc = timestampUtc,
)

internal fun TrackPointEntity.toPoint() = TrackPoint(
    lat = lat,
    lon = lon,
    timestampUtc = recordedAtUtc,
    accuracyM = accuracyM,
    altitudeM = altitudeM,
    speedMps = speedMps,
)
