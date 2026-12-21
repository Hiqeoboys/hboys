package id.nama.hiqeo.feature.history.domain

import id.nama.hiqeo.core.geo.distanceMeters
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import id.nama.hiqeo.feature.trails.domain.TrackWaypoint
import java.time.Duration
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.roundToInt

// Port 1:1 dari app/lib/features/plus/domain/trail_segment_comparison.dart.

data class HikeSample(val session: TrackingSession, val points: List<TrackPoint>)

data class TrailSegmentMetric(
    val index: Int,
    val label: String,
    val distanceM: Double,
    val elevationGainM: Double,
    val elevationLossM: Double,
    val avgGradePercent: Double,
    val durationSeconds: Int,
    val paceSecondsPerKm: Double?,
    val vamMPerHour: Double?,
    val isEstimatedFromSummary: Boolean = false,
) {
    /** Indeks beban segmen untuk menentukan segmen terberat pada sesi tunggal. */
    val difficultyScore: Double
        get() {
            val safeDist = max(100.0, distanceM)
            val positiveGrade = max(0.0, (elevationGainM / safeDist) * 100.0)
            return positiveGrade * 10.0 + elevationGainM * 0.25
        }
}

data class SegmentDeltaRow(
    val index: Int,
    val label: String,
    val latest: TrailSegmentMetric,
    val previous: TrailSegmentMetric? = null,
) {
    /** Positif berarti lebih lambat, negatif berarti lebih cepat. */
    val deltaSeconds: Int? get() = previous?.let { latest.durationSeconds - it.durationSeconds }
}

data class TrailComparisonGroup(
    val routeKey: String,
    val routeTitle: String,
    val sessions: List<TrackingSession>,
    val samples: List<HikeSample> = emptyList(),
    val latestSession: TrackingSession,
    val previousSession: TrackingSession? = null,
    val segments: List<SegmentDeltaRow>,
    val usedWaypoints: Boolean,
    val hardestSegmentIndex: Int? = null,
    val mostStableSegmentIndex: Int? = null,
) {
    val hasMultiSessionComparison: Boolean get() = previousSession != null

    val totalDeltaSeconds: Int?
        get() {
            if (!hasMultiSessionComparison) return null
            var sum = 0
            var hasAny = false
            for (row in segments) {
                row.deltaSeconds?.let { sum += it; hasAny = true }
            }
            return if (hasAny) sum else null
        }

    val hardestSegment: SegmentDeltaRow? get() = hardestSegmentIndex?.let { idx -> segments.firstOrNull { it.index == idx } }
    val mostStableSegment: SegmentDeltaRow? get() = mostStableSegmentIndex?.let { idx -> segments.firstOrNull { it.index == idx } }
}

data class SegmentPairComparison(
    val segments: List<SegmentDeltaRow>,
    val hardestSegmentIndex: Int?,
    val mostStableSegmentIndex: Int?,
    val totalDeltaSeconds: Int?,
)

private data class SegmentSpan(val label: String, val startFrac: Double, val endFrac: Double)
private data class WaypointStop(val name: String, val frac: Double)

object TrailSegmentComparisonBuilder {
    fun buildGroups(
        samples: List<HikeSample>,
        waypointsByRouteKey: Map<String, List<TrackWaypoint>> = emptyMap(),
    ): List<TrailComparisonGroup> {
        if (samples.isEmpty()) return emptyList()

        val hikingSamples = samples.filter { !it.session.isJogging }
        val activeSamples = hikingSamples.ifEmpty { samples }

        val grouped = LinkedHashMap<String, MutableList<HikeSample>>()
        for (sample in activeSamples) {
            grouped.getOrPut(routeKeyForSession(sample.session)) { mutableListOf() }.add(sample)
        }

        val result = mutableListOf<TrailComparisonGroup>()
        for ((key, rawGroup) in grouped) {
            val groupSamples = rawGroup.sortedByDescending { it.session.startedAtUtc }
            val latestSample = groupSamples.first()
            val previousSample = groupSamples.getOrNull(1)
            val waypoints = waypointsByRouteKey[key].orEmpty()
            val spans = buildSpans(waypoints, latestSample.session.isJogging)

            val latestMetrics = sliceSample(latestSample, spans)
            val prevMetrics = previousSample?.let { sliceSample(it, spans) }

            val rows = spans.indices.map { i ->
                SegmentDeltaRow(
                    index = i,
                    label = spans[i].label,
                    latest = latestMetrics[i],
                    previous = prevMetrics?.get(i),
                )
            }

            var hardestIdx: Int? = null
            var mostStableIdx: Int? = null
            if (previousSample == null && latestMetrics.size >= 2) {
                hardestIdx = pickHardestIndex(latestMetrics)
                mostStableIdx = pickMostStableIndex(latestMetrics, exclude = hardestIdx)
            }

            result += TrailComparisonGroup(
                routeKey = key,
                routeTitle = routeTitleForSession(latestSample.session),
                sessions = groupSamples.map { it.session },
                samples = groupSamples,
                latestSession = latestSample.session,
                previousSession = previousSample?.session,
                segments = rows,
                usedWaypoints = filteredStopWaypoints(waypoints).isNotEmpty(),
                hardestSegmentIndex = hardestIdx,
                mostStableSegmentIndex = mostStableIdx,
            )
        }

        return result.sortedWith(
            compareByDescending<TrailComparisonGroup> { it.hasMultiSessionComparison }
                .thenByDescending { it.latestSession.startedAtUtc },
        )
    }

    fun comparePair(
        primary: HikeSample,
        baseline: HikeSample? = null,
        waypoints: List<TrackWaypoint> = emptyList(),
    ): SegmentPairComparison {
        val spans = buildSpans(waypoints, primary.session.isJogging)
        val primaryMetrics = sliceSample(primary, spans)
        val baselineMetrics = baseline?.let { sliceSample(it, spans) }

        val rows = spans.indices.map { i ->
            SegmentDeltaRow(
                index = i,
                label = spans[i].label,
                latest = primaryMetrics[i],
                previous = baselineMetrics?.get(i),
            )
        }

        var hardestIdx: Int? = null
        var mostStableIdx: Int? = null
        if (baseline == null && primaryMetrics.size >= 2) {
            hardestIdx = pickHardestIndex(primaryMetrics)
            mostStableIdx = pickMostStableIndex(primaryMetrics, exclude = hardestIdx)
        }

        val totalDelta = if (baseline != null) {
            var sum = 0
            var hasAny = false
            for (row in rows) {
                row.deltaSeconds?.let { sum += it; hasAny = true }
            }
            if (hasAny) sum else null
        } else {
            null
        }

        return SegmentPairComparison(rows, hardestIdx, mostStableIdx, totalDelta)
    }

    fun routeKeyForSession(session: TrackingSession): String {
        val trailId = session.trailId?.trim()?.lowercase().orEmpty()
        val mountain = session.mountainName?.trim()?.lowercase().orEmpty()
        val trail = session.trailName?.trim()?.lowercase().orEmpty()
        if (trailId.isNotEmpty()) return "trail:$trailId"
        if (mountain.isNotEmpty()) return "route:$mountain|$trail"
        return "session:${session.id}"
    }

    private fun routeTitleForSession(session: TrackingSession): String {
        val mountain = session.mountainName?.trim().orEmpty()
        val trail = session.trailName?.trim().orEmpty()
        return when {
            mountain.isNotEmpty() && trail.isNotEmpty() -> "$mountain · $trail"
            mountain.isNotEmpty() -> mountain
            trail.isNotEmpty() -> trail
            session.isJogging -> "Sesi Jogging"
            else -> "Pendakian Terakhir"
        }
    }

    private fun filteredStopWaypoints(waypoints: List<TrackWaypoint>): List<WaypointStop> {
        if (waypoints.size < 2) return emptyList()
        val maxDist = waypoints.maxOfOrNull { it.distanceFromStartM } ?: 0.0
        if (maxDist < 400.0) return emptyList()

        val sorted = waypoints.sortedBy { it.distanceFromStartM }
        val stops = mutableListOf<WaypointStop>()
        var lastFrac = 0.0
        for (wp in sorted) {
            val frac = (wp.distanceFromStartM / maxDist).coerceIn(0.0, 1.0)
            if (frac <= 0.08 || frac >= 0.92) continue
            if (frac - lastFrac < 0.10) continue
            val cleanName = wp.name.trim()
            if (cleanName.isEmpty()) continue
            stops += WaypointStop(cleanName, frac)
            lastFrac = frac
            if (stops.size >= 4) break
        }
        return stops
    }

    private fun buildSpans(waypoints: List<TrackWaypoint>, isJogging: Boolean): List<SegmentSpan> {
        val stops = filteredStopWaypoints(waypoints)
        if (stops.isNotEmpty()) {
            val spans = mutableListOf<SegmentSpan>()
            var prevLabel = "Start"
            var prevFrac = 0.0
            for (stop in stops) {
                spans += SegmentSpan("$prevLabel – ${stop.name}", prevFrac, stop.frac)
                prevLabel = stop.name
                prevFrac = stop.frac
            }
            spans += SegmentSpan("$prevLabel – Puncak", prevFrac, 1.0)
            return spans
        }
        if (isJogging) {
            return listOf(
                SegmentSpan("KM Awal (0–25%)", 0.0, 0.25),
                SegmentSpan("Segmen 2 (25–50%)", 0.25, 0.50),
                SegmentSpan("Segmen 3 (50–75%)", 0.50, 0.75),
                SegmentSpan("Segmen Akhir (75–100%)", 0.75, 1.0),
            )
        }
        return listOf(
            SegmentSpan("Start – Pos 1", 0.0, 0.25),
            SegmentSpan("Pos 1 – Pos 2", 0.25, 0.50),
            SegmentSpan("Pos 2 – Pos 3", 0.50, 0.75),
            SegmentSpan("Menuju Puncak", 0.75, 1.0),
        )
    }

    private fun sliceSample(sample: HikeSample, spans: List<SegmentSpan>): List<TrailSegmentMetric> {
        val points = sample.points
        val session = sample.session
        if (points.size >= 4) {
            val cumulative = DoubleArray(points.size)
            for (i in 1 until points.size) {
                cumulative[i] = cumulative[i - 1] + distanceMeters(points[i - 1].position, points[i].position)
            }
            val totalDist = cumulative.last()
            if (totalDist >= 100.0) {
                val dist = DoubleArray(spans.size)
                val gain = DoubleArray(spans.size)
                val loss = DoubleArray(spans.size)
                val dur = DoubleArray(spans.size)

                for (i in 1 until points.size) {
                    val prev = points[i - 1]
                    val curr = points[i]
                    val stepDist = cumulative[i] - cumulative[i - 1]
                    val dt = Duration.between(prev.timestampUtc, curr.timestampUtc).toMillis() / 1000.0
                    if (stepDist <= 0 && (dt <= 0 || dt > 120)) continue

                    val midFrac = ((cumulative[i] + cumulative[i - 1]) / 2.0) / totalDist
                    var spanIdx = spans.lastIndex
                    for (s in spans.indices) {
                        if (midFrac <= spans[s].endFrac || s == spans.lastIndex) {
                            spanIdx = s
                            break
                        }
                    }

                    dist[spanIdx] += stepDist
                    if (dt > 0 && dt <= 120) dur[spanIdx] += dt
                    val eleA = prev.altitudeM
                    val eleB = curr.altitudeM
                    if (eleA != null && eleB != null) {
                        val dEle = eleB - eleA
                        if (dEle > 0) gain[spanIdx] += dEle else if (dEle < 0) loss[spanIdx] += -dEle
                    }
                }

                return spans.indices.map { s ->
                    buildMetric(
                        index = s,
                        label = spans[s].label,
                        distanceM = dist[s],
                        elevationGainM = gain[s],
                        elevationLossM = loss[s],
                        durationSeconds = dur[s].roundToInt(),
                        isEstimated = false,
                    )
                }
            }
        }

        // Fallback merata bila titik GPS belum tersimpan pada sesi lama.
        return spans.indices.map { s ->
            val frac = spans[s].endFrac - spans[s].startFrac
            buildMetric(
                index = s,
                label = spans[s].label,
                distanceM = session.distanceM * frac,
                elevationGainM = session.elevationGainM * frac,
                elevationLossM = session.elevationLossM * frac,
                durationSeconds = (session.movingSeconds * frac).roundToInt(),
                isEstimated = true,
            )
        }
    }

    private fun buildMetric(
        index: Int,
        label: String,
        distanceM: Double,
        elevationGainM: Double,
        elevationLossM: Double,
        durationSeconds: Int,
        isEstimated: Boolean,
    ): TrailSegmentMetric {
        val avgGradePercent = if (distanceM > 1.0) ((elevationGainM - elevationLossM) / distanceM) * 100.0 else 0.0
        val pace = if (distanceM >= 50.0 && durationSeconds > 0) durationSeconds / (distanceM / 1000.0) else null
        val vam = if (elevationGainM >= 5.0 && durationSeconds > 0) elevationGainM / (durationSeconds / 3600.0) else null
        return TrailSegmentMetric(
            index = index,
            label = label,
            distanceM = distanceM,
            elevationGainM = elevationGainM,
            elevationLossM = elevationLossM,
            avgGradePercent = avgGradePercent,
            durationSeconds = durationSeconds,
            paceSecondsPerKm = pace,
            vamMPerHour = vam,
            isEstimatedFromSummary = isEstimated,
        )
    }

    private fun pickHardestIndex(metrics: List<TrailSegmentMetric>): Int? =
        metrics.maxByOrNull { it.difficultyScore }?.index

    private fun pickMostStableIndex(metrics: List<TrailSegmentMetric>, exclude: Int?): Int? {
        val paced = metrics.filter { it.paceSecondsPerKm != null }
        if (paced.isEmpty()) return null
        val sortedPaces = paced.map { it.paceSecondsPerKm!! }.sorted()
        val medianPace = sortedPaces[sortedPaces.size / 2]
        var best: TrailSegmentMetric? = null
        var bestDiff = Double.POSITIVE_INFINITY
        for (m in paced) {
            if (metrics.size > 1 && m.index == exclude) continue
            val diff = abs(m.paceSecondsPerKm!! - medianPace)
            if (diff < bestDiff) {
                bestDiff = diff
                best = m
            }
        }
        return best?.index
    }
}
