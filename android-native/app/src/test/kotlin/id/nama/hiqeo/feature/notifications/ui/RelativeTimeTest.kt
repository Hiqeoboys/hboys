package id.nama.hiqeo.feature.notifications.ui

import java.time.Duration
import java.time.Instant
import java.time.ZoneOffset
import org.junit.Assert.assertEquals
import org.junit.Test

class RelativeTimeTest {
    @Test
    fun waktuRelatifNotifikasi() {
        val now = Instant.parse("2026-08-20T10:00:00Z")
        fun ago(d: Duration) = relativeTime(now.minus(d), now, ZoneOffset.UTC)
        assertEquals("Baru saja", ago(Duration.ofSeconds(59)))
        assertEquals("Baru saja", ago(Duration.ofMinutes(-3)))
        assertEquals("59 mnt lalu", ago(Duration.ofMinutes(59)))
        assertEquals("23 jam lalu", ago(Duration.ofHours(23)))
        assertEquals("Kemarin", ago(Duration.ofHours(47)))
        assertEquals("6 hari lalu", ago(Duration.ofDays(6)))
        assertEquals("13 Agu", ago(Duration.ofDays(7)))
    }
}
