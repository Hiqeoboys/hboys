package id.nama.hiqeo.feature.trails.domain

import id.nama.hiqeo.core.geo.distanceMeters
import java.time.Duration
import kotlin.math.floor
import kotlin.math.min
import kotlin.math.sqrt

// Port 1:1 dari app/lib/features/tracking/domain/elevation_profile.dart.

/**
 * Deret ketinggian untuk grafik profil: hanya titik ber-altitude, sampel tiap [distanceStepM]
 * atau [timeStep], rata-rata bergerak [smoothing], lalu dikurangi ke [maxSamples] titik.
 */
fun buildElevationProfile(
    points: List<TrackPoint>,
    distanceStepM: Double = 10.0,
    timeStep: Duration = Duration.ofSeconds(5),
    smoothing: Int = 5,
    maxSamples: Int = 120,
): List<Double> {
    val samples = mutableListOf<Double>()
    var lastKept: TrackPoint? = null
    var distanceSinceKept = 0.0
    var previous: TrackPoint? = null
    for (point in points) {
        val altitude = point.altitudeM ?: continue
        previous?.let { distanceSinceKept += distanceMeters(it.position, point.position) }
        previous = point
        val kept = lastKept
        if (kept == null) {
            samples += altitude
            lastKept = point
            distanceSinceKept = 0.0
            continue
        }
        val elapsed = Duration.between(kept.timestampUtc, point.timestampUtc)
        if (distanceSinceKept >= distanceStepM || elapsed >= timeStep) {
            samples += altitude
            lastKept = point
            distanceSinceKept = 0.0
        }
    }
    return downsample(movingAverage(samples, smoothing), maxSamples)
}

/** Rata-rata bergerak; di tepi jendela menyempit simetris sehingga ujung tidak ditarik keluar rentang. */
fun movingAverage(values: List<Double>, window: Int): List<Double> {
    if (values.size < 3 || window <= 1) return values.toList()
    val half = window / 2
    return values.indices.map { i ->
        val reach = min(half, min(i, values.size - 1 - i))
        var sum = 0.0
        for (j in i - reach..i + reach) sum += values[j]
        sum / (2 * reach + 1)
    }
}

/** Mengurangi [values] menjadi paling banyak [maxSamples] titik berjarak rata. */
fun downsample(values: List<Double>, maxSamples: Int): List<Double> {
    if (values.size <= maxSamples || maxSamples < 2) return values
    // Dart round() membulatkan .5 menjauhi nol; nilai di sini selalu positif.
    return (0 until maxSamples).map { i -> values[(i * (values.size - 1) / (maxSamples - 1).toDouble()).roundHalfUp()] }
}

private fun Double.roundHalfUp(): Int = floor(this + 0.5).toInt()

/** Tangen kubik monoton Fritsch-Carlson untuk titik berjarak sama [h], tanpa overshoot. */
fun monotoneTangents(y: List<Double>, h: Double): List<Double> {
    val n = y.size
    if (n < 2) return List(n) { 0.0 }
    val d = (0 until n - 1).map { k -> (y[k + 1] - y[k]) / h }
    val m = MutableList(n) { 0.0 }
    m[0] = d.first()
    m[n - 1] = d.last()
    for (k in 1 until n - 1) m[k] = if (d[k - 1] * d[k] <= 0) 0.0 else (d[k - 1] + d[k]) / 2
    for (k in 0 until n - 1) {
        if (d[k] == 0.0) {
            m[k] = 0.0
            m[k + 1] = 0.0
            continue
        }
        val alpha = m[k] / d[k]
        val beta = m[k + 1] / d[k]
        val s = alpha * alpha + beta * beta
        if (s > 9) {
            val tau = 3 / sqrt(s)
            m[k] = tau * alpha * d[k]
            m[k + 1] = tau * beta * d[k]
        }
    }
    return m
}

/** Nilai kurva Hermite monoton pada posisi [x] (satuan indeks * [h]). */
fun evaluateMonotone(y: List<Double>, m: List<Double>, h: Double, x: Double): Double {
    val n = y.size
    val clamped = x.coerceIn(0.0, (n - 1) * h)
    var k = floor(clamped / h).toInt()
    if (k >= n - 1) k = n - 2
    val t = (clamped - k * h) / h
    val t2 = t * t
    val t3 = t2 * t
    return (2 * t3 - 3 * t2 + 1) * y[k] + (t3 - 2 * t2 + t) * h * m[k] +
        (-2 * t3 + 3 * t2) * y[k + 1] + (t3 - t2) * h * m[k + 1]
}
