package id.nama.hiqeo.feature.trails.domain

import id.nama.hiqeo.core.geo.LatLng
import java.time.Duration
import java.time.Instant
import kotlin.math.abs
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

// Vektor dari recovery_guidance_test.dart (termasuk grup HeadingProvider).
class RecoveryGuidanceEngineTest {
    private val northSouth = TrackRoute.fromPoints(
        id = "ns-route",
        name = "Jalur Acuan Utara-Selatan",
        points = listOf(
            TrackRoutePoint(-6.91, 108.4, 1500.0),
            TrackRoutePoint(-6.905, 108.4, 1550.0),
            TrackRoutePoint(-6.9, 108.4, 1600.0),
            TrackRoutePoint(-6.89, 108.4, 1700.0),
        ),
    )
    private val t0 = Instant.parse("2026-11-09T10:00:00Z")

    private fun pt(lat: Double, lon: Double, time: Instant, acc: Double = 8.0, speed: Double? = null, heading: Double? = null) =
        TrackPoint(lat, lon, time, acc, speedMps = speed, heading = heading)

    private inline fun <reified T> GuidanceState.req(): T {
        assertTrue("state $this bukan ${T::class.simpleName}", this is T)
        return this as T
    }

    @Test
    fun noiseTidakKeluarJalurDanDwellLimaDetik() {
        val engine = RecoveryGuidanceEngine(GuidanceConfig(offRouteMinM = 40.0, offRouteDwell = Duration.ofSeconds(5))).apply { setRoute(northSouth) }
        var t = t0
        val on = pt(-6.905, 108.4, t)
        assertEquals(0.0, engine.update(on, listOf(on)).req<GuidanceState.OnRoute>().distanceToRouteM, 0.1)
        t = t.plusSeconds(1)
        val n10 = pt(-6.905, 108.40009, t)
        assertTrue(engine.update(n10, listOf(on, n10)).req<GuidanceState.OnRoute>().distanceToRouteM in 9.0..11.0)
        t = t.plusSeconds(1)
        val n20 = pt(-6.905, 108.40018, t)
        assertTrue(engine.update(n20, listOf(on, n20)).req<GuidanceState.OnRoute>().distanceToRouteM in 18.0..22.0)
        t = t.plusSeconds(1)
        val off1 = pt(-6.905, 108.40054, t)
        engine.update(off1, listOf(on, off1)).req<GuidanceState.OnRoute>()
        t = t.plusSeconds(3)
        val off2 = pt(-6.905, 108.40054, t)
        engine.update(off2, listOf(on, off2)).req<GuidanceState.OnRoute>()
        t = t.plusMillis(2500)
        val off3 = pt(-6.905, 108.40054, t)
        assertTrue(engine.update(off3, listOf(on, off3)).req<GuidanceState.FollowingTrail>().offRouteM in 58.0..62.0)
    }

    @Test
    fun kembaliKeJalurSetelahDwellTigaDetik() {
        val engine = RecoveryGuidanceEngine(
            GuidanceConfig(offRouteMinM = 40.0, offRouteDwell = Duration.ofSeconds(1), returnToleranceM = 20.0, returnDwell = Duration.ofSeconds(3)),
        ).apply { setRoute(northSouth) }
        var t = t0
        val start = pt(-6.905, 108.4, t)
        engine.update(start, listOf(start))
        t = t.plusSeconds(2)
        val off1 = pt(-6.905, 108.40054, t)
        engine.update(off1, listOf(start, off1))
        t = t.plusMillis(1100)
        val off2 = pt(-6.905, 108.40054, t)
        engine.update(off2, listOf(start, off1, off2)).req<GuidanceState.FollowingTrail>()
        t = t.plusSeconds(1)
        val near1 = pt(-6.905, 108.400135, t)
        engine.update(near1, listOf(start, near1)).req<GuidanceState.FollowingTrail>()
        t = t.plusSeconds(2)
        val near2 = pt(-6.905, 108.400135, t)
        engine.update(near2, listOf(start, near2)).req<GuidanceState.FollowingTrail>()
        t = t.plusMillis(1100)
        val near3 = pt(-6.905, 108.400135, t)
        engine.update(near3, listOf(start, near3)).req<GuidanceState.Returned>()
        t = t.plusSeconds(1)
        val back = pt(-6.905, 108.4, t)
        engine.update(back, listOf(start, back)).req<GuidanceState.OnRoute>()
    }

    @Test
    fun anchorTitikTerbaruDalamAmbang() {
        val engine = RecoveryGuidanceEngine(GuidanceConfig(offRouteMinM = 40.0, offRouteDwell = Duration.ZERO)).apply { setRoute(northSouth) }
        val p0 = pt(-6.908, 108.4, t0)
        val p1 = pt(-6.906, 108.400135, t0.plusSeconds(10))
        val p2 = pt(-6.905, 108.40027, t0.plusSeconds(20))
        val p3 = pt(-6.905, 108.40054, t0.plusSeconds(30))
        val p4 = pt(-6.905, 108.4009, t0.plusSeconds(40))
        val anchor = engine.update(p4, listOf(p0, p1, p2, p3, p4), nowUtc = p4.timestampUtc)
            .req<GuidanceState.FollowingTrail>().guidePath.last()
        assertEquals(p2.lat, anchor.lat, 1e-5)
        assertEquals(p2.lon, anchor.lon, 1e-5)
    }

    @Test
    fun bearingEmpatArahKardinal() {
        val engine = RecoveryGuidanceEngine(GuidanceConfig(offRouteMinM = 40.0, offRouteDwell = Duration.ZERO, lookaheadM = 30.0))
        val cLat = -6.9
        val cLon = 108.4
        fun check(anchor: LatLng, expected: Double) {
            val dLat = anchor.lat - cLat
            val dLon = anchor.lon - cLon
            engine.setRoute(
                TrackRoute.fromPoints(
                    "dir-route", "Rute Arah",
                    listOf(
                        TrackRoutePoint(anchor.lat - dLon * 0.5, anchor.lon + dLat * 0.5),
                        TrackRoutePoint(anchor.lat + dLon * 0.5, anchor.lon - dLat * 0.5),
                    ),
                ),
            )
            val user = pt(cLat, cLon, t0)
            val pAnchor = pt(anchor.lat, anchor.lon, t0.minusSeconds(10))
            val bearing = engine.update(user, listOf(pAnchor, user), nowUtc = t0).req<GuidanceState.FollowingTrail>().bearingDeg
            assertTrue("bearing $bearing, harap $expected", abs(((bearing - expected + 540) % 360) - 180) < 3.0)
        }
        check(LatLng(-6.8993, 108.4), 0.0)
        check(LatLng(-6.9, 108.4007), 90.0)
        check(LatLng(-6.9007, 108.4), 180.0)
        check(LatLng(-6.9, 108.3993), 270.0)
    }

    @Test
    fun jejakBerkelokLTidakDipotongDiagonal() {
        val lat0 = -6.9
        val lon0 = 108.4
        val engine = RecoveryGuidanceEngine(
            GuidanceConfig(offRouteMinM = 30.0, offRouteDwell = Duration.ZERO, lookaheadM = 20.0, targetReachedM = 8.0, simplifyToleranceM = 4.0),
        ).apply { setRoute(TrackRoute.fromPoints("bend-route", "Rute Sudut", listOf(TrackRoutePoint(lat0, lon0), TrackRoutePoint(lat0 - 0.001, lon0)))) }
        val anchor = pt(lat0, lon0, t0)
        val corner = pt(lat0, lon0 + 0.00072, t0.plusSeconds(30))
        val current = pt(lat0 + 0.00072, lon0 + 0.00072, t0.plusSeconds(60))
        val following = engine.update(current, listOf(anchor, corner, current), nowUtc = current.timestampUtc).req<GuidanceState.FollowingTrail>()
        assertTrue(following.guidePath.size >= 3)
        assertTrue("bearing ${following.bearingDeg}", following.bearingDeg in 170.0..190.0)
    }

    @Test
    fun switchbackTidakSalahCocok() {
        val latBase = -6.9
        val lonBase = 108.4
        val dLat15 = 0.000135
        val dLon100 = 0.0009
        val route = TrackRoute.fromPoints(
            "switchback-route", "Jalur Switchback",
            listOf(
                TrackRoutePoint(latBase, lonBase),
                TrackRoutePoint(latBase, lonBase + dLon100),
                TrackRoutePoint(latBase + dLat15, lonBase + dLon100),
                TrackRoutePoint(latBase + dLat15, lonBase),
            ),
        )
        val engine = RecoveryGuidanceEngine(GuidanceConfig(offRouteMinM = 40.0, switchbackWindowMeters = 80.0)).apply { setRoute(route) }
        val onA = pt(latBase, lonBase + 0.00045, t0)
        engine.update(onA, listOf(onA)).req<GuidanceState.OnRoute>()
        assertEquals(50.0, engine.lastProgressDistanceM!!, 1.0)
        val drift = pt(latBase + 0.00009, lonBase + 0.00045, t0.plusSeconds(1))
        engine.update(drift, listOf(onA, drift)).req<GuidanceState.OnRoute>()
        assertEquals(50.0, engine.lastProgressDistanceM!!, 2.0)
    }

    @Test
    fun fixBasiMenungguGps() {
        val engine = RecoveryGuidanceEngine(GuidanceConfig(staleFixSeconds = 10)).apply { setRoute(northSouth) }
        val p = pt(-6.905, 108.4, t0)
        engine.update(p, listOf(p), nowUtc = t0.plusSeconds(2)).req<GuidanceState.OnRoute>()
        assertEquals(
            GuidanceUnavailableReason.WaitingGps,
            engine.update(p, listOf(p), nowUtc = t0.plusSeconds(15)).req<GuidanceState.Unavailable>().reason,
        )
    }

    @Test
    fun jejakKosongJadiGarisLurus() {
        val engine = RecoveryGuidanceEngine(GuidanceConfig(offRouteMinM = 40.0, offRouteDwell = Duration.ZERO)).apply { setRoute(northSouth) }
        val off = pt(-6.905, 108.40063, t0)
        val s = engine.update(off, emptyList(), nowUtc = t0).req<GuidanceState.StraightLine>()
        assertTrue(s.distToRouteM in 68.0..72.0)
        assertEquals(108.4, s.targetPoint.lon, 1e-4)
        assertTrue(s.bearingDeg in 268.0..272.0)
    }

    @Test
    fun headingPilihCourseGpsSaatBergerak() {
        val provider = HeadingProvider(headingSpeedThresholdMps = 1.0)
        provider.updateGpsFix(pt(-6.9, 108.4, t0, acc = 5.0, speed = 2.5, heading = 120.0))
        val r = provider.currentReading!!
        assertEquals(HeadingSource.GpsCourse, r.source)
        assertEquals(120.0, r.headingDeg, 0.0)
        assertFalse(r.needsCalibration)
    }

    @Test
    fun headingKompasLowPassSaatDiam() {
        val provider = HeadingProvider(headingSpeedThresholdMps = 1.0, lowPassAlpha = 0.5)
        provider.updateGpsFix(pt(-6.9, 108.4, t0, acc = 5.0, speed = 0.0))
        provider.updateCompassRaw(80.0, accuracyDeg = 10.0)
        assertEquals(HeadingSource.Compass, provider.currentReading!!.source)
        assertEquals(80.0, provider.currentReading!!.headingDeg, 0.0)
        assertFalse(provider.currentReading!!.needsCalibration)
        provider.updateCompassRaw(90.0, accuracyDeg = 10.0)
        assertEquals(85.0, provider.currentReading!!.headingDeg, 0.1)
        provider.updateCompassRaw(90.0, accuracyDeg = 45.0)
        assertTrue(provider.currentReading!!.needsCalibration)
    }
}
