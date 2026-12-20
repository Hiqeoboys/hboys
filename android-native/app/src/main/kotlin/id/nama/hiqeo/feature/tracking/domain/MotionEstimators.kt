package id.nama.hiqeo.feature.tracking.domain

import java.time.Duration
import java.time.Instant
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

// Port 1:1 dari app/lib/features/tracking/domain/motion_estimators.dart.

/** Penghalus ketinggian: tolak akurasi > 25 m, median [medianSize], lalu rata-rata bergerak [movingAverageSize]. */
class AltitudeSmoother(
    val medianSize: Int = 5,
    val movingAverageSize: Int = 5,
    val maxAccuracyM: Double = 25.0,
    val maxHorizontalAccuracyM: Double = 25.0,
) {
    private val recentRaw = ArrayDeque<Double>()
    private val recentMedians = ArrayDeque<Double>()
    var value: Double? = null
        private set

    fun breakSegment() {
        recentRaw.clear()
        recentMedians.clear()
    }

    private fun invalid(accuracy: Double?, limit: Double) = accuracy != null && (!accuracy.isFinite() || accuracy > limit)

    fun addIfValid(altitudeM: Double, accuracyM: Double? = null, horizontalAccuracyM: Double? = null): Double? {
        if (!altitudeM.isFinite()) return value
        if (invalid(accuracyM, maxAccuracyM) || invalid(horizontalAccuracyM, maxHorizontalAccuracyM)) return value
        return add(altitudeM, accuracyM, horizontalAccuracyM)
    }

    fun add(altitudeM: Double, accuracyM: Double? = null, horizontalAccuracyM: Double? = null): Double {
        val current = value
        if ((invalid(accuracyM, maxAccuracyM) || invalid(horizontalAccuracyM, maxHorizontalAccuracyM)) && current != null) return current
        recentRaw.addLast(altitudeM)
        if (recentRaw.size > medianSize) recentRaw.removeFirst()
        val sorted = recentRaw.sorted()
        recentMedians.addLast(sorted[sorted.size / 2])
        if (recentMedians.size > movingAverageSize) recentMedians.removeFirst()
        val smoothed = recentMedians.sum() / recentMedians.size
        value = smoothed
        return smoothed
    }
}

private class Sample(val t: Instant, val v: Double)

/** Kecepatan dan pace live pada jendela 10–15 detik, plus pace rata-rata sesi. */
class PaceEstimator(
    val window: Duration = Duration.ofSeconds(15),
    val minSpan: Duration = Duration.ofSeconds(10),
    val minDistanceM: Double = 10.0,
    val minSpeedMps: Double = 0.45,
    val emaAlpha: Double = 0.35,
    val minPaceSec: Double = 60.0,
    val maxPaceSec: Double = 3600.0,
) {
    private val samples = mutableListOf<Sample>()
    private var emaSpeedMps: Double? = null

    /** Saat [isMoving] false, pace live dikosongkan agar waktu berhenti tidak mengencerkan pace berikutnya. */
    fun add(t: Instant, cumulativeMeters: Double, instantSpeedMps: Double? = null, isMoving: Boolean = true) {
        if (!isMoving) {
            samples.clear()
            emaSpeedMps = null
            return
        }
        samples += Sample(t, cumulativeMeters)
        while (samples.size > 2 && Duration.between(samples[1].t, t) > window) samples.removeAt(0)
        if (samples.size < 2) return
        val first = samples.first()
        val last = samples.last()
        val span = Duration.between(first.t, last.t)
        val spanSec = span.toMillis() / 1000.0
        val meters = last.v - first.v
        val sensor = instantSpeedMps?.takeIf { it.isFinite() && it >= minSpeedMps }
        val candidate = when {
            span >= minSpan && meters >= minDistanceM && spanSec > 0 -> {
                val windowSpeed = meters / spanSec
                if (sensor != null) 0.7 * windowSpeed + 0.3 * sensor else windowSpeed
            }
            sensor != null && span >= Duration.ofSeconds(4) && meters >= 6.0 && spanSec > 0 ->
                0.55 * (meters / spanSec) + 0.45 * sensor
            else -> null
        }
        if (candidate == null || candidate < minSpeedMps) {
            if (span >= minSpan && meters < minDistanceM) emaSpeedMps = null
            return
        }
        val prev = emaSpeedMps
        emaSpeedMps = if (prev == null) candidate else prev + emaAlpha * (candidate - prev)
    }

    val speedMps: Double? get() = emaSpeedMps?.takeIf { it >= minSpeedMps }

    fun breakSegment() {
        samples.clear()
        emaSpeedMps = null
    }

    val paceSecPerKm: Double? get() = paceFromSpeed(speedMps)

    /** 1000 / v detik per km; null di luar rentang tampilan. */
    fun paceFromSpeed(speed: Double?): Double? {
        if (speed == null || speed <= 0) return null
        val pace = 1000.0 / speed
        return if (pace < minPaceSec || pace > maxPaceSec) null else pace
    }

    companion object {
        /** `movingSeconds / km`; null bila jarak < [minDistanceM] (30 m). */
        fun computeAveragePaceSecPerKm(distanceM: Double, movingSeconds: Int, minDistanceM: Double = 30.0): Double? {
            if (!distanceM.isFinite() || distanceM < minDistanceM || movingSeconds <= 0) return null
            return movingSeconds / (distanceM / 1000.0)
        }
    }
}

private class VerticalSample(val t: Instant, val altitude: Double, val cumulativeDistanceM: Double?, val speedMps: Double?)

/** Kecepatan vertikal (m/jam) pada jendela 45–60 detik dengan gerbang diam dan dead-band 3 m. */
class VerticalSpeedEstimator(
    val window: Duration = Duration.ofSeconds(60),
    val minSpan: Duration = Duration.ofSeconds(45),
    val deadBandM: Double = 3.0,
    val minSpeedMps: Double = 0.45,
    val minHorizontalM: Double = 8.0,
    val maxMph: Double = 3000.0,
) {
    private val samples = mutableListOf<VerticalSample>()
    private var stationary = false

    fun markStationary() {
        stationary = true
    }

    fun breakSegment() {
        samples.clear()
        stationary = true
    }

    fun add(t: Instant, smoothedAltitudeM: Double, cumulativeDistanceM: Double? = null, speedMps: Double? = null) {
        stationary = speedMps != null && speedMps < minSpeedMps
        samples += VerticalSample(t, smoothedAltitudeM, cumulativeDistanceM, speedMps)
        while (samples.size > 2 && Duration.between(samples[1].t, t) >= window) samples.removeAt(0)
    }

    val metersPerHour: Double?
        get() {
            if (stationary) return 0.0
            if (samples.size < 2) return null
            val first = samples.first()
            val last = samples.last()
            if (last.speedMps != null && last.speedMps < minSpeedMps) return 0.0
            val span = Duration.between(first.t, last.t)
            if (span < minSpan) return null
            if (first.cumulativeDistanceM != null && last.cumulativeDistanceM != null &&
                last.cumulativeDistanceM - first.cumulativeDistanceM < minHorizontalM
            ) {
                return 0.0
            }
            val delta = last.altitude - first.altitude
            if (abs(delta) < deadBandM) return 0.0
            return (delta / (span.toMillis() / 1000.0) * 3600.0).coerceIn(-maxMph, maxMph)
        }
}

private class GradeSample(val t: Instant, val distance: Double, val altitude: Double)

/** Kemiringan rata-rata (pecahan) pada jendela 30 detik untuk kalori ACSM. */
class GradeEstimator(val window: Duration = Duration.ofSeconds(30), val minDistanceM: Double = 5.0) {
    private val samples = mutableListOf<GradeSample>()

    fun breakSegment() {
        samples.clear()
    }

    fun add(t: Instant, cumulativeMeters: Double, smoothedAltitudeM: Double) {
        samples += GradeSample(t, cumulativeMeters, smoothedAltitudeM)
        while (samples.size > 2 && Duration.between(samples[1].t, t) >= window) samples.removeAt(0)
    }

    val grade: Double
        get() {
            if (samples.size < 2) return 0.0
            val first = samples.first()
            val last = samples.last()
            val run = last.distance - first.distance
            if (run < minDistanceM) return 0.0
            return max(-0.10, min(0.35, (last.altitude - first.altitude) / run))
        }
}
