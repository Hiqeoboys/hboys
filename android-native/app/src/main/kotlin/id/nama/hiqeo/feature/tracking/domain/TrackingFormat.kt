package id.nama.hiqeo.feature.tracking.domain

import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlin.math.roundToLong

// Port dari app/lib/features/tracking/presentation/tracking_view_data.dart dan
// buildTrackingNotificationContent (app/lib/infrastructure/tracking/android_foreground_tracking_backend.dart).

fun formatTimer(seconds: Int): String {
    val safe = seconds.coerceAtLeast(0)
    return String.format(Locale.ROOT, "%02d:%02d:%02d", safe / 3600, safe % 3600 / 60, safe % 60)
}

private fun decimal(value: Double, digits: Int) = String.format(Locale.ROOT, "%.${digits}f", value).replace('.', ',')

fun formatDistanceValue(meters: Double): String = decimal(meters / 1000, 1)

fun formatJoggingDistanceKm(meters: Double): String = decimal(((if (meters.isFinite() && meters > 0) meters else 0.0) / 1000.0).coerceIn(0.0, 9999.0), 2)

fun formatElevationValue(meters: Double): String {
    val value = meters.roundToLong()
    val digits = abs(value).toString()
    val grouped = digits.reversed().chunked(3).joinToString(".").reversed()
    return if (value < 0) "-$grouped" else grouped
}

/** Menit:detik per km; "—" di luar 3:00–60:00. */
fun formatPaceValue(secondsPerKm: Double?): String {
    if (secondsPerKm == null || !secondsPerKm.isFinite() || secondsPerKm < 180 || secondsPerKm > 3600) return "—"
    val seconds = secondsPerKm.roundToInt()
    return "${seconds / 60}:${(seconds % 60).toString().padStart(2, '0')}"
}

data class TrackingNotificationContent(val title: String, val text: String)

fun buildTrackingNotificationContent(
    activityType: String,
    status: TrackingStatus?,
    movingSeconds: Int,
    progress: NextPostProgress?,
    isDescentMode: Boolean = false,
    isPaused: Boolean = false,
    mountainName: String? = null,
    trailName: String? = null,
): TrackingNotificationContent {
    if (!isDescentMode && TrackingSession.normalizeActivityType(activityType) == TrackingSession.ACTIVITY_JOGGING) {
        val pace = formatPaceValue(status?.paceSecPerKm).let { if (it == "—") "--:--" else it }
        val core = "Waktu ${formatTimer(movingSeconds)} · ${formatJoggingDistanceKm(status?.distanceM ?: 0.0)} km · Pace $pace/km"
        return TrackingNotificationContent(if (isPaused) "Jogging dijeda" else "Merekam jogging", if (isPaused) "Jeda · $core" else core)
    }
    val mountain = mountainName?.trim().orEmpty()
    val trail = trailName?.trim().orEmpty()
    val tag = when {
        isPaused -> "Dijeda"
        isDescentMode -> "Turun"
        else -> "Naik"
    }
    val title = when {
        mountain.isNotEmpty() && trail.isNotEmpty() -> "$mountain · $trail · $tag"
        mountain.isNotEmpty() -> "$mountain · $tag"
        trail.isNotEmpty() -> "$trail · $tag"
        isPaused -> "Tracking dijeda"
        isDescentMode -> "Pendakian · Turun"
        else -> "Pendakian · Naik"
    }
    val pct = (progress?.percent ?: 0).coerceIn(0, 100)
    val target = progress?.nextPostName?.trim()?.takeIf { it.isNotEmpty() } ?: if (isDescentMode) "Basecamp" else "Puncak"
    return TrackingNotificationContent(title, if (isPaused) "Tracking dijeda · $pct% menuju $target" else "$pct% menuju $target")
}
