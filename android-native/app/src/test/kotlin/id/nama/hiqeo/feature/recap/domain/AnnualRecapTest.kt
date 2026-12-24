package id.nama.hiqeo.feature.recap.domain

import id.nama.hiqeo.feature.history.domain.HikeSample
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionStatus
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AnnualRecapTest {
    private val zone = ZoneId.of("Asia/Jakarta")
    private val now = Instant.parse("2026-10-31T01:00:00Z")

    private fun session(
        id: String, start: String, distanceM: Double, moving: Int, gain: Double, mountain: String? = "Gunung Prau", jogging: Boolean = false, summit: Boolean = false, maxElevation: Double? = null,
    ) = TrackingSession(
        id = id, startedAtUtc = Instant.parse(start), distanceM = distanceM, movingSeconds = moving, elevationGainM = gain, mountainName = mountain, reachedSummit = summit,
        activityType = if (jogging) TrackingSession.ACTIVITY_JOGGING else TrackingSession.ACTIVITY_HIKING, status = TrackingSessionStatus.Completed, maxElevationM = maxElevation,
    )

    private fun track(start: String, altitudes: List<Double>) = altitudes.mapIndexed { i, alt -> TrackPoint(-7.2 + i * 0.001, 109.9, Instant.parse(start).plusSeconds(i * 60L), 5.0, alt) }

    /** Data `annual_recap_page_test.dart`. */
    private val samples = listOf(
        HikeSample(session("a", "2026-03-01T02:00:00Z", 5_000.0, 3_600, 100.0), track("2026-03-01T02:00:00Z", listOf(1600.0, 1625.0, 1650.0, 1675.0, 1700.0))),
        HikeSample(session("b", "2026-06-01T02:00:00Z", 3_000.0, 3_600, 600.0, summit = true), track("2026-06-01T02:00:00Z", listOf(2180.0, 2190.0, 2200.0))),
        HikeSample(session("lalu", "2025-10-31T05:00:00Z", 1_100.0, 1_800, 50.0), emptyList()),
        HikeSample(session("luar", "2025-11-01T02:00:00Z", 9_000.0, 3_600, 500.0), emptyList()),
    )

    @Test
    fun totalSorotanDanPembandingSamaDenganFlutter() {
        val r = AnnualRecap.build(samples, 2026, now, zone)
        assertEquals(2, r.sessionCount)
        assertEquals(8_000.0, r.distanceM, 0.0)
        assertEquals(700.0, r.elevationGainM, 0.0)
        assertEquals(1, r.summitCount)
        assertEquals(LocalDate.of(2026, 10, 31), r.through)

        // Pembanding berhenti di 31 Okt 2025; sesi 1 Nov tidak ikut.
        assertEquals(PreviousYear(1, 1_100.0, LocalDate.of(2025, 10, 31)), r.previous)
        assertEquals(627.27, r.previous!!.distanceChangePercent(r.distanceM)!!, 0.01)

        assertEquals(HighestPoint(2200.0, LocalDate.of(2026, 6, 1), "Gunung Prau"), r.highest)
        assertEquals(LocalDate.of(2026, 6, 1), r.hardest!!.date)
        assertEquals("b", r.hardest.sessionId)
        assertEquals(3, r.hardest.route.size)
        assertEquals(listOf(RecapDestination("Gunung Prau", 2, 2200.0, true)), r.destinations)
        assertEquals("", r.statusLabel)
        assertEquals("19% tinggi Semeru", r.landmark.label)
    }

    @Test
    fun satuSesiTidakMengakuPunyaKebiasaan() {
        val single = listOf(HikeSample(session("a", "2026-03-01T02:00:00Z", 5_000.0, 3_600, 100.0), emptyList()))
        assertEquals(listOf("Rata-rata menanjak 100 m per sesi"), AnnualRecap.build(single, 2026, now, zone).evidences)
    }

    @Test
    fun tahunLampauDihitungPenuhDanPilihanTahunTerurut() {
        val r = AnnualRecap.build(samples, 2025, now, zone)
        assertEquals(2, r.sessionCount)
        assertEquals(LocalDate.of(2025, 12, 31), r.through)
        assertNull(r.previous)
        assertEquals(listOf(2026, 2025), AnnualRecap.availableYears(samples.map { it.session }, now, zone))
        assertEquals(listOf(2026), AnnualRecap.availableYears(emptyList(), now, zone))
    }

    @Test
    fun tahunKosongTidakMengarangData() {
        val r = AnnualRecap.build(emptyList(), 2026, now, zone)
        assertTrue(r.isEmpty)
        assertNull(r.previous)
        assertNull(r.highest)
        assertTrue(r.days.isEmpty() && r.climb.isEmpty())
    }

    @Test
    fun hariDanBulanMemakaiTanggalLokal() {
        // 28 Feb 18.00 UTC = 1 Mar 01.00 WIB; dua sesi di hari yang sama digabung.
        val r = AnnualRecap.build(
            listOf(session("x", "2026-02-28T18:00:00Z", 2_000.0, 1_200, 0.0), session("y", "2026-03-01T05:00:00Z", 3_000.0, 1_200, 0.0)).map { HikeSample(it, emptyList()) },
            2026, now, zone,
        )
        assertEquals(1, r.days.size)
        assertEquals(2, r.days.single().sessions)
        assertEquals(LocalDate.of(2026, 3, 1), r.days.single().date)
        assertEquals(2, r.months[2].sessions)
        assertEquals(0, r.months[1].sessions)
        assertEquals(1, r.bestMonthStreak)
        assertEquals(2, r.weekdayCounts[6])
    }

    @Test
    fun mingguMencakupSetahunPenuh() {
        val r = AnnualRecap.build(samples, 2026, now, zone)
        assertEquals(53, r.weeks.size)
        assertEquals(LocalDate.of(2026, 1, 1), r.weeks.first().from)
        assertEquals(LocalDate.of(2026, 12, 31), r.weeks.last().to)
        assertEquals(r.sessionCount, r.weeks.sumOf { it.sessions })
        // 1 Juni = hari ke-152, minggu ke-22 (indeks 21).
        assertEquals(1, r.weeks[21].sessions)
        assertTrue(LocalDate.of(2026, 6, 1) in r.weeks[21].from..r.weeks[21].to)
        assertEquals(53, AnnualRecap(2028, LocalDate.of(2028, 1, 1)).weeks.size)
    }

    @Test
    fun kurvaTanjakanMencatatHariMelewatiGunung() {
        val hikes = (1..5).map { m -> HikeSample(session("$m", "2026-0$m-10T01:00:00Z", 9_000.0, 14_400, 1_000.0, maxElevation = 2_500.0 + m), emptyList()) }
        val r = AnnualRecap.build(hikes, 2026, now, zone)
        assertEquals(listOf(1_000.0, 2_000.0, 3_000.0, 4_000.0, 5_000.0), r.climb.map { it.totalM })
        assertEquals(Landmark.Rinjani, r.landmark.landmark)
        assertEquals(LocalDate.of(2026, 4, 10), r.landmark.passedOn)
        assertEquals("1,3× tinggi Rinjani", r.landmark.label)
        assertEquals(5, r.bestMonthStreak)
        assertEquals(2_505.0, r.highest!!.altitudeM, 0.0)
        assertEquals("Ritme Terjaga · 5 bulan aktif", r.statusLabel)

        // Belum sampai Everest: dekat ambang tidak boleh tampil "100%".
        assertEquals("99% tinggi Everest", LandmarkStat(Landmark.Everest, 0.999, null).label)
    }

    @Test
    fun arketipeMengikutiKebiasaanTerkuat() {
        fun build(vararg list: TrackingSession) = AnnualRecap.build(list.map { HikeSample(it, emptyList()) }, 2026, now, zone).archetype
        // Jam 08.00 WIB (01.00 UTC), hari Rabu, kecuali disebut lain.
        val walk = session("w", "2026-01-07T01:00:00Z", 6_000.0, 5_000, 100.0)
        assertEquals(Archetype.Pioneer, build(walk))
        assertEquals(Archetype.Rhythm, build(walk.copy(activityType = TrackingSession.ACTIVITY_JOGGING)))
        assertEquals(Archetype.Dawn, build(walk.copy(startedAtUtc = Instant.parse("2026-01-06T22:00:00Z")), walk.copy(id = "2", startedAtUtc = Instant.parse("2026-01-07T22:00:00Z"))))
        assertEquals(Archetype.Climber, build(walk.copy(elevationGainM = 900.0)))
        assertEquals(Archetype.Consistent, build(walk, walk.copy(id = "2", startedAtUtc = Instant.parse("2026-02-04T01:00:00Z")), walk.copy(id = "3", startedAtUtc = Instant.parse("2026-03-04T01:00:00Z"))))
        assertEquals(Archetype.Weekender, build(walk.copy(startedAtUtc = Instant.parse("2026-01-10T01:00:00Z"))))
    }
}
