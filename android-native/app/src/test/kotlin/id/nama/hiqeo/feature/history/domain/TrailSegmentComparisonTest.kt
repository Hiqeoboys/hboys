package id.nama.hiqeo.feature.history.domain

import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionStatus
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import id.nama.hiqeo.feature.trails.domain.TrackWaypoint
import java.time.Instant
import kotlin.math.roundToLong
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

// Port kasus #18 dari app/test/unit/wave5_kartu_and_sport_science_test.dart.
class TrailSegmentComparisonTest {
    private fun realisticHikeTrack(startUtc: Instant, paceFactor: Double = 1.0): List<TrackPoint> {
        val stepLat = 0.00045
        val points = mutableListOf<TrackPoint>()
        var t = startUtc
        var lat = -6.75
        var alt = 2150.0
        points += TrackPoint(lat, 106.95, t, 4.0, alt)
        for (i in 1..48) {
            lat += stepLat
            alt += when {
                i <= 20 -> 16.0
                i <= 26 -> 0.4
                i <= 36 -> 14.0
                else -> -18.0
            }
            if (i == 24) {
                t = t.plusSeconds(180)
                points += TrackPoint(lat, 106.95, t, 4.0, alt)
                continue
            }
            val dtSec = (40.0 * paceFactor).roundToLong()
            t = t.plusSeconds(dtSec)
            points += TrackPoint(lat, 106.95, t, 4.0, alt)
        }
        return points
    }

    @Test
    fun mengelompokkanPosGpxMenghitungSelisihAntarSesiDanSorotanSatuSesi() {
        val tOlder = Instant.parse("2026-10-10T01:00:00Z")
        val ptsOlder = realisticHikeTrack(tOlder, paceFactor = 1.25)
        val sOlder = TrackingSession(
            id = "gede-old",
            startedAtUtc = tOlder,
            endedAtUtc = ptsOlder.last().timestampUtc,
            mountainName = "Gunung Gede",
            trailName = "Cibodas",
            trailId = "gede-cibodas",
            distanceM = 2400.0,
            movingSeconds = 2300,
            elevationGainM = 460.0,
            elevationLossM = 216.0,
            status = TrackingSessionStatus.Completed,
        )

        val tNew = Instant.parse("2026-11-10T01:00:00Z")
        val ptsNew = realisticHikeTrack(tNew, paceFactor = 0.9)
        val sNew = sOlder.copy(id = "gede-new", startedAtUtc = tNew, endedAtUtc = ptsNew.last().timestampUtc, movingSeconds = 1700)

        val tSingle = Instant.parse("2026-09-01T01:00:00Z")
        val ptsSingle = realisticHikeTrack(tSingle)
        val sSingle = TrackingSession(
            id = "merbabu-1",
            startedAtUtc = tSingle,
            endedAtUtc = ptsSingle.last().timestampUtc,
            mountainName = "Gunung Merbabu",
            trailName = "Selo",
            trailId = "merbabu-selo",
            distanceM = 2400.0,
            movingSeconds = 1900,
            elevationGainM = 460.0,
            elevationLossM = 216.0,
            status = TrackingSessionStatus.Completed,
        )

        val waypoints = listOf(
            TrackWaypoint("Pos 1 Panyangcangan", -6.75, 106.95, distanceFromStartM = 700.0),
            TrackWaypoint("Kandang Badak", -6.74, 106.95, distanceFromStartM = 1600.0),
            TrackWaypoint("Puncak", -6.73, 106.95, distanceFromStartM = 2400.0),
        )

        val groups = TrailSegmentComparisonBuilder.buildGroups(
            listOf(HikeSample(sOlder, ptsOlder), HikeSample(sNew, ptsNew), HikeSample(sSingle, ptsSingle)),
            waypointsByRouteKey = mapOf("trail:gede-cibodas" to waypoints),
        )

        assertEquals(2, groups.size)
        val gede = groups.first()
        assertTrue(gede.hasMultiSessionComparison)
        assertTrue(gede.usedWaypoints)
        assertEquals(
            listOf("Start – Pos 1 Panyangcangan", "Pos 1 Panyangcangan – Kandang Badak", "Kandang Badak – Puncak"),
            gede.segments.map { it.label },
        )
        assertNotNull(gede.totalDeltaSeconds)
        assertTrue(gede.totalDeltaSeconds!! < 0)
        gede.segments.forEach { seg ->
            assertTrue(seg.latest.distanceM > 0)
            assertTrue(seg.deltaSeconds!! < 0)
        }

        val merbabu = groups[1]
        assertFalse(merbabu.hasMultiSessionComparison)
        assertEquals(4, merbabu.segments.size)
        assertNotNull(merbabu.hardestSegmentIndex)
        assertNotNull(merbabu.mostStableSegmentIndex)

        val pair = TrailSegmentComparisonBuilder.comparePair(HikeSample(sNew, ptsNew), HikeSample(sOlder, ptsOlder), waypoints)
        assertEquals(gede.totalDeltaSeconds, pair.totalDeltaSeconds)
    }

    @Test
    fun sesiTanpaTitikJatuhKeEstimasiRingkasanDanRouteKeyKonsisten() {
        val s = TrackingSession(
            id = "no-pts",
            startedAtUtc = Instant.parse("2026-11-01T00:00:00Z"),
            endedAtUtc = Instant.parse("2026-11-01T02:00:00Z"),
            mountainName = "Gunung Prau",
            trailName = "Patak Banteng",
            distanceM = 4000.0,
            movingSeconds = 7200,
            elevationGainM = 800.0,
            elevationLossM = 400.0,
            status = TrackingSessionStatus.Completed,
        )
        assertEquals("route:gunung prau|patak banteng", TrailSegmentComparisonBuilder.routeKeyForSession(s))
        val group = TrailSegmentComparisonBuilder.buildGroups(listOf(HikeSample(s, emptyList()))).single()
        assertEquals(4, group.segments.size)
        assertTrue(group.segments.all { it.latest.isEstimatedFromSummary })
        assertEquals(4000.0, group.segments.sumOf { it.latest.distanceM }, 0.01)
    }
}
