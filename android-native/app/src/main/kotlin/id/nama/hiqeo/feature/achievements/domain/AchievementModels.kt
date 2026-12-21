package id.nama.hiqeo.feature.achievements.domain

import java.time.Instant
import java.time.LocalDate

// Port dari app/lib/features/achievements/domain/achievement_models.dart. Payload ke server ada di
// core/network/dto/AchievementDtos.kt (kunci snake_case, skema zod `.strict()`).

enum class BadgePillar(val label: String) {
    Eksplorasi("Eksplorasi"),
    Vertikal("Vertikal"),
    Keselamatan("Keselamatan"),
    Atmosfer("Atmosfer"),
    Fisik("Fisik"),
}

enum class BadgeTier(val label: String) {
    Umum("Umum"),
    Langka("Langka"),
    Epik("Epik"),
    Legendaris("Legendaris"),
}

data class BadgeDefinition(
    val id: String,
    val pillar: BadgePillar,
    val name: String,
    val tier: BadgeTier,
    val requirementText: String,
    /** Hanya tampil di Kartu Story 9:16 (Fase 6), bukan di detail. */
    val storyCardCaption: String,
)

enum class WeeklyStreakStatus(val apiValue: String, val label: String) {
    Active("ACTIVE", "Aktif"),
    AtRisk("AT_RISK", "Rawan Putus"),
    Shielded("SHIELDED", "Dilindungi Shield"),
    Inactive("INACTIVE", "Belum Dimulai"),
    Broken("BROKEN", "Terputus"),
    ;

    companion object {
        fun fromApi(raw: String?): WeeklyStreakStatus = entries.firstOrNull { it.apiValue == raw?.trim()?.uppercase() } ?: Inactive
    }
}

enum class MonthlyStreakStatus(val apiValue: String, val label: String) {
    Active("ACTIVE", "Aktif"),
    AtRisk("AT_RISK", "Rawan Putus"),
    Inactive("INACTIVE", "Belum Dimulai"),
    Broken("BROKEN", "Terputus"),
    ;

    companion object {
        fun fromApi(raw: String?): MonthlyStreakStatus = entries.firstOrNull { it.apiValue == raw?.trim()?.uppercase() } ?: Inactive
    }
}

enum class WeeklyHexState { Active, Shielded, AtRisk, Pending, Missed }

/** Satu minggu ISO (Senin..Minggu, waktu lokal) di strip ritme 8 minggu. */
data class WeeklyRhythmSlot(
    val weekStartLocal: LocalDate,
    val weekEndLocal: LocalDate,
    val state: WeeklyHexState,
    val sessionCount: Int,
    val hikingCount: Int,
    val joggingCount: Int,
    val earnedShield: Boolean,
    val isCurrentWeek: Boolean,
)

data class DualLayerStreakSummary(
    val weeklyCurrent: Int,
    val weeklyLongest: Int,
    val weeklyStatus: WeeklyStreakStatus,
    val hasRecoveryShield: Boolean,
    val shieldEarnedSessionId: String?,
    val monthlyCurrent: Int,
    val monthlyLongest: Int,
    val monthlyStatus: MonthlyStreakStatus,
    val recentWeeks: List<WeeklyRhythmSlot>,
    val computedAtUtc: Instant,
) {
    companion object {
        fun empty(now: Instant = Instant.now()) = DualLayerStreakSummary(
            weeklyCurrent = 0,
            weeklyLongest = 0,
            weeklyStatus = WeeklyStreakStatus.Inactive,
            hasRecoveryShield = false,
            shieldEarnedSessionId = null,
            monthlyCurrent = 0,
            monthlyLongest = 0,
            monthlyStatus = MonthlyStreakStatus.Inactive,
            recentWeeks = emptyList(),
            computedAtUtc = now,
        )
    }
}

data class EvaluatedBadge(
    val definition: BadgeDefinition,
    val isUnlocked: Boolean,
    val unlockedAtUtc: Instant? = null,
    val sessionId: String? = null,
    val mountainName: String? = null,
    val progressCurrent: Double,
    val progressTarget: Double,
    val progressLabel: String,
    val isPinned: Boolean = false,
) {
    val progressRatio: Double
        get() = when {
            isUnlocked -> 1.0
            progressTarget <= 0 -> 0.0
            else -> (progressCurrent / progressTarget).coerceIn(0.0, 1.0)
        }
}

data class AchievementSnapshot(
    val streak: DualLayerStreakSummary,
    val badges: List<EvaluatedBadge>,
    val pinnedBadgeIds: List<String>,
    val evaluatedAtUtc: Instant,
    val validSessionCount: Int = 0,
    val flaggedSpeedCount: Int = 0,
) {
    val unlockedCount: Int get() = badges.count { it.isUnlocked }

    val pinnedBadges: List<EvaluatedBadge>
        get() {
            val byId = badges.associateBy { it.definition.id }
            return pinnedBadgeIds.mapNotNull { id -> byId[id]?.takeIf { it.isUnlocked } }
        }

    /** Hanya lencana terbuka, tanpa duplikat, maksimal [MAX_PINNED_BADGES]. */
    fun withPinnedIds(next: List<String>): AchievementSnapshot {
        val unlocked = badges.filter { it.isUnlocked }.map { it.definition.id }.toSet()
        val clean = next.filter { it in unlocked }.distinct().take(MAX_PINNED_BADGES)
        val pinSet = clean.toSet()
        return copy(badges = badges.map { it.copy(isPinned = it.definition.id in pinSet) }, pinnedBadgeIds = clean)
    }
}

const val MAX_PINNED_BADGES = 3
