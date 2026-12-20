package id.nama.hiqeo.feature.tracking.domain

import java.time.Duration
import java.time.Instant

// Port 1:1 dari app/lib/features/tracking/domain/auto_pause_detector.dart.

/** Mendeteksi berhenti/bergerak untuk waktu bergerak. Mulai dalam kondisi diam. */
class AutoPauseDetector(
    val pauseBelowMps: Double = 0.45,
    val resumeAboveMps: Double = 0.45,
    val pauseAfter: Duration = Duration.ofSeconds(4),
    /** Selisih antar update lebih besar dari ini (sinyal hilang) tidak dihitung bergerak. */
    val maxGap: Duration = Duration.ofSeconds(60),
) {
    private var lastT: Instant? = null
    private var slowSince: Instant? = null

    var isMoving = false
        private set
    var movingTime: Duration = Duration.ZERO
        private set

    /** Jeda manual: jeda tidak dihitung sebagai waktu bergerak saat dilanjutkan. */
    fun onManualPause() {
        lastT = null
        isMoving = false
        slowSince = null
    }

    /** Fix ditolak movement gate: waktu berhenti tidak dihitung dan [lastT] tetap maju. */
    fun onStationaryFix(t: Instant) {
        val last = lastT
        if (last == null || t.isAfter(last)) lastT = t
        isMoving = false
        slowSince = null
    }

    fun update(t: Instant, speedMps: Double) {
        val last = lastT
        lastT = t
        if (last == null) {
            isMoving = speedMps >= resumeAboveMps
            return
        }
        val dt = Duration.between(last, t)
        if (dt.isNegative) return
        if (isMoving) {
            if (speedMps < pauseBelowMps) {
                val since = slowSince ?: last.also { slowSince = it }
                if (Duration.between(since, t) >= pauseAfter) {
                    isMoving = false
                    return
                }
            } else {
                slowSince = null
            }
            if (dt <= maxGap) movingTime += dt
        } else if (speedMps >= resumeAboveMps) {
            isMoving = true
            slowSince = null
            if (dt <= maxGap) movingTime += dt
        }
    }
}
