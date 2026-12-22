package id.nama.hiqeo.feature.history.domain

import id.nama.hiqeo.core.format.groupDigits
import id.nama.hiqeo.core.geo.distanceMeters
import id.nama.hiqeo.feature.achievements.domain.gradeAdjustedCostRatio
import id.nama.hiqeo.feature.tracking.domain.CALORIE_MIN_SPEED_MPS
import id.nama.hiqeo.feature.tracking.domain.DEFAULT_WEIGHT_KG
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.acsmKcalPerKg
import id.nama.hiqeo.feature.tracking.domain.estimateKcal
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import java.time.Duration
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

// Port SessionSportScienceReport (app/lib/features/analytics/domain/sport_science_analytics.dart).

/** Lama waktu per jenis medan; [estimated] = dibagi dari ringkasan elevasi karena titik GPS tidak cukup. */
data class TerrainSeconds(val uphill: Int, val flat: Int, val downhill: Int, val stopped: Int, val estimated: Boolean) {
    val total: Int get() = uphill + flat + downhill + stopped
}

/** Satu kilometer: [pace] apa adanya, [gap] = pace setara jalan datar (detik per km). */
data class KmSplit(val label: String, val distanceM: Double, val gainM: Double, val pace: Double, val gap: Double)

data class SplitReport(val splits: List<KmSplit>, val averageGap: Double?, val note: String)

data class RecoveryEstimate(val kcal: Double, val fluidMl: Int, val note: String)

data class SessionReport(val terrain: TerrainSeconds, val splits: SplitReport, val recovery: RecoveryEstimate) {
    companion object {
        fun from(session: TrackingSession, points: List<TrackPoint>) = SessionReport(terrain(session, points), splits(points), recovery(session, points))
    }
}

/** Satu interval antartitik; [grade] null bila salah satu ketinggian tidak ada. */
private class Step(val seconds: Double, val meters: Double, val climbM: Double?) {
    val speed get() = meters / seconds
    val grade get() = climbM?.takeIf { meters >= 0.5 }?.div(meters)
}

private fun steps(points: List<TrackPoint>): List<Step> = points.zipWithNext().mapNotNull { (a, b) ->
    val seconds = Duration.between(a.timestampUtc, b.timestampUtc).toMillis() / 1000.0
    if (seconds <= 0) return@mapNotNull null
    val from = a.altitudeM
    val to = b.altitudeM
    Step(seconds, distanceMeters(a.position, b.position), if (from != null && to != null) to - from else null)
}

private fun terrain(session: TrackingSession, points: List<TrackPoint>): TerrainSeconds {
    val wall = max(session.movingSeconds.toLong(), session.endedAtUtc?.let { Duration.between(session.startedAtUtc, it).seconds } ?: 0).toInt()
    var up = 0.0
    var flat = 0.0
    var down = 0.0
    var stopped = 0.0
    for (step in steps(points)) {
        val grade = step.grade ?: 0.0
        when {
            step.seconds > 60 || step.speed < 0.25 -> stopped += step.seconds
            grade > 0.03 -> up += step.seconds
            grade < -0.03 -> down += step.seconds
            else -> flat += step.seconds
        }
    }
    if (up + flat + down <= 0) return terrainFromSummary(session, wall)
    val unaccounted = max(0.0, wall - (up + flat + down + stopped))
    return TerrainSeconds(up.roundToInt(), flat.roundToInt(), down.roundToInt(), (stopped + unaccounted).roundToInt(), estimated = false)
}

private fun terrainFromSummary(session: TrackingSession, wall: Int): TerrainSeconds {
    val moving = max(0, session.movingSeconds)
    val distance = max(1.0, session.distanceM)
    val up = (session.elevationGainM / distance * 3.2).coerceIn(0.0, 0.70)
    val down = (session.elevationLossM / distance * 2.8).coerceIn(0.0, 0.65)
    val scale = if (up + down > 0.85) 0.85 / (up + down) else 1.0
    val upSeconds = (moving * up * scale).roundToInt()
    val downSeconds = (moving * down * scale).roundToInt()
    return TerrainSeconds(upSeconds, max(0, moving - upSeconds - downSeconds), downSeconds, max(0, wall - moving), estimated = true)
}

private fun splits(points: List<TrackPoint>): SplitReport {
    val splits = mutableListOf<KmSplit>()
    var meters = 0.0
    var seconds = 0.0
    var gain = 0.0
    var flatSeconds = 0.0
    fun flush() {
        val km = meters / 1000
        val label = if (meters >= 850) "KM ${splits.size + 1}" else "${String.format(java.util.Locale.ROOT, "%.1f", km).replace('.', ',')} km"
        splits += KmSplit(label, meters, gain, seconds / km, (flatSeconds / km).coerceIn(180.0, 3600.0))
        meters = 0.0
        seconds = 0.0
        gain = 0.0
        flatSeconds = 0.0
    }
    for (step in steps(points)) {
        if (step.seconds > 60 || step.meters < 0.5) continue
        val cost = gradeAdjustedCostRatio(step.grade ?: 0.0)
        var left = step.meters
        // Satu interval bisa melewati batas kilometer, jadi waktu dan tanjakannya dibagi menurut jarak.
        while (left > 0) {
            val take = min(left, 1000.0 - meters)
            val share = take / step.meters
            meters += take
            seconds += step.seconds * share
            gain += max(0.0, step.climbM ?: 0.0) * share
            flatSeconds += step.seconds * share / cost
            left -= take
            if (meters >= 999.9) flush()
        }
    }
    if (meters >= if (splits.isEmpty()) 200.0 else 250.0) flush()
    if (splits.isEmpty()) return SplitReport(splits, null, "Titik GPS per kilometer belum cukup untuk memecah split rute.")
    val slowest = splits.maxBy { it.gap }
    val fastest = splits.minBy { it.gap }
    val note = when {
        splits.size < 2 -> "Sesi di bawah 2 km cukup singkat. Konsistensi ritme terlihat jelas saat jarak melampaui 2 km."
        (slowest.gap - fastest.gap) / fastest.gap >= 0.20 -> "Pace tersesuaikan paling melambat di ${if (slowest.distanceM >= 850) slowest.label else "${slowest.label} terakhir"}. Turunkan ritme lebih awal pada sesi berikutnya."
        else -> "Ritme Grade-Adjusted Pace (GAP) cukup stabil di sepanjang ${splits.size} split."
    }
    return SplitReport(splits, splits.sumOf { it.gap * it.distanceM } / splits.sumOf { it.distanceM }, note)
}

private fun recovery(session: TrackingSession, points: List<TrackPoint>): RecoveryEstimate {
    val packKg = if (session.isJogging) 0.0 else 5.0
    val weightKg = DEFAULT_WEIGHT_KG
    val load = weightKg + packKg
    val terrainFactor = if (session.isJogging) 1.0 else 1.1
    var kcal = 0.0
    for (step in steps(points)) {
        if (step.seconds > 60 || step.speed < CALORIE_MIN_SPEED_MPS) continue
        val grade = (step.grade ?: 0.0).coerceIn(-0.30, 0.35)
        kcal += if (session.isJogging && step.speed > 2.2) {
            acsmKcalPerKg(step.speed, grade, step.seconds) * load
        } else {
            // Persamaan Pandolf (watt), lalu 0,01433 kkal per menit per watt.
            val v = step.speed.coerceIn(0.3, 4.0)
            val pack = packKg / weightKg
            val watts = 1.5 * weightKg + 2.0 * load * pack * pack + terrainFactor * load * (1.5 * v * v + 0.35 * v * max(0.0, grade * 100))
            watts * 0.01433 * step.seconds / 60
        }
    }
    if (kcal <= 0 && session.movingSeconds > 0) {
        val gradePercent = if (session.distanceM > 1) session.elevationGainM / session.distanceM * 100 else 0.0
        kcal = estimateKcal(weightKg, Duration.ofSeconds(session.movingSeconds.toLong()), gradePercent, packKg)
    }
    val fluid = ((session.movingSeconds / 3600.0 * 550 + kcal * 0.45).coerceIn(250.0, 6000.0) / 50).roundToInt() * 50
    val note = when {
        session.elevationLossM >= 500 ->
            "Turunan panjang (${groupDigits(session.elevationLossM.roundToInt())} m) membebani otot paha depan (eksentrik). Peregangan ringan dan istirahat 24–48 jam membantu pemulihan sendi lutut."
        session.elevationGainM >= 500 || kcal >= 900 ->
            "Beban tanjakan dan energi cukup tinggi. Penuhi protein 20–30 gram dalam 2 jam setelah turun serta minum bertahap dengan elektrolit."
        else -> "Sesi kategori ringan hingga menengah. Ganti cairan secara bertahap dan lakukan pendinginan singkat untuk menjaga kelenturan betis."
    }
    return RecoveryEstimate(kcal, fluid, note)
}
