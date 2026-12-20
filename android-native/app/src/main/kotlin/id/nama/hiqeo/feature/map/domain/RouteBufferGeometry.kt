package id.nama.hiqeo.feature.map.domain

import id.nama.hiqeo.core.geo.LatLng
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt

// Port 1:1 dari app/lib/features/map/domain/route_buffer_geometry.dart.
// Hasil berupa daftar ring tertutup: satu ring = Polygon, lebih dari satu = MultiPolygon.
object RouteBufferGeometry {
    const val METERS_PER_DEGREE_LAT = 111320.0

    /** Setiap jalur diekspansi selebar [bufferMeters] ke kiri dan kanan. */
    fun computeBufferPolygon(routes: List<List<LatLng>>, bufferMeters: Double = 1500.0): List<List<LatLng>> =
        routes.filter { it.isNotEmpty() }.map { bufferSingleRoute(it, bufferMeters) }.filter { it.isNotEmpty() }

    /** Batas yang diperlebar sejauh [bufferMeters]. */
    fun computeBufferedBounds(points: List<LatLng>, bufferMeters: Double = 1500.0): GeoBounds {
        if (points.isEmpty()) return GeoBounds(0.0, 0.0, 0.0, 0.0)
        val minLat = points.minOf { it.lat }
        val maxLat = points.maxOf { it.lat }
        val minLon = points.minOf { it.lon }
        val maxLon = points.maxOf { it.lon }
        val midLat = (minLat + maxLat) / 2.0
        val dLat = bufferMeters / METERS_PER_DEGREE_LAT
        val dLon = bufferMeters / (METERS_PER_DEGREE_LAT * cosLat(midLat))
        val maxLatitude = GeoBounds.MAX_MERCATOR_LATITUDE
        return GeoBounds(
            south = (minLat - dLat).coerceIn(-maxLatitude, maxLatitude),
            west = (minLon - dLon).coerceIn(-180.0, 180.0),
            north = (maxLat + dLat).coerceIn(-maxLatitude, maxLatitude),
            east = (maxLon + dLon).coerceIn(-180.0, 180.0),
        )
    }

    private fun cosLat(lat: Double) = abs(cos(lat * PI / 180.0)).coerceIn(0.01, 1.0)

    private fun bufferSingleRoute(points: List<LatLng>, bufferMeters: Double): List<LatLng> {
        if (points.isEmpty()) return emptyList()
        // Titik tunggal: poligon lingkaran 12 sisi.
        if (points.size == 1) return circleAroundPoint(points.first(), bufferMeters)

        val left = ArrayList<LatLng>(points.size)
        val right = ArrayList<LatLng>(points.size)
        for (i in points.indices) {
            val current = points[i]
            val metersPerDegLon = METERS_PER_DEGREE_LAT * cosLat(current.lat)

            fun normal(from: LatLng, to: LatLng): Pair<Double, Double> {
                val dx = (to.lon - from.lon) * metersPerDegLon
                val dy = (to.lat - from.lat) * METERS_PER_DEGREE_LAT
                val len = sqrt(dx * dx + dy * dy)
                return if (len > 0) Pair(-dy / len, dx / len) else Pair(0.0, 0.0)
            }

            val (nx, ny) = when (i) {
                0 -> normal(current, points[1])
                points.size - 1 -> normal(points[i - 1], current)
                else -> {
                    val (n1x, n1y) = normal(points[i - 1], current)
                    val (n2x, n2y) = normal(current, points[i + 1])
                    val avgX = (n1x + n2x) / 2.0
                    val avgY = (n1y + n2y) / 2.0
                    val avgLen = sqrt(avgX * avgX + avgY * avgY)
                    if (avgLen > 0.001) Pair(avgX / avgLen, avgY / avgLen) else Pair(n1x, n1y)
                }
            }

            val dLat = (ny * bufferMeters) / METERS_PER_DEGREE_LAT
            val dLon = (nx * bufferMeters) / metersPerDegLon
            left.add(LatLng(current.lat + dLat, current.lon + dLon))
            right.add(LatLng(current.lat - dLat, current.lon - dLon))
        }
        return left + right.asReversed() + left.first()
    }

    private fun circleAroundPoint(point: LatLng, radiusMeters: Double): List<LatLng> {
        val metersPerDegLon = METERS_PER_DEGREE_LAT * cosLat(point.lat)
        val ring = (0 until 12).map { i ->
            val angle = (i * 2 * PI) / 12
            LatLng(
                point.lat + radiusMeters * sin(angle) / METERS_PER_DEGREE_LAT,
                point.lon + radiusMeters * cos(angle) / metersPerDegLon,
            )
        }
        return ring + ring.first()
    }

    /** Batas terluar dari seluruh ring, atau [fallback] bila kosong. */
    fun boundsOf(rings: List<List<LatLng>>, fallback: GeoBounds): GeoBounds {
        val all = rings.flatten()
        if (all.isEmpty()) return fallback
        return GeoBounds(all.minOf { it.lat }, all.minOf { it.lon }, all.maxOf { it.lat }, all.maxOf { it.lon })
    }

    /** GeoJSON Polygon/MultiPolygon (urutan lon, lat) untuk Mapbox TileRegionLoadOptions. */
    fun toGeoJson(rings: List<List<LatLng>>): String {
        fun ring(r: List<LatLng>) = r.joinToString(",", "[", "]") { "[${it.lon},${it.lat}]" }
        return if (rings.size == 1) {
            """{"type":"Polygon","coordinates":[${ring(rings.first())}]}"""
        } else {
            """{"type":"MultiPolygon","coordinates":[${rings.joinToString(",") { "[${ring(it)}]" }}]}"""
        }
    }
}
