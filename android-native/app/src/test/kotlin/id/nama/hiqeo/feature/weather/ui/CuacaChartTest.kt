package id.nama.hiqeo.feature.weather.ui

import org.junit.Assert.assertEquals
import org.junit.Test

class CuacaChartTest {
    @Test
    fun suhuRataTidakDibesarkanBerlebihan() {
        assertEquals(listOf(0f, 0.25f), chartPoints(listOf(10.0, 10.5)))
        assertEquals(listOf(0f, 1f, 0.5f), chartPoints(listOf(8.0, 18.0, 13.0)))
    }

    @Test
    fun labelJamMaksimalEnamDanMemuatUjungnya() {
        assertEquals(listOf(0, 2, 4, 7, 9, 11), axisTicks(12))
        assertEquals(listOf(0, 1, 2), axisTicks(3))
        assertEquals(listOf(0), axisTicks(1))
    }
}
