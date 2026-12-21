package id.nama.hiqeo.core.network.dto

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

// Skema zod `.strict()` di backend/src/routes/achievements.ts. Field request tanpa default karena Json global tidak
// meng-encode nilai default; field nullable opsional dibiarkan default null supaya tidak terkirim.

@Serializable
data class StreakDto(
    @SerialName("weekly_current") val weeklyCurrent: Int,
    @SerialName("weekly_longest") val weeklyLongest: Int,
    @SerialName("weekly_status") val weeklyStatus: String,
    @SerialName("has_recovery_shield") val hasRecoveryShield: Boolean,
    @SerialName("shield_earned_session_id") val shieldEarnedSessionId: String? = null,
    @SerialName("monthly_current") val monthlyCurrent: Int,
    @SerialName("monthly_longest") val monthlyLongest: Int,
    @SerialName("monthly_status") val monthlyStatus: String,
    @SerialName("computed_at") val computedAt: String,
)

@Serializable
data class UnlockedBadgeDto(
    @SerialName("badge_id") val badgeId: String,
    @SerialName("unlocked_at") val unlockedAt: String,
    @SerialName("session_id") val sessionId: String? = null,
    @SerialName("mountain_name") val mountainName: String? = null,
    @SerialName("is_pinned") val isPinned: Boolean,
)

/** `POST /v1/achievements/sync` adalah full replace: lencana yang tidak ada di daftar dihapus server. */
@Serializable
data class AchievementSyncRequest(
    val streak: StreakDto,
    @SerialName("unlocked_badges") val unlockedBadges: List<UnlockedBadgeDto>,
    @SerialName("pinned_badge_ids") val pinnedBadgeIds: List<String>,
)

@Serializable
data class AchievementSyncResponse(val ok: Boolean = false, @SerialName("server_time") val serverTime: String? = null)

@Serializable
data class PinsRequest(@SerialName("badge_ids") val badgeIds: List<String>)

/** Respons tanpa field wajib: baris server boleh kurang lengkap. */
@Serializable
data class RemoteBadgeDto(
    @SerialName("badge_id") val badgeId: String = "",
    @SerialName("unlocked_at") val unlockedAt: String? = null,
    @SerialName("session_id") val sessionId: String? = null,
    @SerialName("mountain_name") val mountainName: String? = null,
    @SerialName("is_pinned") val isPinned: Boolean = false,
)

@Serializable
data class RemoteStreakDto(
    @SerialName("weekly_current") val weeklyCurrent: Int = 0,
    @SerialName("weekly_longest") val weeklyLongest: Int = 0,
    @SerialName("weekly_status") val weeklyStatus: String? = null,
    @SerialName("has_recovery_shield") val hasRecoveryShield: Boolean = false,
    @SerialName("monthly_current") val monthlyCurrent: Int = 0,
    @SerialName("monthly_longest") val monthlyLongest: Int = 0,
    @SerialName("monthly_status") val monthlyStatus: String? = null,
)

/** `GET /v1/users/{id}/achievements`. */
@Serializable
data class UserAchievementsDto(
    @SerialName("can_view") val canView: Boolean = true,
    val streak: RemoteStreakDto? = null,
    @SerialName("pinned_badges") val pinnedBadges: List<RemoteBadgeDto> = emptyList(),
    @SerialName("unlocked_badges") val unlockedBadges: List<RemoteBadgeDto> = emptyList(),
    @SerialName("unlocked_count") val unlockedCount: Int? = null,
    @SerialName("total_badges") val totalBadges: Int = 25,
)
