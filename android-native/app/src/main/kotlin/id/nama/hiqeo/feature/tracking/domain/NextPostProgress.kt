package id.nama.hiqeo.feature.tracking.domain

import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.core.geo.distanceMeters
import id.nama.hiqeo.feature.trails.domain.TrackRoute
import id.nama.hiqeo.feature.trails.domain.TrackRoutePoint
import id.nama.hiqeo.feature.trails.domain.computeHaversineDistanceM
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.roundToInt

// Port 1:1 dari computeNextPostProgress (app/lib/features/map/presentation/widgets/trail_map_bottom_panel.dart).

data class NextPostProgress(val nextPostName: String, val percent: Int, val fraction: Double, val currentWaypointIndex: Int = 0)

private data class Checkpoint(val name: String, val distanceM: Double)

/** Untuk mode turun, [route] adalah `TrackRoute.reversed()`; jarak posnya sudah dihitung dari puncak dan tidak dibalik lagi. */
fun computeNextPostProgress(route: TrackRoute?, userPosition: LatLng?, isDescentMode: Boolean): NextPostProgress {
    val fallback = if (isDescentMode) "Basecamp" else "Puncak"
    if (route == null || route.points.size < 2) return NextPostProgress(fallback, 0, 0.0)
    val total = if (route.totalDistanceM > 0) route.totalDistanceM else computeHaversineDistanceM(route.points)
    val checkpoints = orderedCheckpoints(route, isDescentMode, total)
    if (total <= 1.0 || userPosition == null) {
        return NextPostProgress(checkpoints.first().name, 0, 0.0)
    }
    val user = projectDistanceAlongRouteM(route.points, userPosition)
    var prev = 0.0
    checkpoints.forEachIndexed { idx, cp ->
        if (cp.distanceM > user + HIKE_FINISH_AUTO_COMPLETE_RADIUS_M) {
            val span = cp.distanceM - prev
            val frac = if (span <= 1.0) 1.0 else ((user - prev) / span).coerceIn(0.0, 1.0)
            return NextPostProgress(cp.name, (frac * 100).roundToInt().coerceIn(0, 100), frac, idx)
        }
        prev = cp.distanceM
    }
    return NextPostProgress(checkpoints.last().name, 100, 1.0, checkpoints.size - 1)
}

private fun orderedCheckpoints(route: TrackRoute, isDescentMode: Boolean, total: Double): List<Checkpoint> {
    val fallback = if (isDescentMode) "Basecamp" else "Puncak"
    val list = route.waypoints.mapNotNull { w ->
        val name = w.name.trim().takeIf { it.isNotEmpty() } ?: return@mapNotNull null
        val d = when {
            w.distanceFromStartM > 0 -> w.distanceFromStartM.coerceIn(0.0, total)
            else -> projectDistanceAlongRouteM(route.points, w.position)
        }
        // Lewati pos 0 meter di titik awal.
        if (d <= 25.0) null else Checkpoint(name, d)
    }.sortedBy { it.distanceM }.toMutableList()
    if (list.isEmpty() || total - list.last().distanceM > 120.0) list += Checkpoint(fallback, total)
    return list
}

private fun projectDistanceAlongRouteM(points: List<TrackRoutePoint>, user: LatLng): Double {
    var cumulative = 0.0
    var best = 0.0
    var bestDistSq = Double.POSITIVE_INFINITY
    for (i in 0 until points.size - 1) {
        val a = points[i].position
        val b = points[i + 1].position
        val segLen = distanceMeters(a, b)
        val cosLat = cos((a.lat + b.lat) * 0.5 * PI / 180.0).coerceIn(0.1, 1.0)
        val abx = (b.lon - a.lon) * cosLat
        val aby = b.lat - a.lat
        val apx = (user.lon - a.lon) * cosLat
        val apy = user.lat - a.lat
        val abLenSq = abx * abx + aby * aby
        val t = if (abLenSq < 1e-16) 0.0 else ((apx * abx + apy * aby) / abLenSq).coerceIn(0.0, 1.0)
        val dx = apx - abx * t
        val dy = apy - aby * t
        val distSq = dx * dx + dy * dy
        if (distSq < bestDistSq) {
            bestDistSq = distSq
            best = cumulative + segLen * t
        }
        cumulative += segLen
    }
    return best
}
