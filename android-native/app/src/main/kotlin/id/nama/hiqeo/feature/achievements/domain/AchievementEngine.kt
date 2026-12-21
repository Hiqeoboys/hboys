package id.nama.hiqeo.feature.achievements.domain

import id.nama.hiqeo.core.geo.distanceMeters
import id.nama.hiqeo.feature.map.data.GpxCatalogEntry
import id.nama.hiqeo.feature.map.domain.canonicalMountainKey
import id.nama.hiqeo.feature.profile.domain.canonicalSessionElevationGain
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionStatus
import id.nama.hiqeo.feature.tracking.domain.isSessionValidForPersistence
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import java.time.DayOfWeek
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.YearMonth
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import java.util.Locale
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

// Port 1:1 dari app/lib/features/achievements/domain/achievement_engine.dart, ditambah gradeAdjustedCostRatio dan
// sessionTrainingLoad (sport_science_analytics.dart) serta estimateStepsForSession (hike_analytics.dart).
// Waktu lokal Dart (`toLocal()`) diganti [ZoneId] yang bisa diatur, supaya tes tidak bergantung zona mesin.

/** Satu sesi selesai beserta titiknya. */
data class HikeSample(val session: TrackingSession, val points: List<TrackPoint>)

data class CatalogMountainInfo(val mountainId: String, val mountainName: String, val province: String, val maxElevationM: Int)

class AchievementCatalogLookup private constructor(
    private val byMountainId: Map<String, CatalogMountainInfo>,
    private val byTrailId: Map<String, CatalogMountainInfo>,
    private val byCanonicalName: Map<String, CatalogMountainInfo>,
) {
    fun resolve(session: TrackingSession): CatalogMountainInfo? {
        session.mountainId?.trim()?.lowercase()?.takeIf { it.isNotEmpty() }?.let { id -> byMountainId[id]?.let { return it } }
        session.trailId?.trim()?.lowercase()?.takeIf { it.isNotEmpty() }?.let { id -> byTrailId[id]?.let { return it } }
        session.mountainName?.trim()?.takeIf { it.isNotEmpty() }?.let { name -> byCanonicalName[canonicalMountainKey(name)]?.let { return it } }
        return null
    }

    companion object {
        fun fromEntries(entries: List<GpxCatalogEntry>): AchievementCatalogLookup {
            val byId = mutableMapOf<String, CatalogMountainInfo>()
            val byTrail = mutableMapOf<String, CatalogMountainInfo>()
            val byName = mutableMapOf<String, CatalogMountainInfo>()
            for (e in entries) {
                val idKey = e.mountainId.trim().lowercase()
                val existing = byId[idKey]
                val province = if (existing != null && existing.province.isNotEmpty() && existing.province != "Indonesia") existing.province else e.province.trim()
                val info = CatalogMountainInfo(idKey, e.mountainName.trim(), province, max(existing?.maxElevationM ?: 0, e.maxElevationM))
                byId[idKey] = info
                byTrail[e.trailId.trim().lowercase()] = info
                byName[canonicalMountainKey(e.mountainName)] = info
            }
            return AchievementCatalogLookup(byId, byTrail, byName)
        }
    }
}

/** Rasio biaya metabolik Minetti; > 1 berarti lebih berat dari jalan datar. */
fun gradeAdjustedCostRatio(grade: Double): Double {
    val g = grade.coerceIn(-0.30, 0.30)
    val g2 = g * g
    val g3 = g2 * g
    val g4 = g3 * g
    val g5 = g4 * g
    val cost = 155.4 * g5 - 30.4 * g4 - 43.3 * g3 + 46.3 * g2 + 19.5 * g + 3.6
    return (cost / 3.6).coerceIn(0.65, 3.20)
}

fun sessionTrainingLoad(session: TrackingSession): Double = session.distanceM / 1000.0 + session.elevationGainM / 100.0

/** Langkah tercatat bila ada; selain itu dari jarak, tinggi badan, dan kemiringan rata-rata. */
fun estimateStepsForSession(session: TrackingSession, heightCm: Double = 170.0): Int {
    session.steps?.takeIf { it > 0 }?.let { return it }
    if (!session.distanceM.isFinite() || session.distanceM <= 0) return 0
    val heightM = (if (heightCm > 50) heightCm else 170.0) / 100.0
    val avgGrade = (canonicalSessionElevationGain(session) / max(session.distanceM, 1.0)).coerceIn(0.0, 0.35)
    val strideM = (if (session.isJogging) 0.50 else 0.415) * heightM / (1.0 + 0.65 * avgGrade)
    return if (strideM > 0) dartRound(session.distanceM / strideM).toInt() else 0
}

/** Dart `round()`: setengah menjauhi nol. */
private fun dartRound(v: Double): Long = if (v >= 0) floor(v + 0.5).toLong() else -floor(-v + 0.5).toLong()

private fun secondsBetween(a: Instant, b: Instant): Double = Duration.between(a, b).toMillis() / 1000.0

private fun wholeSecondsBetween(a: Instant, b: Instant): Int = (Duration.between(a, b).toMillis() / 1000).toInt()

private fun fmt1(v: Double) = String.format(Locale.ROOT, "%.1f", v).replace('.', ',')

private fun fmtInt(value: Long): String = value.toString().replace(Regex("\\B(?=(\\d{3})+(?!\\d))"), ".")

private fun fmtInt(value: Double) = fmtInt(dartRound(value))

private class AnalyzedSession(
    val sample: HikeSample,
    val startedLocal: LocalDateTime,
    val endedLocal: LocalDateTime,
    val endedUtc: Instant,
    val movingSeconds: Int,
    val wallSeconds: Int,
    val isBackdatedForStreak: Boolean,
    val gapDriftPct: Double?,
    val catalogInfo: CatalogMountainInfo?,
    val maxAltitudeM: Double?,
    val startToEndDistanceM: Double?,
    val province: String?,
    val steps: Int,
    val downhillSpeedMPerHour: Double?,
) {
    val session: TrackingSession get() = sample.session
    val displayMountainName: String? get() = session.mountainName?.trim()?.takeIf { it.isNotEmpty() } ?: catalogInfo?.mountainName
}

private class WeeklyLayerEvaluation(
    val current: Int,
    val longest: Int,
    val status: WeeklyStreakStatus,
    val hasRecoveryShield: Boolean,
    val shieldEarnedSessionId: String?,
    val recentWeeks8: List<WeeklyRhythmSlot>,
    val longestContiguousWithShield: Int,
    val arrowKneeUnlockedAtUtc: Instant?,
    val longestBonfireRun: Int,
    val bonfireUnlockedAtUtc: Instant?,
)

private class MonthlyLayerEvaluation(
    val current: Int,
    val longest: Int,
    val status: MonthlyStreakStatus,
    val carlUnlockedAtUtc: Instant?,
    val carlSessionId: String?,
    val carlMountain: String?,
)

object AchievementEngine {
    const val HIKING_MAX_SPEED_KMH = 12.0
    const val JOGGING_MAX_SPEED_KMH = 18.0
    const val SPEED_FLAG_MIN_SUSTAINED_SEC = 60.0
    const val BACKDATE_MAX_DAYS = 14L
    const val SAFE_DOWNHILL_SPEED_M_PER_HOUR = 520.0

    fun evaluate(
        samples: List<HikeSample>,
        catalog: AchievementCatalogLookup,
        now: Instant = Instant.now(),
        zone: ZoneId = ZoneId.systemDefault(),
        lastSyncedServerAtUtc: Instant? = null,
        pinnedBadgeIds: List<String> = emptyList(),
        heightCm: Double = 170.0,
    ): AchievementSnapshot {
        val nowLocal = now.atZone(zone).toLocalDateTime()
        val completed = samples
            .filter { it.session.status == TrackingSessionStatus.Completed && isSessionValidForPersistence(it.session) }
            .sortedBy { it.session.startedAtUtc }

        val analyzed = mutableListOf<AnalyzedSession>()
        var flaggedSpeedCount = 0
        for (sample in completed) {
            if (isFlaggedSpeed(sample.session, sample.points)) {
                flaggedSpeedCount++
                continue
            }
            val s = sample.session
            val movingSec = effectiveMovingSeconds(s)
            val wallSec = effectiveWallSeconds(s, movingSec)
            val catalogInfo = if (s.isJogging) null else catalog.resolve(s)
            val endedUtc = s.endedAtUtc ?: s.startedAtUtc.plusSeconds(wallSec.toLong())
            analyzed += AnalyzedSession(
                sample = sample,
                startedLocal = s.startedAtUtc.atZone(zone).toLocalDateTime(),
                endedLocal = endedUtc.atZone(zone).toLocalDateTime(),
                endedUtc = endedUtc,
                movingSeconds = movingSec,
                wallSeconds = wallSec,
                isBackdatedForStreak = isBackdatedForStreak(s, lastSyncedServerAtUtc),
                gapDriftPct = computeSessionFatigueDriftGapPct(sample.points),
                catalogInfo = catalogInfo,
                maxAltitudeM = resolveMaxAltitudeM(s, sample.points),
                startToEndDistanceM = if (sample.points.size >= 2) distanceMeters(sample.points.first().position, sample.points.last().position) else null,
                province = resolveProvince(sample.points, catalogInfo),
                steps = s.steps?.takeIf { it > 0 } ?: estimateStepsForSession(s, heightCm),
                downhillSpeedMPerHour = computeSustainedDownhillSpeedMPerHour(s, sample.points, movingSec),
            )
        }

        val streakSessions = analyzed.filter { !it.isBackdatedForStreak }
        val weekly = evaluateWeeklyLayer(streakSessions, analyzed, nowLocal, zone)
        val monthly = evaluateMonthlyLayer(streakSessions, nowLocal)
        val streak = DualLayerStreakSummary(
            weeklyCurrent = weekly.current,
            weeklyLongest = weekly.longest,
            weeklyStatus = weekly.status,
            hasRecoveryShield = weekly.hasRecoveryShield,
            shieldEarnedSessionId = weekly.shieldEarnedSessionId,
            monthlyCurrent = monthly.current,
            monthlyLongest = monthly.longest,
            monthlyStatus = monthly.status,
            recentWeeks = weekly.recentWeeks8,
            computedAtUtc = now,
        )
        return AchievementSnapshot(
            streak = streak,
            badges = evaluateAllBadges(analyzed, weekly, monthly, now),
            pinnedBadgeIds = emptyList(),
            evaluatedAtUtc = now,
            validSessionCount = analyzed.size,
            flaggedSpeedCount = flaggedSpeedCount,
        ).withPinnedIds(pinnedBadgeIds)
    }

    /** Kecepatan kendaraan > 60 detik berturut-turut (atau rata-rata bila tanpa titik) tidak dihitung. */
    fun isFlaggedSpeed(session: TrackingSession, points: List<TrackPoint>): Boolean {
        val limitMps = (if (session.isJogging) JOGGING_MAX_SPEED_KMH else HIKING_MAX_SPEED_KMH) / 3.6
        if (points.size >= 2) {
            var sustainedFastSec = 0.0
            for (i in 1 until points.size) {
                val prev = points[i - 1]
                val curr = points[i]
                val dt = secondsBetween(prev.timestampUtc, curr.timestampUtc)
                if (dt <= 0) continue
                if (dt > 120) {
                    sustainedFastSec = 0.0
                    continue
                }
                var speedMps = distanceMeters(prev.position, curr.position) / dt
                val sensor = curr.speedMps
                if (speedMps <= 0 && sensor != null && sensor.isFinite()) speedMps = sensor
                if (speedMps > limitMps) {
                    sustainedFastSec += dt
                    if (sustainedFastSec > SPEED_FLAG_MIN_SUSTAINED_SEC) return true
                } else {
                    sustainedFastSec = 0.0
                }
            }
            return false
        }
        val moving = effectiveMovingSeconds(session)
        return moving > SPEED_FLAG_MIN_SUSTAINED_SEC && session.distanceM > 0 && session.distanceM / moving > limitMps
    }

    fun effectiveMovingSeconds(session: TrackingSession): Int =
        session.monotonicMovingSeconds?.takeIf { it > 0 } ?: max(0, session.movingSeconds)

    /** Sesi belum tersinkron yang mulai > 14 hari sebelum sync server terakhir tidak ikut streak. */
    fun isBackdatedForStreak(session: TrackingSession, lastSyncedServerAtUtc: Instant?): Boolean {
        if (lastSyncedServerAtUtc == null || session.syncStatus == TrackingSession.SYNC_SYNCED) return false
        return session.startedAtUtc.isBefore(lastSyncedServerAtUtc.minus(BACKDATE_MAX_DAYS, ChronoUnit.DAYS))
    }

    fun isoWeekStart(local: LocalDateTime): LocalDate = local.toLocalDate().minusDays((local.dayOfWeek.value - DayOfWeek.MONDAY.value).toLong())

    private fun isValidWeeklySession(s: AnalyzedSession): Boolean {
        val km = s.session.distanceM / 1000.0
        val min = s.movingSeconds / 60.0
        return if (s.session.isJogging) km >= 1.5 || min >= 15.0 else km >= 1.0 || min >= 20.0
    }

    private fun isValidMonthlySummitSession(s: AnalyzedSession): Boolean {
        if (s.session.isJogging) return false
        val km = s.session.distanceM / 1000.0
        return km >= 1.5 && (s.session.elevationGainM >= 100.0 || s.movingSeconds / 60.0 >= 30.0)
    }

    /** Selisih Grade-Adjusted Pace paruh kedua terhadap paruh pertama, persen. */
    fun computeSessionFatigueDriftGapPct(pts: List<TrackPoint>): Double? {
        if (pts.size < 10) return null
        val cumulative = DoubleArray(pts.size)
        for (i in 1 until pts.size) cumulative[i] = cumulative[i - 1] + distanceMeters(pts[i - 1].position, pts[i].position)
        val totalDist = cumulative.last()
        if (totalDist < 500) return null
        val mid = totalDist / 2.0
        var h1Dist = 0.0
        var h1Sec = 0.0
        var h2Dist = 0.0
        var h2Sec = 0.0
        for (i in 1 until pts.size) {
            val dt = secondsBetween(pts[i - 1].timestampUtc, pts[i].timestampUtc)
            if (dt <= 0 || dt > 120) continue
            val seg = cumulative[i] - cumulative[i - 1]
            if (seg < 0.5) continue
            val eleA = pts[i - 1].altitudeM
            val eleB = pts[i].altitudeM
            val grade = if (eleA != null && eleB != null) (eleB - eleA) / seg else 0.0
            val eqSec = dt / gradeAdjustedCostRatio(grade)
            if ((cumulative[i] + cumulative[i - 1]) / 2.0 <= mid) {
                h1Dist += seg
                h1Sec += eqSec
            } else {
                h2Dist += seg
                h2Sec += eqSec
            }
        }
        if (h1Dist < 200 || h2Dist < 200 || h1Sec <= 0 || h2Sec <= 0) return null
        val firstGap = h1Sec / (h1Dist / 1000.0)
        val secondGap = h2Sec / (h2Dist / 1000.0)
        if (firstGap <= 0) return null
        return (secondGap - firstGap) / firstGap * 100.0
    }

    /** Beban 7 hari dibanding rata-rata mingguan 28 hari; null bila beban kronis terlalu kecil. */
    private fun computeAcwrOnDay(sessions: List<AnalyzedSession>, refDay: LocalDate): Double? {
        var acute = 0.0
        var total28 = 0.0
        for (s in sessions) {
            val ageDays = ChronoUnit.DAYS.between(s.startedLocal.toLocalDate(), refDay)
            if (ageDays < 0 || ageDays >= 28) continue
            val load = sessionTrainingLoad(s.session)
            total28 += load
            if (ageDays < 7) acute += load
        }
        val chronic = total28 / 4.0
        return if (chronic < 0.5) null else acute / chronic
    }

    private fun isAtRiskWindow(now: LocalDateTime) =
        (now.dayOfWeek == DayOfWeek.SATURDAY && now.hour >= 8) || now.dayOfWeek == DayOfWeek.SUNDAY

    private fun evaluateWeeklyLayer(
        sessions: List<AnalyzedSession>,
        allNonFlagged: List<AnalyzedSession>,
        nowLocal: LocalDateTime,
        zone: ZoneId,
    ): WeeklyLayerEvaluation {
        val currentWeek = isoWeekStart(nowLocal)
        val validByWeek = linkedMapOf<LocalDate, MutableList<AnalyzedSession>>()
        for (s in sessions) {
            if (!isValidWeeklySession(s)) continue
            val week = isoWeekStart(s.startedLocal)
            if (week.isAfter(currentWeek)) continue
            validByWeek.getOrPut(week) { mutableListOf() }.add(s)
        }
        val weekStates = mutableMapOf<LocalDate, WeeklyHexState>()
        val weekEarnedShield = mutableMapOf<LocalDate, Boolean>()
        var current = 0
        var longest = 0
        var hasShield = false
        var shieldSessionId: String? = null
        var consecutiveShielded = 0
        var contiguousWithShield = 0
        var longestContiguousWithShield = 0
        var arrowKneeUnlockedAt: Instant? = null
        var bonfireRun = 0
        var longestBonfireRun = 0
        var bonfireUnlockedAt: Instant? = null
        fun endOfWeekUtc(week: LocalDate) = week.plusDays(6).atStartOfDay(zone).toInstant()

        if (validByWeek.isNotEmpty()) {
            var cursor = validByWeek.keys.min()
            while (!cursor.isAfter(currentWeek)) {
                val weekItems = validByWeek[cursor]
                val isCurr = cursor == currentWeek
                if (!weekItems.isNullOrEmpty()) {
                    weekStates[cursor] = WeeklyHexState.Active
                    current += 1
                    if (current > longest) longest = current
                    consecutiveShielded = 0
                    contiguousWithShield += 1
                    if (contiguousWithShield > longestContiguousWithShield) longestContiguousWithShield = contiguousWithShield
                    if (contiguousWithShield >= 12 && arrowKneeUnlockedAt == null) arrowKneeUnlockedAt = weekItems.first().endedUtc
                    var earnedId: String? = null
                    for (item in weekItems) if (earnsRecoveryShield(item, allNonFlagged)) earnedId = item.session.id
                    if (earnedId != null) {
                        hasShield = true
                        shieldSessionId = earnedId
                        weekEarnedShield[cursor] = true
                    }
                    // Bonfire Lit (#15): ACWR 0,8..1,3 di akhir minggu (atau hari ini untuk minggu berjalan).
                    val weekEndDay = cursor.plusDays(6)
                    val evalDay = if (weekEndDay.isAfter(nowLocal.toLocalDate())) nowLocal.toLocalDate() else weekEndDay
                    val acwr = computeAcwrOnDay(allNonFlagged, evalDay)
                    if (acwr != null && acwr >= 0.8 && acwr <= 1.3) {
                        bonfireRun += 1
                        if (bonfireRun > longestBonfireRun) longestBonfireRun = bonfireRun
                        if (bonfireRun >= 4 && bonfireUnlockedAt == null) bonfireUnlockedAt = weekItems.last().endedUtc
                    } else {
                        bonfireRun = 0
                    }
                } else if (isCurr) {
                    weekStates[cursor] = if (current > 0 && isAtRiskWindow(nowLocal)) WeeklyHexState.AtRisk else WeeklyHexState.Pending
                } else if (current > 0 && hasShield && consecutiveShielded == 0) {
                    // Minggu lampau kosong pertama ditutup Shield: weeklyCurrent utuh (tidak hangus, tidak +1).
                    weekStates[cursor] = WeeklyHexState.Shielded
                    hasShield = false
                    shieldSessionId = null
                    consecutiveShielded = 1
                    contiguousWithShield += 1
                    if (contiguousWithShield > longestContiguousWithShield) longestContiguousWithShield = contiguousWithShield
                    if (contiguousWithShield >= 12 && arrowKneeUnlockedAt == null) arrowKneeUnlockedAt = endOfWeekUtc(cursor)
                    bonfireRun += 1
                    if (bonfireRun > longestBonfireRun) longestBonfireRun = bonfireRun
                    if (bonfireRun >= 4 && bonfireUnlockedAt == null) bonfireUnlockedAt = endOfWeekUtc(cursor)
                } else {
                    weekStates[cursor] = WeeklyHexState.Missed
                    current = 0
                    consecutiveShielded = 0
                    contiguousWithShield = 0
                    bonfireRun = 0
                }
                cursor = cursor.plusDays(7)
            }
        }

        val hasSessionThisWeek = !validByWeek[currentWeek].isNullOrEmpty()
        val prevWasShielded = weekStates[currentWeek.minusDays(7)] == WeeklyHexState.Shielded
        val status = when {
            hasSessionThisWeek -> WeeklyStreakStatus.Active
            current > 0 -> when {
                isAtRiskWindow(nowLocal) -> WeeklyStreakStatus.AtRisk
                prevWasShielded -> WeeklyStreakStatus.Shielded
                else -> WeeklyStreakStatus.Active
            }
            longest > 0 -> WeeklyStreakStatus.Broken
            else -> WeeklyStreakStatus.Inactive
        }
        val recent8 = (-7..0).map { offset ->
            val wStart = currentWeek.plusDays(offset * 7L)
            val list = validByWeek[wStart].orEmpty()
            val isCurr = offset == 0
            WeeklyRhythmSlot(
                weekStartLocal = wStart,
                weekEndLocal = wStart.plusDays(6),
                state = weekStates[wStart] ?: if (isCurr) WeeklyHexState.Pending else WeeklyHexState.Missed,
                sessionCount = list.size,
                hikingCount = list.count { !it.session.isJogging },
                joggingCount = list.count { it.session.isJogging },
                earnedShield = weekEarnedShield[wStart] == true,
                isCurrentWeek = isCurr,
            )
        }
        return WeeklyLayerEvaluation(
            current, longest, status, hasShield, shieldSessionId, recent8,
            longestContiguousWithShield, arrowKneeUnlockedAt, longestBonfireRun, bonfireUnlockedAt,
        )
    }

    /** Shield didapat dari sesi berat, kelelahan tinggi, atau lonjakan beban (ACWR > 1,3). */
    private fun earnsRecoveryShield(item: AnalyzedSession, allNonFlagged: List<AnalyzedSession>): Boolean {
        val s = item.session
        val km = s.distanceM / 1000.0
        if (!s.isJogging && (s.elevationGainM >= 800.0 || s.elevationLossM >= 800.0 || km >= 12.0)) return true
        val drift = item.gapDriftPct
        if (km >= 5.0 && drift != null && drift > 25.0) return true
        val acwr = computeAcwrOnDay(allNonFlagged, item.startedLocal.toLocalDate())
        return acwr != null && acwr > 1.3
    }

    private fun evaluateMonthlyLayer(sessions: List<AnalyzedSession>, nowLocal: LocalDateTime): MonthlyLayerEvaluation {
        val currentMonth = YearMonth.from(nowLocal)
        val validByMonth = mutableMapOf<YearMonth, MutableList<AnalyzedSession>>()
        for (s in sessions) {
            if (!isValidMonthlySummitSession(s)) continue
            val month = YearMonth.from(s.startedLocal)
            if (month.isAfter(currentMonth)) continue
            validByMonth.getOrPut(month) { mutableListOf() }.add(s)
        }
        var current = 0
        var longest = 0
        var carlUnlockedAt: Instant? = null
        var carlSessionId: String? = null
        var carlMountain: String? = null
        if (validByMonth.isNotEmpty()) {
            var cursor = validByMonth.keys.min()
            while (!cursor.isAfter(currentMonth)) {
                val items = validByMonth[cursor]
                if (!items.isNullOrEmpty()) {
                    current += 1
                    if (current > longest) longest = current
                    if (current >= 3 && carlUnlockedAt == null) {
                        carlUnlockedAt = items.first().endedUtc
                        carlSessionId = items.first().session.id
                        carlMountain = items.first().displayMountainName
                    }
                } else if (cursor != currentMonth) {
                    current = 0
                }
                cursor = cursor.plusMonths(1)
            }
        }
        val isLast7Days = currentMonth.lengthOfMonth() - nowLocal.dayOfMonth < 7
        val status = when {
            !validByMonth[currentMonth].isNullOrEmpty() -> MonthlyStreakStatus.Active
            current > 0 -> if (isLast7Days) MonthlyStreakStatus.AtRisk else MonthlyStreakStatus.Active
            longest > 0 -> MonthlyStreakStatus.Broken
            else -> MonthlyStreakStatus.Inactive
        }
        return MonthlyLayerEvaluation(current, longest, status, carlUnlockedAt, carlSessionId, carlMountain)
    }

    private fun buildBadge(def: BadgeDefinition, hit: AnalyzedSession?, progressCurrent: Double, progressTarget: Double, progressLabel: String) =
        EvaluatedBadge(
            definition = def,
            isUnlocked = hit != null,
            unlockedAtUtc = hit?.endedUtc,
            sessionId = hit?.session?.id,
            mountainName = hit?.displayMountainName,
            progressCurrent = progressCurrent,
            progressTarget = progressTarget,
            progressLabel = progressLabel,
        )

    private fun evaluateAllBadges(
        sessions: List<AnalyzedSession>,
        weekly: WeeklyLayerEvaluation,
        monthly: MonthlyLayerEvaluation,
        now: Instant,
    ): List<EvaluatedBadge> {
        val hikes = sessions.filter { !it.session.isJogging }
        val jogs = sessions.filter { it.session.isJogging }

        fun evalOne(def: BadgeDefinition): EvaluatedBadge = when (def.id) {
            "hobbit_adventure" -> {
                var hit: AnalyzedSession? = null
                var bestRatio = 0.0
                for (h in hikes) {
                    val km = h.session.distanceM / 1000.0
                    val gain = h.session.elevationGainM
                    val ratio = min(km / 1.0, gain / 50.0).coerceIn(0.0, 1.0)
                    if (ratio > bestRatio) bestRatio = ratio
                    if (km >= 1.0 && gain >= 50.0) {
                        hit = h
                        break
                    }
                }
                buildBadge(def, hit, if (hit != null) 1.0 else bestRatio, 1.0, if (hit != null) "Terbuka" else "0 / 1 sesi")
            }
            "high_ground" -> {
                var hit: AnalyzedSession? = null
                var maxCatalogAlt = 0.0
                for (h in hikes) {
                    if (h.catalogInfo == null) continue
                    val alt = h.maxAltitudeM ?: 0.0
                    if (alt > maxCatalogAlt) maxCatalogAlt = alt
                    if (alt >= 3000.0) {
                        hit = h
                        break
                    }
                }
                buildBadge(
                    def, hit, min(maxCatalogAlt, 3000.0), 3000.0,
                    if (hit != null) "${fmtInt(hit.maxAltitudeM ?: 3000.0)} mdpl" else "${fmtInt(maxCatalogAlt)} / 3.000 mdpl",
                )
            }
            "limgrave_caelid" -> {
                val provinces = mutableSetOf<String>()
                var hit: AnalyzedSession? = null
                for (h in hikes) {
                    val p = h.province
                    if (!p.isNullOrEmpty()) {
                        provinces += p
                        if (provinces.size >= 3 && hit == null) hit = h
                    }
                }
                buildBadge(def, hit, min(provinces.size, 3).toDouble(), 3.0, "${provinces.size} / 3 provinsi")
            }
            "no_waypoint" -> {
                var hit: AnalyzedSession? = null
                var bestStraightKm = 0.0
                for (h in hikes) {
                    val km = h.session.distanceM / 1000.0
                    val straightKm = (h.startToEndDistanceM ?: 0.0) / 1000.0
                    if (straightKm > bestStraightKm) bestStraightKm = straightKm
                    if (km >= 8.0 && straightKm >= 2.0) {
                        hit = h
                        break
                    }
                }
                buildBadge(
                    def, hit, min(bestStraightKm, 2.0), 2.0,
                    if (hit != null) "${fmt1((hit.startToEndDistanceM ?: 2000.0) / 1000)} km lintas jalur" else "${fmt1(bestStraightKm)} / 2,0 km lurus",
                )
            }
            "climb_em_all" -> {
                val mountains = mutableSetOf<String>()
                var hit: AnalyzedSession? = null
                for (h in hikes) {
                    val info = h.catalogInfo ?: continue
                    mountains += info.mountainId
                    if (mountains.size >= 10 && hit == null) hit = h
                }
                buildBadge(def, hit, min(mountains.size, 10).toDouble(), 10.0, "${mountains.size} / 10 gunung")
            }
            "lima_cm", "erdtree_height" -> {
                val target = if (def.id == "lima_cm") 3676.0 else 8848.0
                var totalGain = 0.0
                var hit: AnalyzedSession? = null
                for (s in sessions) {
                    totalGain += s.session.elevationGainM
                    if (totalGain >= target && hit == null) hit = s
                }
                buildBadge(def, hit, min(totalGain, target), target, "${fmtInt(totalGain)} / ${fmtInt(target)} m")
            }
            "foolish_ambitions" -> {
                var hit: AnalyzedSession? = null
                var bestGain = 0.0
                for (h in hikes) {
                    if (h.session.elevationGainM > bestGain) bestGain = h.session.elevationGainM
                    if (h.session.elevationGainM >= 1500.0 && hit == null) hit = h
                }
                buildBadge(def, hit, min(bestGain, 1500.0), 1500.0, "${fmtInt(bestGain)} / 1.500 m")
            }
            "porter_bridges" -> {
                var totalKm = 0.0
                var hit: AnalyzedSession? = null
                for (s in sessions) {
                    totalKm += s.session.distanceM / 1000.0
                    if (totalKm >= 100.0 && hit == null) hit = s
                }
                buildBadge(def, hit, min(totalKm, 100.0), 100.0, "${fmt1(totalKm)} / 100 km")
            }
            "walk_mordor" -> {
                var hit: AnalyzedSession? = null
                var bestKm = 0.0
                for (h in hikes) {
                    val km = h.session.distanceM / 1000.0
                    if (km > bestKm) bestKm = km
                    if (km >= 20.0 && hit == null) hit = h
                }
                buildBadge(def, hit, min(bestKm, 20.0), 20.0, "${fmt1(bestKm)} / 20,0 km")
            }
            "marauder_map" -> {
                var hit: AnalyzedSession? = null
                var bestOfflinePct = 0.0
                for (h in hikes) {
                    if (!h.session.offlineMapDownloaded || h.wallSeconds <= 0) continue
                    val pct = h.session.offlineDurationSeconds.toDouble() / h.wallSeconds * 100.0
                    if (pct > bestOfflinePct) bestOfflinePct = pct
                    if (pct >= 50.0 && hit == null) hit = h
                }
                buildBadge(def, hit, min(bestOfflinePct, 50.0), 50.0, if (hit != null) "Terbuka" else "${dartRound(bestOfflinePct)}% / 50% offline")
            }
            "spawn_point" -> {
                var hit: AnalyzedSession? = null
                var bestBacktrackMin = 0.0
                for (h in hikes) {
                    val btMin = h.session.backtrackingSeconds / 60.0
                    if (btMin > bestBacktrackMin) bestBacktrackMin = btMin
                    val endDist = h.startToEndDistanceM
                    if (h.session.backtrackingSeconds >= 600 && endDist != null && endDist <= 150.0 && hit == null) hit = h
                }
                buildBadge(
                    def, hit, min(bestBacktrackMin, 10.0), 10.0,
                    if (hit != null) "Terbuka" else "${floor(bestBacktrackMin).toLong()} / 10 mnt backtracking",
                )
            }
            "balanced_thanos" -> {
                var hit: AnalyzedSession? = null
                var closestDrift: Double? = null
                for (h in hikes) {
                    val drift = h.gapDriftPct
                    if (h.session.distanceM / 1000.0 < 5.0 || drift == null) continue
                    val absDrift = abs(drift)
                    if (closestDrift == null || absDrift < closestDrift) closestDrift = absDrift
                    if (absDrift <= 15.0 && hit == null) hit = h
                }
                val label = when {
                    hit != null -> "Drift ${fmt1(abs(hit.gapDriftPct!!))}%"
                    closestDrift != null -> "Drift terbaik ${fmt1(closestDrift)}%"
                    else -> "0 / 1 sesi >= 5 km"
                }
                buildBadge(def, hit, if (hit != null) 1.0 else 0.0, 1.0, label)
            }
            "vibranium_knees" -> {
                var hit: AnalyzedSession? = null
                var bestSafeLoss = 0.0
                for (h in hikes) {
                    val speed = h.downhillSpeedMPerHour
                    if (speed != null && speed >= SAFE_DOWNHILL_SPEED_M_PER_HOUR) continue
                    if (h.session.elevationLossM > bestSafeLoss) bestSafeLoss = h.session.elevationLossM
                    if (h.session.elevationLossM >= 1000.0 && hit == null) hit = h
                }
                buildBadge(def, hit, min(bestSafeLoss, 1000.0), 1000.0, "${fmtInt(bestSafeLoss)} / 1.000 m turun")
            }
            "bonfire_lit" -> {
                val unlocked = weekly.longestBonfireRun >= 4
                EvaluatedBadge(
                    definition = def,
                    isUnlocked = unlocked,
                    unlockedAtUtc = if (unlocked) weekly.bonfireUnlockedAtUtc else null,
                    progressCurrent = min(weekly.longestBonfireRun, 4).toDouble(),
                    progressTarget = 4.0,
                    progressLabel = "${min(weekly.longestBonfireRun, 4)} / 4 minggu",
                )
            }
            "bravo_six" -> {
                val hit = hikes.firstOrNull { h ->
                    val startMin = h.startedLocal.hour * 60 + h.startedLocal.minute
                    startMin in 60..270 && h.movingSeconds >= 90 * 60 && h.session.elevationGainM >= 300.0 // 01:00..04:30
                }
                buildBadge(def, hit, if (hit != null) 1.0 else 0.0, 1.0, if (hit != null) "Terbuka" else "0 / 1 pendakian dini hari")
            }
            "chihiro_lantern" -> {
                val hit = hikes.firstOrNull { h ->
                    val startMin = h.startedLocal.hour * 60 + h.startedLocal.minute
                    val endMin = h.endedLocal.hour * 60 + h.endedLocal.minute
                    val sameDay = h.startedLocal.toLocalDate() == h.endedLocal.toLocalDate()
                    val crossedDusk = !sameDay || startMin < 18 * 60 + 30
                    val endedEvening = endMin >= 18 * 60 + 30 && endMin <= 22 * 60
                    crossedDusk && endedEvening && hasIntactGpsTrack(h.sample.points, h.wallSeconds)
                }
                buildBadge(def, hit, if (hit != null) 1.0 else 0.0, 1.0, if (hit != null) "Terbuka" else "0 / 1 pendakian senja")
            }
            "yuru_camp" -> {
                var hit: AnalyzedSession? = null
                var bestHours = 0.0
                for (h in hikes) {
                    val km = h.session.distanceM / 1000.0
                    val hrs = h.wallSeconds / 3600.0
                    if (km >= 3.0 && hrs > bestHours) bestHours = hrs
                    if (h.wallSeconds >= 3 * 3600 && km >= 3.0) {
                        val restRatio = (h.wallSeconds - h.movingSeconds).toDouble() / h.wallSeconds
                        if (restRatio >= 0.30 && restRatio <= 0.55) {
                            hit = h
                            break
                        }
                    }
                }
                buildBadge(def, hit, if (hit != null) 3.0 else min(bestHours, 3.0), 3.0, if (hit != null) "Terbuka" else "${fmt1(bestHours)} / 3,0 jam")
            }
            "miller_planet" -> {
                var hit: AnalyzedSession? = null
                var bestWallHrs = 0.0
                for (h in hikes) {
                    val hrs = h.wallSeconds / 3600.0
                    if (hrs > bestWallHrs) bestWallHrs = hrs
                    if (h.wallSeconds >= 8 * 3600 && h.movingSeconds >= 300 * 60) {
                        hit = h
                        break
                    }
                }
                buildBadge(def, hit, min(bestWallHrs, 8.0), 8.0, "${fmt1(bestWallHrs)} / 8,0 jam")
            }
            "carl_balloons" -> {
                val unlocked = monthly.longest >= 3
                EvaluatedBadge(
                    definition = def,
                    isUnlocked = unlocked,
                    unlockedAtUtc = if (unlocked) monthly.carlUnlockedAtUtc else null,
                    sessionId = if (unlocked) monthly.carlSessionId else null,
                    mountainName = if (unlocked) monthly.carlMountain else null,
                    progressCurrent = min(monthly.longest, 3).toDouble(),
                    progressTarget = 3.0,
                    progressLabel = "${min(monthly.longest, 3)} / 3 bulan",
                )
            }
            "run_forrest" -> {
                var hit: AnalyzedSession? = null
                var bestKm = 0.0
                for (j in jogs) {
                    val km = j.session.distanceM / 1000.0
                    if (km > bestKm) bestKm = km
                    if (km >= 3.0 && j.movingSeconds >= 15 * 60) {
                        hit = j
                        break
                    }
                }
                buildBadge(def, hit, min(bestKm, 3.0), 3.0, if (hit != null) "Terbuka" else "${fmt1(bestKm)} / 3,0 km")
            }
            "saitama_steps" -> {
                var totalSteps = 0L
                var hit: AnalyzedSession? = null
                for (s in sessions) {
                    totalSteps += s.steps
                    if (totalSteps >= 100_000 && hit == null) hit = s
                }
                buildBadge(def, hit, min(totalSteps, 100_000L).toDouble(), 100_000.0, "${fmtInt(totalSteps)} / 100.000 langkah")
            }
            "training_arc" -> {
                var hit: AnalyzedSession? = null
                var bestPriorJogs = 0
                val qualifyingJogs = jogs.filter { it.session.distanceM >= 2000.0 }
                for (h in hikes) {
                    if (h.session.elevationGainM < 800.0) continue
                    val windowStart = h.session.startedAtUtc.minus(14, ChronoUnit.DAYS)
                    val count = qualifyingJogs.count { j ->
                        !j.session.startedAtUtc.isBefore(windowStart) && j.session.startedAtUtc.isBefore(h.session.startedAtUtc)
                    }
                    if (count > bestPriorJogs) bestPriorJogs = count
                    if (count >= 3 && hit == null) hit = h
                }
                if (hit == null && bestPriorJogs == 0) {
                    val recentCutoff = now.minus(14, ChronoUnit.DAYS)
                    bestPriorJogs = qualifyingJogs.count { !it.session.startedAtUtc.isBefore(recentCutoff) }
                }
                buildBadge(def, hit, min(bestPriorJogs, 3).toDouble(), 3.0, "${min(bestPriorJogs, 3)} / 3 sesi jogging")
            }
            "cj_stamina" -> {
                var hit: AnalyzedSession? = null
                var bestWindowKm = 0.0
                var left = 0
                var rollingM = 0.0
                for (right in jogs.indices) {
                    val rightStart = jogs[right].session.startedAtUtc
                    rollingM += jogs[right].session.distanceM
                    while (left < right && Duration.between(jogs[left].session.startedAtUtc, rightStart) > Duration.ofDays(30)) {
                        rollingM -= jogs[left].session.distanceM
                        left++
                    }
                    val km = rollingM / 1000.0
                    if (km > bestWindowKm) bestWindowKm = km
                    if (km >= 42.2 && hit == null) hit = jogs[right]
                }
                buildBadge(def, hit, min(bestWindowKm, 42.2), 42.2, "${fmt1(bestWindowKm)} / 42,2 km")
            }
            "arrow_knee" -> {
                val unlocked = weekly.longestContiguousWithShield >= 12
                EvaluatedBadge(
                    definition = def,
                    isUnlocked = unlocked,
                    unlockedAtUtc = if (unlocked) weekly.arrowKneeUnlockedAtUtc else null,
                    progressCurrent = min(weekly.longestContiguousWithShield, 12).toDouble(),
                    progressTarget = 12.0,
                    progressLabel = "${min(weekly.longestContiguousWithShield, 12)} / 12 minggu",
                )
            }
            else -> EvaluatedBadge(definition = def, isUnlocked = false, progressCurrent = 0.0, progressTarget = 1.0, progressLabel = "0 / 1")
        }

        return HIQEO_BADGE_CATALOG.map(::evalOne)
    }

    private fun effectiveWallSeconds(session: TrackingSession, movingSec: Int): Int {
        val ended = session.endedAtUtc ?: return movingSec
        return max(movingSec, wholeSecondsBetween(session.startedAtUtc, ended))
    }

    private fun resolveMaxAltitudeM(session: TrackingSession, points: List<TrackPoint>): Double? {
        var best = session.maxElevationM?.takeIf { it.isFinite() && it > 0 }
        for (pt in points) {
            val alt = pt.altitudeM
            if (alt != null && alt.isFinite() && alt > 0 && (best == null || alt > best)) best = alt
        }
        return best
    }

    private fun resolveProvince(points: List<TrackPoint>, catalogInfo: CatalogMountainInfo?): String? {
        if (catalogInfo != null && catalogInfo.province.isNotEmpty() && catalogInfo.province.lowercase() != "indonesia") return catalogInfo.province
        val first = points.firstOrNull() ?: return null
        return IndonesiaRegionResolver.resolve(first.lat, first.lon).trim().takeIf { it.isNotEmpty() && it.lowercase() != "indonesia" }
    }

    private fun computeSustainedDownhillSpeedMPerHour(session: TrackingSession, points: List<TrackPoint>, movingSec: Int): Double? {
        if (points.size >= 2) {
            var verticalLoss = 0.0
            var durationSec = 0.0
            for (i in 1 until points.size) {
                val prev = points[i - 1]
                val curr = points[i]
                val dt = secondsBetween(prev.timestampUtc, curr.timestampUtc)
                if (dt <= 0 || dt > 60) continue
                val eleA = prev.altitudeM ?: continue
                val eleB = curr.altitudeM ?: continue
                val dist = distanceMeters(prev.position, curr.position)
                if (dist < 1.0) continue
                val drop = eleA - eleB
                if (drop > 0 && drop / dist >= 0.05) {
                    verticalLoss += drop
                    durationSec += dt
                }
            }
            if (verticalLoss >= 15.0 && durationSec >= 120.0) return verticalLoss / (durationSec / 3600.0)
        }
        if (session.elevationLossM > 0 && movingSec >= 120) return session.elevationLossM / (movingSec / 3600.0)
        return null
    }

    private fun hasIntactGpsTrack(points: List<TrackPoint>, wallSeconds: Int): Boolean {
        if (points.size < 4) return false
        var maxGapSec = 0.0
        for (i in 1 until points.size) maxGapSec = max(maxGapSec, secondsBetween(points[i - 1].timestampUtc, points[i].timestampUtc))
        if (maxGapSec > 2700) return false // Jeda > 45 menit berarti trek terputus.
        val spanSec = wholeSecondsBetween(points.first().timestampUtc, points.last().timestampUtc)
        return wallSeconds <= 0 || spanSec >= wallSeconds * 0.5
    }
}
