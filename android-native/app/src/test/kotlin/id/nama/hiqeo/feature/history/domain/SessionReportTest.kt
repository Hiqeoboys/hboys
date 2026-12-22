package id.nama.hiqeo.feature.history.domain

import id.nama.hiqeo.feature.tracking.TRACK_T0
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.pointAt
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SessionReportTest {
    private fun session(distance: Double, moving: Int, gain: Double = 0.0, loss: Double = 0.0, type: String = TrackingSession.ACTIVITY_HIKING, wall: Long = moving.toLong()) =
        TrackingSession("s", TRACK_T0, TRACK_T0.plusSeconds(wall), distanceM = distance, movingSeconds = moving, elevationGainM = gain, elevationLossM = loss, activityType = type)

    @Test
    fun terrainSplitsTimeByGradeAndStops() {
        val points = mutableListOf(TrackPoint(-6.9, 107.6, TRACK_T0, 5.0, 1000.0))
        fun walk(climb: Double, seconds: Long = 10) = points.last().let { points += it.copy(lat = it.lat + 10 / 111_195.0, timestampUtc = it.timestampUtc.plusSeconds(seconds), altitudeM = it.altitudeM!! + climb) }
        repeat(6) { walk(1.0) }
        repeat(3) { walk(0.0) }
        repeat(4) { walk(-1.0) }
        walk(0.0, seconds = 120)
        val terrain = SessionReport.from(session(140.0, 130, wall = 300), points).terrain
        assertEquals(TerrainSeconds(uphill = 60, flat = 30, downhill = 40, stopped = 170, estimated = false), terrain)
        assertEquals(300, terrain.total)
    }

    @Test
    fun terrainFallsBackToSummaryWithoutPoints() {
        val terrain = SessionReport.from(session(1000.0, 1000, gain = 100.0, loss = 100.0, wall = 1500), emptyList()).terrain
        assertTrue(terrain.estimated)
        assertEquals(TerrainSeconds(320, 400, 280, 500, true), terrain)
    }

    @Test
    fun splitsCutEveryKilometerAndGapIsFasterOnClimbs() {
        // 1,2 m/detik selama 2.100 detik = 2,52 km, menanjak terus 16,7%.
        val points = (0L..2100L step 5).map { pointAt(it) }
        val report = SessionReport.from(session(2520.0, 2100, gain = 420.0), points).splits
        assertEquals(listOf("KM 1", "KM 2", "0,5 km"), report.splits.map { it.label })
        assertEquals(833.3, report.splits[0].pace, 1.0)
        assertEquals(166.7, report.splits[0].gainM, 1.0)
        assertTrue(report.splits.all { it.gap < it.pace })
        assertNotNull(report.averageGap)
        assertEquals("Ritme Grade-Adjusted Pace (GAP) cukup stabil di sepanjang 3 split.", report.note)
    }

    @Test
    fun splitsStayEmptyForVeryShortTracks() {
        val report = SessionReport.from(session(120.0, 100), (0L..100L step 5).map { pointAt(it) }).splits
        assertTrue(report.splits.isEmpty())
        assertNull(report.averageGap)
    }

    @Test
    fun recoveryRoundsFluidAndPicksNoteBySessionLoad() {
        val easy = SessionReport.from(session(2520.0, 2100), (0L..2100L step 5).map { pointAt(it) }).recovery
        assertTrue(easy.kcal > 100)
        assertEquals(0, easy.fluidMl % 50)
        assertTrue(easy.note.startsWith("Sesi kategori ringan"))
        val steep = SessionReport.from(session(9000.0, 14_000, gain = 200.0, loss = 800.0), emptyList()).recovery
        assertTrue(steep.kcal > 0)
        assertTrue(steep.note.startsWith("Turunan panjang (800 m)"))
        assertEquals(250, SessionReport.from(session(0.0, 0), emptyList()).recovery.fluidMl)
    }
}
