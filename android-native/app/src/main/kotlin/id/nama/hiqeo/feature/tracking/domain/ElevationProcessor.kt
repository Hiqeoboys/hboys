package id.nama.hiqeo.feature.tracking.domain

// Port 1:1 dari app/lib/features/tracking/domain/elevation_processor.dart.

/**
 * Total tanjakan/turunan dengan anchor hysteresis: 3 m bila barometer, 8 m bila GPS murni,
 * dan perpindahan horizontal minimal [minHorizontalStepM] agar goyangan HP saat diam = 0 m.
 */
class ElevationProcessor(
    thresholdM: Double? = null,
    val minHorizontalStepM: Double = 4.0,
    val useBarometer: Boolean = false,
) {
    val thresholdM: Double = thresholdM ?: if (useBarometer) BAROMETER_THRESHOLD_M else GPS_THRESHOLD_M
    private var reference: Double? = null
    private var refDistanceM: Double? = null
    var gainMeters = 0.0
        private set
    var lossMeters = 0.0
        private set

    /** Mengakhiri referensi sementara (mis. jeda manual) tanpa menghapus total. */
    fun breakSegment() {
        reference = null
        refDistanceM = null
    }

    fun add(altitudeM: Double, cumulativeDistanceM: Double? = null) {
        val ref = reference
        if (ref == null) {
            reference = altitudeM
            refDistanceM = cumulativeDistanceM
            return
        }
        val refDistance = refDistanceM
        if (cumulativeDistanceM != null && refDistance != null && cumulativeDistanceM - refDistance < minHorizontalStepM) return
        val diff = altitudeM - ref
        if (diff >= thresholdM) {
            gainMeters += diff
        } else if (diff <= -thresholdM) {
            lossMeters += -diff
        } else {
            return
        }
        reference = altitudeM
        if (cumulativeDistanceM != null) refDistanceM = cumulativeDistanceM
    }

    companion object {
        const val BAROMETER_THRESHOLD_M = 3.0
        const val GPS_THRESHOLD_M = 8.0
    }
}
