package id.nama.hiqeo.feature.history.ui

import id.nama.hiqeo.feature.history.domain.TrailSegmentMetric
import org.junit.Assert.assertEquals
import org.junit.Test

class SegmentMetricsTest {
    private val base = TrailSegmentMetric(0, "Pos 1", 1_200.0, 180.0, 12.0, 15.0, 1_800, paceSecondsPerKm = null, vamMPerHour = null)

    @Test
    fun paceDanVamHanyaTampilBilaAdaDatanya() {
        assertEquals(listOf("Jarak", "Naik", "Turun", "Durasi"), segmentMetrics(base).map { it.first })
        val full = segmentMetrics(base.copy(paceSecondsPerKm = 1_500.0, vamMPerHour = 359.6)).toMap()
        assertEquals("25:00 /km", full["Pace"])
        assertEquals("360 m/jam", full["VAM"])
        assertEquals("180 m", full["Naik"])
    }
}
