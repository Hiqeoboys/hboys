package id.nama.hiqeo.feature.analytics.domain

import id.nama.hiqeo.core.format.formatDecimal
import id.nama.hiqeo.core.format.groupDigits
import id.nama.hiqeo.core.geo.distanceMeters
import id.nama.hiqeo.feature.achievements.domain.estimateStepsForSession
import id.nama.hiqeo.feature.history.domain.HikeSample
import id.nama.hiqeo.feature.profile.domain.canonicalSessionElevationGain
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import kotlin.math.roundToInt

// Port app/lib/features/plus/domain/hike_analytics.dart. `FatigueAnalysis` tidak di-port: layar memakai GAP drift dari SportScience.kt.

/** "Terakhir" = lima sesi selesai terbaru, bukan rentang hari, karena pengguna tidak selalu beraktivitas setiap bulan. */
enum class AnalyticsRange(val label: String, val description: String) {
    Recent("Terakhir", "Lima sesi selesai terbaru"),
    Year("Tahun ini", "Sesi selesai tahun ini"),
    All("Semua", "Seluruh riwayat di HP ini"),
}

enum class AnalyticsActivity(val label: String) {
    All("Semua"),
    Hiking("Pendakian"),
    Jogging("Jogging"),
}

/** Sesi untuk satu jenis aktivitas; [samples] terurut terbaru dulu. */
fun scopeSamples(samples: List<HikeSample>, activity: AnalyticsActivity): List<HikeSample> = when (activity) {
    AnalyticsActivity.All -> samples
    AnalyticsActivity.Hiking -> samples.filter { !it.session.isJogging }
    AnalyticsActivity.Jogging -> samples.filter { it.session.isJogging }
}

fun rangeSamples(scoped: List<HikeSample>, range: AnalyticsRange, now: Instant, zone: ZoneId): List<HikeSample> = when (range) {
    AnalyticsRange.Recent -> scoped.take(5)
    AnalyticsRange.Year -> now.atZone(zone).year.let { year -> scoped.filter { it.session.startedAtUtc.atZone(zone).year == year } }
    AnalyticsRange.All -> scoped
}

data class PaceZone(val label: String, val rangeHint: String, val seconds: Int, val distanceM: Double)

data class JoggingSummary(
    val totalSteps: Int = 0,
    val averageStepsPerSession: Int = 0,
    val cadenceSpm: Double? = null,
    val averagePaceSecPerKm: Double? = null,
    val usedStepEstimate: Boolean = false,
    val paceZones: List<PaceZone> = emptyList(),
) {
    val totalZoneSeconds: Int get() = paceZones.sumOf { it.seconds }
}

enum class SlopeKind(val label: String, val gradeHint: String) {
    Uphill("Menanjak", "di atas 3%"),
    Flat("Datar", "−3% sampai 3%"),
    Downhill("Menurun", "di bawah −3%"),
}

/** Dihitung dari segmen berketinggian dengan jeda antar-titik ≤ 60 detik, jadi istirahat tidak terbaca sebagai berjalan lambat. */
data class SlopePace(val kind: SlopeKind, val distanceM: Double, val movingSeconds: Int) {
    /** Minimal 100 m agar satu segmen aneh tidak menjadi "pace". */
    val secondsPerKm: Double? get() = if (distanceM >= 100 && movingSeconds > 0) movingSeconds / (distanceM / 1000) else null
}

data class PersonalRecord(val label: String, val value: String, val unit: String, val occurredAt: Instant)

data class HikeAnalytics(
    val sampleCount: Int = 0,
    val distanceM: Double = 0.0,
    val movingSeconds: Int = 0,
    val elevationGainM: Double = 0.0,
    val slopePaces: List<SlopePace> = emptyList(),
    val verticalSpeedMPerHour: Double? = null,
    val records: List<PersonalRecord> = emptyList(),
    val jogging: JoggingSummary = JoggingSummary(),
) {
    companion object {
        private const val BRISK_BELOW_SEC_PER_KM = 330.0
        private const val TEMPO_UP_TO_SEC_PER_KM = 420.0

        fun build(samples: List<HikeSample>, heightCm: Double = 170.0): HikeAnalytics {
            if (samples.isEmpty()) return HikeAnalytics()
            var totalSteps = 0
            // Urutan: santai, sedang, cepat.
            val zoneSeconds = IntArray(3)
            val zoneDistance = DoubleArray(3)
            val slopeDistance = DoubleArray(SlopeKind.entries.size)
            val slopeSeconds = IntArray(SlopeKind.entries.size)

            fun addZone(pace: Double, seconds: Int, distanceM: Double) {
                val zone = if (pace < BRISK_BELOW_SEC_PER_KM) 2 else if (pace <= TEMPO_UP_TO_SEC_PER_KM) 1 else 0
                zoneSeconds[zone] += seconds
                zoneDistance[zone] += distanceM
            }

            for ((session, points) in samples) {
                totalSteps += estimateStepsForSession(session, heightCm)
                var zoned = false
                for (i in 1 until points.size) {
                    val previous = points[i - 1]
                    val current = points[i]
                    val seconds = Duration.between(previous.timestampUtc, current.timestampUtc).toMillis() / 1000.0
                    if (seconds <= 0 || seconds > 60) continue
                    val segmentM = distanceMeters(previous.position, current.position)
                    if (segmentM < 0.5) continue
                    val pace = seconds / (segmentM / 1000)
                    if (pace in 150.0..1800.0) {
                        zoned = true
                        addZone(pace, seconds.roundToInt(), segmentM)
                    }
                    val from = previous.altitudeM ?: continue
                    val to = current.altitudeM ?: continue
                    val grade = (to - from) / segmentM
                    val kind = if (grade > 0.03) SlopeKind.Uphill else if (grade < -0.03) SlopeKind.Downhill else SlopeKind.Flat
                    slopeDistance[kind.ordinal] += segmentM
                    slopeSeconds[kind.ordinal] += seconds.roundToInt()
                }
                if (!zoned && session.distanceM >= 100 && session.movingSeconds > 0) {
                    addZone(session.movingSeconds / (session.distanceM / 1000), session.movingSeconds, session.distanceM)
                }
            }

            val sessions = samples.map { it.session }
            val distanceM = sessions.sumOf { it.distanceM }
            val movingSeconds = sessions.sumOf { it.movingSeconds }
            val gainM = sessions.sumOf(::canonicalSessionElevationGain)
            val longest = sessions.maxBy { it.distanceM }
            val highest = sessions.maxBy(::canonicalSessionElevationGain)
            val longestTime = sessions.maxBy { it.movingSeconds }
            return HikeAnalytics(
                sampleCount = samples.size,
                distanceM = distanceM,
                movingSeconds = movingSeconds,
                elevationGainM = gainM,
                slopePaces = SlopeKind.entries.map { SlopePace(it, slopeDistance[it.ordinal], slopeSeconds[it.ordinal]) },
                verticalSpeedMPerHour = if (movingSeconds > 0 && gainM > 0) gainM / (movingSeconds / 3600.0) else null,
                records = listOf(
                    PersonalRecord("Jarak terjauh", formatDecimal(longest.distanceM / 1000), "km", longest.startedAtUtc),
                    PersonalRecord("Elevasi terbesar", groupDigits(canonicalSessionElevationGain(highest).roundToInt()), "m", highest.startedAtUtc),
                    PersonalRecord("Durasi bergerak", formatDecimal(longestTime.movingSeconds / 3600.0), "jam", longestTime.startedAtUtc),
                ),
                jogging = JoggingSummary(
                    totalSteps = totalSteps,
                    averageStepsPerSession = (totalSteps.toDouble() / samples.size).roundToInt(),
                    cadenceSpm = if (movingSeconds >= 30 && totalSteps > 0) totalSteps / (movingSeconds / 60.0) else null,
                    averagePaceSecPerKm = if (distanceM >= 100 && movingSeconds > 0) movingSeconds / (distanceM / 1000) else null,
                    usedStepEstimate = sessions.any { (it.steps ?: 0) <= 0 },
                    paceZones = listOf(
                        PaceZone("Santai", "> 7:00 /km", zoneSeconds[0], zoneDistance[0]),
                        PaceZone("Sedang", "5:30–7:00", zoneSeconds[1], zoneDistance[1]),
                        PaceZone("Cepat", "< 5:30 /km", zoneSeconds[2], zoneDistance[2]),
                    ),
                ),
            )
        }
    }
}
