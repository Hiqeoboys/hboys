package id.nama.hiqeo.core.geo

import kotlin.math.PI
import kotlin.math.asin
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

// Port 1:1 dari packages/geo_utils/lib/src/geo.dart.

const val EARTH_RADIUS_M = 6371008.8

data class LatLng(val lat: Double, val lon: Double)

private fun rad(degrees: Double) = degrees * PI / 180

/** Jarak lingkaran-besar (haversine) dalam meter. */
fun distanceMeters(a: LatLng, b: LatLng): Double {
    val dLat = rad(b.lat - a.lat)
    val dLon = rad(b.lon - a.lon)
    val h = sin(dLat / 2).pow(2) + cos(rad(a.lat)) * cos(rad(b.lat)) * sin(dLon / 2).pow(2)
    return 2 * EARTH_RADIUS_M * asin(min(1.0, sqrt(h)))
}

/** Arah awal dari [from] ke [to], 0..360 derajat searah jarum jam dari utara sebenarnya. */
fun bearingDegrees(from: LatLng, to: LatLng): Double {
    val phi1 = rad(from.lat)
    val phi2 = rad(to.lat)
    val dLon = rad(to.lon - from.lon)
    val y = sin(dLon) * cos(phi2)
    val x = cos(phi1) * sin(phi2) - sin(phi1) * cos(phi2) * cos(dLon)
    return (atan2(y, x) * 180 / PI + 360) % 360
}

private const val METERS_PER_DEGREE = EARTH_RADIUS_M * PI / 180

/**
 * Jarak titik [p] ke segmen a-b dalam meter, memakai proyeksi lokal
 * (akurat untuk jarak pendek seperti deteksi keluar jalur).
 */
fun distanceToSegmentMeters(p: LatLng, a: LatLng, b: LatLng): Double {
    val cosLat = cos(rad(p.lat))
    fun x(q: LatLng) = (q.lon - p.lon) * cosLat * METERS_PER_DEGREE
    fun y(q: LatLng) = (q.lat - p.lat) * METERS_PER_DEGREE

    val ax = x(a); val ay = y(a); val bx = x(b); val by = y(b)
    val dx = bx - ax; val dy = by - ay
    val len2 = dx * dx + dy * dy
    var t = 0.0
    if (len2 > 0) t = ((-ax) * dx + (-ay) * dy) / len2 // p berada di titik asal
    t = t.coerceIn(0.0, 1.0)
    val cx = ax + t * dx
    val cy = ay + t * dy
    return sqrt(cx * cx + cy * cy)
}

/** Jarak terdekat titik ke polyline. Mengembalikan infinity jika [line] kosong. */
fun distanceToPolylineMeters(p: LatLng, line: List<LatLng>): Double {
    if (line.isEmpty()) return Double.POSITIVE_INFINITY
    if (line.size == 1) return distanceMeters(p, line.first())
    var best = Double.POSITIVE_INFINITY
    for (i in 0 until line.size - 1) {
        val d = distanceToSegmentMeters(p, line[i], line[i + 1])
        if (d < best) best = d
    }
    return best
}

/**
 * Titik terdekat pada polyline dari [p]. Titik di segmen diinterpolasi
 * memakai proyeksi lokal yang sama dengan [distanceToSegmentMeters].
 */
fun closestPointOnPolyline(p: LatLng, line: List<LatLng>): LatLng {
    require(line.isNotEmpty()) { "Polyline tidak boleh kosong" }
    if (line.size == 1) return line.first()

    val cosLat = cos(rad(p.lat))
    fun x(q: LatLng) = (q.lon - p.lon) * cosLat * METERS_PER_DEGREE
    fun y(q: LatLng) = (q.lat - p.lat) * METERS_PER_DEGREE

    var best = Double.POSITIVE_INFINITY
    var bestX = 0.0
    var bestY = 0.0
    for (i in 0 until line.size - 1) {
        val ax = x(line[i]); val ay = y(line[i])
        val bx = x(line[i + 1]); val by = y(line[i + 1])
        val dx = bx - ax; val dy = by - ay
        val len2 = dx * dx + dy * dy
        var t = 0.0
        if (len2 > 0) t = ((-ax) * dx + (-ay) * dy) / len2
        t = t.coerceIn(0.0, 1.0)
        val cx = ax + t * dx
        val cy = ay + t * dy
        val d2 = cx * cx + cy * cy
        if (d2 < best) {
            best = d2
            bestX = cx
            bestY = cy
        }
    }
    return LatLng(p.lat + bestY / METERS_PER_DEGREE, p.lon + bestX / (cosLat * METERS_PER_DEGREE))
}
