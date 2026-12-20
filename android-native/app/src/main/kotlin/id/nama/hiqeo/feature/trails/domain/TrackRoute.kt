package id.nama.hiqeo.feature.trails.domain

import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.core.geo.distanceMeters
import id.nama.hiqeo.core.geo.distanceToSegmentMeters
import id.nama.hiqeo.feature.map.domain.GeoBounds
import id.nama.hiqeo.feature.map.domain.MapTrail
import java.time.Instant

// Port 1:1 dari app/lib/features/trails/domain/track_route.dart.

/** Satu waypoint / pos pada rute GPX. */
data class TrackWaypoint(
    val name: String,
    val lat: Double,
    val lon: Double,
    val elevationM: Double? = null,
    val distanceFromStartM: Double = 0.0,
    val symbol: String? = null,
    val description: String? = null,
) {
    val position: LatLng get() = LatLng(lat, lon)
}

/** Satu titik pada rute jalur. */
data class TrackRoutePoint(val lat: Double, val lon: Double, val ele: Double? = null, val time: Instant? = null) {
    val position: LatLng get() = LatLng(lat, lon)
}

data class ElevationStats(val gainM: Double, val lossM: Double, val minElevationM: Double? = null, val maxElevationM: Double? = null)

/** Rute jalur independen dari UI. */
class TrackRoute(
    val id: String,
    val name: String,
    /** Titik asli lengkap untuk metrik dan simulasi. */
    val points: List<TrackRoutePoint>,
    /** Titik Douglas-Peucker untuk digambar di peta. */
    val simplifiedPoints: List<TrackRoutePoint>,
    val totalDistanceM: Double,
    val totalElevationGainM: Double,
    val totalElevationLossM: Double,
    val bounds: GeoBounds,
    val elevationProfile: List<Double>,
    val minElevationM: Double? = null,
    val maxElevationM: Double? = null,
    val description: String? = null,
    val regionHint: String? = null,
    /** Pos dari `<wpt>` yang diurutkan sepanjang jalur. */
    val waypoints: List<TrackWaypoint> = emptyList(),
    /** Segmen per `<trkseg>`/`<rte>` agar tidak ada garis lurus antarsegmen. */
    segments: List<List<TrackRoutePoint>>? = null,
    simplifiedSegments: List<List<TrackRoutePoint>>? = null,
) {
    val segments: List<List<TrackRoutePoint>> = segments ?: if (points.isNotEmpty()) listOf(points) else emptyList()
    val simplifiedSegments: List<List<TrackRoutePoint>> =
        simplifiedSegments ?: if (simplifiedPoints.isNotEmpty()) listOf(simplifiedPoints) else emptyList()

    val isEmpty: Boolean get() = points.isEmpty()
    val startPoint: TrackRoutePoint? get() = points.firstOrNull()
    val endPoint: TrackRoutePoint? get() = points.lastOrNull()

    /** Titik elevasi tertinggi; titik akhir bila tanpa `<ele>`. */
    val summitPoint: TrackRoutePoint?
        get() {
            if (points.isEmpty()) return null
            var highest: TrackRoutePoint? = null
            for (pt in points) {
                val ele = pt.ele ?: continue
                val best = highest?.ele
                if (highest == null || best == null || ele > best) highest = pt
            }
            return highest ?: points.last()
        }

    val positions: List<LatLng> get() = points.map { it.position }
    val simplifiedPositions: List<LatLng> get() = simplifiedPoints.map { it.position }

    /** Membalik urutan rute dari puncak ke titik awal (mode turun). */
    fun reversed(suffix: String? = null): TrackRoute {
        val reversedWaypoints = waypoints.map {
            it.copy(distanceFromStartM = (totalDistanceM - it.distanceFromStartM).coerceIn(0.0, totalDistanceM))
        }.sortedBy { it.distanceFromStartM }
        return fromSegments(
            id = "${id}_turun",
            name = if (suffix == null) name else "$name $suffix",
            segments = segments.asReversed().map { it.asReversed().toList() },
            waypoints = reversedWaypoints,
            description = description,
            regionHint = regionHint,
            maxElevationOverrideM = maxElevationM,
        )
    }

    fun toMapTrail(source: String = "GPX", verified: Boolean = false, verifiedAtUtc: Instant? = null, verifiedBy: String? = null) =
        MapTrail(
            id = id,
            name = name,
            source = source,
            verified = verified,
            verifiedAtUtc = verifiedAtUtc,
            verifiedBy = verifiedBy,
            points = if (simplifiedPositions.size >= 2) simplifiedPositions else positions,
        )

    companion object {
        fun fromPoints(
            id: String,
            name: String,
            points: List<TrackRoutePoint>,
            waypoints: List<TrackWaypoint> = emptyList(),
            simplifyToleranceM: Double = 5.0,
            elevationThresholdM: Double = 2.5,
            elevationSmoothingWindow: Int = 5,
            description: String? = null,
            regionHint: String? = null,
            maxElevationOverrideM: Double? = null,
        ) = fromSegments(
            id, name, if (points.isEmpty()) emptyList() else listOf(points), waypoints,
            simplifyToleranceM, elevationThresholdM, elevationSmoothingWindow, description, regionHint, maxElevationOverrideM,
        )

        /** Mempertahankan batas `<trkseg>` agar jarak dan garis tidak melompat antarsegmen. */
        fun fromSegments(
            id: String,
            name: String,
            segments: List<List<TrackRoutePoint>>,
            waypoints: List<TrackWaypoint> = emptyList(),
            simplifyToleranceM: Double = 5.0,
            elevationThresholdM: Double = 2.5,
            elevationSmoothingWindow: Int = 5,
            description: String? = null,
            regionHint: String? = null,
            maxElevationOverrideM: Double? = null,
        ): TrackRoute {
            val clean = segments.filter { it.isNotEmpty() }
            val flat = clean.flatten()
            var distance = 0.0
            var gain = 0.0
            var loss = 0.0
            var minEle: Double? = null
            var maxEle: Double? = null
            val simplifiedSegs = mutableListOf<List<TrackRoutePoint>>()
            for (seg in clean) {
                distance += computeHaversineDistanceM(seg)
                val stats = computeElevationStats(seg.map { it.ele }, elevationThresholdM, elevationSmoothingWindow)
                gain += stats.gainM
                loss += stats.lossM
                stats.minElevationM?.let { minEle = minEle?.coerceAtMost(it) ?: it }
                stats.maxElevationM?.let { maxEle = maxEle?.coerceAtLeast(it) ?: it }
                simplifiedSegs += simplifyDouglasPeucker(seg, simplifyToleranceM)
            }
            var resolvedMax = maxEle
            if (maxElevationOverrideM != null && maxElevationOverrideM.isFinite() &&
                (resolvedMax == null || maxElevationOverrideM > resolvedMax)
            ) resolvedMax = maxElevationOverrideM

            return TrackRoute(
                id = id,
                name = name,
                points = flat,
                simplifiedPoints = simplifiedSegs.flatten(),
                segments = clean,
                simplifiedSegments = simplifiedSegs,
                totalDistanceM = distance,
                totalElevationGainM = gain,
                totalElevationLossM = loss,
                minElevationM = minEle,
                maxElevationM = resolvedMax,
                bounds = computeRouteBounds(flat),
                elevationProfile = buildRouteElevationProfile(flat, smoothing = elevationSmoothingWindow),
                waypoints = waypoints,
                description = description,
                regionHint = regionHint,
            )
        }
    }
}

/** Jarak total Haversine (meter). */
fun computeHaversineDistanceM(points: List<TrackRoutePoint>): Double {
    if (points.size < 2) return 0.0
    var total = 0.0
    for (i in 1 until points.size) total += distanceMeters(points[i - 1].position, points[i].position)
    return total
}

/**
 * Tanjakan, turunan, dan elevasi min/maks. Elevasi dihaluskan rata-rata bergerak lalu dihitung
 * dengan histeresis [thresholdM] agar noise mikro tidak terhitung.
 */
fun computeElevationStats(rawElevations: List<Double?>, thresholdM: Double = 2.5, smoothingWindow: Int = 5): ElevationStats {
    val valid = rawElevations.filterNotNull().filter { it.isFinite() }
    if (valid.isEmpty()) return ElevationStats(0.0, 0.0)
    val minEle = valid.min()
    val maxEle = valid.max()
    if (valid.size < 2) return ElevationStats(0.0, 0.0, minEle, maxEle)
    val smoothed = movingAverage(valid, smoothingWindow)
    var anchor = smoothed.first()
    var gain = 0.0
    var loss = 0.0
    for (i in 1 until smoothed.size) {
        val diff = smoothed[i] - anchor
        if (diff >= thresholdM) {
            gain += diff
            anchor = smoothed[i]
        } else if (diff <= -thresholdM) {
            loss += -diff
            anchor = smoothed[i]
        }
    }
    return ElevationStats(gain, loss, minEle, maxEle)
}

/** Ramer-Douglas-Peucker iteratif dengan toleransi tegak lurus [toleranceM] meter. */
fun simplifyDouglasPeucker(points: List<TrackRoutePoint>, toleranceM: Double = 5.0): List<TrackRoutePoint> {
    if (points.size <= 2 || toleranceM <= 0) return points.toList()
    val keep = BooleanArray(points.size)
    keep[0] = true
    keep[points.size - 1] = true
    val stack = ArrayDeque<Pair<Int, Int>>()
    stack.addLast(0 to points.size - 1)
    while (stack.isNotEmpty()) {
        val (start, end) = stack.removeLast()
        if (end - start <= 1) continue
        var maxDist = -1.0
        var split = -1
        val a = points[start].position
        val b = points[end].position
        for (i in start + 1 until end) {
            val d = distanceToSegmentMeters(points[i].position, a, b)
            if (d > maxDist) {
                maxDist = d
                split = i
            }
        }
        if (maxDist > toleranceM && split != -1) {
            keep[split] = true
            stack.addLast(start to split)
            stack.addLast(split to end)
        }
    }
    return points.filterIndexed { i, _ -> keep[i] }
}

/** Kotak pembatas rute; diberi bantalan ~100 m bila semua titik identik. */
fun computeRouteBounds(points: List<TrackRoutePoint>): GeoBounds {
    if (points.isEmpty()) return GeoBounds(south = -6.91, west = 108.39, north = -6.89, east = 108.41)
    var south = points.minOf { it.lat }
    var north = points.maxOf { it.lat }
    var west = points.minOf { it.lon }
    var east = points.maxOf { it.lon }
    val minSpan = 0.001
    if (north - south < minSpan) {
        south -= minSpan / 2
        north += minSpan / 2
    }
    if (east - west < minSpan) {
        west -= minSpan / 2
        east += minSpan / 2
    }
    return GeoBounds(south, west, north, east)
}

/** Profil ketinggian rute yang dihaluskan untuk grafik. */
fun buildRouteElevationProfile(
    points: List<TrackRoutePoint>,
    distanceStepM: Double = 20.0,
    smoothing: Int = 5,
    maxSamples: Int = 120,
): List<Double> {
    val samples = mutableListOf<Double>()
    var previous: TrackRoutePoint? = null
    var distanceSinceKept = 0.0
    var hasKept = false
    for (point in points) {
        val ele = point.ele
        if (ele == null || !ele.isFinite()) continue
        previous?.let { distanceSinceKept += distanceMeters(it.position, point.position) }
        previous = point
        if (!hasKept || distanceSinceKept >= distanceStepM) {
            samples += ele
            hasKept = true
            distanceSinceKept = 0.0
        }
    }
    // Pastikan titik terakhir yang punya elevasi ikut tercakup.
    points.lastOrNull { it.ele != null && it.ele.isFinite() }?.ele?.let { last ->
        if (samples.isNotEmpty() && samples.last() != last) samples += last
    }
    return downsample(movingAverage(samples, smoothing), maxSamples)
}
