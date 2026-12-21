package id.nama.hiqeo.feature.profile.domain

import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionStatus
import id.nama.hiqeo.feature.tracking.domain.isSessionValidForPersistence
import java.util.Locale
import kotlin.math.abs
import kotlin.math.floor

// Port 1:1 dari app/lib/features/profile/domain/profile_summary.dart. Profil dan Riwayat menjumlahkan angka yang sama.

fun isMeaningfulCompletedSession(session: TrackingSession): Boolean =
    session.status == TrackingSessionStatus.Completed && isSessionValidForPersistence(session)

fun canonicalSessionElevationGain(session: TrackingSession): Double =
    session.elevationGainM.takeIf { it.isFinite() && it > 0 } ?: 0.0

fun validCompletedHikingSessions(sessions: Iterable<TrackingSession>): List<TrackingSession> =
    sessions.filter { isMeaningfulCompletedSession(it) && !it.isJogging }

/** Ringkasan lokal Profil: hanya pendakian (bukan jogging) selesai yang valid. */
data class ProfileSummary(val hikeCount: Int, val distanceM: Double, val elevationGainM: Double, val maxElevationM: Double = 0.0) {
    val hikeCountLabel: String get() = "$hikeCount"
    val distanceLabel: String get() = formatProfileDistance(distanceM)
    val elevationGainLabel: String get() = "${grouped(dartRound(elevationGainM))} m"

    val distanceKmDigits: String
        get() {
            val km = (if (distanceM.isFinite() && distanceM > 0) distanceM else 0.0) / 1000
            return when {
                km <= 0.05 -> "0"
                km >= 10 -> "${dartRound(km)}"
                else -> String.format(Locale.ROOT, "%.1f", km)
            }
        }

    val maxElevationDigits: String get() = "${dartRound(maxElevationM)}"

    companion object {
        val EMPTY = ProfileSummary(0, 0.0, 0.0, 0.0)

        fun fromSessions(sessions: Iterable<TrackingSession>): ProfileSummary {
            var count = 0
            var distance = 0.0
            var gain = 0.0
            var maxElevation = 0.0
            for (s in validCompletedHikingSessions(sessions)) {
                count++
                if (s.distanceM.isFinite() && s.distanceM > 0) distance += s.distanceM
                gain += canonicalSessionElevationGain(s)
                val ele = s.maxElevationM
                if (ele != null && ele.isFinite() && ele > maxElevation) maxElevation = ele
            }
            return ProfileSummary(count, distance, gain, maxElevation)
        }
    }
}

fun formatProfileDistance(meters: Double): String {
    val km = (if (meters.isFinite() && meters > 0) meters else 0.0) / 1000
    if (km >= 10) return "${grouped(dartRound(km))} km"
    val text = String.format(Locale.ROOT, "%.1f", km).replace('.', ',')
    return if (text == "0,0") "0 km" else "$text km"
}

/** Dart `round()`: setengah menjauhi nol. */
private fun dartRound(v: Double): Long = if (v >= 0) floor(v + 0.5).toLong() else -floor(-v + 0.5).toLong()

/** Pemisah ribuan titik; minus memakai U+2212 seperti Flutter. */
private fun grouped(value: Long): String {
    if (value == 0L) return "0"
    val digits = abs(value).toString()
    val buffer = StringBuilder()
    for (i in digits.indices) {
        if (i > 0 && (digits.length - i) % 3 == 0) buffer.append('.')
        buffer.append(digits[i])
    }
    return if (value < 0) "−$buffer" else buffer.toString()
}
