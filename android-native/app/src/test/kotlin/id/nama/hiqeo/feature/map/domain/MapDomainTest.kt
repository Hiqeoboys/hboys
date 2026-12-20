package id.nama.hiqeo.feature.map.domain

import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.feature.map.data.GpxCatalog
import java.io.File
import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

// Vektor dari map_package_test.dart (grup GeoBounds), route_buffer_geometry_test.dart dan
// gpx_remote_cache_geojson_size_anon_limit_test.dart (GeoJSON + estimasi ukuran).
class MapDomainTest {
    private val assets = File("src/main/assets")
    private val readAsset: (String) -> String? = { path -> File(assets, path).takeIf { it.exists() }?.readText() }
    private val catalog = GpxCatalog.parse(File(assets, GpxCatalog.ASSET_PATH).readText())

    @Test fun geoBoundsMenghitungLuasBolaUntukKotakKecil() {
        val bounds = GeoBounds(south = 0.0, west = 0.0, north = 0.01, east = 0.01)
        assertTrue(bounds.isValid)
        assertEquals(1.237, bounds.areaKm2, 0.01)
        assertEquals(0.005, bounds.center.lat, 1e-9)
        assertEquals(0.005, bounds.center.lon, 1e-9)
    }

    @Test fun geoBoundsMenolakBatasTerbalikDanLintasAntiMeridian() {
        assertFalse(GeoBounds(south = 1.0, west = 0.0, north = 0.0, east = 1.0).isValid)
        assertFalse(GeoBounds(south = 0.0, west = 170.0, north = 1.0, east = -170.0).isValid)
        assertFalse(GeoBounds(south = -90.0, west = 0.0, north = 0.0, east = 1.0).isValid)
    }

    @Test fun poligonGeoJsonMemakaiUrutanLonLatDanTertutup() {
        val ring = GeoBounds(south = -7.5, west = 110.4, north = -7.4, east = 110.5).ring()
        assertEquals(LatLng(-7.5, 110.4), ring.first())
        assertEquals(ring.first(), ring.last())
        assertTrue(RouteBufferGeometry.toGeoJson(listOf(ring)).startsWith("""{"type":"Polygon","coordinates":[[[110.4,-7.5],"""))
    }

    @Test fun bufferKosongMenghasilkanTanpaRing() {
        assertTrue(RouteBufferGeometry.computeBufferPolygon(emptyList()).isEmpty())
    }

    @Test fun bufferTitikTunggalMenghasilkanLingkaranTertutup() {
        val rings = RouteBufferGeometry.computeBufferPolygon(listOf(listOf(LatLng(-6.915, 108.370))), 1500.0)
        assertEquals(1, rings.size)
        assertEquals(13, rings.first().size) // 12 sisi + titik penutup
        assertEquals(rings.first().first(), rings.first().last())
    }

    @Test fun bufferPolylineMenghasilkanPoligonTertutup() {
        val route = listOf(LatLng(-6.915, 108.370), LatLng(-6.910, 108.380), LatLng(-6.905, 108.390))
        val rings = RouteBufferGeometry.computeBufferPolygon(listOf(route), 1500.0)
        assertEquals(1, rings.size)
        assertTrue(rings.first().size > route.size * 2)
        assertEquals(rings.first().first(), rings.first().last())
    }

    @Test fun bufferMultiRouteMenghasilkanMultiPolygon() {
        val rings = RouteBufferGeometry.computeBufferPolygon(
            listOf(
                listOf(LatLng(-6.915, 108.370), LatLng(-6.910, 108.380)),
                listOf(LatLng(-6.890, 108.410), LatLng(-6.880, 108.420)),
            ),
            1500.0,
        )
        assertEquals(2, rings.size)
        assertTrue(RouteBufferGeometry.toGeoJson(rings).startsWith("""{"type":"MultiPolygon""""))
    }

    @Test fun bufferedBoundsMelebarSimetrisDanMelingkupiTitik() {
        val points = listOf(LatLng(-6.915487, 108.370458), LatLng(-6.904885, 108.399639))
        val b = RouteBufferGeometry.computeBufferedBounds(points, 1500.0)
        assertTrue(b.south < -6.915487 && b.north > -6.904885 && b.west < 108.370458 && b.east > 108.399639)
        points.forEach { assertTrue(b.contains(it)) }
    }

    @Test fun seluruh37GeoJsonTerpetakanDanValid() {
        val mapped = catalog.entries.mapNotNull { it.geojson }
        assertEquals(37, mapped.size)
        mapped.forEach { file ->
            val raw = readAsset("geojson/$file") ?: error("GeoJSON hilang: $file")
            assertTrue("Poligon tidak valid: $file", TrailGeoJsonRegistry.parseGeoJsonPolygonRings(raw).isNotEmpty())
        }
    }

    @Test fun paketMemakaiGeoJsonResmi() {
        val packs = catalog.buildPacks(readAsset)
        assertEquals(31, packs.size)
        assertEquals(packs.map { it.name }.sorted(), packs.map { it.name })
        fun geometry(id: String) = catalog.geometryFor(packs.first { it.id == id }, null, readAsset)

        assertTrue(geometry("gede").matchedGeoJsonPaths.contains("geojson/gede via putri.geojson"))
        assertTrue(geometry("agung").usesGeoJson)
        assertTrue(
            geometry("merbabu").matchedGeoJsonPaths.containsAll(
                listOf("geojson/merbabu via selo.geojson", "geojson/merbabu via suwanting.geojson", "geojson/merbabu via thekelan.geojson"),
            ),
        )
        // Nama berkas GeoJSON berbeda dari trail_id tetap tersambung.
        mapOf(
            "argopuro" to "geojson/argopuro via baderan.geojson",
            "semeru" to "geojson/semeru via ranu pane.geojson",
            "talang" to "geojson/talang via batumbuk.geojson",
        ).forEach { (id, path) -> assertTrue(id, geometry(id).matchedGeoJsonPaths.contains(path)) }
    }

    @Test fun jalurTanpaGeoJsonMemakaiKoridorDanEstimasiUkuranMasukAkal() {
        val synthetic = MountainPack(
            id = "synthetic_no_geojson", name = "Gunung Uji Fallback", province = "Jawa Timur",
            elevationM = 2500, trailCount = 1, sizeMb = 10,
            pack = MountainMapPackage(
                id = "synthetic_no_geojson", name = "Gunung Uji Fallback", version = 1,
                dataDateUtc = Instant.parse("2026-01-01T00:00:00Z"), verified = false,
                offline = OfflineConfig(GeoBounds(-8.0, 112.0, -7.95, 112.05), 10, 15, 50.0, 2000),
                trails = listOf(
                    MapTrail("synthetic_trail_only", "Via Uji", "synthetic", false, listOf(LatLng(-7.99, 112.01), LatLng(-7.97, 112.03))),
                ),
            ),
        )
        assertFalse(catalog.geometryFor(synthetic, null, readAsset).usesGeoJson)

        val agung = catalog.buildPacks(readAsset).first { it.id == "agung" }
        val estimate = OfflineMapSizeEstimator.estimateForGeometry(catalog.geometryFor(agung, null, readAsset))
        assertTrue(estimate.vector2dTiles > 0 && estimate.satelliteTiles > 0 && estimate.dem3dTiles > 0)
        assertTrue(estimate.sizeMb >= 5)
        // Satelit dan DEM berhenti di z14, outdoors sampai z15.
        assertTrue(estimate.vector2dTiles > estimate.satelliteTiles)
        assertEquals(14, OfflineMapSizeEstimator.satelliteMaxZoomFor(15))
        assertEquals(10, OfflineMapSizeEstimator.terrainDemMaxZoomFor(8))
    }

    @Test fun formatElevasiPemisahTitik() {
        assertEquals("3.142", MountainPack.formatGrouped(3142))
        assertEquals("950", MountainPack.formatGrouped(950))
    }
}
