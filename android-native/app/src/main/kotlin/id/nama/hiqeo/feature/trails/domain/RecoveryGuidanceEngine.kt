package id.nama.hiqeo.feature.trails.domain

import id.nama.hiqeo.core.geo.EARTH_RADIUS_M
import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.core.geo.bearingDegrees
import id.nama.hiqeo.core.geo.distanceMeters
import id.nama.hiqeo.core.geo.distanceToSegmentMeters
import java.time.Duration
import java.time.Instant
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

// Port 1:1 dari app/lib/features/trails/domain/recovery_guidance_engine.dart.

/** Mesin murni pemandu kembali ke jalur utama melalui jejak rekaman. */
class RecoveryGuidanceEngine(val config: GuidanceConfig = GuidanceConfig()) {
    private var route: TrackRoute? = null
    private var cumulative = doubleArrayOf(0.0)
    private var totalRouteDistanceM = 0.0

    var isOffRoute = false
        private set
    private var offRouteCandidateSince: Instant? = null
    private var returnCandidateSince: Instant? = null
    var lastProgressDistanceM: Double? = null
        private set
    private var lastSegmentIndex: Int? = null
    private var initialRemainingTrailM: Double? = null
    private var initialStraightLineDistM: Double? = null
    private var cachedAnchorIndex: Int? = null
    private var cachedAnchorPoint: TrackPoint? = null
    private var activeBacktrackSpine: List<LatLng>? = null
    private var spineProgressIdx = 0
    private var spineCursorT = 0.0

    private class RouteProjection(val projectedPoint: LatLng, val distanceM: Double, val routeDistanceM: Double, val segmentIndex: Int)
    private class SegmentProjection(val projectedPoint: LatLng, val distanceM: Double, val t: Double)
    private data class SpineProjection(val segIdx: Int, val t: Double, val distM: Double, val projected: LatLng)

    /** Menetapkan rute acuan dan jarak kumulatif segmen. */
    fun setRoute(route: TrackRoute?) {
        this.route = route
        if (route == null || route.points.isEmpty()) {
            cumulative = doubleArrayOf(0.0)
            totalRouteDistanceM = 0.0
            reset()
            return
        }
        val pts = route.points
        val cum = DoubleArray(pts.size)
        var sum = 0.0
        for (i in 1 until pts.size) {
            sum += distanceMeters(pts[i - 1].position, pts[i].position)
            cum[i] = sum
        }
        cumulative = cum
        totalRouteDistanceM = sum
        reset()
    }

    /** Mengosongkan dwell timer, jejak, dan indeks segmen. */
    fun reset() {
        isOffRoute = false
        offRouteCandidateSince = null
        returnCandidateSince = null
        lastProgressDistanceM = null
        lastSegmentIndex = null
        initialRemainingTrailM = null
        initialStraightLineDistM = null
        clearAnchorAndSpine()
    }

    private fun clearAnchorAndSpine() {
        cachedAnchorIndex = null
        cachedAnchorPoint = null
        clearSpine()
    }

    private fun clearSpine() {
        activeBacktrackSpine = null
        spineProgressIdx = 0
        spineCursorT = 0.0
    }

    /**
     * Memproses satu fix GPS dan jejak terbaru. [isExplicitRequest] (pengguna menekan tombol petunjuk)
     * mengevaluasi seketika tanpa dwell timer.
     */
    fun update(
        fix: TrackPoint?,
        recordedTrail: List<TrackPoint>,
        nowUtc: Instant? = null,
        isExplicitRequest: Boolean = false,
        allowStaleFix: Boolean = false,
    ): GuidanceState {
        val route = route
        if (route == null || route.points.isEmpty()) return GuidanceState.Unavailable(GuidanceUnavailableReason.NoRoute)
        if (fix == null) return GuidanceState.Unavailable(GuidanceUnavailableReason.WaitingGps)

        val now = nowUtc ?: fix.timestampUtc
        val fixAgeSec = Duration.between(fix.timestampUtc, now).toMillis() / 1000.0
        if (!allowStaleFix && fixAgeSec > config.staleFixSeconds) {
            return GuidanceState.Unavailable(GuidanceUnavailableReason.WaitingGps)
        }

        // 1. Jarak ke jalur utama dengan preferensi jendela switchback.
        val match = findClosestPointOnRoute(fix.position)
        val distToRouteM = match.distanceM
        val offThreshold = config.offRouteThresholdM(fix.accuracyM)
        val returnThreshold = config.returnThresholdM(fix.accuracyM)

        // 2. Histeresis dan dwell time.
        if (isExplicitRequest) {
            if (distToRouteM > offThreshold) {
                isOffRoute = true
                offRouteCandidateSince = null
                returnCandidateSince = null
                initialRemainingTrailM = null
                initialStraightLineDistM = null
            } else {
                isOffRoute = false
                offRouteCandidateSince = null
                returnCandidateSince = null
                lastProgressDistanceM = match.routeDistanceM
                lastSegmentIndex = match.segmentIndex
                initialStraightLineDistM = null
                clearAnchorAndSpine()
                return GuidanceState.OnRoute(distToRouteM)
            }
        } else if (!isOffRoute) {
            if (distToRouteM > offThreshold) {
                val since = offRouteCandidateSince ?: now.also { offRouteCandidateSince = it }
                if (Duration.between(since, now) >= config.offRouteDwell) {
                    isOffRoute = true
                    offRouteCandidateSince = null
                    returnCandidateSince = null
                    initialRemainingTrailM = null
                    initialStraightLineDistM = null
                }
            } else {
                offRouteCandidateSince = null
            }
            if (!isOffRoute) {
                lastProgressDistanceM = match.routeDistanceM
                lastSegmentIndex = match.segmentIndex
                initialStraightLineDistM = null
                return GuidanceState.OnRoute(distToRouteM)
            }
        } else {
            if (distToRouteM <= returnThreshold) {
                val since = returnCandidateSince ?: now.also { returnCandidateSince = it }
                if (Duration.between(since, now) >= config.returnDwell) {
                    isOffRoute = false
                    offRouteCandidateSince = null
                    returnCandidateSince = null
                    initialRemainingTrailM = null
                    initialStraightLineDistM = null
                    lastProgressDistanceM = match.routeDistanceM
                    lastSegmentIndex = match.segmentIndex
                    clearAnchorAndSpine()
                    return GuidanceState.Returned
                }
            } else {
                returnCandidateSince = null
            }
        }

        // 3. Keluar jalur: cari anchor pada jejak rekaman.
        return buildOffRouteGuidance(fix, distToRouteM, recordedTrail)
    }

    private fun buildOffRouteGuidance(fix: TrackPoint, distToRouteM: Double, recordedTrail: List<TrackPoint>): GuidanceState {
        val current = fix.position
        val valid = recordedTrail.filter { it.accuracyM <= config.trailMaxAccuracyM }
        if (valid.isEmpty()) {
            cachedAnchorIndex = null
            cachedAnchorPoint = null
            return buildStraightLineGuidance(current, distToRouteM, fix.accuracyM)
        }

        // Anchor: titik jejak terbaru ke belakang yang pernah berada dalam ambang dari jalur utama.
        var anchorIndex: Int? = null
        val cachedIdx = cachedAnchorIndex
        val cachedPt = cachedAnchorPoint
        if (cachedIdx != null && cachedIdx < valid.size && cachedPt != null &&
            valid[cachedIdx].timestampUtc == cachedPt.timestampUtc
        ) anchorIndex = cachedIdx
        if (anchorIndex == null) {
            for (i in valid.indices.reversed()) {
                val pt = valid[i]
                if (findClosestPointOnRoute(pt.position).distanceM <= config.offRouteThresholdM(pt.accuracyM)) {
                    anchorIndex = i
                    cachedAnchorIndex = i
                    cachedAnchorPoint = pt
                    break
                }
            }
        }
        if (anchorIndex == null) {
            clearAnchorAndSpine()
            return buildStraightLineGuidance(current, distToRouteM, fix.accuracyM)
        }

        // Spine backtrack dari titik terjauh menuju anchor, agar pendaki yang pulang tidak diputar ke titik terdalam.
        if ((activeBacktrackSpine?.size ?: 0) < 2) {
            val raw = (valid.size - 1 downTo anchorIndex).map { valid[it].position }.toMutableList()
            if (raw.isEmpty() || distanceMeters(current, raw.first()) > 2.0) raw.add(0, current)
            activeBacktrackSpine = simplifyLatLngDouglasPeucker(resamplePolyline(raw, config.trailResampleM), config.simplifyToleranceM)
            spineProgressIdx = 0
            spineCursorT = 0.0
        }

        var spine = activeBacktrackSpine!!
        if (spine.size < 2) {
            clearSpine()
            return buildStraightLineGuidance(current, distToRouteM, fix.accuracyM)
        }

        // Proyeksikan posisi ke segmen spine mulai dari kursor maju.
        val startSeg = spineProgressIdx.coerceIn(0, spine.size - 2)
        var best = SpineProjection(startSeg, 0.0, Double.POSITIVE_INFINITY, spine.first())
        for (i in startSeg until spine.size - 1) {
            val proj = projectPointOntoSegment(current, spine[i], spine[i + 1])
            if (proj.distanceM < best.distM) best = SpineProjection(i, proj.t, proj.distanceM, proj.projectedPoint)
        }

        // Sambungkan pangkal spine hanya bila pendaki terus menjauh di belakang pangkal sebelum pulang.
        if (spineProgressIdx == 0 && spineCursorT <= 0.01 && best.segIdx == 0 && best.t <= 0.01 && best.distM > 15.0) {
            spine = simplifyLatLngDouglasPeucker(resamplePolyline(listOf(current) + spine, config.trailResampleM), config.simplifyToleranceM)
            activeBacktrackSpine = spine
            best = SpineProjection(0, 0.0, 0.0, spine.first())
        } else if (best.distM <= 40.0) {
            if (best.segIdx > spineProgressIdx) {
                spineProgressIdx = best.segIdx
                spineCursorT = best.t
            } else if (best.segIdx == spineProgressIdx && best.t > spineCursorT) {
                spineCursorT = best.t
            }
        }

        val curSeg = spineProgressIdx.coerceIn(0, spine.size - 2)
        val nextVertexIdx = if (spineCursorT > 0.02 || distanceMeters(current, spine[curSeg]) < 4.0) {
            (curSeg + 1).coerceIn(1, spine.size - 1)
        } else curSeg

        var guidePath = buildList {
            add(current)
            if (best.distM > 40.0) add(best.projected)
            for (i in nextVertexIdx until spine.size) add(spine[i])
        }
        if (guidePath.size >= 2 && distanceMeters(guidePath[0], guidePath[1]) < 1.5) guidePath = guidePath.drop(1)

        if (guidePath.size < 2) {
            // Sudah di ujung anchor tapi masih sedikit di luar toleransi: pandu ke tepi jalur GPX terdekat.
            val routeMatch = findClosestPointOnRoute(current)
            if (distanceMeters(current, routeMatch.projectedPoint) >= 2.0) {
                guidePath = listOf(current, routeMatch.projectedPoint)
            } else {
                return buildStraightLineGuidance(current, distToRouteM, fix.accuracyM)
            }
        }

        initialStraightLineDistM = null

        val guideCum = DoubleArray(guidePath.size)
        var guideTotal = 0.0
        for (i in 1 until guidePath.size) {
            guideTotal += distanceMeters(guidePath[i - 1], guidePath[i])
            guideCum[i] = guideTotal
        }

        // 4. Target: titik sekitar lookaheadM di depan; maju bila sudah lebih dekat dari targetReachedM.
        var targetIdx = 1
        for (i in 1 until guidePath.size) {
            targetIdx = i
            if (guideCum[i] >= config.lookaheadM) break
        }
        while (targetIdx < guidePath.size - 1 && distanceMeters(current, guidePath[targetIdx]) < config.targetReachedM) targetIdx++

        val target = guidePath[targetIdx]
        val distToNext = distanceMeters(current, target)
        val remaining = distToNext + (guideTotal - guideCum[targetIdx])

        // 5. Progres = 1 - sisa / sisa awal.
        if ((initialRemainingTrailM ?: 0.0) <= 0) initialRemainingTrailM = remaining
        val initial = initialRemainingTrailM!!
        val progress = if (initial <= 0) 1.0 else (1.0 - remaining / initial).coerceIn(0.0, 1.0)

        return GuidanceState.FollowingTrail(
            bearingDeg = bearingDegrees(current, target),
            distToNextM = distToNext,
            remainingTrailM = remaining,
            offRouteM = distToRouteM,
            progress = progress,
            targetPoint = target,
            guidePath = guidePath,
        )
    }

    private fun buildStraightLineGuidance(current: LatLng, distToRouteM: Double, accuracyM: Double?): GuidanceState.StraightLine {
        initialRemainingTrailM = null
        clearSpine()
        val target = findClosestPointOnRoute(current).projectedPoint
        if ((initialStraightLineDistM ?: 0.0) <= 0) initialStraightLineDistM = distToRouteM
        val initial = initialStraightLineDistM!!
        val progress = if (initial <= 0.0) 1.0 else (1.0 - distToRouteM / initial).coerceIn(0.0, 1.0)
        return GuidanceState.StraightLine(bearingDegrees(current, target), distToRouteM, progress, target, accuracyM)
    }

    /** Segmen terdekat dengan preferensi jendela progres agar tidak salah cocok pada switchback. */
    private fun findClosestPointOnRoute(p: LatLng): RouteProjection {
        val route = route
        if (route == null || route.points.size < 2) {
            val only = route?.points?.firstOrNull()?.position ?: p
            return RouteProjection(only, distanceMeters(p, only), 0.0, 0)
        }
        val pts = route.points
        val lastSeg = lastSegmentIndex
        val lastDist = lastProgressDistanceM

        // 1. Segmen tetangga langsung: pertahankan bila masih dalam offRouteMinM.
        if (lastSeg != null && lastSeg < pts.size - 1) {
            val immediate = linkedSetOf(lastSeg).apply {
                if (lastSeg + 1 < pts.size - 1) add(lastSeg + 1)
                if (lastSeg - 1 >= 0) add(lastSeg - 1)
            }
            val bestImm = immediate.map { projectOnSegment(p, pts[it].position, pts[it + 1].position, it) }.minBy { it.distanceM }
            if (bestImm.distanceM <= config.offRouteMinM) return bestImm
        }

        // 2. Jendela jarak kumulatif di sekitar progres terakhir.
        if (lastDist != null) {
            val winMin = max(0.0, lastDist - config.switchbackWindowMeters)
            val winMax = min(totalRouteDistanceM, lastDist + config.switchbackWindowMeters)
            var bestWin: RouteProjection? = null
            for (i in 0 until pts.size - 1) {
                if (cumulative[i + 1] < winMin || cumulative[i] > winMax) continue
                val proj = projectOnSegment(p, pts[i].position, pts[i + 1].position, i)
                if (bestWin == null || proj.distanceM < bestWin.distanceM) bestWin = proj
            }
            if (bestWin != null && bestWin.distanceM <= config.offRouteMinM * 1.5) return bestWin
        }

        // 3. Seluruh segmen.
        return (0 until pts.size - 1).map { projectOnSegment(p, pts[it].position, pts[it + 1].position, it) }.minBy { it.distanceM }
    }

    private fun projectPointOntoSegment(p: LatLng, a: LatLng, b: LatLng): SegmentProjection {
        val metersPerDegree = EARTH_RADIUS_M * PI / 180.0
        val cosLat = cos(p.lat * PI / 180.0)
        fun x(q: LatLng) = (q.lon - p.lon) * cosLat * metersPerDegree
        fun y(q: LatLng) = (q.lat - p.lat) * metersPerDegree
        val ax = x(a); val ay = y(a); val bx = x(b); val by = y(b)
        val dx = bx - ax; val dy = by - ay
        val len2 = dx * dx + dy * dy
        val t = (if (len2 > 0) ((-ax) * dx + (-ay) * dy) / len2 else 0.0).coerceIn(0.0, 1.0)
        val projX = ax + t * dx
        val projY = ay + t * dy
        val projected = LatLng(
            p.lat + projY / metersPerDegree,
            p.lon + if (abs(cosLat) > 1e-6) projX / (cosLat * metersPerDegree) else 0.0,
        )
        return SegmentProjection(projected, sqrt(projX * projX + projY * projY), t)
    }

    private fun projectOnSegment(p: LatLng, a: LatLng, b: LatLng, segIdx: Int): RouteProjection {
        val proj = projectPointOntoSegment(p, a, b)
        return RouteProjection(proj.projectedPoint, proj.distanceM, cumulative[segIdx] + proj.t * distanceMeters(a, b), segIdx)
    }
}

/** Interpolasi ulang polyline dengan jarak tetap [intervalM]. */
fun resamplePolyline(points: List<LatLng>, intervalM: Double): List<LatLng> {
    if (points.size <= 1 || intervalM <= 0) return points.toList()
    val cum = DoubleArray(points.size)
    var total = 0.0
    for (i in 1 until points.size) {
        total += distanceMeters(points[i - 1], points[i])
        cum[i] = total
    }
    if (total <= intervalM) return listOf(points.first(), points.last())

    val result = mutableListOf(points.first())
    var target = intervalM
    var seg = 0
    while (target < total && seg < points.size - 1) {
        while (seg < points.size - 1 && cum[seg + 1] < target) seg++
        if (seg >= points.size - 1) break
        val p0 = points[seg]
        val p1 = points[seg + 1]
        val segLen = cum[seg + 1] - cum[seg]
        val t = if (segLen > 0) ((target - cum[seg]) / segLen).coerceIn(0.0, 1.0) else 0.0
        result += LatLng(p0.lat + t * (p1.lat - p0.lat), p0.lon + t * (p1.lon - p0.lon))
        target += intervalM
    }
    if (distanceMeters(result.last(), points.last()) > 0.5) result += points.last()
    return result
}

/** Ramer-Douglas-Peucker untuk [LatLng]. */
fun simplifyLatLngDouglasPeucker(points: List<LatLng>, toleranceM: Double = 4.0): List<LatLng> {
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
        for (i in start + 1 until end) {
            val d = distanceToSegmentMeters(points[i], points[start], points[end])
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
