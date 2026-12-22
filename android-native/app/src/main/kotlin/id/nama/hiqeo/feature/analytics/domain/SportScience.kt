package id.nama.hiqeo.feature.analytics.domain

import id.nama.hiqeo.core.geo.distanceMeters
import id.nama.hiqeo.feature.achievements.domain.gradeAdjustedCostRatio
import id.nama.hiqeo.feature.achievements.domain.sessionTrainingLoad
import id.nama.hiqeo.feature.history.domain.HikeSample
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

// Port 1:1 bagian antar-sesi app/lib/features/analytics/domain/sport_science_analytics.dart, kecuali syarat beban dasar di computeAcwr. Semua angka adalah perkiraan.

enum class AcwrZone(val label: String, val explanation: String) {
    InsufficientData(
        "Data 28 hari belum cukup",
        "ACWR membandingkan beban 7 hari terakhir dengan rata-rata 4 minggu terakhir (100 m tanjakan dihitung setara 1 km datar).",
    ),
    Recovery("Fase Pemulihan", "Rasio di bawah 0,8 menandakan intensitas minggu ini lebih ringan, cocok untuk pemulihan setelah pendakian berat."),
    Optimal("Progres Optimal", "Rasio 0,8–1,3 menunjukkan kenaikan beban 7 hari terakhir selaras dengan kebugaran dasar 4 minggu terakhir."),
    Elevated("Beban Meningkat", "Beban latihan 7 hari terakhir berada sedikit di atas zona aman (0,8–1,3). Pantau rasa pegal sebelum menambah jarak."),
    HighRisk(
        "Waspada: Risiko Cedera Overuse",
        "Lonjakan beban minggu ini melebihi 1,5 kali rata-rata bulanan. Sisipkan hari pemulihan agar otot dan sendi sempat beradaptasi.",
    ),
}

data class WeeklyLoad(val label: String, val load: Double, val sessionCount: Int)

data class AcwrReport(val weeks: List<WeeklyLoad>, val ratio: Double?, val zone: AcwrZone)

data class DescentBar(val label: String, val lossM: Double)

data class EccentricReport(
    val bars: List<DescentBar>,
    val totalLossM: Double,
    val avgDescentSpeedMPerHour: Double?,
    val kneeLoadLabel: String,
    val guidance: String,
)

data class AltitudeVamReport(val below2000Seconds: Int, val mid2000To2500Seconds: Int, val above2500Seconds: Int, val steepVamMPerHour: Double?) {
    val totalSeconds: Int get() = below2000Seconds + mid2000To2500Seconds + above2500Seconds
    val note: String
        get() = if (steepVamMPerHour != null) {
            "VAM (kecepatan naik vertikal rata-rata) dihitung hanya pada segmen tanjakan nyata ≥ 5% (minimal +15 m dan ≥ 2 menit)."
        } else {
            "Belum ada segmen tanjakan nyata (minimal +15 m selama ≥ 2 menit dengan kemiringan ≥ 5%) pada sesi terpilih."
        }
}

/** GAP = pace setara medan datar. [driftPercent] positif berarti paruh kedua lebih lambat. */
data class FatigueDrift(val firstHalfGap: Double, val secondHalfGap: Double, val driftPercent: Double, val sessionsUsed: Int) {
    val guidance: String
        get() = when {
            driftPercent >= 12 -> "Grade-Adjusted Pace (GAP, yakni kecepatan setara medan datar) melambat cukup tajam di paruh kedua. Jadwalkan asupan karbohidrat dan jeda minum lebih rutin sejak paruh awal."
            driftPercent > 4 -> "Ada perlambatan ringan pada paruh kedua setelah efek tanjakan dinetralkan oleh perhitungan GAP. Kondisi daya tahan tergolong terjaga."
            driftPercent < -4 -> "Paruh kedua lebih kencang dibanding paruh pertama pada hitungan GAP. Pembagian tenaga sejak awal jalur sudah sangat baik."
            else -> "GAP paruh pertama dan kedua nyaris seimbang, menandakan pengaturan tempo yang stabil sepanjang jalur."
        }

    companion object {
        const val EMPTY_GUIDANCE = "Dibutuhkan minimal satu sesi ≥ 500 m dengan titik GPS lengkap untuk mengukur penurunan GAP antara paruh awal dan akhir."
    }
}

data class SportScienceReport(val acwr: AcwrReport, val eccentric: EccentricReport, val altitudeVam: AltitudeVamReport, val fatigue: FatigueDrift?) {
    companion object {
        /** [allSamples] untuk beban 28 hari, [rangeSamples] (terbaru dulu) untuk modul lain. */
        fun build(allSamples: List<HikeSample>, rangeSamples: List<HikeSample>, now: Instant, zone: ZoneId) = SportScienceReport(
            acwr = computeAcwr(allSamples, now, zone),
            eccentric = computeEccentric(rangeSamples, zone),
            altitudeVam = computeAltitudeVam(rangeSamples),
            fatigue = computeFatigueDrift(rangeSamples),
        )
    }
}

internal fun computeAcwr(samples: List<HikeSample>, now: Instant, zone: ZoneId): AcwrReport {
    val today = now.atZone(zone).toLocalDate()
    // Terlama ke terbaru: M-3, M-2, M-1, 7 hari terakhir.
    val loads = DoubleArray(4)
    val counts = IntArray(4)
    for ((session, _) in samples) {
        val age = ChronoUnit.DAYS.between(session.startedAtUtc.atZone(zone).toLocalDate(), today)
        if (age !in 0..27) continue
        val week = 3 - (age / 7).toInt()
        loads[week] += sessionTrainingLoad(session)
        counts[week]++
    }
    val chronic = loads.sum() / 4
    // Beda dari Flutter: tanpa beban di tiga minggu sebelumnya rasionya selalu tepat 4, peringatan cedera yang tidak berdasar.
    val hasBaseline = loads.take(3).sum() > 0
    val ratio = if (chronic >= 0.5 && hasBaseline) loads[3] / chronic else null
    val zoneOf = when {
        ratio == null -> AcwrZone.InsufficientData
        ratio > 1.5 -> AcwrZone.HighRisk
        ratio > 1.3 -> AcwrZone.Elevated
        ratio >= 0.8 -> AcwrZone.Optimal
        else -> AcwrZone.Recovery
    }
    return AcwrReport(listOf("M-3", "M-2", "M-1", "7 hr").mapIndexed { i, label -> WeeklyLoad(label, loads[i], counts[i]) }, ratio, zoneOf)
}

private class SustainedVertical(val verticalM: Double, val seconds: Double)

private const val MIN_SUSTAINED_VERTICAL_M = 15.0
private const val MIN_SUSTAINED_SECONDS = 120.0
private const val MIN_SUSTAINED_GRADE = 0.05

/** Total naik (atau turun) pada segmen yang benar-benar menanjak/menurun ≥ 5%, ≥ 15 m, dan ≥ 2 menit. */
private fun sustainedVertical(points: List<TrackPoint>, uphill: Boolean): SustainedVertical {
    // Rata-rata bergerak 5 titik, agar fluktuasi GPS di jalan datar tidak terbaca sebagai tanjakan curam.
    val altitude = points.mapIndexed { i, p ->
        if (p.altitudeM?.isFinite() != true) return@mapIndexed null
        points.subList(max(0, i - 2), min(points.size, i + 3)).mapNotNull { it.altitudeM?.takeIf(Double::isFinite) }.average()
    }
    var verticalM = 0.0
    var seconds = 0.0
    var segDist = 0.0
    var segSec = 0.0
    var segVert = 0.0
    var offSlopeDist = 0.0

    fun flush() {
        if (segVert >= MIN_SUSTAINED_VERTICAL_M && segSec >= MIN_SUSTAINED_SECONDS && segDist > 0 && segVert / segDist >= MIN_SUSTAINED_GRADE) {
            verticalM += segVert
            seconds += segSec
        }
        segDist = 0.0
        segSec = 0.0
        segVert = 0.0
        offSlopeDist = 0.0
    }

    for (i in 1 until points.size) {
        val dt = Duration.between(points[i - 1].timestampUtc, points[i].timestampUtc).toMillis() / 1000.0
        val dist = distanceMeters(points[i - 1].position, points[i].position)
        val from = altitude[i - 1]
        val to = altitude[i]
        if (dt <= 0 || dt > 60 || dist < 1.0 || dist / dt < 0.4 || from == null || to == null) {
            flush()
            continue
        }
        val vertical = if (uphill) to - from else from - to
        val grade = vertical / dist
        when {
            grade >= MIN_SUSTAINED_GRADE -> offSlopeDist = 0.0
            // Bagian datar pendek (≤ 40 m) di tengah satu segmen tetap dihitung.
            segDist > 0 && grade >= 0 && offSlopeDist + dist <= 40.0 -> offSlopeDist += dist
            else -> {
                flush()
                continue
            }
        }
        segDist += dist
        segSec += dt
        segVert += vertical
    }
    flush()
    return SustainedVertical(verticalM, seconds)
}

internal fun computeEccentric(samples: List<HikeSample>, zone: ZoneId): EccentricReport {
    if (samples.isEmpty()) {
        return EccentricReport(
            emptyList(), 0.0, null, "Belum ada data turunan",
            "Beban turun tercatat saat sesi memiliki penurunan elevasi nyata dengan titik GPS berketinggian.",
        )
    }
    val recent = samples.take(6).reversed()
    var descentM = 0.0
    var descentSec = 0.0
    val bars = recent.map { (session, points) ->
        val sustained = sustainedVertical(points, uphill = false)
        descentM += sustained.verticalM
        descentSec += sustained.seconds
        val day = session.startedAtUtc.atZone(zone)
        DescentBar("${day.dayOfMonth}/${day.monthValue}", if (session.elevationLossM > 0) session.elevationLossM else sustained.verticalM)
    }
    val total = bars.sumOf { it.lossM }
    val average = total / recent.size
    val speed = if (descentSec > 0) descentM / (descentSec / 3600) else null
    val (label, guidance) = when {
        speed == null && average < 300 -> (if (average > 0) "Ringan" else "Medan datar · ringan") to
            "Sesi terlalu datar atau singkat (turunan nyata < 15 m / < 2 menit) untuk menghitung kecepatan turun spesifik. Stres lutut tergolong ringan."
        average >= 700 || (speed != null && speed >= 520) -> "Tinggi · jaga lutut" to
            "Turunan curam menghasilkan beban eksentrik tinggi pada tempurung lutut (patellofemoral). Gunakan trekking pole dan perpendek langkah saat turun."
        average >= 300 -> "Menengah" to
            "Beban turunan berada di rentang wajar pendakian. Jaga kontrol paha depan dan hindari mengunci lutut saat menjejak batu."
        else -> "Ringan" to "Akumulasi penurunan masih ringan sehingga stres benturan pada sendi lutut relatif rendah."
    }
    return EccentricReport(bars, total, speed, label, guidance)
}

internal fun computeAltitudeVam(samples: List<HikeSample>): AltitudeVamReport {
    var below = 0.0
    var mid = 0.0
    var above = 0.0
    var gain = 0.0
    var seconds = 0.0
    for ((_, points) in samples) {
        for (i in 1 until points.size) {
            val dt = Duration.between(points[i - 1].timestampUtc, points[i].timestampUtc).toMillis() / 1000.0
            if (dt <= 0 || dt > 60) continue
            val from = points[i - 1].altitudeM ?: continue
            val to = points[i].altitudeM ?: continue
            val average = (from + to) / 2
            if (average > 2500) above += dt else if (average >= 2000) mid += dt else below += dt
        }
        val sustained = sustainedVertical(points, uphill = true)
        gain += sustained.verticalM
        seconds += sustained.seconds
    }
    val vam = if (gain >= MIN_SUSTAINED_VERTICAL_M && seconds >= MIN_SUSTAINED_SECONDS) gain / (seconds / 3600) else null
    return AltitudeVamReport(below.roundToInt(), mid.roundToInt(), above.roundToInt(), vam)
}

internal fun computeFatigueDrift(samples: List<HikeSample>): FatigueDrift? {
    // Indeks 0 = paruh pertama, 1 = paruh kedua.
    val dist = DoubleArray(2)
    val gapSec = DoubleArray(2)
    var used = 0
    for ((_, points) in samples) {
        if (points.size < 10) continue
        val cumulative = DoubleArray(points.size)
        for (i in 1 until points.size) cumulative[i] = cumulative[i - 1] + distanceMeters(points[i - 1].position, points[i].position)
        if (cumulative.last() < 500) continue
        val halfDist = DoubleArray(2)
        val halfSec = DoubleArray(2)
        for (i in 1 until points.size) {
            val dt = Duration.between(points[i - 1].timestampUtc, points[i].timestampUtc).toMillis() / 1000.0
            val segment = cumulative[i] - cumulative[i - 1]
            if (dt <= 0 || dt > 120 || segment < 0.5) continue
            val from = points[i - 1].altitudeM
            val to = points[i].altitudeM
            val grade = if (from != null && to != null) (to - from) / segment else 0.0
            val half = if ((cumulative[i] + cumulative[i - 1]) / 2 <= cumulative.last() / 2) 0 else 1
            halfDist[half] += segment
            halfSec[half] += dt / gradeAdjustedCostRatio(grade)
        }
        if (halfDist.all { it >= 200 } && halfSec.all { it > 0 }) {
            used++
            for (h in 0..1) {
                dist[h] += halfDist[h]
                gapSec[h] += halfSec[h]
            }
        }
    }
    if (used == 0) return null
    val first = gapSec[0] / (dist[0] / 1000)
    val second = gapSec[1] / (dist[1] / 1000)
    return FatigueDrift(first, second, (second - first) / first * 100, used)
}
