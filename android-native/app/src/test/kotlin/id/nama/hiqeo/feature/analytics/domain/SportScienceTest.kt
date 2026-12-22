package id.nama.hiqeo.feature.analytics.domain

import id.nama.hiqeo.feature.history.domain.HikeSample
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionStatus
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import kotlin.math.roundToLong
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

private val ZONE: ZoneId = ZoneId.of("Asia/Jakarta")
private val NOW: Instant = Instant.parse("2026-11-22T03:00:00Z")

/** `_buildRealisticHikeTrack` Flutter: 48 segmen ±50 m, naik 300 m, datar, naik 140 m, lalu turun 216 m. */
private fun hikeTrack(start: Instant, secondHalfFactor: Double = 1.0): List<TrackPoint> {
    var t = start
    var lat = -6.75
    var alt = 2150.0
    return buildList {
        add(TrackPoint(lat, 106.95, t, 4.0, alt))
        for (i in 1..48) {
            lat += 0.00045
            alt += if (i <= 20) 16.0 else if (i <= 26) 0.4 else if (i <= 36) 14.0 else -18.0
            t = t.plusSeconds(if (i == 24) 180 else (40.0 * if (i > 24) secondHalfFactor else 1.0).roundToLong())
            add(TrackPoint(lat, 106.95, t, 4.0, alt))
        }
    }
}

private fun session(id: String, start: Instant, distanceM: Double, moving: Int, gain: Double = 0.0, loss: Double = 0.0, type: String = TrackingSession.ACTIVITY_HIKING, steps: Int? = null) =
    TrackingSession(
        id = id, startedAtUtc = start, distanceM = distanceM, movingSeconds = moving, elevationGainM = gain, elevationLossM = loss,
        activityType = type, steps = steps, status = TrackingSessionStatus.Completed,
    )

private fun daysAgo(days: Long): Instant = NOW.minus(Duration.ofDays(days))

class SportScienceTest {
    /** Port kasus "Cross-session" wave5_kartu_and_sport_science_test.dart. */
    @Test
    fun lonjakanTujuhHariTerbacaRisikoTinggiDanModulLainTerisi() {
        val samples = listOf(1L, 2, 4, 11, 18, 22, 25).map { ago ->
            val spike = ago <= 7
            HikeSample(
                session("s$ago", daysAgo(ago), if (spike) 14_000.0 else 5_000.0, if (spike) 16_000 else 7_200, if (spike) 1_200.0 else 300.0, if (spike) 1_100.0 else 280.0),
                hikeTrack(daysAgo(ago), secondHalfFactor = 1.45),
            )
        }
        val report = SportScienceReport.build(samples, samples, NOW, ZONE)

        // Beban: 3 × 26 = 78 minggu ini, 8 pada M-1 dan M-2, 16 pada M-3 → 78 / 27,5.
        assertEquals(listOf(16.0, 8.0, 8.0, 78.0), report.acwr.weeks.map { it.load })
        assertEquals(listOf(2, 1, 1, 3), report.acwr.weeks.map { it.sessionCount })
        assertEquals(78 / 27.5, report.acwr.ratio!!, 1e-9)
        assertEquals(AcwrZone.HighRisk, report.acwr.zone)

        // Enam sesi terbaru, terlama di kiri.
        assertEquals(6, report.eccentric.bars.size)
        assertEquals("31/10", report.eccentric.bars.first().label)
        assertEquals(3 * 1_100.0 + 3 * 280.0, report.eccentric.totalLossM, 1e-9)
        assertNotNull(report.eccentric.avgDescentSpeedMPerHour)
        assertEquals("Tinggi · jaga lutut", report.eccentric.kneeLoadLabel)

        assertTrue(report.altitudeVam.above2500Seconds > 0)
        assertTrue(report.altitudeVam.steepVamMPerHour!! > 100)
        assertTrue(report.fatigue!!.driftPercent > 10)
        assertEquals(7, report.fatigue.sessionsUsed)
    }

    @Test
    fun acwrTanpaBebanCukupTidakMengarangRasio() {
        val old = listOf(HikeSample(session("lama", daysAgo(28), 10_000.0, 7_200, 500.0), emptyList()))
        val report = computeAcwr(old, NOW, ZONE)
        assertNull(report.ratio)
        assertEquals(AcwrZone.InsufficientData, report.zone)
        assertEquals(0.0, report.weeks.sumOf { it.load }, 0.0)
    }

    @Test
    fun acwrMingguPertamaBukanRisikoCedera() {
        val first = HikeSample(session("baru", daysAgo(2), 7_200.0, 9_800, 620.0), emptyList())
        val report = computeAcwr(listOf(first), NOW, ZONE)
        assertNull(report.ratio)
        assertEquals(AcwrZone.InsufficientData, report.zone)
        assertEquals(1, report.weeks.last().sessionCount)

        val earlier = HikeSample(session("lama", daysAgo(9), 7_200.0, 9_800, 620.0), emptyList())
        assertEquals(2.0, computeAcwr(listOf(first, earlier), NOW, ZONE).ratio!!, 1e-9)
    }

    @Test
    fun acwrMemakaiTanggalLokalBukanUtc() {
        // 15 Nov 23.30 UTC = 16 Nov 06.30 WIB, jadi masih 6 hari lalu pada 22 Nov.
        val s = listOf(HikeSample(session("batas", Instant.parse("2026-11-15T23:30:00Z"), 8_000.0, 3_600), emptyList()))
        assertEquals(1, computeAcwr(s, NOW, ZONE).weeks.last().sessionCount)
    }

    @Test
    fun sesiDatarTanpaTitikTidakPunyaVamAtauDrift() {
        val flat = listOf(HikeSample(session("datar", daysAgo(1), 5_000.0, 1_800, type = TrackingSession.ACTIVITY_JOGGING), emptyList()))
        val report = SportScienceReport.build(flat, flat, NOW, ZONE)
        assertNull(report.fatigue)
        assertNull(report.altitudeVam.steepVamMPerHour)
        assertEquals(0, report.altitudeVam.totalSeconds)
        assertEquals("Medan datar · ringan", report.eccentric.kneeLoadLabel)
        assertEquals("Belum ada data turunan", computeEccentric(emptyList(), ZONE).kneeLoadLabel)
    }
}

class HikeAnalyticsTest {
    private val hike = HikeSample(session("h", daysAgo(2), 2_400.0, 1_900, 460.0, 216.0), hikeTrack(daysAgo(2)))
    private val jog = HikeSample(session("j", daysAgo(400), 5_000.0, 1_800, type = TrackingSession.ACTIVITY_JOGGING, steps = 4_500), emptyList())

    @Test
    fun rentangDanJenisAktivitasMenyaringSesi() {
        val many = (1L..8).map { HikeSample(session("$it", daysAgo(it), 2_000.0, 1_000), emptyList()) } + jog
        assertEquals(listOf("1", "2", "3", "4", "5"), rangeSamples(many, AnalyticsRange.Recent, NOW, ZONE).map { it.session.id })
        assertEquals(8, rangeSamples(many, AnalyticsRange.Year, NOW, ZONE).size)
        assertEquals(9, rangeSamples(many, AnalyticsRange.All, NOW, ZONE).size)
        assertEquals(listOf("j"), scopeSamples(many, AnalyticsActivity.Jogging).map { it.session.id })
        assertEquals(8, scopeSamples(many, AnalyticsActivity.Hiking).size)
    }

    @Test
    fun paceDipisahPerKemiringan() {
        val a = HikeAnalytics.build(listOf(hike))
        val (up, flat, down) = a.slopePaces
        // 30 segmen naik, 5 datar (satu jeda 180 detik dikeluarkan), 12 turun; masing-masing ±50 m per 40 detik.
        assertEquals(30 * 40, up.movingSeconds)
        assertEquals(5 * 40, flat.movingSeconds)
        assertEquals(12 * 40, down.movingSeconds)
        assertEquals(800.0, up.secondsPerKm!!, 5.0)
        assertEquals(460 / (1_900 / 3600.0), a.verticalSpeedMPerHour!!, 1e-9)
    }

    @Test
    fun joggingTanpaTitikMemakaiRataRataSesi() {
        val a = HikeAnalytics.build(listOf(jog))
        // 6:00 /km = zona Sedang; 4.500 langkah / 30 menit = 150 spm.
        assertEquals(listOf(0, 1_800, 0), a.jogging.paceZones.map { it.seconds })
        assertEquals(150.0, a.jogging.cadenceSpm!!, 1e-9)
        assertEquals(360.0, a.jogging.averagePaceSecPerKm!!, 1e-9)
        assertEquals(false, a.jogging.usedStepEstimate)
        assertNull(a.slopePaces.first().secondsPerKm)
    }

    @Test
    fun rekorPribadiMenunjukSesiMasingMasing() {
        val records = HikeAnalytics.build(listOf(hike, jog)).records
        assertEquals(listOf("5,0", "460", "0,5"), records.map { it.value })
        assertEquals(listOf(jog, hike, hike).map { it.session.startedAtUtc }, records.map { it.occurredAt })
        assertTrue(HikeAnalytics.build(emptyList()).records.isEmpty())
    }
}
