package id.nama.hiqeo.feature.profile.ui

import id.nama.hiqeo.core.network.dto.RecentHikeDto
import id.nama.hiqeo.core.plus.PlusAccess
import id.nama.hiqeo.core.plus.PlusAccessState
import id.nama.hiqeo.feature.auth.formatBirthDate
import id.nama.hiqeo.feature.auth.plusStatusTitle
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ProfileTextTest {
    @Test
    fun cacheSizeUsesIndonesianDecimals() {
        assertEquals("0 MB", formatMegabytes(0))
        assertEquals("< 0,1 MB", formatMegabytes(20_000))
        assertEquals("1,5 MB", formatMegabytes(1_572_864))
        assertEquals("2 MB", formatMegabytes(2_097_152))
        assertEquals("120 MB", formatMegabytes(120L * 1_048_576))
    }

    @Test
    fun plusLabelsFollowPlanAndState() {
        val annual = PlusAccess(PlusAccessState.Active, "annual")
        assertEquals("Hiqeo Plus Tahunan", plusStatusTitle(annual))
        assertEquals("Hiqeo Ultima", plusStatusTitle(PlusAccess(PlusAccessState.Active, "ultima", lifetime = true)))
        assertEquals("Paket Gratis", plusStatusTitle(PlusAccess(PlusAccessState.Expired, "annual")))
        assertEquals("Ultima · berlaku selamanya", plusMenuSubtitle(PlusAccess(PlusAccessState.Active, "ultima", lifetime = true)))
        assertEquals("Paket Tahunan · aktif", plusMenuSubtitle(annual))
        assertEquals("Paket Tahunan · masa tenggang", plusMenuSubtitle(annual.copy(state = PlusAccessState.Grace)))
        assertEquals("Paket Tahunan · berakhir", plusMenuSubtitle(annual.copy(state = PlusAccessState.Expired)))
    }

    @Test
    fun totalTimeSwitchesUnit() {
        assertEquals("0" to "mnt", profileTime(0))
        assertEquals("1" to "mnt", profileTime(5))
        assertEquals("59" to "mnt", profileTime(3599))
        assertEquals("1:05" to "jam", profileTime(3900))
        assertEquals("100" to "jam", profileTime(360_000))
    }

    @Test
    fun recentHikeHidesEmptyMetrics() {
        assertEquals(emptyList<Pair<String, String>>(), recentHikeMetrics(RecentHikeDto("a")))
        val run = RecentHikeDto("b", activityType = TrackingSession.ACTIVITY_JOGGING, distanceM = 5000.0, movingSeconds = 1800)
        assertEquals(listOf("Jarak", "Durasi", "Pace"), recentHikeMetrics(run).map { it.first })
        assertEquals("6:00 /km", recentHikeMetrics(run).last().second)
        assertEquals("< 1 mnt", recentHikeMetrics(RecentHikeDto("c", movingSeconds = 20)).single().second)
    }

    @Test
    fun birthDateIsWrittenInIndonesian() {
        assertEquals("8 April 1995", formatBirthDate("1995-04-08"))
        assertNull(formatBirthDate(null))
        assertNull(formatBirthDate("bukan tanggal"))
    }
}
