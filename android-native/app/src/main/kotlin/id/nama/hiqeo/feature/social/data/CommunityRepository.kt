package id.nama.hiqeo.feature.social.data

import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.media.R2Uploader
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.CommunityApi
import id.nama.hiqeo.core.network.OfflineGetCache
import id.nama.hiqeo.core.network.apiCall
import id.nama.hiqeo.core.network.dto.CommunitiesEnvelope
import id.nama.hiqeo.core.network.dto.CommunityDto
import id.nama.hiqeo.core.network.dto.CommunityMemberDto
import id.nama.hiqeo.core.network.dto.CommunityMessageDto
import id.nama.hiqeo.core.network.dto.CreateCommunityRequest
import id.nama.hiqeo.core.network.dto.LatestUnreadDto
import id.nama.hiqeo.core.network.dto.MessagesEnvelope
import id.nama.hiqeo.core.network.dto.ReadRequest
import id.nama.hiqeo.core.network.dto.SendMessageRequest
import id.nama.hiqeo.core.network.dto.UpdateCommunityRequest
import id.nama.hiqeo.data.AccountPrefs
import id.nama.hiqeo.feature.social.domain.ReadMark
import id.nama.hiqeo.feature.social.domain.UnreadRow
import id.nama.hiqeo.feature.social.domain.UnreadTracker
import id.nama.hiqeo.feature.social.domain.communitySnippet
import id.nama.hiqeo.feature.social.domain.decodeReadMarks
import id.nama.hiqeo.feature.social.domain.encodeReadMarks
import id.nama.hiqeo.feature.social.domain.latestReadMark
import id.nama.hiqeo.feature.social.domain.parseServerInstant
import java.io.File
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.encodeToJsonElement

data class CommunitySummary(val community: CommunityDto, val snippet: String?, val hasUnread: Boolean) {
    val isMine: Boolean get() = community.isMember || community.myRole == "owner"
}

data class CommunityList(val items: List<CommunitySummary>, val fromCache: Boolean) {
    val mine: List<CommunitySummary> get() = items.filter { it.isMine }
    val others: List<CommunitySummary> get() = items.filterNot { it.isMine }
    val hasAnyUnread: Boolean get() = items.any { it.hasUnread }
}

data class MessagePage(val messages: List<CommunityMessageDto>, val fromCache: Boolean)

/**
 * REST `/v1/communities`. Daftar komunitas dan halaman pertama pesan di-cache di namespace privat akun (K8), jadi
 * terhapus saat logout. Unread dihitung dari field daftar + `latest-unread` (K7) dan penanda baca lokal yang disimpan per
 * akun di [AccountPrefs] (Fase 7, K8).
 */
@Singleton
class CommunityRepository @Inject constructor(
    private val api: CommunityApi,
    private val uploader: R2Uploader,
    private val cache: OfflineGetCache,
    private val tokenStore: TokenStore,
    private val json: Json,
    private val accountPrefs: AccountPrefs,
) {
    private val unread = UnreadTracker()
    private var trackerOwner: String? = null
    private var lastRows: Pair<List<CommunityDto>, Map<String, LatestUnreadDto>?> = emptyList<CommunityDto>() to null

    private val mutableList = MutableStateFlow<CommunityList?>(null)
    val list: StateFlow<CommunityList?> = mutableList.asStateFlow()

    private fun requireUser(): String =
        tokenStore.current()?.user?.id ?: throw ApiException(401, "SESSION_EXPIRED", "Masuk akun untuk membuka komunitas.")

    suspend fun refresh(): CommunityList {
        val uid = requireUser()
        val entry = cache.get(LIST_KEY, uid) { json.encodeToJsonElement(apiCall(json) { api.list() }) }
        val communities = json.decodeFromJsonElement<CommunitiesEnvelope>(entry.payload).communities
        // Tanpa latest-unread (offline/galat) unread hanya memakai field daftar.
        val latest = if (entry.fromCache) null else try {
            apiCall(json) { api.latestUnread() }.items.associateBy { it.roomId }
        } catch (_: ApiException) {
            null
        }
        ensureTracker(uid)
        synchronized(this) { lastRows = communities to latest }
        // Penanda ruang yang tidak lagi diikuti dibuang agar data tersimpan tidak tumbuh tanpa batas.
        if (unread.retain(communities.filter { it.isMember }.map { it.id }.toSet())) persistMarks(uid)
        return publish(uid, entry.fromCache)
    }

    /** Penanda baca akun [uid] dimuat dari disk sekali; ganti akun memuat penanda akun itu sendiri. */
    private suspend fun ensureTracker(uid: String) {
        if (synchronized(this) { trackerOwner } == uid) return
        val saved = decodeReadMarks(accountPrefs.chatReadMarks(uid))
        synchronized(this) {
            if (trackerOwner != uid) {
                unread.restore(saved)
                trackerOwner = uid
            }
        }
    }

    private suspend fun persistMarks(uid: String) = accountPrefs.setChatReadMarks(uid, encodeReadMarks(unread.snapshot()))

    /** Akun keluar atau berganti: daftar, penanda, dan baris unread akun lama dibuang dari memori (badge ikut hilang). */
    fun clearForAccountChange() {
        synchronized(this) {
            unread.clear()
            trackerOwner = null
            lastRows = emptyList<CommunityDto>() to null
        }
        mutableList.value = null
    }

    /** Kursor baca saat ruang dibuka, sebelum `markRead`: penanda lokal atau kursor server, mana yang lebih baru. */
    suspend fun readCursor(communityId: String): ReadMark? {
        val uid = tokenStore.current()?.user?.id ?: return null
        ensureTracker(uid)
        val (communities, latest) = synchronized(this) { lastRows }
        val l = latest?.get(communityId)
        val serverAt = listOfNotNull(
            parseServerInstant(communities.firstOrNull { it.id == communityId }?.lastReadAt),
            parseServerInstant(l?.lastReadAt),
        ).maxOrNull()
        val server = when {
            serverAt != null -> ReadMark(serverAt.toEpochMilli(), l?.lastReadMessageId)
            l?.lastReadMessageId != null -> ReadMark(0, l.lastReadMessageId)
            else -> null
        }
        return latestReadMark(unread.mark(communityId), server)
    }

    private fun publish(uid: String, fromCache: Boolean): CommunityList {
        val (communities, latest) = synchronized(this) { lastRows }
        val rows = communities.filter { it.isMember && (latest == null || it.id in latest) }.map { c ->
            val l = latest?.get(c.id)
            val serverRead = listOfNotNull(parseServerInstant(c.lastReadAt), parseServerInstant(l?.lastReadAt)).maxOrNull()
            UnreadRow(
                roomId = c.id,
                messageId = c.lastMessageId,
                senderId = c.lastMessageSenderId,
                senderName = c.lastMessageSenderName,
                messageType = c.lastMessageType,
                content = c.lastMessagePreview,
                isDeleted = c.lastMessageIsDeleted,
                createdAt = parseServerInstant(c.lastMessageAt),
                serverReadAt = serverRead,
                serverReadMessageId = l?.lastReadMessageId,
                floors = listOf(parseServerInstant(l?.joinedAt), parseServerInstant(l?.firstEnteredAt), parseServerInstant(l?.accountCreatedAt)),
            )
        }
        val previews = unread.previews(rows, uid)
        val items = communities.map { c ->
            val snippet = c.lastMessageId?.let { communitySnippet(c.lastMessageSenderName, c.lastMessageType, c.lastMessagePreview, c.lastMessageIsDeleted) }
            CommunitySummary(c, snippet, previews[c.id]?.hasUnread == true)
        }
        return CommunityList(items, fromCache).also { mutableList.value = it }
    }

    fun cached(id: String): CommunityDto? = mutableList.value?.items?.firstOrNull { it.community.id == id }?.community

    /** Titik unread hilang segera; `POST read` best effort (gagal tidak mengganggu chat). */
    suspend fun markRead(communityId: String, last: CommunityMessageDto?) {
        val uid = tokenStore.current()?.user?.id ?: return
        ensureTracker(uid)
        val atMs = maxOf(System.currentTimeMillis(), parseServerInstant(last?.createdAt)?.toEpochMilli() ?: 0)
        unread.markRead(communityId, atMs, last?.id)
        persistMarks(uid)
        if (mutableList.value != null) publish(uid, mutableList.value!!.fromCache)
        try {
            apiCall(json) { api.read(communityId, ReadRequest(last?.id?.takeUnless { it.startsWith(LOCAL_ID_PREFIX) })) }
        } catch (_: ApiException) {
            // Kursor server tertinggal; dicoba lagi saat ruang dibuka berikutnya.
        }
    }

    suspend fun members(communityId: String): List<CommunityMemberDto> = apiCall(json) { api.members(communityId) }.members

    /** Mencatat kunjungan supaya WS mau men-subscribe dan riwayat terlihat. Galat diabaikan (offline: cache tetap tampil). */
    suspend fun firstEntry(communityId: String) {
        try {
            apiCall(json) { api.firstEntry(communityId) }
        } catch (_: ApiException) {
        }
    }

    /** Halaman pertama ([before] null) di-cache per akun; halaman lama selalu dari server. */
    suspend fun messages(communityId: String, before: String? = null): MessagePage {
        if (before != null) return MessagePage(apiCall(json) { api.messages(communityId, before, PAGE_SIZE) }.messages, fromCache = false)
        val entry = cache.get(messagesKey(communityId), requireUser()) { json.encodeToJsonElement(apiCall(json) { api.messages(communityId, null, PAGE_SIZE) }) }
        return MessagePage(json.decodeFromJsonElement<MessagesEnvelope>(entry.payload).messages, entry.fromCache)
    }

    /** POST tidak pernah diulang otomatis (pesan ganda). 403 `HIQEO_PLUS_SOCIAL_REQUIRED` diteruskan apa adanya. */
    suspend fun send(communityId: String, request: SendMessageRequest): CommunityMessageDto =
        apiCall(json) { api.send(communityId, request) }.message

    /** Foto chat: unggah `community-media` (anggota + Plus) lalu kirim pesan bertipe image. */
    suspend fun uploadChatImage(communityId: String, webp: ByteArray): String = uploader.upload("community-media", webp, "image/webp", communityId)

    suspend fun uploadChatVideo(communityId: String, mp4: File): String = uploader.upload("community-media", mp4, "video/mp4", communityId)

    suspend fun deleteMessage(messageId: String) {
        apiCall(json) { api.deleteMessage(messageId) }
    }

    suspend fun join(communityId: String) {
        apiCall(json) { api.join(communityId) }
        refresh()
    }

    suspend fun leave(communityId: String) {
        apiCall(json) { api.leave(communityId) }
        refresh()
    }

    /** Avatar komunitas butuh id dan status owner, jadi diunggah setelah komunitas dibuat. */
    suspend fun create(name: String, description: String?, avatarWebp: ByteArray?): CommunityDto {
        val created = apiCall(json) { api.create(CreateCommunityRequest(name.trim(), description?.trim()?.ifEmpty { null })) }.community
            ?: throw ApiException(0, "INVALID_RESPONSE", "Komunitas gagal dibuat.")
        val result = avatarWebp?.let { update(created.id, avatarWebp = it) } ?: created
        refresh()
        return result
    }

    /** Owner saja. Field null tidak dikirim (PATCH `coalesce`, jadi nilai lama tidak bisa dihapus lewat null). */
    suspend fun update(communityId: String, name: String? = null, description: String? = null, avatarWebp: ByteArray? = null): CommunityDto {
        val avatarUrl = avatarWebp?.let { "${uploader.upload("community-avatar", it, "image/webp", communityId)}?v=${System.currentTimeMillis()}" }
        val updated = apiCall(json) { api.update(communityId, UpdateCommunityRequest(name?.trim(), description?.trim(), avatarUrl)) }.community
            ?: throw ApiException(0, "INVALID_RESPONSE", "Komunitas gagal diperbarui.")
        refresh()
        return updated
    }

    suspend fun delete(communityId: String) {
        apiCall(json) { api.delete(communityId) }
        refresh()
    }

    companion object {
        const val PAGE_SIZE = 40
        const val LIST_KEY = "communities_list"
        const val LOCAL_ID_PREFIX = "local-"

        /** Kunci OfflineGetCache hanya `[a-z0-9_]`; UUID komunitas dibuang tanda hubungnya. */
        fun messagesKey(communityId: String) = "comm_msgs_" + communityId.lowercase().filter { it in 'a'..'z' || it in '0'..'9' }.take(64)
    }
}
