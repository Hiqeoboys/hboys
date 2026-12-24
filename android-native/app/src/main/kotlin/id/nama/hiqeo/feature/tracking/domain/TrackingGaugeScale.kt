package id.nama.hiqeo.feature.tracking.domain

import java.time.Duration
import java.time.Instant
import java.util.Locale
import kotlin.math.abs
import kotlin.math.ceil

// Port `computeJoggingPaceGaugeScale`, `computeHikingVerticalGaugeScale`, dan `JoggingDisplayMetrics` tracking_view_data.dart.

/** Rentang pengukur garis: kiri = lambat, kanan = cepat; [normalized] 0..1 di antaranya. */
data class GaugeScale(val leftLabel: String, val rightLabel: String, val normalized: Float)

private fun clock(seconds: Int) = String.format(Locale.ROOT, "%02d:%02d", seconds / 60, seconds % 60)

/** Rentang selebar 5 menit per km yang memuat pace saat ini (05:00–01:00 untuk pace di bawah 5 menit). */
fun joggingPaceScale(secondsPerKm: Double?, active: Boolean): GaugeScale {
    if (!active || secondsPerKm == null || !secondsPerKm.isFinite() || secondsPerKm <= 0) return GaugeScale("10:00", "05:00", 0f)
    val (slow, fast) = if (secondsPerKm <= 300) {
        300 to 60
    } else {
        ceil((secondsPerKm - 1e-6) / 300).toInt().coerceIn(2, 12).let { it * 300 to (it - 1) * 300 }
    }
    return GaugeScale(clock(slow), clock(fast), ((slow - secondsPerKm) / (slow - fast)).coerceIn(0.0, 1.0).toFloat())
}

/** Rentang kecepatan vertikal yang memuat nilai saat ini; label bertanda minus saat turun. */
fun hikingVerticalScale(metersPerHour: Double?, active: Boolean): GaugeScale {
    if (!active || metersPerHour == null || !metersPerHour.isFinite() || abs(metersPerHour) < 1e-3) return GaugeScale("0 m/jam", "300 m/jam", 0f)
    val speed = abs(metersPerHour).coerceAtMost(MAX_VERTICAL_SPEED)
    val (low, high) = when {
        speed <= 300 -> 0 to 300
        speed <= 600 -> 300 to 600
        speed <= 1000 -> 600 to 1000
        else -> ceil((speed - 1e-6) / 500).toInt().coerceIn(3, 6).let { (it - 1) * 500 to it * 500 }
    }
    val sign = if (metersPerHour < 0) "-" else ""
    fun label(value: Int) = (if (value == 0) "0" else sign + formatElevationValue(value.toDouble())) + " m/jam"
    return GaugeScale(label(low), label(high), ((speed - low) / (high - low)).coerceIn(0.0, 1.0).toFloat())
}

fun formatVerticalSpeedValue(metersPerHour: Double?): String =
    if (metersPerHour == null || !metersPerHour.isFinite()) "--" else formatElevationValue(metersPerHour.coerceIn(-MAX_VERTICAL_SPEED, MAX_VERTICAL_SPEED))

/** GPS pernah terkunci pada sesi ini. */
fun hasGpsFix(status: TrackingStatus?): Boolean = status != null && (status.hasValidFix || status.pointCount > 0)

/** Pace jogging saat ini; null saat diam, dijeda, atau titik GPS terakhir lebih lama dari 10 detik. */
fun livePace(status: TrackingStatus?, now: Instant): Double? {
    if (status == null || status.isPaused || !status.isMoving) return null
    val fixAt = status.lastValidFixAtUtc ?: return null
    return if (Duration.between(fixAt, now) > Duration.ofSeconds(10)) null else status.paceSecPerKm
}

private const val MAX_VERTICAL_SPEED = 3000.0
