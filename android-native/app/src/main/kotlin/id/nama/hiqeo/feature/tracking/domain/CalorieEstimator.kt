package id.nama.hiqeo.feature.tracking.domain

import java.time.Duration
import java.time.Instant
import kotlin.math.max

// Port 1:1 dari app/lib/features/tracking/domain/calorie_estimator.dart. Ini PERKIRAAN, bukan pengukuran.

/** Estimasi kalori berbasis MET. */
fun estimateKcal(weightKg: Double, movingTime: Duration, avgGradePercent: Double = 0.0, packKg: Double = 0.0): Double {
    val met = (4.5 + 0.3 * max(0.0, avgGradePercent)).coerceIn(3.0, 10.0)
    val hours = movingTime.seconds / 3600.0
    return met * (weightKg + packKg) * hours
}

/** Kecepatan minimum (m/s) agar kalori dihitung. */
const val CALORIE_MIN_SPEED_MPS = 0.3

/** Berat badan bawaan (kg) bila profil belum diisi. */
const val DEFAULT_WEIGHT_KG = 65.0

/**
 * Kkal per kg untuk satu interval memakai persamaan jalan ACSM
 * (VO2 = 3,5 + 0,1·v + 1,8·v·kemiringan, v m/menit; kkal/mnt = VO2·berat/1000·5).
 * Di bawah 20 m/menit dipakai MET 2,0; di atas 130 m/menit MET = km/jam (7–18).
 */
fun acsmKcalPerKg(speedMps: Double, grade: Double, seconds: Double): Double {
    if (seconds <= 0 || speedMps < CALORIE_MIN_SPEED_MPS) return 0.0
    val vPerMin = speedMps * 60.0
    val minutes = seconds / 60.0
    if (vPerMin < 20) return (2.0 * 3.5) / 1000.0 * 5.0 * minutes
    if (vPerMin > 130) {
        val met = (speedMps * 3.6).coerceIn(7.0, 18.0)
        return (met * 3.5) / 1000.0 * 5.0 * minutes
    }
    val vo2 = max(3.5, 3.5 + 0.1 * vPerMin + 1.8 * vPerMin * grade)
    return vo2 / 1000.0 * 5.0 * minutes
}

/** Mengakumulasi kkal/kg per interval waktu bergerak. */
class KcalAccumulator(val maxGap: Duration = Duration.ofSeconds(30)) {
    private var lastT: Instant? = null
    var kcalPerKg = 0.0
        private set

    fun breakSegment() {
        lastT = null
    }

    /** [speedMps] null berarti kecepatan belum diketahui (tidak menambah). */
    fun add(t: Instant, speedMps: Double?, grade: Double) {
        val last = lastT
        lastT = t
        if (last == null || speedMps == null) return
        val dt = Duration.between(last, t)
        if (dt <= Duration.ZERO || dt > maxGap) return
        kcalPerKg += acsmKcalPerKg(speedMps, grade, dt.toMillis() / 1000.0)
    }
}
