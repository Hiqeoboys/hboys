package id.nama.hiqeo.feature.social.data

import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.LeaderboardApi
import id.nama.hiqeo.core.network.OfflineGetCache
import id.nama.hiqeo.core.network.apiCall
import id.nama.hiqeo.core.network.dto.LeaderboardDto
import id.nama.hiqeo.core.network.dto.LeaderboardEntryDto
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.serialization.json.Json

enum class LeaderboardCategory(val apiValue: String, val label: String) {
    Mountains("mountains", "Gunung Terbanyak"),
    Distance("distance", "Jarak Terjauh"),
    Elevation("elevation", "Elevasi Tertinggi"),
}

data class LeaderboardPage(val entries: List<LeaderboardEntryDto>, val fromCache: Boolean, val savedAtMillis: Long)

/** `GET /v1/leaderboard` (butuh token), periode dikunci tahunan (K5). Cache privat per akun `leaderboard_<cat>_yearly`. */
@Singleton
class LeaderboardRepository @Inject constructor(
    private val api: LeaderboardApi,
    private val cache: OfflineGetCache,
    private val tokenStore: TokenStore,
    private val json: Json,
) {
    /** Melempar `SESSION_EXPIRED` (401) bila tidak login, sama seperti request bertoken yang gagal dipulihkan. */
    suspend fun load(category: LeaderboardCategory): LeaderboardPage {
        val uid = tokenStore.current()?.user?.id ?: throw ApiException(401, "SESSION_EXPIRED", "Masuk akun diperlukan.")
        val entry = cache.get("leaderboard_${category.apiValue}_$PERIOD", uid) { apiCall(json) { api.leaderboard(category.apiValue, PERIOD) } }
        val entries = json.decodeFromJsonElement(LeaderboardDto.serializer(), entry.payload).entries
        return LeaderboardPage(entries, entry.fromCache, entry.savedAtMillis)
    }

    private companion object {
        const val PERIOD = "yearly"
    }
}
