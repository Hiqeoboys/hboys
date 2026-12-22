package id.nama.hiqeo.feature.map.ui

import id.nama.hiqeo.core.network.dto.TrailGuideDto
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class TrailGuideTextTest {
    @Test
    fun hargaTiketDirapikan() {
        mapOf(
            "Rp25000" to "Rp 25.000",
            "Rp. 20,000-35,000" to "Rp 20.000 - 35.000",
            "Rp 15.0000" to "Rp 150.000",
            "Rp 30.000 - 45.000" to "Rp 30.000 - 45.000",
            "Rp 1,5 jt" to "Rp 1,5 jt",
            "Rp 25.000,00" to "Rp 25.000",
            "  " to "",
        ).forEach { (raw, expected) -> assertEquals(raw, expected, normalizeHtmEstimate(raw)) }
    }

    @Test
    fun batangKesulitan() {
        assertEquals(1, difficultyBars(guide(level = "pemula"), 2000.0))
        assertEquals(3, difficultyBars(guide(level = "menengah"), 1100.0))
        assertEquals("Mahir", difficultyLabel(difficultyBars(guide(level = "mahir"), 0.0)))
        assertEquals(4, difficultyBars(null, 1400.0))
        assertEquals(1, difficultyBars(null, 100.0))
    }

    @Test
    fun daftarPosSelaluDiawaliTitikMulai() {
        assertEquals(listOf("Basecamp", "Puncak"), trailStops(emptyList()))
        assertEquals(listOf("Basecamp", "Pos 1"), trailStops(listOf("Pos 1")))
        assertEquals(listOf("Gerbang Cibodas", "Pos 1"), trailStops(listOf("Gerbang Cibodas", "Pos 1")))
        assertEquals(StopKind.Post, stopKind("Puncak Bayangan", first = false, last = false))
        assertEquals(StopKind.Summit, stopKind("Kawah", first = false, last = false))
    }

    @Test
    fun penandaAirTidakMunculTanpaDasar() {
        assertTrue(stopHasWater("Mata Air Lebak", null))
        assertTrue(stopHasWater("Pos 3", "Sumber air ada di pos 3"))
        assertFalse(stopHasWater("Pos 3", "Tidak ada air di pos 3. Isi di basecamp"))
        assertFalse(stopHasWater("Pos 1", "Sumber air di pos 10"))
        assertFalse(stopHasWater("Shelter 2", "Isi air di shelter 1"))
        assertFalse(stopHasWater("Pos Kaliandra", null))
    }

    @Test
    fun tautanBookingHanyaHttpsTanpaUserinfo() {
        assertEquals("https://booking.example.go.id/x", safeBookingUrl(" https://booking.example.go.id/x "))
        listOf("http://a.id", "javascript:alert(1)", "https://bank.id@evil.example", "https://", "bukan url", null).forEach { assertNull(it, safeBookingUrl(it)) }
        assertEquals("Booking Online Resmi", bookingLabel(" "))
        assertEquals("Booking Online TNGGP", bookingLabel("TNGGP"))
    }

    @Test
    fun bulanVerifikasiMemakaiZonaWaktuLokal() {
        assertEquals("Desember 2026", verifiedMonthYear("2026-11-30T20:00:00.000Z", ZoneId.of("Asia/Jakarta")))
        assertEquals("Desember 2026", verifiedMonthYear("2026-12-05T00:00:00+00:00", ZoneId.of("Asia/Jakarta")))
        assertNull(verifiedMonthYear("kemarin"))
        assertNull(verifiedMonthYear(null))
    }

    private fun guide(level: String) = TrailGuideDto(trailId = "t", mountainName = "g", routeName = "r", difficultyLevel = level)

    @Test
    fun ringkasanHujanTidakMengulangKata() {
        assertEquals("Hujan ringan · 100%", rainSummary("Hujan ringan", 100))
        assertEquals("Berawan · Hujan 40%", rainSummary("Berawan", 40))
    }
}
