package id.nama.hiqeo.feature.tracking.domain

import org.junit.Assert.assertEquals
import org.junit.Test

class TrackingGaugeScaleTest {
    @Test
    fun rentangPaceMengikutiPaceSaatIni() {
        assertEquals(GaugeScale("10:00", "05:00", 0f), joggingPaceScale(null, active = true))
        assertEquals(GaugeScale("10:00", "05:00", 0f), joggingPaceScale(360.0, active = false))
        assertEquals(GaugeScale("10:00", "05:00", 0.8f), joggingPaceScale(360.0, active = true))
        assertEquals(GaugeScale("05:00", "01:00", 0.25f), joggingPaceScale(240.0, active = true))
        // Tepat di batas tetap di rentang yang lebih cepat.
        assertEquals(GaugeScale("10:00", "05:00", 0f), joggingPaceScale(600.0, active = true))
        assertEquals(GaugeScale("60:00", "55:00", 0f), joggingPaceScale(9_000.0, active = true))
    }

    @Test
    fun rentangVertikalNaikDanTurun() {
        assertEquals(GaugeScale("0 m/jam", "300 m/jam", 0f), hikingVerticalScale(0.0, active = true))
        assertEquals(GaugeScale("0 m/jam", "300 m/jam", 0.5f), hikingVerticalScale(150.0, active = true))
        assertEquals(GaugeScale("0 m/jam", "-300 m/jam", 0.5f), hikingVerticalScale(-150.0, active = true))
        assertEquals(GaugeScale("-600 m/jam", "-1.000 m/jam", 0.5f), hikingVerticalScale(-800.0, active = true))
        assertEquals(GaugeScale("1.000 m/jam", "1.500 m/jam", 0.4f), hikingVerticalScale(1_200.0, active = true))
        assertEquals(GaugeScale("2.500 m/jam", "3.000 m/jam", 1f), hikingVerticalScale(9_000.0, active = true))
        assertEquals("-3.000", formatVerticalSpeedValue(-9_000.0))
        assertEquals("--", formatVerticalSpeedValue(null))
    }
}
