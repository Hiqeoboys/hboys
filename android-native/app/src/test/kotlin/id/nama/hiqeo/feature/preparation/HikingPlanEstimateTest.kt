package id.nama.hiqeo.feature.preparation

import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.feature.achievements.domain.IndonesiaRegionResolver
import id.nama.hiqeo.feature.achievements.domain.IndonesiaTimeZone
import id.nama.hiqeo.feature.preparation.domain.CarrierLoad
import id.nama.hiqeo.feature.preparation.domain.HikingPace
import id.nama.hiqeo.feature.preparation.domain.HikingPlanEstimate
import id.nama.hiqeo.feature.preparation.domain.RouteMetrics
import id.nama.hiqeo.feature.preparation.domain.daylightSegments
import id.nama.hiqeo.feature.preparation.domain.estimateSolarTimes
import id.nama.hiqeo.feature.trails.domain.TrackWaypoint
import java.time.Duration
import java.time.LocalDate
import java.time.LocalDateTime
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Kasus dari smart_hike_estimator_test.dart, open_meteo_and_hiking_estimator_test.dart, dan plus_domain_test.dart. */
class HikingPlanEstimateTest {
    private fun wp(name: String, elevation: Double, distance: Double) = TrackWaypoint(name, 0.0, 0.0, elevation, distance)

    @Test
    fun `gunung tektok tanpa camp dan jeda 20 menit per pos`() {
        val est = HikingPlanEstimate.calculate(
            "Gunung Manglayang",
            RouteMetrics(3400.0, 640.0, 1178.0, 1818.0, LatLng(-6.87, 107.74), listOf(wp("Pos 1 Batu Kuda", 1480.0, 1700.0))),
            LocalDateTime.of(2026, 6, 15, 7, 0),
            HikingPace.Normal,
            CarrierLoad.Ringan,
        )
        assertFalse(est.isCampMountain)
        assertEquals(Duration.ZERO, est.campRest)
        assertNull(est.summitAttackDepartLocal)
        assertEquals(1, est.intermediatePostCount)
        assertEquals(Duration.ofMinutes(20), est.ascentBreaks)
        assertEquals(Duration.ofMinutes(45), est.summitRest)
        assertEquals("WIB", est.timeZoneLabel)
        assertTrue(est.descentMoving < est.ascentMoving)
    }

    @Test
    fun `gunung tinggi menyisipkan camp lalu summit attack menuju sunrise`() {
        val est = HikingPlanEstimate.calculate(
            "Gunung Merbabu",
            RouteMetrics(
                9200.0, 1560.0, 1585.0, 3145.0, LatLng(-7.455, 110.438),
                listOf(wp("Pos 1 Lembah", 2020.0, 2600.0), wp("Pos 2 Dampo", 2450.0, 4900.0), wp("Pos 3 Sabana Camp", 2780.0, 6800.0)),
            ),
            LocalDateTime.of(2026, 6, 20, 14, 30),
            HikingPace.Normal,
            CarrierLoad.Sedang,
        )
        assertTrue(est.isCampMountain)
        assertTrue(est.campRest.toMinutes() >= 90)
        assertNotNull(est.summitAttackDepartLocal)
        assertEquals(Duration.ofMinutes(40), est.ascentBreaks)
        assertEquals(5, est.summitArrivalLocal.hour)
        assertEquals(est.summitAttackDepartLocal, est.postEtas.first { it.isCampPoint }.departLocal)
        assertTrue(est.gear.any { "tenda" in it.lowercase() })
        assertTrue("Camp" in est.summaryText && "summit attack" in est.summaryText)
    }

    @Test
    fun `kecepatan dan beban mengubah durasi, air, dan kalori`() {
        fun plan(pace: HikingPace, load: CarrierLoad) = HikingPlanEstimate.calculate(
            "Gunung Gede",
            RouteMetrics(6400.0, 1410.0, 1548.0, 2958.0, waypoints = listOf(wp("POS 1", 1868.0, 1600.0), wp("PUNCAK GEDE", 2949.0, 6400.0))),
            LocalDateTime.of(2026, 11, 21, 6, 0),
            pace,
            load,
        )
        val normal = plan(HikingPace.Normal, CarrierLoad.Ringan)
        val heavy = plan(HikingPace.Normal, CarrierLoad.Berat)
        assertTrue(plan(HikingPace.Cepat, CarrierLoad.Ringan).totalRoundTrip < normal.totalRoundTrip)
        assertTrue(heavy.totalRoundTrip > normal.totalRoundTrip)
        assertTrue(heavy.waterLiters > normal.waterLiters)
        assertTrue(heavy.caloriesKcal > normal.caloriesKcal)
        assertEquals(listOf("Basecamp", "POS 1", "PUNCAK GEDE", "Kembali ke Basecamp"), normal.postEtas.map { it.name })
        normal.postEtas.zipWithNext { a, b -> assertFalse(b.etaLocal.isBefore(a.etaLocal)) }
    }

    /** Layar Flutter Siap Naik, Gunung Agung via Besakih tanpa GPX: "10j 48m · 6,0 L" (lihat screenshot referensi). */
    @Test
    fun `saran jam mulai membuat rencana kembali sebelum terbenam dan bilah siang menutup seluruh perjalanan`() {
        val metrics = RouteMetrics(6100.0, 1866.0, 1166.0, 3032.0, LatLng(-8.34, 115.5))
        fun at(start: LocalDateTime) = HikingPlanEstimate.calculate("Gunung Agung", metrics, start, HikingPace.Santai, CarrierLoad.Berat)
        val plan = at(LocalDateTime.of(2026, 11, 24, 8, 0))
        assertEquals(false, plan.fitsBeforeSunset)
        assertEquals(plan.totalRoundTrip.toMinutes(), daylightSegments(plan).sumOf { it.minutes })
        val better = HikingPlanEstimate.recommendedEarlierStart(plan, ::at)
        if (better != null) {
            assertEquals(0, better.minute % 15)
            assertEquals(true, at(better).fitsBeforeSunset)
        }
        val short = HikingPlanEstimate.calculate("Pendek", RouteMetrics(1500.0, 200.0, 800.0, 1000.0, LatLng(-7.0, 110.0)), LocalDateTime.of(2026, 6, 1, 7, 0), HikingPace.Cepat, CarrierLoad.Ringan)
        assertNull(HikingPlanEstimate.recommendedEarlierStart(short) { error("tidak dipanggil") })
    }

    @Test
    fun `zona waktu dan matahari terbenam`() {
        assertEquals(IndonesiaTimeZone.Wib, IndonesiaRegionResolver.timeZoneAt(-6.7, 107.0))
        assertEquals(IndonesiaTimeZone.Wita, IndonesiaRegionResolver.timeZoneAt(-8.34, 115.5))
        assertEquals(IndonesiaTimeZone.Wit, IndonesiaRegionResolver.timeZoneAt(-4.08, 137.1))
        val sunset = estimateSolarTimes(LocalDate.of(2026, 3, 20), 0.0, 105.0, 7)!!.sunset
        assertEquals(18, sunset.hour)
        assertTrue(sunset.minute in 0..25)
        assertNull(estimateSolarTimes(LocalDate.of(2026, 6, 21), 80.0, 0.0, 0))
    }
}
