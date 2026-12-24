package id.nama.hiqeo.feature.history.domain

import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class RouteReplayTest {
    private val start: Instant = Instant.parse("2026-05-01T00:00:00Z")

    /** Titik pada [meters] ke utara; 111.195 m per derajat lintang. */
    private fun point(meters: Double, seconds: Long, altitude: Double? = null) = TrackPoint(-6.9 + meters / 111_195.0, 107.6, start.plusSeconds(seconds), 5.0, altitude)

    private fun session(distance: Double, moving: Int) = TrackingSession("s", start, distanceM = distance, movingSeconds = moving)

    @Test
    fun progressIsShareOfDistanceEvenWhenSamplingIsUneven() {
        // 10 titik rapat di 100 m pertama, lalu satu titik di 1.000 m.
        val points = (0..9).map { point(it * 100 / 9.0, it * 9L, 1000.0 + it * 10 / 9.0) } + point(1000.0, 140, 1100.0)
        val replay = RouteReplay(session(1000.0, 140), points)
        assertEquals(1060.0, replay.altitudeM(0.6f)!!, 0.5)
        assertEquals(600.0, replay.distanceM(0.6f), 0.1)
        assertEquals(1000.0, replay.altitudeM(0f)!!, 0.01)
        assertEquals(1100.0, replay.altitudeM(1f)!!, 0.01)
        assertEquals(10.0, replay.gradePercent(0.6f)!!, 0.5)
        assertEquals(72, replay.elevationProfile().size)
    }

    @Test
    fun movingTimeSkipsPausesAndEndsAtSessionTotal() {
        val points = listOf(point(0.0, 0), point(50.0, 50), point(50.0, 650), point(100.0, 700))
        val replay = RouteReplay(session(100.0, 100), points)
        assertEquals(50, replay.movingSeconds(0.5f))
        assertEquals(100, replay.movingSeconds(1f))
    }

    @Test
    fun climbFractionCountsOnlyTheUphillParts() {
        // Naik 30 m, turun 20 m, lalu naik 10 m.
        val replay = RouteReplay(session(300.0, 300), listOf(point(0.0, 0, 100.0), point(100.0, 100, 130.0), point(200.0, 200, 110.0), point(300.0, 300, 120.0)))
        assertEquals(0.0, replay.climbFraction(0f)!!, 1e-6)
        assertEquals(0.75, replay.climbFraction(0.5f)!!, 0.01)
        assertEquals(1.0, replay.climbFraction(1f)!!, 1e-6)
        assertNull(RouteReplay(session(100.0, 100), listOf(point(0.0, 0, 100.0), point(100.0, 100, 90.0))).climbFraction(0.5f))
    }

    @Test
    fun missingDataStaysEmptyInsteadOfZero() {
        val flat = RouteReplay(session(200.0, 100), listOf(point(0.0, 0), point(200.0, 60)))
        assertTrue(flat.isPlayable)
        assertFalse(flat.hasElevation)
        assertNull(flat.altitudeM(0.5f))
        assertNull(flat.climbFraction(0.5f))
        assertNull(flat.gradePercent(0.5f))
        assertNull(flat.maxGradePercent)
        assertTrue(flat.elevationProfile().isEmpty())

        for (points in listOf(emptyList(), listOf(point(0.0, 0, 900.0)), listOf(point(0.0, 0, 900.0), point(0.0, 5, 900.0)))) {
            val replay = RouteReplay(session(1500.0, 600), points)
            assertFalse(replay.isPlayable)
            assertNull(replay.altitudeM(0.5f))
            assertNull(replay.paceSecondsPerKm(0.5f))
            assertEquals(300, replay.movingSeconds(0.5f))
        }
    }

    @Test
    fun positionFollowsDistanceNotPointIndex() {
        val replay = RouteReplay(session(1000.0, 140), listOf(point(0.0, 0), point(50.0, 5), point(100.0, 9), point(1000.0, 140)))
        assertEquals(-6.9 + 550 / 111_195.0, replay.positionAt(0.55f)!!.lat, 1e-6)
        assertEquals(replay.path.first(), replay.positionAt(-1f))
        assertEquals(replay.path.last().lat, replay.positionAt(1f)!!.lat, 1e-9)
        assertNull(RouteReplay(session(1000.0, 140), listOf(point(0.0, 0))).positionAt(0.5f))
    }

    @Test
    fun segmentRangesFollowDistanceAndCloseAtOne() {
        val ranges = segmentRanges(listOf(100.0, 300.0, 600.0))
        assertEquals(listOf(0f, 0.1f, 0.4f), ranges.map { it.start })
        assertEquals(1f, ranges.last().endInclusive)
        assertTrue(segmentRanges(listOf(0.0, 0.0)).isEmpty())
        assertTrue(segmentRanges(emptyList()).isEmpty())
    }
}
