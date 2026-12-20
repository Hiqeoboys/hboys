package id.nama.hiqeo.feature.map.domain

import id.nama.hiqeo.core.geo.LatLng
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonPrimitive

/** Geometri area unduhan offline satu paket gunung atau satu jalur. */
data class ResolvedOfflineRegionGeometry(
    /** Ring tertutup; satu ring = Polygon, lebih = MultiPolygon. */
    val rings: List<List<LatLng>>,
    val bounds: GeoBounds,
    /** Benar bila minimal satu jalur memakai berkas `.geojson` resmi. */
    val usesGeoJson: Boolean,
    val matchedGeoJsonPaths: List<String>,
) {
    val geoJson: String get() = RouteBufferGeometry.toGeoJson(rings)
}

// Port dari app/lib/features/map/domain/trail_geojson_registry.dart. Pemetaan jalur ke berkas
// ada di field `geojson` katalog bundel (tools/sync-gpx-catalog.mjs), bukan di kode.
object TrailGeoJsonRegistry {
    private const val CORRIDOR_BUFFER_METERS = 750.0
    private const val TIGHT_FALLBACK_PAD_DEG = 0.0065

    /** Ring luar dari GeoJSON Polygon, MultiPolygon, Feature, FeatureCollection, atau GeometryCollection. */
    fun parseGeoJsonPolygonRings(rawJson: String): List<List<LatLng>> {
        val rings = mutableListOf<List<LatLng>>()
        fun visit(node: JsonElement?) {
            if (node !is JsonObject) return
            when ((node["type"] as? JsonPrimitive)?.content) {
                "FeatureCollection" -> (node["features"] as? JsonArray)?.forEach(::visit)
                "Feature" -> visit(node["geometry"])
                "GeometryCollection" -> (node["geometries"] as? JsonArray)?.forEach(::visit)
                "Polygon" -> (node["coordinates"] as? JsonArray)?.firstOrNull()?.let { normalizeRing(it) }?.let(rings::add)
                "MultiPolygon" -> (node["coordinates"] as? JsonArray)?.forEach { poly ->
                    (poly as? JsonArray)?.firstOrNull()?.let { normalizeRing(it) }?.let(rings::add)
                }
                else -> Unit
            }
        }
        visit(Json.parseToJsonElement(rawJson))
        return rings
    }

    private fun normalizeRing(raw: JsonElement): List<LatLng>? {
        if (raw !is JsonArray) return null
        val pts = raw.mapNotNull { p ->
            if (p !is JsonArray || p.size < 2) return@mapNotNull null
            val lon = runCatching { p[0].jsonPrimitive.doubleOrNull }.getOrNull()
            val lat = runCatching { p[1].jsonPrimitive.doubleOrNull }.getOrNull()
            if (lon == null || lat == null || !lon.isFinite() || !lat.isFinite()) null else LatLng(lat, lon)
        }
        return closeRing(pts)
    }

    private fun closeRing(pts: List<LatLng>): List<LatLng>? {
        if (pts.size < 3) return null
        return if (pts.first() == pts.last()) pts else pts + pts.first()
    }

    /**
     * Geometri unduhan offline dan estimasi ukuran. Bila [trailId] diberikan, hanya jalur itu.
     * Jalur terpetakan memakai berkas `.geojson`; sisanya koridor ketat dari titik jalur.
     * [geojsonFor] memetakan trailId ke nama berkas, [readAsset] membaca `geojson/<berkas>`.
     */
    fun resolveGeometryForPack(
        pack: MountainPack,
        trailId: String? = null,
        geojsonFor: (String) -> String?,
        readAsset: (String) -> String?,
    ): ResolvedOfflineRegionGeometry {
        val cleanTrailId = trailId?.trim()?.lowercase()?.takeIf { it.isNotEmpty() }
        val candidates = if (cleanTrailId != null) setOf(cleanTrailId)
        else pack.pack.trails.map { it.id.trim().lowercase() }.toSet()

        val rings = mutableListOf<List<LatLng>>()
        val matched = mutableListOf<String>()
        for (tid in candidates) {
            val file = geojsonFor(tid) ?: continue
            val path = "geojson/$file"
            val loaded = readAsset(path)?.let { runCatching { parseGeoJsonPolygonRings(it) }.getOrNull() }.orEmpty()
            if (loaded.isNotEmpty()) {
                rings += loaded
                if (path !in matched) matched += path
            }
        }
        if (rings.isNotEmpty()) {
            return ResolvedOfflineRegionGeometry(
                rings = rings,
                bounds = RouteBufferGeometry.boundsOf(rings, pack.pack.offline.bounds),
                usesGeoJson = true,
                matchedGeoJsonPaths = matched,
            )
        }
        return resolveCorridorFallback(pack, trailId)
    }

    /** Fallback koridor 750 m dari titik jalur, lalu kotak ketat bila jalur tanpa titik. */
    fun resolveCorridorFallback(pack: MountainPack, trailId: String? = null): ResolvedOfflineRegionGeometry {
        val cleanTrailId = trailId?.trim()?.lowercase()?.takeIf { it.isNotEmpty() }
        val trailsPoints = pack.pack.trails
            .filter { it.points.isNotEmpty() && (cleanTrailId == null || it.id.trim().lowercase() == cleanTrailId) }
            .map { it.points }
        if (trailsPoints.isNotEmpty()) {
            val rings = RouteBufferGeometry.computeBufferPolygon(trailsPoints, CORRIDOR_BUFFER_METERS)
                .mapNotNull { closeRing(it) }
            if (rings.isNotEmpty()) {
                return ResolvedOfflineRegionGeometry(
                    rings = rings,
                    bounds = RouteBufferGeometry.boundsOf(rings, pack.pack.offline.bounds),
                    usesGeoJson = false,
                    matchedGeoJsonPaths = emptyList(),
                )
            }
        }
        val base = pack.pack.offline.bounds
        val pad = TIGHT_FALLBACK_PAD_DEG * 0.15
        val tight = GeoBounds(base.south - pad, base.west - pad, base.north + pad, base.east + pad)
        return ResolvedOfflineRegionGeometry(listOf(tight.ring()), tight, usesGeoJson = false, matchedGeoJsonPaths = emptyList())
    }
}
