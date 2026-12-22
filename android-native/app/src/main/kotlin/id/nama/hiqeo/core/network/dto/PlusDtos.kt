package id.nama.hiqeo.core.network.dto

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement

/** Satu paket dari `GET /v1/plus/config` (format server: `priceIdr`, `durationDays`; tanpa label siap tampil). */
@Serializable
data class PlusPlanDto(
    val id: String,
    val title: String,
    val priceIdr: Long,
    val durationDays: Int? = null,
)

/** `plans` dibaca per entri supaya satu paket rusak tidak menjatuhkan seluruh Paywall (sama dengan Flutter). */
@Serializable
data class PlusConfigDto(
    val graceDays: Int = 3,
    val plans: List<JsonElement> = emptyList(),
)

/** Satu baris `GET /v1/leaderboard`. Maks 100 baris, sudah diurutkan server. */
@Serializable
data class LeaderboardEntryDto(
    @SerialName("rank_pos") val rank: Int,
    @SerialName("user_id") val userId: String,
    val username: String = "",
    @SerialName("display_name") val displayName: String = "Pendaki Hiqeo",
    @SerialName("avatar_url") val avatarUrl: String? = null,
    @SerialName("mountains_count") val mountainsCount: Int = 0,
    @SerialName("total_distance_m") val totalDistanceM: Double = 0.0,
    @SerialName("max_elevation_m") val maxElevationM: Double = 0.0,
    @SerialName("is_official") val isOfficial: Boolean = false,
    @SerialName("has_plus_rim") val hasPlusRim: Boolean = false,
    @SerialName("plus_plan_id") val plusPlanId: String? = null,
)

@Serializable
data class LeaderboardDto(val entries: List<LeaderboardEntryDto> = emptyList())
