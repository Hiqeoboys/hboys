package id.nama.hiqeo.feature.history.domain

import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.core.geo.distanceMeters
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.isUsableCoordinate
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import java.time.Duration

/**
 * Nilai telemetri di tiap titik rute untuk putar ulang. Kemajuan `t` (0..1) selalu berarti bagian jarak, sama dengan
 * `sampleRouteAtProgress` di `history_map.html`; Flutter mencampur indeks titik dan jarak sehingga penanda peta dan
 * grafik bisa berselisih saat GPS merekam tidak merata.
 */
class RouteReplay(private val session: TrackingSession, points: List<TrackPoint>) {
    private val track = points.filter { isUsableCoordinate(it.lat, it.lon) }
    private val meters = DoubleArray(track.size)
    private val moving = DoubleArray(track.size)
    private val altitudes: DoubleArray?
    val path: List<LatLng> = track.map { it.position }

    init {
        for (i in 1 until track.size) {
            val step = distanceMeters(track[i - 1].position, track[i].position)
            val seconds = Duration.between(track[i - 1].timestampUtc, track[i].timestampUtc).toMillis() / 1000.0
            meters[i] = meters[i - 1] + step
            moving[i] = moving[i - 1] + if (seconds > 0 && seconds <= 60 && step / seconds >= 0.25) seconds else 0.0
        }
        val known = track.mapNotNull { it.altitudeM }
        altitudes = if (known.size < 2) {
            null
        } else {
            var last = known.first()
            DoubleArray(track.size) { i -> track[i].altitudeM?.also { last = it } ?: last }
        }
    }

    private val climbed: DoubleArray? by lazy {
        altitudes?.let { a -> DoubleArray(a.size).also { sum -> for (i in 1 until a.size) sum[i] = sum[i - 1] + (a[i] - a[i - 1]).coerceAtLeast(0.0) } }
    }

    val isPlayable: Boolean = track.size >= 2 && meters.last() > 0
    val hasElevation: Boolean get() = isPlayable && altitudes != null

    fun distanceM(t: Float): Double = (if (session.distanceM > 0) session.distanceM else meters.lastOrNull() ?: 0.0) * t

    /** Titik di bagian jarak [t]; null bila rute tidak bisa diputar. */
    fun positionAt(t: Float): LatLng? {
        if (!isPlayable) return null
        val (i, fraction) = locate(t)
        val a = path[i]
        val b = path[i + 1]
        return LatLng(a.lat + (b.lat - a.lat) * fraction, a.lon + (b.lon - a.lon) * fraction)
    }

    fun movingSeconds(t: Float): Int = (session.movingSeconds * if (isPlayable && moving.last() > 0) at(moving, t) / moving.last() else t.toDouble()).toInt()

    fun altitudeM(t: Float): Double? = altitudes?.takeIf { isPlayable }?.let { at(it, t) }

    /** Bagian tanjakan yang sudah dilewati di [t] (0..1); null bila ketinggian tidak direkam atau rutenya tidak menanjak. */
    fun climbFraction(t: Float): Double? = climbed?.takeIf { isPlayable && it.last() > 0 }?.let { at(it, t) / it.last() }

    /** Kemiringan di jendela ±2,5% rute, dibatasi ±45%. */
    fun gradePercent(t: Float): Double? = grade(t - 0.025f, t + 0.025f, minMeters = 8.0)?.coerceIn(-45.0, 45.0)

    /** Tanjakan paling curam dari 36 potongan rute. */
    val maxGradePercent: Double? by lazy { (0 until 36).mapNotNull { grade(it / 36f, (it + 1) / 36f, minMeters = 12.0) }.maxOrNull()?.coerceIn(0.0, 45.0) }

    /** Pace di jendela ±4% rute; null saat hampir diam. */
    fun paceSecondsPerKm(t: Float): Double? {
        if (!isPlayable) return null
        val from = (t - 0.04f).coerceAtLeast(0f)
        val to = (t + 0.04f).coerceAtMost(1f)
        val seconds = at(moving, to) - at(moving, from)
        val distance = meters.last() * (to - from)
        return if (seconds >= 4 && distance >= 15) (seconds / distance * 1000).coerceIn(150.0, 3600.0) else null
    }

    /** Ketinggian di [count] titik berjarak sama; kosong bila GPS tidak merekam ketinggian. */
    fun elevationProfile(count: Int = 72): List<Float> = if (hasElevation) List(count) { altitudeM(it / (count - 1f))!!.toFloat() } else emptyList()

    private fun grade(from: Float, to: Float, minMeters: Double): Double? {
        val a = from.coerceAtLeast(0f)
        val b = to.coerceAtMost(1f)
        val run = (meters.lastOrNull() ?: 0.0) * (b - a)
        if (!hasElevation || run < minMeters) return null
        return (altitudeM(b)!! - altitudeM(a)!!) / run * 100
    }

    private fun at(values: DoubleArray, t: Float): Double {
        val (i, fraction) = locate(t)
        return values[i] + (values[i + 1] - values[i]) * fraction
    }

    /** Indeks titik sebelum [t] dan bagian jarak menuju titik berikutnya. */
    private fun locate(t: Float): Pair<Int, Double> {
        val target = meters.last() * t.coerceIn(0f, 1f)
        val found = meters.binarySearch(target)
        val i = (if (found >= 0) found else -found - 2).coerceIn(0, meters.size - 2)
        val span = meters[i + 1] - meters[i]
        return i to if (span <= 0) 0.0 else (target - meters[i]) / span
    }
}

/** Rentang kemajuan tiap segmen dari jarak kumulatifnya; segmen terakhir selalu berakhir di 1. */
fun segmentRanges(distancesM: List<Double>): List<ClosedFloatingPointRange<Float>> {
    val total = distancesM.sum()
    if (total <= 0) return emptyList()
    var done = 0.0
    return distancesM.mapIndexed { i, distance ->
        val from = (done / total).toFloat()
        done += distance
        from..if (i == distancesM.lastIndex) 1f else (done / total).toFloat()
    }
}
