package id.nama.hiqeo.feature.tracking.sync

import id.nama.hiqeo.feature.tracking.domain.DEFAULT_WEIGHT_KG
import id.nama.hiqeo.feature.tracking.domain.PaceEstimator
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.buildCompactRoutePoints
import id.nama.hiqeo.feature.tracking.domain.encodeSimplifiedRoutePolyline
import id.nama.hiqeo.feature.tracking.domain.estimateKcal
import id.nama.hiqeo.feature.tracking.domain.estimateStepsFromDistance
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import java.time.Duration
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

// Port dari _defaultRemoteUpsert (app/lib/features/tracking/application/hike_sync_outbox_worker.dart).
// Bedanya: leaderboard_eligible, start_tolerance_m, dan summit_tolerance_m tidak dikirim karena
// hikeSessionSchema backend `.strict()` menolaknya. Server menghitung kelayakan leaderboard sendiri.

private val ISO_MILLIS: DateTimeFormatter = DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'").withZone(ZoneOffset.UTC)

private fun Double.roundTo(decimals: Int): Double = "%.${decimals}f".format(java.util.Locale.ROOT, this).toDouble()

/** Nama gunung untuk payload: nama generik diganti nama katalog, lalu "Pendakian Gunung". */
fun resolveMountainName(session: TrackingSession, catalogName: (mountainId: String?, trailId: String?) -> String?): String? {
    if (session.isJogging) return null
    val clean = session.mountainName?.trim()
    val generic = clean.isNullOrEmpty() || clean.lowercase() == "pendakian" || clean.lowercase() == "pendakian gunung"
    if (!generic) return clean
    catalogName(session.mountainId, session.trailId)?.trim()?.takeIf { it.isNotEmpty() }?.let { return it }
    return clean?.takeIf { it.isNotEmpty() } ?: "Pendakian Gunung"
}

fun buildHikeSyncPayload(session: TrackingSession, points: List<TrackPoint>, mountainName: String?): JsonObject {
    val calories = session.caloriesKcal?.takeIf { it.isFinite() && it > 0 }?.roundTo(1)
        ?: session.movingSeconds.takeIf { it > 0 }?.let {
            val grade = if (session.distanceM > 0) (session.elevationGainM / session.distanceM * 100).coerceIn(0.0, 25.0) else 0.0
            estimateKcal(DEFAULT_WEIGHT_KG, Duration.ofSeconds(it.toLong()), grade).takeIf { k -> k.isFinite() && k > 0 }?.roundTo(1)
        }
    val steps = session.steps?.takeIf { it > 0 }
        ?: estimateStepsFromDistance(session.distanceM).takeIf { session.distanceM > 0 && it > 0 }
    var maxEle = session.maxElevationM
    for (pt in points) {
        val alt = pt.altitudeM ?: continue
        if (alt.isFinite() && alt > 0 && (maxEle == null || alt > maxEle)) maxEle = alt
    }
    val pace = PaceEstimator.computeAveragePaceSecPerKm(session.distanceM, session.movingSeconds)
    val localId = session.effectiveLocalUuid
    val hiking = !session.isJogging
    return buildJsonObject {
        put("id", localId)
        put("local_uuid", localId)
        put("mountain_name", mountainName)
        put("trail_name", if (hiking) session.trailName else null)
        put("started_at", ISO_MILLIS.format(session.startedAtUtc))
        put("ended_at", ISO_MILLIS.format(session.endedAtUtc ?: session.startedAtUtc))
        put("distance_m", session.distanceM)
        put("elevation_gain_m", session.elevationGainM)
        put("elevation_loss_m", session.elevationLossM)
        put("moving_seconds", session.movingSeconds)
        put("reached_summit", hiking && !session.isStravaImport && session.reachedSummit)
        put("activity_type", session.activityType)
        put("source", session.source)
        if (hiking) session.mountainId?.trim()?.takeIf { it.isNotEmpty() }?.let { put("mountain_id", it) }
        if (hiking) session.trailId?.trim()?.takeIf { it.isNotEmpty() }?.let { put("trail_id", it) }
        if (hiking && maxEle != null && maxEle > 0) put("max_elevation_m", maxEle)
        if (pace != null && pace.isFinite() && pace > 0) put("avg_pace_sec_per_km", pace.roundTo(2))
        calories?.let { put("calories", it) }
        steps?.let { put("steps", it) }
        if (hiking) {
            session.trailDistanceM?.let { put("trail_distance_m", it) }
            session.startDistanceM?.let { put("start_distance_m", it) }
            session.summitDistanceM?.let { put("summit_distance_m", it) }
        }
        buildCompactRoutePoints(points)?.let { route ->
            put("route_points", JsonArray(route.map { p -> JsonArray(p.map(::JsonPrimitive)) }))
        }
        encodeSimplifiedRoutePolyline(points)?.let { put("route_polyline_b64", it) }
    }
}

/** Kunci yang diizinkan hikeSessionSchema backend; dipakai tes untuk memastikan payload tetap subset. */
val HIKE_SYNC_ALLOWED_KEYS = setOf(
    "id", "local_uuid", "mountain_id", "mountain_name", "trail_id", "trail_name", "activity_type", "source",
    "distance_m", "moving_seconds", "elevation_gain_m", "elevation_loss_m", "max_elevation_m", "calories", "steps",
    "avg_pace_sec_per_km", "reached_summit", "trail_distance_m", "start_distance_m", "summit_distance_m",
    "route_points", "route_polyline_b64", "started_at", "ended_at",
)

