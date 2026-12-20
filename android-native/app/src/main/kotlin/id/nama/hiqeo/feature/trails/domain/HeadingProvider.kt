package id.nama.hiqeo.feature.trails.domain

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

// Port dari heading_provider.dart dan compass/domain/compass_calibration.dart. Langganan sensor
// ada di feature/trails/sensor/CompassSensor.kt; kelas ini murni agar bisa diuji di JVM.

fun normalizeHeading(degrees: Double): Double {
    val normalized = degrees % 360
    return if (normalized < 0) normalized + 360 else normalized
}

fun applyHeadingOffset(headingDegrees: Double, offsetDegrees: Double) = normalizeHeading(headingDegrees + offsetDegrees)

fun offsetForReference(rawHeadingDegrees: Double, referenceHeadingDegrees: Double) =
    normalizeHeading(referenceHeadingDegrees - rawHeadingDegrees)

enum class CompassAccuracyQuality { High, Medium, Low, Unknown }

fun compassAccuracyQuality(accuracyDegrees: Double) = when {
    accuracyDegrees < 0 -> CompassAccuracyQuality.Unknown
    accuracyDegrees <= 15 -> CompassAccuracyQuality.High
    accuracyDegrees <= 30 -> CompassAccuracyQuality.Medium
    else -> CompassAccuracyQuality.Low
}

enum class HeadingSource {
    /** Course GPS saat bergerak di atas ambang kecepatan. */
    GpsCourse,
    /** Magnetometer saat diam atau lambat. */
    Compass,
}

data class HeadingReading(
    /** 0..360 derajat searah jarum jam dari utara. */
    val headingDeg: Double,
    val source: HeadingSource,
    val accuracyDeg: Double? = null,
    /** Akurasi kompas > 30° atau tidak diketahui. */
    val needsCalibration: Boolean = false,
)

/** Memilih course GPS saat bergerak (> [headingSpeedThresholdMps]) dan kompas ber-low-pass saat diam. */
class HeadingProvider(
    val headingSpeedThresholdMps: Double = 1.0,
    val lowPassAlpha: Double = 0.25,
) {
    private val state = MutableStateFlow<HeadingReading?>(null)
    val readings: StateFlow<HeadingReading?> = state.asStateFlow()
    val currentReading: HeadingReading? get() = state.value

    private var lastFix: TrackPoint? = null
    private var filteredCompassHeading: Double? = null
    private var lastCompassAccuracy: Double? = null
    private var lastNeedsCalibration = false

    fun updateGpsFix(fix: TrackPoint) {
        lastFix = fix
        val speed = fix.speedMps
        val heading = fix.heading
        if (speed != null && speed > headingSpeedThresholdMps && heading != null && heading.isFinite()) {
            state.value = HeadingReading(normalizeHeading(heading), HeadingSource.GpsCourse, fix.accuracyM, false)
            return
        }
        emitCompassReading()
    }

    /** Masukan kompas mentah: dari [id.nama.hiqeo.feature.trails.sensor.CompassSensor] atau tes. */
    fun updateCompassRaw(rawHeadingDeg: Double, accuracyDeg: Double? = null) {
        if (!rawHeadingDeg.isFinite()) return
        lastCompassAccuracy = accuracyDeg
        lastNeedsCalibration = accuracyDeg == null || accuracyDeg < 0 || accuracyDeg > 30.0
        val raw = normalizeHeading(rawHeadingDeg)
        val prev = filteredCompassHeading
        // Low-pass melingkar agar batas 0/360° mulus.
        filteredCompassHeading = if (prev == null) raw else normalizeHeading(prev + lowPassAlpha * (((raw - prev + 540) % 360) - 180))
        val speed = lastFix?.speedMps
        if (speed == null || speed <= headingSpeedThresholdMps) emitCompassReading()
    }

    private fun emitCompassReading() {
        val heading = filteredCompassHeading ?: return
        state.value = HeadingReading(heading, HeadingSource.Compass, lastCompassAccuracy, lastNeedsCalibration)
    }
}
