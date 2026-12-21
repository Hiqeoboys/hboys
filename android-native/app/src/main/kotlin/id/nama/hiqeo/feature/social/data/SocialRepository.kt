package id.nama.hiqeo.feature.social.data

import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.FriendApi
import id.nama.hiqeo.core.network.OfflineGetCache
import id.nama.hiqeo.core.network.ReportApi
import id.nama.hiqeo.core.network.apiCall
import id.nama.hiqeo.core.network.dto.FriendRequestBody
import id.nama.hiqeo.core.network.dto.FriendRespondBody
import id.nama.hiqeo.core.network.dto.FriendshipDto
import id.nama.hiqeo.core.network.dto.FriendshipsEnvelope
import id.nama.hiqeo.core.network.dto.ReportRequest
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.encodeToJsonElement
import kotlinx.serialization.json.jsonPrimitive

/** Alasan bawaan laporan, sama dengan `ModerationService.defaultReasons` Flutter. */
val REPORT_REASONS = listOf(
    "Spam atau promosi tidak relevan",
    "Ujaran kebencian atau pelecehan",
    "Konten tidak pantas atau berbahaya",
    "Penipuan atau informasi palsu",
    "Lainnya",
)

enum class ReportTarget(val wire: String) { CommunityMessage("community_message"), Community("community"), UserAccount("user_account"), JejakPost("jejak_post") }

/** Endpoint `/v1/friends` dan `POST /v1/reports`. Daftar teman di-cache per akun (namespace privat, dihapus saat logout). */
@Singleton
class SocialRepository @Inject constructor(
    private val friendApi: FriendApi,
    private val reportApi: ReportApi,
    private val cache: OfflineGetCache,
    private val tokenStore: TokenStore,
    private val json: Json,
) {
    private fun userId() = tokenStore.current()?.user?.id

    suspend fun friendships(): List<FriendshipDto> {
        val uid = userId() ?: return emptyList()
        val entry = cache.get(FRIENDS_CACHE_KEY, uid) { json.encodeToJsonElement(apiCall(json) { friendApi.list() }) }
        return json.decodeFromJsonElement<FriendshipsEnvelope>(entry.payload).friendships
    }

    /** true bila permintaan sudah ada sebelumnya. */
    suspend fun requestFriend(targetUserId: String): Boolean {
        val response = apiCall(json) { friendApi.request(FriendRequestBody(targetUserId)) }
        return response["duplicate"]?.jsonPrimitive?.content == "true"
    }

    suspend fun respond(friendshipId: String, accept: Boolean) {
        apiCall(json) { friendApi.respond(friendshipId, FriendRespondBody(accept)) }
    }

    suspend fun removeFriendship(friendshipId: String) {
        try {
            apiCall(json) { friendApi.delete(friendshipId) }
        } catch (e: ApiException) {
            if (e.statusCode != 404) throw e
        }
    }

    /** Port `ModerationService.submitReport`: alasan 1–500, detail dan cuplikan dipotong 500. */
    suspend fun report(
        target: ReportTarget,
        targetId: String,
        reason: String,
        details: String? = null,
        reportedUserId: String? = null,
        communityId: String? = null,
        excerpt: String? = null,
    ) {
        if (userId() == null) throw ApiException(401, "SESSION_EXPIRED", "Masuk akun terlebih dahulu untuk mengirim laporan.")
        val cleanReason = reason.trim()
        require(cleanReason.isNotEmpty()) { "Alasan laporan tidak boleh kosong." }
        require(cleanReason.length <= 500) { "Alasan laporan maksimal 500 karakter." }
        val metadata = buildJsonObject {
            communityId?.takeIf { it.isNotEmpty() }?.let { put("community_id", JsonPrimitive(it)) }
            reportedUserId?.takeIf { it.isNotEmpty() }?.let { put("reported_user_id", JsonPrimitive(it)) }
            details?.trim()?.take(500)?.takeIf { it.isNotEmpty() }?.let { put("details", JsonPrimitive(it)) }
        }
        val body = ReportRequest(target.wire, targetId, cleanReason, excerpt?.trim()?.take(500)?.takeIf { it.isNotEmpty() }, metadata)
        apiCall(json) { reportApi.report(body) }
    }

    private companion object {
        const val FRIENDS_CACHE_KEY = "friends"
    }
}
