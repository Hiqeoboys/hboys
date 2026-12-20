package id.nama.hiqeo.feature.map.data

import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.feature.map.domain.GeoBounds
import id.nama.hiqeo.feature.map.domain.MapTrail
import id.nama.hiqeo.feature.map.domain.MountainMapPackage
import id.nama.hiqeo.feature.map.domain.MountainPack
import id.nama.hiqeo.feature.map.domain.OfflineConfig
import id.nama.hiqeo.feature.map.domain.OfflineMapSizeEstimator
import id.nama.hiqeo.feature.map.domain.ResolvedOfflineRegionGeometry
import id.nama.hiqeo.feature.map.domain.TrailGeoJsonRegistry
import java.time.Instant
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/** Satu jalur di `assets/catalog/gpx_catalog.json` (hasil tools/sync-gpx-catalog.mjs). */
@Serializable
data class GpxCatalogEntry(
    val mountainId: String,
    val mountainName: String,
    val province: String,
    val trailId: String,
    val trailName: String,
    val gpxFilename: String,
    val geojson: String? = null,
    val distanceM: Double,
    val elevationGainM: Double,
    val maxElevationM: Int,
    val south: Double,
    val west: Double,
    val north: Double,
    val east: Double,
    val previewPoints: List<List<Double>>,
)

@Serializable
private data class GpxCatalogFile(val trails: List<GpxCatalogEntry>)

/** Katalog gunung bundel, port dari MountainPackData.createDefaultPacks + resolveGeometryForPack. */
class GpxCatalog(val entries: List<GpxCatalogEntry>) {
    private val geojsonByTrail = entries.mapNotNull { e -> e.geojson?.let { e.trailId to it } }.toMap()

    fun geojsonFor(trailId: String): String? = geojsonByTrail[trailId]

    fun geometryFor(pack: MountainPack, trailId: String?, readAsset: (String) -> String?): ResolvedOfflineRegionGeometry =
        TrailGeoJsonRegistry.resolveGeometryForPack(pack, trailId, ::geojsonFor, readAsset)

    /** Paket per gunung, ukuran dari geometri unduhan sebenarnya, urut nama. */
    fun buildPacks(readAsset: (String) -> String?): List<MountainPack> =
        entries.groupBy { it.mountainId }.map { (mountainId, group) ->
            val first = group.first()
            val trails = group.map { e ->
                MapTrail(
                    id = e.trailId,
                    name = e.trailName,
                    source = "Jalur Lokal Hiqeo",
                    verified = true,
                    verifiedAtUtc = CATALOG_DATE,
                    verifiedBy = VERIFIED_BY,
                    distanceM = e.distanceM,
                    elevationGainM = e.elevationGainM,
                    maxElevationM = e.maxElevationM.toDouble(),
                    points = e.previewPoints.map { LatLng(it[0], it[1]) },
                    gpxFilename = e.gpxFilename,
                )
            }
            val province = group.firstOrNull { it.province.isNotEmpty() && it.province != "Indonesia" }?.province
                ?: first.province
            val elevation = group.maxOf { it.maxElevationM }
            val bounds = GeoBounds(
                south = group.minOf { it.south } - PAD_DEG,
                west = group.minOf { it.west } - PAD_DEG,
                north = group.maxOf { it.north } + PAD_DEG,
                east = group.maxOf { it.east } + PAD_DEG,
            )
            val preliminary = pack(mountainId, first.mountainName, province, elevation, 24, bounds, trails)
            val geometry = geometryFor(preliminary, null, readAsset)
            val sizeMb = OfflineMapSizeEstimator.estimateForGeometry(geometry).sizeMb
            pack(mountainId, first.mountainName, province, elevation, sizeMb, geometry.bounds, trails)
        }.sortedBy { it.name }

    private fun pack(
        id: String, name: String, province: String, elevationM: Int, sizeMb: Int,
        bounds: GeoBounds, trails: List<MapTrail>,
    ) = MountainPack(
        id = id,
        name = name,
        province = province,
        elevationM = elevationM,
        trailCount = trails.size,
        sizeMb = sizeMb,
        pack = MountainMapPackage(
            id = id,
            name = name,
            version = 1,
            dataDateUtc = CATALOG_DATE,
            verified = true,
            verifiedAtUtc = CATALOG_DATE,
            verifiedBy = VERIFIED_BY,
            offline = OfflineConfig(bounds, minZoom = 10, maxZoom = 15, maxAreaKm2 = 180.0, maxTiles = 3600),
            trails = trails,
            province = province,
            elevationM = elevationM,
            sizeMb = sizeMb,
        ),
    )

    companion object {
        const val ASSET_PATH = "catalog/gpx_catalog.json"
        private val CATALOG_DATE: Instant = Instant.parse("2026-10-01T00:00:00Z")
        private const val VERIFIED_BY = "Tim Pemetaan Hiqeo"
        private const val PAD_DEG = 0.008
        private val json = Json { ignoreUnknownKeys = true }

        fun parse(raw: String) = GpxCatalog(json.decodeFromString<GpxCatalogFile>(raw).trails)
    }
}
