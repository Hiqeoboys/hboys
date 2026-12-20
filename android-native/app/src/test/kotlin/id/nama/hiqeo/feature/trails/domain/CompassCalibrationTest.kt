package id.nama.hiqeo.feature.trails.domain

import org.junit.Assert.assertEquals
import org.junit.Test

// Vektor dari compass_calibration_test.dart.
class CompassCalibrationTest {
    @Test
    fun normalisasi() {
        assertEquals(350.0, normalizeHeading(-10.0), 0.0)
        assertEquals(350.0, normalizeHeading(-370.0), 0.0)
        assertEquals(0.0, normalizeHeading(360.0), 0.0)
        assertEquals(5.0, normalizeHeading(725.0), 0.0)
        assertEquals(10.0, applyHeadingOffset(350.0, 20.0), 0.0)
        assertEquals(350.0, applyHeadingOffset(10.0, -20.0), 0.0)
    }

    @Test
    fun offsetAcuan() {
        assertEquals(20.0, offsetForReference(350.0, 10.0), 0.0)
        assertEquals(350.0, offsetForReference(100.0, 90.0), 0.0)
        assertEquals(0.0, offsetForReference(45.0, 45.0), 0.0)
    }

    @Test
    fun kualitasAkurasi() {
        assertEquals(CompassAccuracyQuality.Unknown, compassAccuracyQuality(-1.0))
        assertEquals(CompassAccuracyQuality.High, compassAccuracyQuality(0.0))
        assertEquals(CompassAccuracyQuality.High, compassAccuracyQuality(15.0))
        assertEquals(CompassAccuracyQuality.Medium, compassAccuracyQuality(16.0))
        assertEquals(CompassAccuracyQuality.Medium, compassAccuracyQuality(30.0))
        assertEquals(CompassAccuracyQuality.Low, compassAccuracyQuality(31.0))
    }
}
