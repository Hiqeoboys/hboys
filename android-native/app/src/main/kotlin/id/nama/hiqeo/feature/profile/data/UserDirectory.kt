package id.nama.hiqeo.feature.profile.data

import id.nama.hiqeo.core.network.ProfileApi
import id.nama.hiqeo.core.network.apiCall
import id.nama.hiqeo.core.network.dto.HikeRouteDto
import id.nama.hiqeo.core.network.dto.PublicProfileDto
import id.nama.hiqeo.core.network.dto.UserSummaryDto
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.serialization.json.Json

/** Cari akun Hiqeo lain dan buka profil publiknya. Dipakai layar teman dan kontak darurat akun Hiqeo. */
@Singleton
class UserDirectory @Inject constructor(private val api: ProfileApi, private val json: Json) {
    /** Prefiks username tanpa `@`; kosong atau > 32 karakter tidak dikirim ke server. */
    suspend fun search(query: String): List<UserSummaryDto> {
        val q = query.trim().removePrefix("@").lowercase()
        if (q.isEmpty() || q.length > 32) return emptyList()
        return apiCall(json) { api.search(q) }.users
    }

    suspend fun publicProfile(userId: String): PublicProfileDto = apiCall(json) { api.publicProfile(userId) }.profile

    suspend fun hikeRoute(userId: String, hikeId: String): HikeRouteDto = apiCall(json) { api.hikeRoute(userId, hikeId) }
}
