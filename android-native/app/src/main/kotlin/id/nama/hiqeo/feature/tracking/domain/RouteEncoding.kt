package id.nama.hiqeo.feature.tracking.domain

import id.nama.hiqeo.core.geo.distanceToSegmentMeters
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import java.io.ByteArrayOutputStream
import java.util.Base64
import java.util.zip.GZIPOutputStream
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive

// Port dari app/lib/features/plus/domain/cloud_backup_bundle.dart (simplifyTrackPoints, encodeSimplifiedRoutePolyline),
// _buildCompactRoutePoints (hike_sync_outbox_worker.dart), dan estimateStepsFromDistance (pedometer_step_counter.dart).

/** Ramer–Douglas–Peucker berbasis meter; toleransi naik bertahap lalu sampling rata bila masih > [maxPoints]. */
fun simplifyTrackPoints(points: List<TrackPoint>, epsilonMeters: Double = 8.0, maxPoints: Int = 350): List<TrackPoint> {
    if (points.size <= 2) return points.toList()
    var simplified = rdp(points, epsilonMeters)
    for (factor in doubleArrayOf(1.4, 1.9, 2.6)) {
        if (simplified.size <= maxPoints) break
        simplified = rdp(points, epsilonMeters * factor)
    }
    if (simplified.size > maxPoints) {
        val step = (simplified.size - 1).toDouble() / (maxPoints - 1)
        return buildList {
            add(simplified.first())
            for (i in 1 until maxPoints - 1) add(simplified[dartRound(i * step)])
            add(simplified.last())
        }
    }
    return simplified
}

private fun rdp(points: List<TrackPoint>, epsilonMeters: Double): List<TrackPoint> {
    val n = points.size
    val keep = BooleanArray(n).also { it[0] = true; it[n - 1] = true }
    val stack = ArrayDeque<Pair<Int, Int>>().apply { addLast(0 to n - 1) }
    while (stack.isNotEmpty()) {
        val (start, end) = stack.removeLast()
        if (end - start <= 1) continue
        val a = points[start].position
        val b = points[end].position
        var maxDist = -1.0
        var index = -1
        for (i in start + 1 until end) {
            val d = distanceToSegmentMeters(points[i].position, a, b)
            if (d > maxDist) {
                maxDist = d
                index = i
            }
        }
        if (index != -1 && maxDist > epsilonMeters) {
            keep[index] = true
            stack.addLast(start to index)
            stack.addLast(index to end)
        }
    }
    return points.filterIndexed { i, _ -> keep[i] }
}

/** Dart `round()`: setengah menjauhi nol. */
private fun dartRound(v: Double): Int = if (v >= 0) (v + 0.5).toInt() else -((-v + 0.5).toInt())

private fun round5(v: Double) = Math.round(v * 100000).toDouble() / 100000
private fun round1(v: Double) = Math.round(v * 10).toDouble() / 10

/** `[[lat, lon, alt|null], ...]` → JSON → gzip → base64 untuk kolom `route_polyline_b64`. */
fun encodeSimplifiedRoutePolyline(points: List<TrackPoint>, epsilonMeters: Double = 8.0, maxPoints: Int = 250): String? {
    if (points.size < 2) return null
    val packed = JsonArray(
        simplifyTrackPoints(points, epsilonMeters, maxPoints).map { pt ->
            JsonArray(listOf(JsonPrimitive(round5(pt.lat)), JsonPrimitive(round5(pt.lon)), pt.altitudeM?.let { JsonPrimitive(round1(it)) } ?: JsonNull))
        },
    )
    val bytes = ByteArrayOutputStream().also { out -> GZIPOutputStream(out).use { it.write(packed.toString().encodeToByteArray()) } }.toByteArray()
    return Base64.getEncoder().encodeToString(bytes)
}

/** Maks 80 titik `[lat, lon]` 5 desimal; null bila < 2 titik valid. */
fun buildCompactRoutePoints(points: List<TrackPoint>): List<List<Double>>? {
    val valid = points.filter {
        it.lat.isFinite() && it.lon.isFinite() && it.lat in -90.0..90.0 && it.lon in -180.0..180.0 &&
            !(abs(it.lat) < 1e-6 && abs(it.lon) < 1e-6)
    }
    if (valid.size < 2) return null
    val simplified = simplifyTrackPoints(valid, epsilonMeters = 12.0, maxPoints = 80)
    if (simplified.size < 2) return null
    return simplified.map { listOf(round5(it.lat), round5(it.lon)) }
}

/** Langkah dari jarak dengan panjang langkah 0,415 × tinggi badan. */
fun estimateStepsFromDistance(distanceM: Double, heightCm: Double = DEFAULT_HEIGHT_CM): Int {
    if (!distanceM.isFinite() || distanceM <= 0) return 0
    val strideM = 0.415 * (if (heightCm > 50) heightCm else DEFAULT_HEIGHT_CM) / 100.0
    return (distanceM / strideM).roundToInt()
}

const val DEFAULT_HEIGHT_CM = 170.0
