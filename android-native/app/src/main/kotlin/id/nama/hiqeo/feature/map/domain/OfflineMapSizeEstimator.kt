package id.nama.hiqeo.feature.map.domain

import id.nama.hiqeo.core.geo.LatLng
import kotlin.math.PI
import kotlin.math.atan
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlin.math.tan

data class OfflineMapSizeEstimate(
    val totalBytes: Long,
    val vector2dTiles: Int,
    val satelliteTiles: Int,
    val dem3dTiles: Int,
    val usesGeoJson: Boolean,
) {
    val totalTiles: Int get() = vector2dTiles + satelliteTiles + dem3dTiles
    val sizeMb: Int get() = max(1, ceil(totalBytes / (1024.0 * 1024.0)).toInt())
}

// Port 1:1 dari app/lib/features/map/domain/offline_map_size_estimator.dart.
object OfflineMapSizeEstimator {
    const val OUTDOORS_MIN_ZOOM = 10
    const val OUTDOORS_MAX_ZOOM = 15
    const val SATELLITE_MAX_ZOOM_CAP = 14
    const val TERRAIN_DEM_MAX_ZOOM_CAP = 14

    // Rata-rata ukuran ubin terkalibrasi di pegunungan Indonesia: outdoors pbf, satelit JPEG, terrain-DEM webp.
    const val BYTES_PER_OUTDOORS_TILE = 32 * 1024
    const val BYTES_PER_SATELLITE_TILE = 38 * 1024
    const val BYTES_PER_DEM_TILE = 20 * 1024

    // Style pack Outdoors + Satellite Streets + glyph/sprite + GPX lokal.
    const val STYLE_AND_GPX_OVERHEAD_BYTES = 5L * 1024 * 1024

    fun satelliteMaxZoomFor(maxZoom: Int) = min(maxZoom, SATELLITE_MAX_ZOOM_CAP).coerceIn(OUTDOORS_MIN_ZOOM, SATELLITE_MAX_ZOOM_CAP)

    fun terrainDemMaxZoomFor(maxZoom: Int) = min(maxZoom, TERRAIN_DEM_MAX_ZOOM_CAP).coerceIn(OUTDOORS_MIN_ZOOM, TERRAIN_DEM_MAX_ZOOM_CAP)

    fun estimateForGeometry(
        geometry: ResolvedOfflineRegionGeometry,
        minZoom: Int = OUTDOORS_MIN_ZOOM,
        maxZoom: Int = OUTDOORS_MAX_ZOOM,
    ): OfflineMapSizeEstimate {
        val safeMin = minZoom.coerceIn(0, 14)
        val safeMax = max(safeMin, maxZoom).coerceIn(safeMin, 15)
        val satMax = min(safeMax, SATELLITE_MAX_ZOOM_CAP)
        val demMax = min(safeMax, TERRAIN_DEM_MAX_ZOOM_CAP)
        var vector = 0
        var sat = 0
        var dem = 0
        for (z in safeMin..safeMax) {
            val count = countIntersectingTilesAtZoom(geometry.rings, z)
            vector += count
            if (z <= satMax) sat += count
            if (z <= demMax) dem += count
        }
        val total = STYLE_AND_GPX_OVERHEAD_BYTES + vector.toLong() * BYTES_PER_OUTDOORS_TILE +
            sat.toLong() * BYTES_PER_SATELLITE_TILE + dem.toLong() * BYTES_PER_DEM_TILE
        return OfflineMapSizeEstimate(total, vector, sat, dem, geometry.usesGeoJson)
    }

    private fun lonToTileX(lon: Double, zoom: Int): Int {
        val n = 1 shl zoom
        return floor(((lon.coerceIn(-180.0, 180.0) + 180.0) / 360.0) * n).toInt().coerceIn(0, n - 1)
    }

    private fun latToTileY(lat: Double, zoom: Int): Int {
        val n = 1 shl zoom
        val rad = lat.coerceIn(-85.05112878, 85.05112878) * PI / 180.0
        val y = (1.0 - ln(tan(rad) + 1.0 / cos(rad)) / PI) * 0.5 * n
        return floor(y).toInt().coerceIn(0, n - 1)
    }

    private class Box(val south: Double, val west: Double, val north: Double, val east: Double)

    private fun tileBounds(x: Int, y: Int, zoom: Int): Box {
        val n = (1 shl zoom).toDouble()
        fun yToLat(ty: Int): Double {
            val t = PI - (2.0 * PI * ty) / n
            return (180.0 / PI) * atan(0.5 * (exp(t) - exp(-t)))
        }
        return Box(yToLat(y + 1), (x / n) * 360.0 - 180.0, yToLat(y), ((x + 1) / n) * 360.0 - 180.0)
    }

    private fun countIntersectingTilesAtZoom(rings: List<List<LatLng>>, zoom: Int): Int {
        if (rings.isEmpty()) return 1
        val seen = HashSet<Long>()
        for (ring in rings) {
            if (ring.size < 3) continue
            val x0 = lonToTileX(ring.minOf { it.lon }, zoom)
            val x1 = lonToTileX(ring.maxOf { it.lon }, zoom)
            val y0 = latToTileY(ring.maxOf { it.lat }, zoom)
            val y1 = latToTileY(ring.minOf { it.lat }, zoom)
            for (tx in x0..x1) for (ty in y0..y1) {
                if (tileIntersectsRing(tileBounds(tx, ty, zoom), ring)) seen.add((tx.toLong() shl 20) or ty.toLong())
            }
        }
        return max(1, seen.size)
    }

    private fun tileIntersectsRing(box: Box, ring: List<LatLng>): Boolean {
        if (ring.any { it.lon >= box.west && it.lon <= box.east && it.lat >= box.south && it.lat <= box.north }) return true
        val samples = listOf(
            (box.west + box.east) * 0.5 to (box.south + box.north) * 0.5,
            box.west to box.south, box.east to box.south, box.east to box.north, box.west to box.north,
        )
        if (samples.any { (x, y) -> pointInRing(x, y, ring) }) return true
        for (i in 0 until ring.size - 1) {
            val ax = ring[i].lon; val ay = ring[i].lat
            val bx = ring[i + 1].lon; val by = ring[i + 1].lat
            if (max(ax, bx) < box.west || min(ax, bx) > box.east || max(ay, by) < box.south || min(ay, by) > box.north) continue
            if (segmentsIntersect(ax, ay, bx, by, box.west, box.south, box.east, box.south) ||
                segmentsIntersect(ax, ay, bx, by, box.east, box.south, box.east, box.north) ||
                segmentsIntersect(ax, ay, bx, by, box.east, box.north, box.west, box.north) ||
                segmentsIntersect(ax, ay, bx, by, box.west, box.north, box.west, box.south)
            ) return true
        }
        return false
    }

    private fun pointInRing(x: Double, y: Double, ring: List<LatLng>): Boolean {
        var inside = false
        var j = ring.size - 1
        for (i in ring.indices) {
            val xi = ring[i].lon; val yi = ring[i].lat
            val xj = ring[j].lon; val yj = ring[j].lat
            val dy = if (yj - yi == 0.0) 1e-12 else yj - yi
            if ((yi > y) != (yj > y) && x < (xj - xi) * (y - yi) / dy + xi) inside = !inside
            j = i
        }
        return inside
    }

    private fun segmentsIntersect(
        ax: Double, ay: Double, bx: Double, by: Double,
        cx: Double, cy: Double, dx: Double, dy: Double,
    ): Boolean {
        fun orient(px: Double, py: Double, qx: Double, qy: Double, rx: Double, ry: Double) =
            (qx - px) * (ry - py) - (qy - py) * (rx - px)
        val o1 = orient(ax, ay, bx, by, cx, cy)
        val o2 = orient(ax, ay, bx, by, dx, dy)
        val o3 = orient(cx, cy, dx, dy, ax, ay)
        val o4 = orient(cx, cy, dx, dy, bx, by)
        return (o1 > 0) != (o2 > 0) && (o3 > 0) != (o4 > 0)
    }
}
