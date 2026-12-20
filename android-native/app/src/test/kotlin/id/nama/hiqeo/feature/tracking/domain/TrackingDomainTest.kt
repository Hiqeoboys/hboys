package id.nama.hiqeo.feature.tracking.domain

import id.nama.hiqeo.core.power.PowerProfileManager
import id.nama.hiqeo.core.power.gpsIntervalFor
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import id.nama.hiqeo.feature.trails.domain.TrackRoute
import id.nama.hiqeo.feature.trails.domain.TrackRoutePoint
import id.nama.hiqeo.feature.trails.domain.parseGpxXmlString
import id.nama.hiqeo.ui.glass.PowerProfile
import java.io.File
import java.time.Instant
import kotlin.time.Duration.Companion.seconds
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test

class TrackingDomainTest {
    private val t0 = Instant.parse("2026-12-10T06:00:00Z")

    // Vektor dari app/test/unit/session_distance_validator_test.dart.
    @Test
    fun batasJarakSesi() {
        assertFalse(isValidSessionDistance(TrackingSession.ACTIVITY_HIKING, 999.0))
        assertFalse(isValidSessionDistance(TrackingSession.ACTIVITY_HIKING, 1000.0))
        assertTrue(isValidSessionDistance(TrackingSession.ACTIVITY_HIKING, 1001.0))
        assertFalse(isValidSessionDistance(TrackingSession.ACTIVITY_JOGGING, 499.0))
        assertTrue(isValidSessionDistance(TrackingSession.ACTIVITY_JOGGING, 500.0))
        assertTrue(isValidSessionDistance(TrackingSession.ACTIVITY_JOGGING, 501.0))
        assertFalse(isValidSessionDistance(TrackingSession.ACTIVITY_HIKING, Double.NaN))
        val message = shortSessionConfirmMessage(TrackingSession.ACTIVITY_HIKING, 640.0)
        assertTrue(message, message.contains("640 m"))
        assertTrue(message, message.contains("tidak akan disimpan ke riwayat"))
    }

    @Test
    fun eligibilityBatasJarakMinimum() {
        val route = TrackRoute.fromPoints(
            id = "short-hill",
            name = "Bukit Pendek",
            points = listOf(TrackRoutePoint(-6.8, 107.6, 1000.0), TrackRoutePoint(-6.791, 107.6, 1120.0)),
        )
        val pts = listOf(
            TrackPoint(lat = -6.8, lon = 107.6, timestampUtc = t0, accuracyM = 5.0),
            TrackPoint(lat = -6.791, lon = 107.6, timestampUtc = t0.plusSeconds(1200), accuracyM = 5.0),
        )
        val atBoundary = evaluateLeaderboardEligibility(route, pts, 1000.0)
        assertFalse(atBoundary.isEligible)
        assertFalse(atBoundary.minimumDistanceSatisfied)
        val above = evaluateLeaderboardEligibility(route, pts, 1001.0)
        assertTrue(above.isEligible)
        assertTrue(above.minimumDistanceSatisfied)
    }

    // Vektor dari app/test/unit/batch1_leaderboard_eligibility_test.dart (GPX nyata di data_pipeline bila ada).
    @Test
    fun toleransiDanEligibilityGpxNyata() {
        val dir = File("../../data_pipeline/gpx")
        assumeTrue(dir.isDirectory)
        fun load(name: String) = parseGpxXmlString(File(dir, name).readText(), id = name)
        val manglayang = load("MANGLAYANG VIA BATU KUDA.gpx")
        val merbabu = load("MERBABU VIA SUWANTING.gpx")
        val argopuro = load("ARGOPURO VIA BADERAN - BERMI.gpx")

        computeLeaderboardTolerance(1200.0).let {
            assertEquals(150.0, it.startToleranceM, 0.0)
            assertEquals(100.0, it.summitToleranceM, 0.0)
        }
        computeLeaderboardTolerance(manglayang.totalDistanceM).let {
            assertTrue(it.startToleranceM in 150.0..999.99)
            assertTrue(it.summitToleranceM <= 350.0)
        }
        computeLeaderboardTolerance(merbabu.totalDistanceM).let {
            assertTrue(it.startToleranceM in 150.0..1000.0)
            assertTrue(it.summitToleranceM in 100.0..350.0)
        }
        assertTrue(argopuro.totalDistanceM > 10_000.0)
        computeLeaderboardTolerance(argopuro.totalDistanceM).let {
            assertEquals(1000.0, it.startToleranceM, 0.0)
            assertEquals(350.0, it.summitToleranceM, 0.0)
        }

        fun track(route: TrackRoute, end: Int = route.points.lastIndex, latShift: Double = 0.0) =
            (0..minOf(end, route.points.lastIndex)).map { i ->
                val p = route.points[i]
                TrackPoint(lat = p.lat + if (i == 0) latShift else 0.0, lon = p.lon, altitudeM = p.ele, accuracyM = 8.0, speedMps = 1.1, timestampUtc = t0.plusSeconds(i * 10L))
            }

        val valid = track(merbabu)
        evaluateLeaderboardEligibility(merbabu, valid, merbabu.totalDistanceM).let {
            assertTrue(it.isEligible && it.startedNearTrailhead && it.reachedFinalSummit && it.minimumDistanceSatisfied)
        }
        evaluateLeaderboardEligibility(manglayang, track(manglayang, latShift = 0.02), manglayang.totalDistanceM).let {
            assertFalse(it.isEligible)
            assertFalse(it.startedNearTrailhead)
        }
        val halfEnd = Math.round(manglayang.points.size * 0.45).toInt()
        evaluateLeaderboardEligibility(manglayang, track(manglayang, end = halfEnd), manglayang.totalDistanceM * 0.45).let {
            assertFalse(it.isEligible)
            assertTrue(it.startedNearTrailhead)
            assertFalse(it.reachedFinalSummit)
        }
        evaluateLeaderboardEligibility(manglayang, listOf(valid.first(), valid.last()), 80.0).let {
            assertFalse(it.isEligible)
            assertFalse(it.minimumDistanceSatisfied)
        }
    }

    @Test
    fun stepTallyMengabaikanLangkahSaatJeda() {
        val t = StepTally()
        t.onRaw(10_000)
        t.onRaw(10_120)
        assertEquals(120, t.sessionSteps)
        t.pause()
        t.onRaw(10_300)
        assertEquals(120, t.sessionSteps)
        t.resume()
        t.onRaw(10_350)
        assertEquals(170, t.sessionSteps)
    }

    @Test
    fun profilDayaHisteresis() {
        val m = PowerProfileManager()
        assertEquals(PowerProfile.Normal, m.update(41))
        assertEquals(PowerProfile.Saver, m.update(39))
        assertEquals(PowerProfile.Saver, m.update(42))
        assertEquals(PowerProfile.Normal, m.update(43))
        assertEquals(PowerProfile.Critical, m.update(19))
        assertEquals(PowerProfile.Critical, m.update(22))
        assertEquals(PowerProfile.Saver, m.update(23))
        assertEquals(PowerProfile.Normal, m.update(5, charging = true))
        assertEquals(5.seconds, gpsIntervalFor(PowerProfile.Critical))
        assertEquals(1.seconds, gpsIntervalFor(PowerProfile.Saver))
    }

    @Test
    fun notifikasiDanFormat() {
        assertEquals("01:02:03", formatTimer(3723))
        assertEquals("1.2", formatDistanceValue(1234.0).replace(',', '.'))
        val n = buildTrackingNotificationContent(
            activityType = TrackingSession.ACTIVITY_JOGGING,
            status = null,
            movingSeconds = 65,
            progress = null,
            isDescentMode = false,
            isPaused = true,
            mountainName = null,
            trailName = null,
        )
        assertTrue(n.title.isNotBlank())
    }
}
