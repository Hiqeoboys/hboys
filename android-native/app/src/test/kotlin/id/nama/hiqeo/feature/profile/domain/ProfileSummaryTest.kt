package id.nama.hiqeo.feature.profile.domain

import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionStatus
import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Test

// Port dari app/test/unit/profile_summary_test.dart.
class ProfileSummaryTest {
    private fun session(id: String, distanceM: Double = 0.0, gain: Double = 0.0, status: TrackingSessionStatus = TrackingSessionStatus.Completed) =
        TrackingSession(id = id, startedAtUtc = Instant.parse("2026-01-01T00:00:00Z"), distanceM = distanceM, elevationGainM = gain, status = status)

    @Test
    fun `hanya menghitung sesi selesai`() {
        val summary = ProfileSummary.fromSessions(
            listOf(session("a", 12000.0, 800.0), session("b", 5000.0, 200.0), session("c", 90000.0, 5000.0, TrackingSessionStatus.Active)),
        )
        assertEquals(2, summary.hikeCount)
        assertEquals(17000.0, summary.distanceM, 0.0)
        assertEquals(1000.0, summary.elevationGainM, 0.0)
    }

    @Test
    fun `tanpa sesi berarti nol`() {
        val summary = ProfileSummary.fromSessions(emptyList())
        assertEquals("0", summary.hikeCountLabel)
        assertEquals("0 km", summary.distanceLabel)
        assertEquals("0 m", summary.elevationGainLabel)
    }

    @Test
    fun `label jarak memakai koma di bawah 10 km dan pembulatan di atasnya`() {
        assertEquals("0,5 km", formatProfileDistance(500.0))
        assertEquals("9,5 km", formatProfileDistance(9500.0))
        assertEquals("31 km", formatProfileDistance(31400.0))
        assertEquals("148 km", formatProfileDistance(148400.0))
        assertEquals("14.876 km", formatProfileDistance(14876000.0))
        assertEquals("0 km", formatProfileDistance(0.0))
    }

    @Test
    fun `jarak negatif atau tidak terhingga tidak ditampilkan sebagai minus`() {
        assertEquals("0 km", formatProfileDistance(-1200.0))
        assertEquals("0 km", formatProfileDistance(Double.NaN))
        assertEquals("0 km", formatProfileDistance(Double.POSITIVE_INFINITY))
    }

    @Test
    fun `tanjakan memakai titik ribuan dan tanda minus tipografis`() {
        assertEquals("1.234 m", ProfileSummary(1, 1000.0, 1234.4).elevationGainLabel)
        assertEquals("1.235 m", ProfileSummary(1, 1000.0, 1234.6).elevationGainLabel)
        assertEquals("−1.234 m", ProfileSummary(1, 1000.0, -1234.0).elevationGainLabel)
    }
}
