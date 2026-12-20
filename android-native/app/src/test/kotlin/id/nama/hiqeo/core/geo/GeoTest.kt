package id.nama.hiqeo.core.geo

import java.util.Locale
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

// Vektor dari packages/geo_utils/test/geo_test.dart.
class GeoTest {
    @Test fun jarakBandungJakartaSekitar116Km() {
        val bandung = LatLng(-6.9175, 107.6191)
        val jakarta = LatLng(-6.2088, 106.8456)
        assertEquals(116200.0, distanceMeters(bandung, jakarta), 3000.0)
    }

    @Test fun jarakTitikSamaNol() {
        val p = LatLng(-7.0, 107.0)
        assertEquals(0.0, distanceMeters(p, p), 0.0)
    }

    @Test fun bearingUtara0DanTimur90() {
        assertEquals(0.0, bearingDegrees(LatLng(0.0, 0.0), LatLng(1.0, 0.0)), 0.01)
        assertEquals(90.0, bearingDegrees(LatLng(0.0, 0.0), LatLng(0.0, 1.0)), 0.01)
    }

    @Test fun jarakTitikKeSegmen() {
        val p = LatLng(0.0009, 0.005) // sekitar 100 m di utara segmen
        assertEquals(100.0, distanceToSegmentMeters(p, LatLng(0.0, 0.0), LatLng(0.0, 0.01)), 1.5)
    }

    @Test fun titikDiLuarUjungSegmenDihitungKeUjungTerdekat() {
        val p = LatLng(0.0, 0.011)
        assertEquals(111.0, distanceToSegmentMeters(p, LatLng(0.0, 0.0), LatLng(0.0, 0.01)), 2.0)
    }

    @Test fun polylineKosongInfinity() {
        assertEquals(Double.POSITIVE_INFINITY, distanceToPolylineMeters(LatLng(0.0, 0.0), emptyList()), 0.0)
    }

    @Test fun closestPointMemproyeksikanKeSegmenTerdekat() {
        val point = closestPointOnPolyline(LatLng(0.001, 0.004), listOf(LatLng(0.0, 0.0), LatLng(0.0, 0.01)))
        assertEquals(0.0, point.lat, 1e-9)
        assertEquals(0.004, point.lon, 1e-9)
    }

    @Test fun closestPointMemakaiUjungTerdekatDiLuarSegmen() {
        val point = closestPointOnPolyline(LatLng(0.002, 0.02), listOf(LatLng(0.0, 0.0), LatLng(0.0, 0.01)))
        assertEquals(0.0, point.lat, 1e-9)
        assertEquals(0.01, point.lon, 1e-9)
    }

    @Test fun closestPointSatuTitikMengembalikanTitikItu() {
        val line = listOf(LatLng(-7.5, 110.4))
        assertEquals(line.first(), closestPointOnPolyline(LatLng(-7.4, 110.5), line))
    }

    @Test fun closestPointMenolakJalurKosong() {
        assertThrows(IllegalArgumentException::class.java) { closestPointOnPolyline(LatLng(0.0, 0.0), emptyList()) }
    }

    @Test fun formatKoordinat() {
        val p = LatLng(-6.9175, 107.6191)
        assertEquals("-6.9175, 107.6191", formatDecimal(p, digits = 4))
        assertTrue(formatDms(p).startsWith("6° 55'"))
        assertTrue(formatDms(p).contains("S"))
        assertTrue(formatDms(p).contains("E"))
    }

    @Test fun formatTidakTerpengaruhLocaleIndonesia() {
        val previous = Locale.getDefault()
        Locale.setDefault(Locale.forLanguageTag("id-ID"))
        try {
            assertEquals("-6.917500, 107.619100", formatDecimal(LatLng(-6.9175, 107.6191)))
            assertEquals("6° 55' 3.0\" S 107° 37' 8.8\" E", formatDms(LatLng(-6.9175, 107.6191)))
        } finally {
            Locale.setDefault(previous)
        }
    }
}
