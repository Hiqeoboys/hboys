package id.nama.hiqeo.feature.tracking.domain

import java.util.Locale
import kotlin.math.roundToLong

// Port 1:1 dari app/lib/features/tracking/domain/session_distance_validator.dart (tanpa pesan impor Strava, Fase 6).

/** Pendakian wajib melebihi 1.000 m. */
const val MIN_HIKING_DISTANCE_EXCLUSIVE_M = 1000.0

/** Jogging minimal 500 m. */
const val MIN_JOGGING_DISTANCE_INCLUSIVE_M = 500.0

const val SESSION_DISTANCE_TOO_SHORT_CODE = "SESSION_DISTANCE_TOO_SHORT"
const val SHORT_SESSION_DISCARDED_MESSAGE = "Sesi dibuang karena jarak di bawah batas minimum."

fun isValidSessionDistance(activityType: String, distanceM: Double): Boolean {
    if (!distanceM.isFinite() || distanceM <= 0) return false
    return if (TrackingSession.normalizeActivityType(activityType) == TrackingSession.ACTIVITY_JOGGING) {
        distanceM >= MIN_JOGGING_DISTANCE_INCLUSIVE_M
    } else {
        distanceM > MIN_HIKING_DISTANCE_EXCLUSIVE_M
    }
}

fun isSessionValidForPersistence(session: TrackingSession) = isValidSessionDistance(session.activityType, session.distanceM)

fun formatSessionDistanceForNotice(distanceM: Double): String {
    if (!distanceM.isFinite() || distanceM <= 0) return "0 m"
    if (distanceM < 1000.0) return "${distanceM.roundToLong()} m"
    if (distanceM == 1000.0) return "1.000 m"
    return String.format(Locale.ROOT, "%.2f", distanceM / 1000.0).replace('.', ',') + " km"
}

fun minimumDistanceRequirementText(activityType: String) =
    if (TrackingSession.normalizeActivityType(activityType) == TrackingSession.ACTIVITY_JOGGING) {
        "Jogging minimal 500 m"
    } else {
        "Pendakian minimal melebihi 1 km"
    }

fun shortSessionConfirmMessage(activityType: String, distanceM: Double) =
    "Jarak saat ini ${formatSessionDistanceForNotice(distanceM)}. ${minimumDistanceRequirementText(activityType)}. " +
        "Jika diakhiri sekarang, sesi tidak akan disimpan ke riwayat."
