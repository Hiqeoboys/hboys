package id.nama.hiqeo.core.geo

import java.math.BigDecimal
import java.math.RoundingMode
import java.util.Locale
import kotlin.math.abs
import kotlin.math.floor

// Port 1:1 dari packages/geo_utils/lib/src/coordinate_format.dart.
// Locale.ROOT wajib: locale id-ID memakai koma desimal.

/** Derajat desimal, mis. "-6.917500, 107.619100". */
fun formatDecimal(p: LatLng, digits: Int = 6): String =
    "%.${digits}f, %.${digits}f".format(Locale.ROOT, p.lat, p.lon)

/** Derajat-menit-detik, mis. `6° 55' 3.0" S 107° 37' 8.8" E`. */
fun formatDms(p: LatLng): String {
    fun one(value: Double, positive: String, negative: String): String {
        val hemisphere = if (value >= 0) positive else negative
        val absValue = abs(value)
        var degrees = floor(absValue).toInt()
        val minutesFull = (absValue - degrees) * 60
        var minutes = floor(minutesFull).toInt()
        // Dart toStringAsFixed membulatkan half-up dari nilai double sebenarnya.
        var seconds = BigDecimal((minutesFull - minutes) * 60).setScale(1, RoundingMode.HALF_UP).toDouble()
        if (seconds >= 60) {
            seconds = 0.0
            minutes += 1
        }
        if (minutes >= 60) {
            minutes = 0
            degrees += 1
        }
        return "$degrees° $minutes' ${"%.1f".format(Locale.ROOT, seconds)}\" $hemisphere"
    }
    return "${one(p.lat, "N", "S")} ${one(p.lon, "E", "W")}"
}
