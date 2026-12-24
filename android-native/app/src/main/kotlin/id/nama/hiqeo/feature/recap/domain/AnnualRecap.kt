package id.nama.hiqeo.feature.recap.domain

import id.nama.hiqeo.core.format.formatDecimal
import id.nama.hiqeo.core.format.groupDigits
import id.nama.hiqeo.feature.achievements.domain.estimateStepsForSession
import id.nama.hiqeo.feature.history.domain.HikeSample
import id.nama.hiqeo.feature.kartu.domain.KartuData
import id.nama.hiqeo.feature.kartu.domain.NormalizedPoint
import id.nama.hiqeo.feature.profile.domain.canonicalSessionElevationGain
import id.nama.hiqeo.feature.profile.domain.isMeaningfulCompletedSession
import id.nama.hiqeo.feature.tracking.domain.DEFAULT_WEIGHT_KG
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionStatus
import id.nama.hiqeo.feature.tracking.domain.estimateKcal
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import kotlin.math.roundToInt

// Port angka app/lib/features/plus/domain/annual_recap.dart, ditambah data untuk visual baru: beban per hari, kurva
// tanjakan kumulatif, tanggal melewati gunung pembanding, dan pilihan tahun (Flutter hanya tahun berjalan).

enum class Archetype(val title: String) {
    Rhythm("Penjaga Ritme Lintasan"),
    Dawn("Pemburu Fajar"),
    Climber("Penakluk Tanjakan"),
    Consistent("Penjelajah Konsisten"),
    Weekender("Pengelana Akhir Pekan"),
    Pioneer("Perintis Jejak"),
}

enum class Landmark(val label: String, val heightM: Int) {
    Semeru("Semeru", 3676),
    Rinjani("Rinjani", 3726),
    Everest("Everest", 8849),
}

/** Tanjakan setahun terhadap satu gunung; [passedOn] = hari total tanjakan melewati tingginya. */
data class LandmarkStat(val landmark: Landmark, val ratio: Double, val passedOn: LocalDate?) {
    val label: String
        get() = "${if (ratio >= 1) "${formatDecimal(ratio)}×" else "${(ratio * 100).toInt()}%"} tinggi ${landmark.label}"
}

/** Satu hari aktif; [effort] = jumlah skor usaha sesi hari itu. */
data class RecapDay(val date: LocalDate, val sessions: Int, val distanceM: Double, val effort: Double)

/** Tujuh hari sejak 1 Januari (minggu ke-53 hanya 1–2 hari); [effort] membentuk satu puncak pada punggungan tahun. */
data class RecapWeek(val from: LocalDate, val to: LocalDate, val sessions: Int, val distanceM: Double, val effort: Double)

data class RecapMonth(val sessions: Int, val distanceM: Double, val gainM: Double)

/** Total tanjakan setelah sesi pada [date]. */
data class ClimbStep(val date: LocalDate, val totalM: Double)

data class HighestPoint(val altitudeM: Double, val date: LocalDate, val place: String?)

data class HardestSession(val sessionId: String, val date: LocalDate, val distanceM: Double, val gainM: Double, val movingSeconds: Int, val place: String?, val route: List<NormalizedPoint>)

data class RecapDestination(val name: String, val visits: Int, val maxElevationM: Double?, val reachedSummit: Boolean)

/** Periode yang sama tahun sebelumnya, sampai dan termasuk [until]. */
data class PreviousYear(val sessions: Int, val distanceM: Double, val until: LocalDate) {
    /** Null bila jarak tahun lalu nol. */
    fun distanceChangePercent(currentM: Double): Double? = if (distanceM > 0) (currentM - distanceM) / distanceM * 100 else null
}

data class AnnualRecap(
    val year: Int,
    /** Hari terakhir periode: hari ini untuk tahun berjalan, 31 Desember untuk tahun lampau. */
    val through: LocalDate,
    val sessionCount: Int = 0,
    val distanceM: Double = 0.0,
    val movingSeconds: Int = 0,
    val elevationGainM: Double = 0.0,
    val steps: Int = 0,
    val caloriesKcal: Int = 0,
    val summitCount: Int = 0,
    val longestDistanceM: Double = 0.0,
    val activeMonths: Int = 0,
    val bestMonthStreak: Int = 0,
    /** Senin..Minggu. */
    val weekdayCounts: List<Int> = List(7) { 0 },
    val months: List<RecapMonth> = List(12) { RecapMonth(0, 0.0, 0.0) },
    val days: List<RecapDay> = emptyList(),
    val climb: List<ClimbStep> = emptyList(),
    val statusLabel: String = "",
    val archetype: Archetype = Archetype.Pioneer,
    val tagline: String = "",
    val evidences: List<String> = emptyList(),
    val landmark: LandmarkStat = LandmarkStat(Landmark.Semeru, 0.0, null),
    val highest: HighestPoint? = null,
    val hardest: HardestSession? = null,
    val destinations: List<RecapDestination> = emptyList(),
    /** Null bila tidak ada sesi pada periode yang sama tahun lalu. */
    val previous: PreviousYear? = null,
) {
    val isEmpty: Boolean get() = sessionCount == 0

    /** Semua minggu tahun ini, termasuk yang belum terjadi (kosong). */
    val weeks: List<RecapWeek> by lazy {
        val length = LocalDate.of(year, 1, 1).lengthOfYear()
        val byWeek = days.groupBy { (it.date.dayOfYear - 1) / 7 }
        List((length + 6) / 7) { w ->
            val list = byWeek[w].orEmpty()
            RecapWeek(LocalDate.ofYearDay(year, w * 7 + 1), LocalDate.ofYearDay(year, minOf(w * 7 + 7, length)), list.sumOf { it.sessions }, list.sumOf { it.distanceM }, list.sumOf { it.effort })
        }
    }

    companion object {
        /** Tahun berjalan selalu ada, lalu setiap tahun yang punya sesi, terbaru dulu. */
        fun availableYears(sessions: List<TrackingSession>, now: Instant, zone: ZoneId): List<Int> =
            (sessions.filter(::isMeaningfulCompletedSession).map { it.startedAtUtc.atZone(zone).year } + now.atZone(zone).year).distinct().sortedDescending()

        /** [samples] boleh memuat tahun lain; titik GPS hanya dipakai untuk sesi pada [year]. */
        fun build(
            samples: List<HikeSample>,
            year: Int,
            now: Instant,
            zone: ZoneId,
            weightKg: Double = DEFAULT_WEIGHT_KG,
            heightCm: Double = 170.0,
        ): AnnualRecap {
            fun dayOf(session: TrackingSession) = session.startedAtUtc.atZone(zone).toLocalDate()
            val today = now.atZone(zone).toLocalDate()
            val through = if (year == today.year) today else LocalDate.of(year, 12, 31)
            val completed = samples.filter { it.session.status == TrackingSessionStatus.Completed }
            val until = through.minusYears(1)
            val before = completed.map { it.session }.filter { s -> dayOf(s).let { it.year == year - 1 && it <= until } }
            val previous = if (before.isEmpty()) null else PreviousYear(before.size, before.sumOf { it.distanceM }, until)

            val current = completed.filter { dayOf(it.session).year == year }.sortedBy { it.session.startedAtUtc }
            if (current.isEmpty()) return AnnualRecap(year, through, previous = previous)

            var highest: HighestPoint? = null
            val visits = LinkedHashMap<String, RecapDestination>()
            val climb = ArrayList<ClimbStep>(current.size)
            var calories = 0.0
            var climbed = 0.0
            for ((session, points) in current) {
                val gain = canonicalSessionElevationGain(session)
                val place = placeOf(session)
                climbed += gain
                climb += ClimbStep(dayOf(session), climbed)
                calories += session.caloriesKcal?.takeIf { it.isFinite() && it > 0 } ?: estimateKcal(
                    weightKg,
                    Duration.ofSeconds(session.movingSeconds.toLong()),
                    if (session.distanceM > 1) gain / session.distanceM * 100 else 0.0,
                    if (session.isJogging) 0.0 else 5.0,
                )
                val topPoint = points.filter { it.altitudeM?.isFinite() == true }.maxByOrNull { it.altitudeM!! }
                val recorded = session.maxElevationM?.takeIf { it.isFinite() && it > 0 }
                val sessionTop = when {
                    topPoint != null && (recorded == null || topPoint.altitudeM!! >= recorded) ->
                        HighestPoint(topPoint.altitudeM!!, topPoint.timestampUtc.atZone(zone).toLocalDate(), place)
                    recorded != null -> HighestPoint(recorded, dayOf(session), place)
                    else -> null
                }
                if (sessionTop != null && sessionTop.altitudeM > (highest?.altitudeM ?: Double.NEGATIVE_INFINITY)) highest = sessionTop
                if (place != null) {
                    val seen = visits[place]
                    visits[place] = RecapDestination(
                        place,
                        (seen?.visits ?: 0) + 1,
                        listOfNotNull(seen?.maxElevationM, sessionTop?.altitudeM).maxOrNull(),
                        seen?.reachedSummit == true || session.reachedSummit,
                    )
                }
            }

            val sessions = current.map { it.session }
            val distanceM = sessions.sumOf { it.distanceM }
            val months = List(12) { m -> sessions.filter { dayOf(it).monthValue == m + 1 }.let { list -> RecapMonth(list.size, list.sumOf { it.distanceM }, list.sumOf(::canonicalSessionElevationGain)) } }
            val activeMonths = months.count { it.sessions > 0 }
            val streak = longestStreak(months)
            val weekdays = List(7) { d -> sessions.count { dayOf(it).dayOfWeek.value == d + 1 } }
            val hardest = current.maxBy { effortScore(it.session) }
            val dawnStarts = sessions.count { it.startedAtUtc.atZone(zone).hour < 7 }
            val archetype = archetypeOf(
                sessionCount = sessions.size, distanceM = distanceM, gainM = climbed, dawnStarts = dawnStarts,
                weekendSessions = weekdays[5] + weekdays[6], joggingCount = sessions.count { it.isJogging }, activeMonths = activeMonths, streak = streak,
            )
            return AnnualRecap(
                year = year,
                through = through,
                sessionCount = sessions.size,
                distanceM = distanceM,
                movingSeconds = sessions.sumOf { it.movingSeconds },
                elevationGainM = climbed,
                steps = sessions.sumOf { estimateStepsForSession(it, heightCm) },
                caloriesKcal = calories.roundToInt(),
                summitCount = sessions.count { it.reachedSummit },
                longestDistanceM = sessions.maxOf { it.distanceM },
                activeMonths = activeMonths,
                bestMonthStreak = streak,
                weekdayCounts = weekdays,
                months = months,
                days = sessions.groupBy(::dayOf).map { (date, list) -> RecapDay(date, list.size, list.sumOf { it.distanceM }, list.sumOf(::effortScore)) },
                climb = climb,
                statusLabel = statusLabel(sessions.size, climbed, distanceM, activeMonths),
                archetype = archetype,
                tagline = taglineOf(archetype, year),
                evidences = evidencesOf(sessions.size, distanceM, climbed, dawnStarts, activeMonths, streak, weekdays),
                landmark = landmarkStat(climbed, climb),
                highest = highest,
                hardest = hardest.let { (session, points) ->
                    HardestSession(session.id, dayOf(session), session.distanceM, canonicalSessionElevationGain(session), session.movingSeconds, placeOf(session), KartuData.fromSession(session, points).route)
                },
                destinations = visits.values.sortedWith(compareByDescending<RecapDestination> { it.maxElevationM ?: 0.0 }.thenByDescending { it.visits }),
                previous = previous,
            )
        }

        /** Bobot usaha relatif: jarak (km), tanjakan (100 m = 1 km), dan durasi gerak (1 jam = 0,5 km). */
        internal fun effortScore(session: TrackingSession): Double =
            session.distanceM / 1000 + canonicalSessionElevationGain(session) / 100 + session.movingSeconds / 3600.0 * 0.5

        private fun placeOf(session: TrackingSession): String? =
            session.mountainName?.trim()?.ifEmpty { null } ?: session.trailName?.trim()?.ifEmpty { null }

        private fun longestStreak(months: List<RecapMonth>): Int {
            var best = 0
            var run = 0
            for (month in months) {
                run = if (month.sessions > 0) run + 1 else 0
                best = maxOf(best, run)
            }
            return best
        }

        private fun statusLabel(sessions: Int, gainM: Double, distanceM: Double, activeMonths: Int): String = when {
            sessions >= 24 || gainM >= 15_000 || distanceM >= 200_000 -> "Puncak Konsistensi · $activeMonths bulan aktif"
            sessions >= 12 || gainM >= 6_000 || distanceM >= 80_000 -> "Penjelajah Tangguh · $activeMonths bulan aktif"
            sessions >= 5 || activeMonths >= 3 -> "Ritme Terjaga · $activeMonths bulan aktif"
            else -> ""
        }

        internal fun landmarkStat(gainM: Double, climb: List<ClimbStep>): LandmarkStat {
            val landmark = if (gainM >= 7500) Landmark.Everest else if (gainM >= Landmark.Semeru.heightM) Landmark.Rinjani else Landmark.Semeru
            return LandmarkStat(landmark, gainM / landmark.heightM, climb.firstOrNull { it.totalM >= landmark.heightM }?.date)
        }

        private fun archetypeOf(
            sessionCount: Int, distanceM: Double, gainM: Double, dawnStarts: Int, weekendSessions: Int, joggingCount: Int, activeMonths: Int, streak: Int,
        ): Archetype {
            fun share(count: Int) = count.toDouble() / sessionCount
            return when {
                share(joggingCount) >= 0.65 -> Archetype.Rhythm
                share(dawnStarts) >= 0.45 && dawnStarts >= 2 -> Archetype.Dawn
                gainM / sessionCount >= 450 || (distanceM > 100 && gainM / (distanceM / 1000) >= 75) -> Archetype.Climber
                activeMonths >= 4 || streak >= 3 -> Archetype.Consistent
                share(weekendSessions) >= 0.6 -> Archetype.Weekender
                else -> Archetype.Pioneer
            }
        }

        private fun taglineOf(archetype: Archetype, year: Int): String = when (archetype) {
            Archetype.Rhythm -> "Sebagian besar kilometermu di $year dibangun lewat jogging teratur."
            Archetype.Dawn -> "Kamu terbiasa berangkat pagi, sebelum suhu jalur menghangat."
            Archetype.Climber -> "Rute bergradien curam jadi karakter utama langkahmu di $year."
            Archetype.Consistent -> "Ritme langkahmu terjaga lintas bulan sepanjang $year."
            Archetype.Weekender -> "Akhir pekan jadi jadwal utamamu kembali ke alam terbuka."
            Archetype.Pioneer -> "Setiap sesi di $year membangun fondasi kebugaran jalurmu."
        }

        private fun evidencesOf(sessions: Int, distanceM: Double, gainM: Double, dawnStarts: Int, activeMonths: Int, streak: Int, weekdays: List<Int>): List<String> {
            val favorite = weekdays.indices.maxBy { weekdays[it] }
            return listOfNotNull(
                if (dawnStarts > 0) "$dawnStarts dari $sessions sesi dimulai sebelum pukul 07.00" else if (activeMonths > 1) "Aktif di $activeMonths bulan, terpanjang $streak bulan berturut-turut" else null,
                if (gainM / sessions >= 50) "Rata-rata menanjak ${groupDigits((gainM / sessions).roundToInt())} m per sesi" else "Rata-rata ${formatDecimal(distanceM / 1000 / sessions)} km per sesi",
                if (weekdays[favorite] > 1) "Hari paling rutin: ${DAY_NAMES[favorite]} (${weekdays[favorite]} sesi)" else null,
            )
        }

        val DAY_NAMES = listOf("Senin", "Selasa", "Rabu", "Kamis", "Jumat", "Sabtu", "Minggu")
    }
}
