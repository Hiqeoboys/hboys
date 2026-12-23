package id.nama.hiqeo.feature.map.ui

import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.feature.trails.domain.GuidanceState
import id.nama.hiqeo.feature.trails.domain.TrackRoute
import id.nama.hiqeo.feature.trails.domain.TrackRoutePoint
import id.nama.hiqeo.feature.trails.domain.TrackWaypoint
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class TrailMapLogicTest {
    private val points = listOf(TrackRoutePoint(-7.0, 107.0, 1000.0), TrackRoutePoint(-7.01, 107.01, 1500.0), TrackRoutePoint(-7.02, 107.02, 2000.0))

    private fun route(points: List<TrackRoutePoint>, vararg waypoints: TrackWaypoint) = TrackRoute.fromSegments("t", "Jalur", listOf(points), waypoints = waypoints.toList())

    @Test
    fun awalDanPuncakMemakaiNamaGpxTanpaDigambarDuaKali() {
        val items = waypointItems(
            route(points, TrackWaypoint("Basecamp Cibodas", -7.0, 107.0), TrackWaypoint("Pos 1", -7.01, 107.01), TrackWaypoint("Puncak Gede", -7.02, 107.02)),
        )
        assertEquals(listOf("Basecamp Cibodas", "Pos 1", "Puncak Gede"), items.map { it.name })
        assertEquals(listOf(WaypointKind.Basecamp, WaypointKind.Post, WaypointKind.Summit), items.map { it.kind })
        assertEquals("1.000 mdpl", items.first().detail)
    }

    @Test
    fun ujungJalurTerpisahBilaMelewatiPuncak() {
        val items = waypointItems(route(points + TrackRoutePoint(-7.03, 107.03, 1200.0)))
        assertEquals(listOf("Basecamp", "Puncak", "Akhir Jalur"), items.map { it.name })
        assertEquals(LatLng(-7.02, 107.02), items[1].position)
    }

    @Test
    fun ketukanMemilihTitikTerdekatDalamRadius() {
        val pixels = listOf(0.0 to 0.0, 50.0 to 0.0)
        assertEquals(1, nearestWithin(pixels, 40.0, 0.0, 38.0))
        assertNull(nearestWithin(pixels, 200.0, 0.0, 38.0))
    }

    @Test
    fun arahDanJarak() {
        assertEquals("BL", cardinalShort(330.0))
        assertEquals("Utara", cardinalName(359.0))
        assertEquals("Lurus", turnLabel(5.0, 355.0))
        assertEquals("Belok kanan 20°", turnLabel(10.0, 350.0))
        assertEquals("Belok kiri 90°", turnLabel(270.0, 0.0))
        assertEquals("Putar balik", turnLabel(180.0, 0.0))
        assertEquals("850 m", formatDistance(850.0))
        assertEquals("1,2 km", formatDistance(1200.0))
        assertEquals("120 m · Belok kanan 90°", guidanceSummary(GuidanceState.StraightLine(90.0, 120.0, 0.0, LatLng(0.0, 0.0)), 0.0))
        assertEquals("120 m · Timur", guidanceSummary(GuidanceState.StraightLine(90.0, 120.0, 0.0, LatLng(0.0, 0.0)), null))
    }

    @Test
    fun petaGagalDimuatDijelaskanSesuaiSebabnya() {
        fun issue(style: Boolean = false, tiles: Boolean = false, online: Boolean = false, saved: Boolean = false) = mapIssue(style, tiles, online, saved)
        assertNull(issue())
        assertEquals(MapIssue.NotSaved, issue(style = true))
        assertEquals(MapIssue.NotSaved, issue(tiles = true))
        assertEquals(MapIssue.LoadFailed, issue(style = true, online = true))
        assertEquals(MapIssue.LoadFailed, issue(style = true, saved = true))
        // Ubin di luar paket offline, atau ubin yang masih diulang Mapbox saat online, tidak mengganggu pengguna.
        assertNull(issue(tiles = true, saved = true))
        assertNull(issue(tiles = true, online = true))
    }
}
