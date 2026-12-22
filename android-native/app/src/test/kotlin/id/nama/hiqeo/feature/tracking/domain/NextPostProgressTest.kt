package id.nama.hiqeo.feature.tracking.domain

import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.feature.trails.domain.TrackRoute
import id.nama.hiqeo.feature.trails.domain.TrackRoutePoint
import id.nama.hiqeo.feature.trails.domain.TrackWaypoint
import org.junit.Assert.assertEquals
import org.junit.Test

class NextPostProgressTest {
    // Jalur lurus ke utara, sekitar 1,1 km per 0,01 derajat; Pos 1 dekat basecamp dan Pos 3 dekat puncak.
    private val points = (0..10).map { TrackRoutePoint(-7.0 + it * 0.01, 107.0, 1000.0 + it * 100) }
    private val total = TrackRoute.fromSegments("t", "Jalur", listOf(points)).totalDistanceM
    private val route = TrackRoute.fromSegments(
        "t", "Jalur", listOf(points),
        waypoints = listOf(
            TrackWaypoint("Pos 1", -6.98, 107.0, distanceFromStartM = total * 0.2),
            TrackWaypoint("Pos 3", -6.92, 107.0, distanceFromStartM = total * 0.8),
        ),
    )

    @Test
    fun naikMenujuPosTerdekatDiDepan() {
        assertEquals("Pos 1", computeNextPostProgress(route, LatLng(-6.99, 107.0), isDescentMode = false).nextPostName)
        assertEquals("Puncak", computeNextPostProgress(route, LatLng(-6.91, 107.0), isDescentMode = false).nextPostName)
    }

    @Test
    fun turunMembacaPosDariPuncakKeBasecamp() {
        val down = route.reversed()
        assertEquals("Pos 3", computeNextPostProgress(down, null, isDescentMode = true).nextPostName)
        assertEquals("Pos 3", computeNextPostProgress(down, LatLng(-6.91, 107.0), isDescentMode = true).nextPostName)
        assertEquals("Pos 1", computeNextPostProgress(down, LatLng(-6.95, 107.0), isDescentMode = true).nextPostName)
        assertEquals("Basecamp", computeNextPostProgress(down, LatLng(-6.99, 107.0), isDescentMode = true).nextPostName)
    }
}
