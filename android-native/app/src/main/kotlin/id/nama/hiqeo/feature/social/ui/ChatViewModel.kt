package id.nama.hiqeo.feature.social.ui

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import androidx.annotation.RequiresApi
import androidx.core.content.FileProvider
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.navigation.toRoute
import dagger.hilt.android.lifecycle.HiltViewModel
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.media.compressAvatarWebp
import id.nama.hiqeo.core.media.compressChatPhotoWebp
import id.nama.hiqeo.core.media.prepareChatVideo
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.dto.CommunityDto
import id.nama.hiqeo.core.network.dto.CommunityMemberDto
import id.nama.hiqeo.core.network.dto.CommunityMessageDto
import id.nama.hiqeo.core.network.dto.FriendshipDto
import id.nama.hiqeo.core.network.dto.SendMessageRequest
import id.nama.hiqeo.core.plus.PlusAccess
import id.nama.hiqeo.core.plus.PlusRepository
import id.nama.hiqeo.core.plus.hasFullPlusSocial
import id.nama.hiqeo.core.plus.requiresPlusSocial
import id.nama.hiqeo.core.push.SafetyAlerts
import id.nama.hiqeo.core.realtime.RealtimeClient
import id.nama.hiqeo.core.realtime.RealtimeEvent
import id.nama.hiqeo.feature.jejak.ui.blockAfterReport
import id.nama.hiqeo.feature.social.data.BlockRepository
import id.nama.hiqeo.feature.social.data.ChatMuteRepository
import id.nama.hiqeo.feature.social.data.CommunityRepository
import id.nama.hiqeo.feature.social.data.CommunityRepository.Companion.LOCAL_ID_PREFIX
import id.nama.hiqeo.feature.social.data.ReportTarget
import id.nama.hiqeo.feature.social.data.SocialRepository
import id.nama.hiqeo.feature.social.domain.MuteChoice
import id.nama.hiqeo.feature.social.domain.ReadMark
import id.nama.hiqeo.feature.social.domain.UnreadMarker
import id.nama.hiqeo.feature.social.domain.computeUnreadMarker
import id.nama.hiqeo.feature.social.domain.muteChoice
import id.nama.hiqeo.feature.social.domain.muteKey
import id.nama.hiqeo.feature.social.domain.muteStatusLabel
import id.nama.hiqeo.feature.social.domain.muteUntil
import id.nama.hiqeo.feature.social.domain.parseServerInstant
import id.nama.hiqeo.feature.social.domain.resolveCommunitySenderName
import id.nama.hiqeo.feature.social.domain.resolveMentionedUserIds
import java.io.File
import java.io.IOException
import java.time.Instant
import java.util.UUID
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable

@Serializable
data class KomunitasChat(val communityId: String)

enum class SendStatus { Sent, Sending, Failed }

data class ChatMessage(val dto: CommunityMessageDto, val status: SendStatus = SendStatus.Sent)

/** Pesan melayang di atas ruang chat. */
data class ChatNotice(val text: String, val isError: Boolean)

data class ChatUiState(
    val community: CommunityDto? = null,
    val messages: List<ChatMessage> = emptyList(),
    val members: List<CommunityMemberDto> = emptyList(),
    val loading: Boolean = true,
    /** Muat pertama gagal dan belum ada pesan yang bisa ditampilkan. */
    val loadFailed: Boolean = false,
    val loadingOlder: Boolean = false,
    val reachedStart: Boolean = false,
    val fromCache: Boolean = false,
    val replyTo: CommunityMessageDto? = null,
    /** Teks progres media ("Memproses video…", "Mengunggah…"); null bila tidak ada unggahan berjalan. */
    val mediaStatus: String? = null,
    val plusRequired: Boolean = false,
    val notice: ChatNotice? = null,
    /** Aksi komunitas (gabung, keluar, simpan, hapus) atau media sedang berjalan. */
    val busy: Boolean = false,
    /** Galat aksi komunitas, ditampilkan di dialognya. */
    val actionError: String? = null,
    /** Sudah keluar dari komunitas atau komunitasnya dihapus: layar ditutup. */
    val gone: Boolean = false,
    /** Relasi pertemanan untuk sheet pengirim; null selama belum dimuat. */
    val friendships: List<FriendshipDto>? = null,
    /** Pemisah "N pesan belum dibaca" dari kursor baca saat ruang dibuka; hilang setelah mengirim pesan sendiri. */
    val unreadDivider: UnreadMarker? = null,
)

/**
 * Ruang chat komunitas: `first-entry`, subscribe WS, halaman 40 dengan `before`, dan kirim optimistis. Pesan lokal
 * ber-id `local-…` diganti pesan server saat POST berhasil; bila event WS datang lebih dulu, pesan lokal dibuang.
 */
@HiltViewModel
class ChatViewModel @Inject constructor(
    savedState: SavedStateHandle,
    @param:ApplicationContext private val context: Context,
    private val repository: CommunityRepository,
    private val social: SocialRepository,
    private val mutes: ChatMuteRepository,
    private val realtime: RealtimeClient,
    private val alerts: SafetyAlerts,
    private val tokenStore: TokenStore,
    private val sharer: ChatMediaSharer,
    private val blocks: BlockRepository,
    plus: PlusRepository,
) : ViewModel() {
    val communityId = savedState.toRoute<KomunitasChat>().communityId

    private val mutable = MutableStateFlow(ChatUiState(community = repository.cached(communityId)))
    val state: StateFlow<ChatUiState> = mutable.asStateFlow()

    val muteLabel: StateFlow<String> = mutes.mutes.map { muteStatusLabel(it[muteKey("community", communityId)]?.until, Instant.now()) }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), "")

    /** Hanya untuk membedakan masa tenggang; yang boleh mengirim tetap [canSend]. */
    val access: StateFlow<PlusAccess> = plus.access

    private val pendingRequests = HashMap<String, SendMessageRequest>()
    private var lastMarkedId: String? = null
    private var openCursor: ReadMark? = null
    private var dividerResolved = false

    val myUserId: String? get() = tokenStore.current()?.user?.id

    val isOwner: Boolean get() = mutable.value.community?.let { it.myRole == "owner" || (it.ownerId != null && it.ownerId == myUserId) } == true

    val canSend: Boolean get() = tokenStore.current()?.user?.let { hasFullPlusSocial(it.isPlus, it.plusPlanId, it.plusExpiresAt) } == true

    init {
        viewModelScope.launch { realtime.events.collect(::onEvent) }
        viewModelScope.launch { blocks.ids.collect { ids -> mutable.update { s -> s.copy(messages = s.messages.filterNot { it.dto.senderId in ids }) } } }
        viewModelScope.launch {
            repository.firstEntry(communityId)
            // Server baru mau men-subscribe setelah kunjungan tercatat.
            realtime.subscribe(communityId)
            if (mutable.value.community == null) {
                try {
                    repository.refresh()
                } catch (_: ApiException) {
                }
                mutable.update { it.copy(community = repository.cached(communityId)) }
            }
            // Diambil sebelum pesan tampil: layar menunda markRead sampai posisi awal (pemisah) selesai.
            openCursor = repository.readCursor(communityId)
            loadLatest()
            try {
                mutable.update { it.copy(members = repository.members(communityId)) }
            } catch (_: ApiException) {
                // Tanpa daftar anggota: sebutan hanya tidak punya saran.
            }
        }
    }

    override fun onCleared() {
        realtime.unsubscribe(communityId)
        if (alerts.activeCommunityId == communityId) alerts.activeCommunityId = null
    }

    /** Ruang terbuka di layar: push untuk ruang ini ditekan. */
    fun setVisible(visible: Boolean) {
        if (visible) alerts.activeCommunityId = communityId else if (alerts.activeCommunityId == communityId) alerts.activeCommunityId = null
    }

    private suspend fun loadLatest() {
        try {
            val page = repository.messages(communityId)
            mutable.update { s ->
                val messages = merge(s.messages, page.messages)
                s.copy(
                    messages = messages,
                    unreadDivider = if (dividerResolved) s.unreadDivider else unreadMarker(messages),
                    loading = false,
                    loadFailed = false,
                    fromCache = page.fromCache,
                    reachedStart = s.messages.isEmpty() && page.messages.size < CommunityRepository.PAGE_SIZE,
                )
            }
            dividerResolved = true
        } catch (e: ApiException) {
            mutable.update {
                if (it.messages.isEmpty()) it.copy(loading = false, loadFailed = true) else it.copy(loading = false, notice = errorNotice(e, "Tidak ada koneksi internet."))
            }
        }
    }

    fun reload() {
        mutable.update { it.copy(loading = true, loadFailed = false) }
        viewModelScope.launch { loadLatest() }
    }

    private fun errorNotice(e: ApiException, offline: String) = ChatNotice(e.message.takeIf { e.statusCode != 0 } ?: offline, isError = true)

    private fun unreadMarker(messages: List<ChatMessage>): UnreadMarker? = computeUnreadMarker(
        messages.map { it.dto }.filterNot { it.id.startsWith(LOCAL_ID_PREFIX) },
        openCursor,
        myUserId.orEmpty(),
        idOf = { it.id },
        senderIdOf = { it.senderId },
        createdAtOf = { parseServerInstant(it.createdAt) },
    )

    fun loadOlder() {
        val s = mutable.value
        if (s.loadingOlder || s.reachedStart || s.loading) return
        val oldest = s.messages.firstOrNull { !it.dto.id.startsWith(LOCAL_ID_PREFIX) }?.dto?.createdAt ?: return
        mutable.update { it.copy(loadingOlder = true) }
        viewModelScope.launch {
            try {
                val page = repository.messages(communityId, before = oldest)
                mutable.update { it.copy(messages = merge(it.messages, page.messages), loadingOlder = false, reachedStart = page.messages.size < CommunityRepository.PAGE_SIZE) }
            } catch (e: ApiException) {
                mutable.update { it.copy(loadingOlder = false, notice = errorNotice(e, "Tidak ada koneksi internet.")) }
            }
        }
    }

    private fun onEvent(event: RealtimeEvent) {
        when (event) {
            is RealtimeEvent.CommunityMessage -> if (event.communityId == communityId) {
                mutable.update { it.copy(messages = merge(it.messages, listOf(event.message))) }
            }
            is RealtimeEvent.CommunityMessageDeleted -> if (event.communityId == communityId) markDeleted(event.messageId)
            RealtimeEvent.Reconnected -> viewModelScope.launch { loadLatest() }
            else -> Unit
        }
    }

    /** Gabung per id, urut naik menurut waktu; pesan lokal yang masih dikirim tetap di bawah. */
    private fun merge(current: List<ChatMessage>, incoming: List<CommunityMessageDto>): List<ChatMessage> {
        val byId = LinkedHashMap<String, ChatMessage>()
        current.forEach { byId[it.dto.id] = it }
        // Server menyaring halaman pesan, tetapi tidak pesan realtime dan cache.
        incoming.filterNot { it.senderId in blocks.ids.value }.forEach { byId[it.id] = ChatMessage(it) }
        val (local, server) = byId.values.partition { it.dto.id.startsWith(LOCAL_ID_PREFIX) }
        return server.sortedBy { parseServerInstant(it.dto.createdAt) ?: Instant.MAX } + local
    }

    private fun markDeleted(messageId: String) = mutable.update { s ->
        s.copy(messages = s.messages.map { if (it.dto.id == messageId) it.copy(dto = it.dto.copy(isDeleted = true, content = null, mediaUrl = null, mediaThumbnailUrl = null)) else it })
    }

    /** Dipanggil layar saat pesan terbaru terlihat. */
    fun onLatestVisible() {
        val last = mutable.value.messages.lastOrNull { !it.dto.id.startsWith(LOCAL_ID_PREFIX) }?.dto
        if (last?.id == lastMarkedId && lastMarkedId != null) return
        lastMarkedId = last?.id
        viewModelScope.launch { repository.markRead(communityId, last) }
    }

    fun setReply(message: CommunityMessageDto?) = mutable.update { it.copy(replyTo = message) }

    fun quoteNotFound() = mutable.update { it.copy(notice = ChatNotice("Pesan asli tidak ditemukan di riwayat saat ini.", isError = false)) }

    fun dismissNotice() = mutable.update { it.copy(notice = null) }

    fun sendText(text: String) {
        val body = text.trim().take(4000)
        if (body.isEmpty()) return
        val reply = mutable.value.replyTo
        val mentions = resolveMentionedUserIds(body, mutable.value.members)
        enqueue(
            SendMessageRequest("text", content = body, replyToMessageId = reply?.id, mentionedUserIds = mentions.ifEmpty { null }),
            reply,
        )
    }

    fun isVideo(uri: Uri): Boolean = if (uri == photoUri()) false else uri == videoUri() || context.contentResolver.getType(uri)?.startsWith("video/") == true

    /** Kirim media dari pratinjau beserta keterangannya; hasil kamera dihapus setelah diproses. */
    fun sendMedia(uri: Uri, caption: String) {
        val text = caption.trim().take(4000).ifEmpty { null }
        if (isVideo(uri)) sendVideo(uri, text) else sendImage(uri, text)
    }

    private fun sendImage(uri: Uri, caption: String?) = uploadMedia("Mengunggah foto…", uri, caption) {
        val url = repository.uploadChatImage(communityId, compressChatPhotoWebp(context, uri))
        SendMessageRequest("image", mediaUrl = url, mediaMime = "image/webp")
    }

    /** Berkas tetap di `cacheDir/camera/` (dibagikan FileProvider) supaya hasil kamera ditemukan walau proses dibuat ulang. */
    private fun captureUri(name: String): Uri {
        val file = File(context.cacheDir, "camera/$name")
        file.parentFile?.mkdirs()
        return FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", file)
    }

    fun photoUri(): Uri = captureUri("chat_capture.jpg")

    fun videoUri(): Uri = captureUri("chat_capture.mp4")

    /** Pratinjau dibatalkan atau hasil kamera sudah terkirim. Berkas galeri tidak pernah disentuh. */
    fun discardCapture(uri: Uri) {
        if (uri == photoUri() || uri == videoUri()) File(context.cacheDir, "camera/${uri.lastPathSegment}").delete()
    }

    fun cameraUnavailable() = mutable.update { it.copy(notice = ChatNotice("Aplikasi kamera tidak ditemukan. Pilih media dari galeri.", isError = true)) }

    /** Port `sendVideoMessage`: kompres (fail-closed), unggah video, thumbnail best effort, lalu pesan `video`. */
    private fun sendVideo(uri: Uri, caption: String?) = uploadMedia("Memproses video…", uri, caption) {
        val video = prepareChatVideo(context, uri)
        try {
            mutable.update { it.copy(mediaStatus = "Mengunggah video…") }
            val url = repository.uploadChatVideo(communityId, video.file)
            val thumbnail = video.thumbnailWebp?.let {
                try {
                    repository.uploadChatImage(communityId, it)
                } catch (_: ApiException) {
                    null // Video tetap terkirim tanpa thumbnail, seperti Flutter.
                }
            }
            SendMessageRequest("video", mediaUrl = url, mediaThumbnailUrl = thumbnail, mediaMime = video.mime, mediaDurationSec = video.durationSec)
        } finally {
            video.file.delete()
        }
    }

    private fun uploadMedia(processing: String, source: Uri, caption: String?, build: suspend () -> SendMessageRequest) {
        if (mutable.value.mediaStatus != null) return
        // Balasan ditangkap sekarang: bilahnya langsung hilang seperti di Flutter, bukan setelah unggahan selesai.
        val reply = mutable.value.replyTo
        val mentions = resolveMentionedUserIds(caption.orEmpty(), mutable.value.members)
        mutable.update { it.copy(mediaStatus = processing, replyTo = null) }
        viewModelScope.launch {
            var sent = false
            try {
                enqueue(build().copy(content = caption, replyToMessageId = reply?.id, mentionedUserIds = mentions.ifEmpty { null }), reply)
                sent = true
            } catch (e: ApiException) {
                if (e.statusCode == 0) mutable.update { it.copy(notice = ChatNotice(UPLOAD_FAILED, isError = true)) } else fail(e)
            } catch (e: IOException) {
                mutable.update { it.copy(notice = ChatNotice(e.message ?: "Media tidak bisa diproses.", isError = true)) }
            } finally {
                discardCapture(source)
                mutable.update { it.copy(mediaStatus = null, replyTo = if (sent) it.replyTo else it.replyTo ?: reply) }
            }
        }
    }

    private fun enqueue(request: SendMessageRequest, reply: CommunityMessageDto?) {
        val user = tokenStore.current()?.user ?: return
        val local = CommunityMessageDto(
            id = "$LOCAL_ID_PREFIX${UUID.randomUUID()}",
            communityId = communityId,
            senderId = user.id,
            senderName = resolveCommunitySenderName(fullName = user.fullName, username = user.username, email = user.email),
            senderAvatar = user.avatarUrl,
            messageType = request.messageType,
            content = request.content,
            mediaUrl = request.mediaUrl,
            mediaThumbnailUrl = request.mediaThumbnailUrl,
            mediaMime = request.mediaMime,
            mediaDurationSec = request.mediaDurationSec,
            replyToMessageId = reply?.id,
            replySenderName = reply?.senderName,
            replyContent = reply?.content,
            mentionedUserIds = request.mentionedUserIds.orEmpty(),
            createdAt = Instant.now().toString(),
        )
        pendingRequests[local.id] = request
        dividerResolved = true
        mutable.update { it.copy(messages = it.messages + ChatMessage(local, SendStatus.Sending), replyTo = it.replyTo?.takeIf { shown -> shown.id != reply?.id }, unreadDivider = null) }
        deliver(local.id)
    }

    fun retry(localId: String) {
        mutable.update { s -> s.copy(messages = s.messages.map { if (it.dto.id == localId) it.copy(status = SendStatus.Sending) else it }) }
        deliver(localId)
    }

    fun discard(localId: String) {
        pendingRequests.remove(localId)
        mutable.update { s -> s.copy(messages = s.messages.filterNot { it.dto.id == localId }) }
    }

    private fun deliver(localId: String) {
        val request = pendingRequests[localId] ?: return
        viewModelScope.launch {
            try {
                val sent = repository.send(communityId, request)
                pendingRequests.remove(localId)
                mutable.update { s -> s.copy(messages = merge(s.messages.filterNot { it.dto.id == localId }, listOf(sent))) }
                onLatestVisible()
            } catch (e: ApiException) {
                mutable.update { s -> s.copy(messages = s.messages.map { if (it.dto.id == localId) it.copy(status = SendStatus.Failed) else it }) }
                fail(e)
            }
        }
    }

    private fun fail(e: ApiException) = mutable.update {
        when {
            e.requiresPlusSocial -> it.copy(plusRequired = true)
            e.code == "COMMUNITY_MEMBERSHIP_REQUIRED" -> it.copy(notice = ChatNotice("Gabung komunitas dulu untuk mengirim pesan.", isError = true))
            else -> it.copy(notice = errorNotice(e, "Tidak ada koneksi internet. Pesan belum terkirim."))
        }
    }

    fun canDelete(message: CommunityMessageDto): Boolean {
        val me = myUserId ?: return false
        return !message.isDeleted && !message.id.startsWith(LOCAL_ID_PREFIX) && (message.senderId == me || mutable.value.community?.ownerId == me)
    }

    fun delete(message: CommunityMessageDto) = perform("Pesan belum bisa dihapus. Periksa sinyal lalu coba lagi.", inDialog = false) {
        repository.deleteMessage(message.id)
        markDeleted(message.id)
    }

    suspend fun report(message: CommunityMessageDto, reason: String, details: String?, alsoBlock: Boolean, senderName: String): Boolean = submitReport(message.senderId.takeIf { alsoBlock }, senderName) {
        social.report(
            ReportTarget.CommunityMessage, message.id, reason, details,
            reportedUserId = message.senderId, communityId = communityId, excerpt = message.content?.takeIf { it.isNotBlank() } ?: "[${message.messageType}]",
        )
    }

    suspend fun reportCommunity(reason: String, details: String?): Boolean = submitReport {
        val community = mutable.value.community
        social.report(ReportTarget.Community, communityId, reason, details, reportedUserId = community?.ownerId, communityId = communityId, excerpt = community?.name)
    }

    fun block(userId: String, name: String) = perform("$name belum bisa diblokir. Periksa sinyal lalu coba lagi.", inDialog = false) {
        blocks.block(userId)
        mutable.update { it.copy(notice = ChatNotice("$name diblokir.", isError = false)) }
    }

    private suspend fun submitReport(blockUserId: String? = null, name: String = "", send: suspend () -> Unit): Boolean = try {
        send()
        val text = blockAfterReport(blocks, blockUserId, name)
        mutable.update { it.copy(notice = ChatNotice(text, isError = false)) }
        true
    } catch (_: ApiException) {
        false
    }

    /** Satu aksi pada satu waktu. Galat tampil di dialognya ([inDialog]) atau sebagai pesan melayang. */
    private fun perform(failure: String, inDialog: Boolean = true, onDone: () -> Unit = {}, block: suspend () -> Unit) {
        if (mutable.value.busy) return
        mutable.update { it.copy(busy = true, actionError = null) }
        viewModelScope.launch {
            val error = try {
                block()
                null
            } catch (e: ApiException) {
                e.message.takeIf { e.statusCode != 0 } ?: failure
            } catch (e: IOException) {
                e.message ?: failure
            }
            mutable.update {
                it.copy(
                    busy = false,
                    community = repository.cached(communityId) ?: it.community,
                    actionError = error?.takeIf { inDialog },
                    notice = if (error != null && !inDialog) ChatNotice(error, isError = true) else it.notice,
                )
            }
            if (error == null) onDone()
        }
    }

    fun clearActionError() = mutable.update { it.copy(actionError = null) }

    fun join(onJoined: () -> Unit) = perform("Belum bisa bergabung ke komunitas. Periksa sinyal lalu coba lagi.", inDialog = false, onDone = onJoined) {
        repository.join(communityId)
        try {
            val members = repository.members(communityId)
            mutable.update { it.copy(members = members) }
        } catch (_: ApiException) {
            // Sudah bergabung; daftar anggota hanya untuk saran sebutan.
        }
    }

    fun leave() = perform("Belum bisa keluar dari komunitas. Periksa sinyal lalu coba lagi.") {
        repository.leave(communityId)
        mutable.update { it.copy(gone = true) }
    }

    fun deleteCommunity() = perform("Komunitas belum bisa dihapus. Periksa sinyal lalu coba lagi.") {
        repository.delete(communityId)
        mutable.update { it.copy(gone = true) }
    }

    fun save(name: String, description: String, avatar: Uri?, onSaved: () -> Unit) = perform("Perubahan belum bisa disimpan. Coba lagi.", onDone = onSaved) {
        val current = mutable.value.community
        repository.update(
            communityId,
            name = name.takeIf { it.isNotBlank() && it.trim() != current?.name },
            description = description.takeIf { it.trim() != current?.description.orEmpty() },
            avatarWebp = avatar?.let { compressAvatarWebp(context, it) },
        )
    }

    fun loadFriendships() {
        if (!canSend) return
        viewModelScope.launch {
            val friendships = try {
                social.friendships()
            } catch (_: ApiException) {
                null // Status tidak diketahui: tombol tambah teman tetap mati.
            }
            mutable.update { it.copy(friendships = friendships ?: it.friendships) }
        }
    }

    fun addFriend(userId: String, name: String) = perform("Permintaan teman belum terkirim. Periksa sinyal lalu coba lagi.", inDialog = false) {
        social.requestFriend(userId)
        mutable.update { it.copy(notice = ChatNotice("Permintaan pertemanan dikirim ke $name.", isError = false)) }
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    fun saveMedia(message: CommunityMessageDto) = media("Media belum bisa disimpan ke galeri.") {
        sharer.saveToGallery(sharer.download(message))
        mutable.update { it.copy(notice = ChatNotice("Media disimpan ke galeri.", isError = false)) }
    }

    fun shareMedia(message: CommunityMessageDto, onReady: (Intent) -> Unit) = media("Media belum bisa dibagikan saat ini.") {
        onReady(sharer.shareIntent(sharer.download(message)))
    }

    private fun media(failure: String, block: suspend () -> Unit) = perform(failure, inDialog = false) {
        try {
            block()
        } catch (e: IOException) {
            throw IOException(failure, e) // Rincian teknis unduhan tidak berguna bagi pengguna.
        }
    }

    fun muteChoiceNow(): MuteChoice = muteChoice(mutes.until("community", communityId), Instant.now())

    fun setMute(choice: MuteChoice) {
        viewModelScope.launch { mutes.setMutedUntil("community", communityId, muteUntil(choice, Instant.now())) }
    }

    private companion object {
        const val UPLOAD_FAILED = "Media belum bisa diunggah. Periksa koneksi lalu coba lagi."
    }
}
