package id.nama.hiqeo.feature.trails.domain

import java.time.Duration
import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

// Vektor dari straight_line_guidance_test.dart.
class StraightLineGuidanceTest {
    private val t0 = Instant.parse("2026-11-09T10:00:00Z")
    private val engine = RecoveryGuidanceEngine(
        GuidanceConfig(offRouteMinM = 40.0, offRouteDwell = Duration.ZERO, returnToleranceM = 20.0, returnDwell = Duration.ofSeconds(3)),
    ).apply {
        setRoute(TrackRoute.fromPoints("main-trail", "Jalur Utama", listOf(TrackRoutePoint(-6.9, 108.4), TrackRoutePoint(-6.91, 108.4))))
    }

    private fun pt(lat: Double, lon: Double, time: Instant, acc: Double = 5.0) = TrackPoint(lat, lon, time, acc)

    private inline fun <reified T> GuidanceState.req(): T {
        assertTrue("state $this bukan ${T::class.simpleName}", this is T)
        return this as T
    }

    @Test
    fun tidakAdaKataAman() {
        assertTrue(StraightLineGuidanceTexts.allUserFacingTexts.isNotEmpty())
        for (text in StraightLineGuidanceTexts.allUserFacingTexts) assertFalse(text, text.lowercase().contains("aman"))
    }

    @Test
    fun labelMode() = assertEquals("Garis lurus, bukan rute", StraightLineGuidanceTexts.MODE_LABEL)

    @Test
    fun teksDialogDanKartu() {
        with(StraightLineGuidanceTexts) {
            assertEquals("Peringatan penting", DIALOG_TITLE)
            assertTrue(DIALOG_CONTENT.contains("Petunjuk ini hanya garis lurus ke jalur terdekat"))
            assertTrue(DIALOG_CONTENT.contains("tebing, jurang, sungai"))
            assertEquals("Batal", DIALOG_CANCEL)
            assertEquals("SOS", DIALOG_SOS)
            assertEquals("Saya mengerti", DIALOG_ACKNOWLEDGE)
            assertTrue(WARNING_CARD_TEXT.contains("Ini hanya arah lurus. Di antaranya bisa ada tebing, jurang, atau sungai."))
            assertEquals("Kamu jauh dari jalur. Pertimbangkan berhenti dan minta bantuan.", FAR_FROM_ROUTE_WARNING)
            assertEquals("Akurasi GPS rendah, arah bisa meleset.", LOW_ACCURACY_WARNING)
        }
    }

    @Test
    fun garisLurusBilaJejakKosong() {
        val s = engine.update(pt(-6.905, 108.3991, t0), emptyList(), nowUtc = t0).req<GuidanceState.StraightLine>()
        assertEquals(-6.905, s.targetPoint.lat, 1e-4)
        assertEquals(108.4, s.targetPoint.lon, 1e-4)
        assertTrue(s.distToRouteM in 95.0..105.0)
        assertEquals(90.0, s.bearingDeg, 3.0)
        assertEquals(0.0, s.progress, 1e-3)
    }

    @Test
    fun garisLurusBilaTanpaAnchor() {
        val p1 = pt(-6.905, 108.3986, t0.minusSeconds(20))
        val p2 = pt(-6.905, 108.3988, t0.minusSeconds(10))
        val user = pt(-6.905, 108.399, t0)
        assertTrue(engine.update(user, listOf(p1, p2, user), nowUtc = t0).req<GuidanceState.StraightLine>().distToRouteM in 105.0..115.0)
    }

    @Test
    fun progresNaikDanTerclamp() {
        assertEquals(0.0, engine.update(pt(-6.905, 108.3991, t0), emptyList(), nowUtc = t0).req<GuidanceState.StraightLine>().progress, 1e-2)
        val t1 = t0.plusSeconds(10)
        assertEquals(0.5, engine.update(pt(-6.905, 108.39955, t1), emptyList(), nowUtc = t1).req<GuidanceState.StraightLine>().progress, 0.05)
        val t2 = t1.plusSeconds(10)
        assertEquals(0.0, engine.update(pt(-6.905, 108.3989, t2), emptyList(), nowUtc = t2).req<GuidanceState.StraightLine>().progress, 0.0)
    }

    @Test
    fun beralihKeIkutiJejak() {
        val user = pt(-6.905, 108.3991, t0)
        engine.update(user, emptyList(), nowUtc = t0).req<GuidanceState.StraightLine>()
        val anchor = pt(-6.905, 108.4, t0.minus(Duration.ofMinutes(5)))
        val mid = pt(-6.905, 108.3995, t0.minus(Duration.ofMinutes(2)))
        val f = engine.update(user, listOf(anchor, mid, user), nowUtc = t0.plusSeconds(5)).req<GuidanceState.FollowingTrail>()
        assertEquals(108.4, f.guidePath.last().lon, 1e-4)
    }

    @Test
    fun beralihKeReturned() {
        engine.update(pt(-6.905, 108.3991, t0), emptyList(), nowUtc = t0).req<GuidanceState.StraightLine>()
        val t1 = t0.plusSeconds(1)
        val near = pt(-6.905, 108.39986, t1)
        engine.update(near, emptyList(), nowUtc = t1).req<GuidanceState.StraightLine>()
        val t2 = t1.plusMillis(3100)
        engine.update(near, emptyList(), nowUtc = t2).req<GuidanceState.Returned>()
        val t3 = t2.plusSeconds(1)
        engine.update(pt(-6.905, 108.4, t3), emptyList(), nowUtc = t3).req<GuidanceState.OnRoute>()
    }

    @Test
    fun akurasiBurukDiteruskan() {
        assertEquals(45.0, engine.update(pt(-6.905, 108.3991, t0, acc = 45.0), emptyList(), nowUtc = t0).req<GuidanceState.StraightLine>().accuracyM!!, 0.0)
    }
}
