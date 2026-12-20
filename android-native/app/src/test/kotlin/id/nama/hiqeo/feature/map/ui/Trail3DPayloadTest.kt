package id.nama.hiqeo.feature.map.ui

import android.net.Uri
import id.nama.hiqeo.feature.trails.domain.TrackRoute
import id.nama.hiqeo.feature.trails.domain.TrackRoutePoint
import id.nama.hiqeo.feature.trails.domain.TrackWaypoint
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class Trail3DPayloadTest {
    private val route = TrackRoute.fromSegments(
        "t", "Jalur",
        listOf(
            listOf(TrackRoutePoint(-7.0, 107.0, 1000.0), TrackRoutePoint(-7.001, 107.001, 1100.0)),
            listOf(TrackRoutePoint(-7.02, 107.02, 1500.0), TrackRoutePoint(-7.021, 107.021, 1600.0)),
        ),
        waypoints = listOf(
            TrackWaypoint("Pos Bawah", -7.0, 107.0),
            TrackWaypoint("Pos 2", -7.01, 107.01),
            TrackWaypoint("Puncak Asli", -7.021, 107.021),
        ),
    )

    @Test
    fun multiSegmenDanNamaPos() {
        val payload = trailUpdatePayload(route, fitBounds = true)
        val coords = payload.getValue("trailCoords").jsonArray
        assertEquals(2, coords.size)
        assertTrue(coords[0].jsonArray[0] is JsonArray) // [[lon,lat],...] per segmen
        assertEquals("Pos Bawah", payload.getValue("basecampName").jsonPrimitive.content)
        assertEquals("Puncak Asli", payload.getValue("summitName").jsonPrimitive.content)
        assertEquals(1, payload.getValue("waypoints").jsonArray.size)
        assertEquals("107.0", payload.getValue("basecamp").jsonArray[0].jsonPrimitive.content)
    }

    @Test
    fun configAwalTanpaFitBounds() {
        val config = trailInitConfig(route, isDark = true, isSatellite = false)
        assertEquals("dark", config.getValue("theme").jsonPrimitive.content)
        assertFalse("fitBounds" in config)
        assertTrue("trailCoords" in config)
    }

    @Test
    fun navigasiHanyaAssetLokal() {
        assertTrue(isAllowedTrail3DNavigation(Uri.parse(TRAIL_3D_URL)))
        assertTrue(isAllowedTrail3DNavigation(Uri.parse("about:blank")))
        assertFalse(isAllowedTrail3DNavigation(Uri.parse("http://appassets.androidplatform.net/assets/maplibre/trail_3d_map.html")))
        assertFalse(isAllowedTrail3DNavigation(Uri.parse("https://evil.example/assets/maplibre/trail_3d_map.html")))
        assertFalse(isAllowedTrail3DNavigation(Uri.parse("file:///android_asset/maplibre/trail_3d_map.html")))
    }
}
