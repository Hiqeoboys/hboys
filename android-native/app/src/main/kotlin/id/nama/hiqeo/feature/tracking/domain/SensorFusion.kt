package id.nama.hiqeo.feature.tracking.domain

import kotlin.math.max
import kotlin.math.pow

// Port dari app/lib/infrastructure/location/barometer_altitude.dart dan pedometer_step_counter.dart (inti hitungannya).

/** Ketinggian barometrik (rata-rata 3 sampel tekanan) yang dikalibrasi sekali ke ketinggian GPS yang bagus. */
class BarometerAltitude {
    private val window = ArrayDeque<Double>()
    private var pressureHpa: Double? = null
    private var offset: Double? = null

    val hasReading: Boolean get() = pressureHpa != null

    fun onPressure(hpa: Double) {
        if (!hpa.isFinite() || hpa <= 0) return
        window.addLast(hpa)
        if (window.size > 3) window.removeFirst()
        pressureHpa = window.average()
    }

    /** null bila belum ada tekanan atau kalibrasi pertama belum punya fix GPS yang layak. */
    fun altitudeFor(gpsAltitudeM: Double?, accuracyM: Double, altitudeAccuracyM: Double?): Double? {
        val pressure = pressureHpa?.takeIf { it > 0 } ?: return null
        val barometric = 44330.0 * (1.0 - (pressure / 1013.25).pow(0.1903))
        val calibration = offset
        if (calibration == null) {
            val gpsOk = gpsAltitudeM != null && accuracyM.isFinite() && accuracyM <= 30.0 &&
                (altitudeAccuracyM == null || altitudeAccuracyM <= 25.0)
            if (!gpsOk) return null
            offset = gpsAltitudeM - barometric
            return gpsAltitudeM
        }
        return barometric + calibration
    }

    companion object {
        const val REPORTED_ACCURACY_M = 1.5
    }
}

/** Langkah sesi dari `TYPE_STEP_COUNTER` kumulatif: baseline di event pertama, langkah saat jeda tidak dihitung. */
class StepTally {
    private var baseline: Int? = null
    private var lastRaw: Int? = null
    private var pauseStartRaw: Int? = null
    private var pausedOffset = 0

    var sessionSteps: Int = 0
        private set

    fun onRaw(raw: Int) {
        if (baseline == null) baseline = raw
        lastRaw = raw
        if (pauseStartRaw != null) return
        sessionSteps = max(0, raw - baseline!! - pausedOffset)
    }

    fun pause() {
        if (pauseStartRaw == null) pauseStartRaw = lastRaw ?: baseline ?: 0
    }

    fun resume() {
        val start = pauseStartRaw ?: return
        lastRaw?.let { pausedOffset += max(0, it - start) }
        pauseStartRaw = null
    }
}
