package id.nama.hiqeo.feature.tracking.domain

import id.nama.hiqeo.feature.trails.domain.TrackPoint
import java.time.Instant

// Port dari app/lib/features/tracking/domain/tracking_diagnostics.dart. toMap/fromMap tidak di-port:
// native tidak mengirim diagnosa lintas isolate.

/** Hitungan dan data fix terakhir untuk diagnosa pipeline lokasi. */
class TrackingDiagnostics {
    var received = 0
    var accepted = 0
    var rejectedMocked = 0
    var rejectedAccuracy = 0
    var rejectedDuplicateTime = 0
    var rejectedJump = 0
    var rejectedJitter = 0

    /** Rata-rata bergerak (10 fix) akurasi horizontal, meter. */
    var avgAccuracyM: Double? = null
    var lastReject: FixRejectReason? = null
    var lastAccuracyM: Double? = null
    var lastIsMocked = false
    var lastReceivedAtUtc: Instant? = null

    val rejected: Int get() = rejectedMocked + rejectedAccuracy + rejectedDuplicateTime + rejectedJump + rejectedJitter

    fun lastFixAgeSeconds(nowUtc: Instant): Double? = lastReceivedAtUtc?.let { millisBetween(it, nowUtc) / 1000.0 }

    fun record(p: TrackPoint, reason: FixRejectReason?) {
        received++
        when (reason) {
            null -> accepted++
            FixRejectReason.Mocked -> rejectedMocked++
            FixRejectReason.Accuracy -> rejectedAccuracy++
            FixRejectReason.DuplicateTime -> rejectedDuplicateTime++
            FixRejectReason.Jump -> rejectedJump++
            FixRejectReason.Jitter -> rejectedJitter++
        }
        lastReject = reason
        lastAccuracyM = p.accuracyM
        lastIsMocked = p.isMocked
        lastReceivedAtUtc = p.receivedAtUtc ?: p.timestampUtc
        val previous = avgAccuracyM
        avgAccuracyM = if (previous == null) p.accuracyM else previous + (p.accuracyM - previous) / 10
    }
}
