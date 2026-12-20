package id.nama.hiqeo.feature.trails.domain

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test

// Vektor dari gpx_route_and_simulation_test.dart dan gpx_anti_straight_line_test.dart.
class GpxTrailParserTest {
    @Test
    fun jarakHaversine() {
        val pts = listOf(
            TrackRoutePoint(-6.9, 108.4, 1400.0),
            TrackRoutePoint(-6.89, 108.4, 1500.0),
            TrackRoutePoint(-6.88, 108.4, 1600.0),
        )
        assertEquals(2223.9, computeHaversineDistanceM(pts), 5.0)
    }

    @Test
    fun tanjakanBernoiseTidakMembengkak() {
        val ele = (0..100).map { 1500.0 + it + if (it % 2 == 0) 1.4 else -1.4 }
        val stats = computeElevationStats(ele, thresholdM = 2.5, smoothingWindow = 5)
        assertTrue(stats.gainM in 95.0..103.0)
        assertTrue(stats.lossM < 3.0)
        assertEquals(1501.4, stats.minElevationM!!, 2.0)
        assertEquals(1601.4, stats.maxElevationM!!, 2.0)
    }

    @Test
    fun tanpaElevasiMultiSegmenDanRte() {
        val trk = parseGpxXmlString(
            """<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1"><trk><name>Jalur Multi Segmen</name>
<trkseg><trkpt lat="-6.9100" lon="108.4100"></trkpt><trkpt lat="-6.9050" lon="108.4100"></trkpt></trkseg>
<trkseg><trkpt lat="-6.9000" lon="108.4100"></trkpt></trkseg></trk></gpx>""",
        )
        assertEquals("Jalur Multi Segmen", trk.name)
        assertEquals(3, trk.points.size)
        // Dart mengharap > 1000 m, padahal fromSegments-nya sendiri tidak menghitung lompatan antarsegmen: 556 m.
        assertEquals(556.0, trk.totalDistanceM, 5.0)
        assertEquals(0.0, trk.totalElevationGainM, 0.0)
        assertNull(trk.minElevationM)
        assertNull(trk.maxElevationM)

        val rte = parseGpxXmlString(
            """<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1"><rte><name>Rute Alternatif</name>
<rtept lat="-6.9100" lon="108.4100"><ele>1200</ele></rtept>
<rtept lat="-6.9000" lon="108.4100"><ele>1350</ele></rtept></rte></gpx>""",
        )
        assertEquals("Rute Alternatif", rte.name)
        assertEquals(2, rte.points.size)
        assertEquals(1200.0, rte.minElevationM!!, 0.0)
        assertEquals(1350.0, rte.maxElevationM!!, 0.0)
    }

    @Test
    fun multiTrksegTidakDisambung() {
        val route = parseGpxXmlString(
            """<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="test" xmlns="http://www.topografix.com/GPX/1/1"><trk><name>Multi Seg</name>
<trkseg><trkpt lat="-7.0000" lon="107.0000"><ele>1000</ele></trkpt><trkpt lat="-7.0005" lon="107.0005"><ele>1050</ele></trkpt></trkseg>
<trkseg><trkpt lat="-7.0200" lon="107.0200"><ele>1500</ele></trkpt><trkpt lat="-7.0205" lon="107.0205"><ele>1550</ele></trkpt></trkseg>
</trk></gpx>""",
            id = "multi_seg",
        )
        assertEquals(2, route.segments.size)
        assertTrue(route.totalDistanceM < 400)
        assertEquals(100.0, route.totalElevationGainM, 30.0)
    }

    @Test
    fun wptSajaBukanGarisDanPosDiurutkan() {
        val route = parseGpxXmlString(
            """<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" xmlns="http://www.topografix.com/GPX/1/1">
<wpt lat="-7.000" lon="107.000"><ele>1000</ele><name>Pos 1</name></wpt>
<wpt lat="-7.020" lon="107.020"><ele>2000</ele><name>Puncak</name></wpt></gpx>""",
            id = "wpt_only",
        )
        assertTrue(route.points.isEmpty())
        assertEquals(2, route.waypoints.size)
        assertEquals(2000.0, route.maxElevationM!!, 0.0)
    }

    @Test
    fun rteDenganGpxxRpt() {
        val route = parseGpxXmlString(
            """<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" xmlns="http://www.topografix.com/GPX/1/1" xmlns:gpxx="http://www.garmin.com/xmlschemas/GpxExtensions/v3">
<rte><name>Kurva Lama</name>
<rtept lat="-7.7546" lon="112.5485"><ele>2000</ele><extensions><gpxx:RoutePointExtension>
<gpxx:rpt lat="-7.7540" lon="112.5495"/><gpxx:rpt lat="-7.7535" lon="112.5505"/>
</gpxx:RoutePointExtension></extensions></rtept>
<rtept lat="-7.7530" lon="112.5515"><ele>2100</ele></rtept></rte></gpx>""",
            id = "rte_ext",
        )
        assertEquals(4, route.points.size)
        assertEquals(1, route.segments.size)
    }

    @Test
    fun doctypeDanEntitasDitolak() {
        val xxe = """<?xml version="1.0"?><!DOCTYPE gpx [<!ENTITY x SYSTEM "file:///etc/passwd">]><gpx><trk><name>&x;</name></trk></gpx>"""
        assertThrows(GpxFormatException::class.java) { parseGpxXmlString(xxe) }
        assertThrows(GpxFormatException::class.java) { parseGpxXmlString("<gpx><trk>") }
    }

    @Test
    fun douglasPeuckerKolinear() {
        // tes.gpx yang dipakai tes Dart tidak ada di repo; cukup uji titik kolinear + sudut.
        val line = (0..10).map { TrackRoutePoint(-6.9 + it * 0.0001, 108.4) } + TrackRoutePoint(-6.899, 108.401)
        val simplified = simplifyDouglasPeucker(line, 5.0)
        assertEquals(listOf(line.first(), line[10], line.last()), simplified)
    }

    @Test
    fun seluruhGpxDataPipelineValid() {
        val files = File("../../data_pipeline/gpx").listFiles { f -> f.extension == "gpx" }
        assumeTrue(files != null && files.isNotEmpty())
        assertTrue(files!!.size >= 35)
        for (f in files) {
            val route = parseGpxXmlString(f.readText(), id = f.nameWithoutExtension)
            assertTrue("${f.name} kurang titik", route.points.size >= 2)
            assertTrue("${f.name} di luar Indonesia", route.points.all { it.lat in -11.5..6.5 && it.lon in 94.5..141.5 })
        }
    }

    @Test
    fun naismithDanNamaPos() {
        assertEquals(Pair(30, 20), estimateTrailDurationsNaismith(0.0, 0.0))
        val (up, down) = estimateTrailDurationsNaismith(10_000.0, 1200.0)
        assertEquals(240, up)
        assertEquals(156, down)
    }
}
