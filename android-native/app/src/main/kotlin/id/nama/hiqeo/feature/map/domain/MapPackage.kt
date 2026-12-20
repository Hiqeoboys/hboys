package id.nama.hiqeo.feature.map.domain

import id.nama.hiqeo.core.geo.EARTH_RADIUS_M
import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.core.geo.distanceMeters
import java.time.Instant
import kotlin.math.PI
import kotlin.math.sin

// Port dari app/lib/features/map/domain/map_package.dart. MapPackageParser, TileCountEstimator dan
// OfflinePlan tidak di-port: hanya dipakai jalur offline lama (assets/map_packs), bukan pack_<key>.

/** Batas persegi dalam derajat. Lintas anti-meridian tidak didukung. */
data class GeoBounds(val south: Double, val west: Double, val north: Double, val east: Double) {
    val isValid: Boolean
        get() = south.isFinite() && west.isFinite() && north.isFinite() && east.isFinite() &&
            south >= -MAX_MERCATOR_LATITUDE && north <= MAX_MERCATOR_LATITUDE && south < north &&
            west >= -180 && west < east && east <= 180

    /** Luas bola bumi di dalam batas, kilometer persegi. */
    val areaKm2: Double
        get() {
            if (!isValid) return 0.0
            val dLon = (east - west) * PI / 180
            return EARTH_RADIUS_M * EARTH_RADIUS_M * dLon * (sin(north * PI / 180) - sin(south * PI / 180)) / 1e6
        }

    val center: LatLng get() = LatLng((south + north) / 2, (west + east) / 2)

    fun contains(point: LatLng): Boolean =
        point.lat >= south && point.lat <= north && point.lon >= west && point.lon <= east

    /** Ring poligon tertutup searah jarum jam dari barat daya. */
    fun ring(): List<LatLng> = listOf(
        LatLng(south, west), LatLng(south, east), LatLng(north, east), LatLng(north, west), LatLng(south, west),
    )

    companion object {
        /** Batas lintang Web Mercator yang dipakai Mapbox. */
        const val MAX_MERCATOR_LATITUDE = 85.05112878
    }
}

data class OfflineConfig(
    val bounds: GeoBounds,
    val minZoom: Int,
    val maxZoom: Int,
    val maxAreaKm2: Double,
    val maxTiles: Int,
)

data class MapTrail(
    val id: String,
    val name: String,
    val source: String,
    val verified: Boolean,
    val points: List<LatLng>,
    val verifiedAtUtc: Instant? = null,
    val verifiedBy: String? = null,
    val distanceM: Double? = null,
    val elevationGainM: Double? = null,
    val maxElevationM: Double? = null,
    /** Nama berkas GPX di server, hanya untuk pemuatan rute, jangan ditampilkan di UI. */
    val gpxFilename: String? = null,
) {
    val effectiveDistanceM: Double
        get() {
            distanceM?.let { return it }
            if (points.size < 2) return 0.0
            return points.zipWithNext { a, b -> distanceMeters(a, b) }.sum()
        }
}

data class MountainMapPackage(
    val id: String,
    val name: String,
    val version: Int,
    val dataDateUtc: Instant,
    val verified: Boolean,
    val offline: OfflineConfig,
    val trails: List<MapTrail>,
    val verifiedAtUtc: Instant? = null,
    val verifiedBy: String? = null,
    val province: String? = null,
    val elevationM: Int? = null,
    val sizeMb: Int? = null,
) {
    fun trailById(id: String): MapTrail? = trails.firstOrNull { it.id == id }
}
