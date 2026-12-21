package id.nama.hiqeo.feature.social.ui

import android.content.Context
import android.net.Uri
import androidx.core.content.FileProvider
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.navigation.toRoute
import dagger.hilt.android.lifecycle.HiltViewModel
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.media.compressChatPhotoWebp
import id.nama.hiqeo.core.media.prepareChatVideo
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.dto.CommunityDto
import id.nama.hiqeo.core.network.dto.CommunityMemberDto
import id.nama.hiqeo.core.network.dto.CommunityMessageDto
import id.nama.hiqeo.core.network.dto.SendMessageRequest
import id.nama.hiqeo.core.plus.hasFullPlusSocial
import id.nama.hiqeo.core.plus.requiresPlusSocial
import id.nama.hiqeo.core.push.SafetyAlerts
import id.nama.hiqeo.core.realtime.RealtimeClient
import id.nama.hiqeo.core.realtime.RealtimeEvent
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

data class ChatUiState(
    val community: CommunityDto? = null,
    val messages: List<ChatMessage> = emptyList(),
    val members: List<CommunityMemberDto> = emptyList(),
    val loading: Boolean = true,
    val loadingOlder: Boolean = false,
    val reachedStart: Boolean = false,
    val fromCache: Boolean = false,
    val replyTo: CommunityMessageDto? = null,
    /** Teks progres media ("Memproses video…", "Mengunggah…"); null bila tidak ada unggahan berjalan. */
    val mediaStatus: String? = null,
    val plusRequired: Boolean = false,
    val notice: String? = null,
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
) : ViewModel() {
    val communityId = savedState.toRoute<KomunitasChat>().communityId

    private val mutable = MutableStateFlow(ChatUiState(community = repository.cached(communityId)))
    val state: StateFlow<ChatUiState> = mutable.asStateFlow()

    val muteLabel: StateFlow<String> = mutes.mutes.map { muteStatusLabel(it[muteKey("community", communityId)]?.until, Instant.now()) }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), "")

    private val pendingRequests = HashMap<String, SendMessageRequest>()
    private var lastMarkedId: String? = null
    private var openCursor: ReadMark? = null
    private var dividerResolved = false

    val myUserId: String? get() = tokenStore.current()?.user?.id

    val canSend: Boolean get() = tokenStore.current()?.user?.let { hasFullPlusSocial(it.isPlus, it.plusPlanId, it.plusExpiresAt) } == true

    init {
        viewModelScope.launch { realtime.events.collect(::onEvent) }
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
                    fromCache = page.fromCache,
                    reachedStart = s.messages.isEmpty() && page.messages.size < CommunityRepository.PAGE_SIZE,
                )
            }
            dividerResolved = true
        } catch (e: ApiException) {
            mutable.update { it.copy(loading = false, notice = if (e.statusCode == 0) "Tidak ada koneksi internet." else e.message) }
        }
    }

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
                mutable.update { it.copy(loadingOlder = false, notice = e.message) }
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
        incoming.forEach { byId[it.id] = ChatMessage(it) }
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

    fun dismissNotice() = mutable.update { it.copy(notice = null, plusRequired = false) }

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

    /** Photo Picker gambar atau video: dibedakan dari MIME content resolver. */
    fun sendMedia(uri: Uri) {
        if (context.contentResolver.getType(uri)?.startsWith("video/") == true) sendVideo(uri) else sendImage(uri)
    }

    fun sendImage(uri: Uri) = uploadMedia {
        val url = repository.uploadChatImage(communityId, compressChatPhotoWebp(context, uri))
        SendMessageRequest("image", mediaUrl = url, mediaMime = "image/webp")
    }

    /** Berkas tetap di `cacheDir/camera/` (dibagikan FileProvider) supaya hasil rekaman ditemukan walau proses dibuat ulang. */
    private val captureFile get() = File(context.cacheDir, "camera/chat_capture.mp4")

    fun newCaptureUri(): Uri {
        captureFile.parentFile?.mkdirs()
        return FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", captureFile)
    }

    fun onVideoCaptured(success: Boolean) {
        if (success) sendVideo(newCaptureUri(), deleteAfter = true) else captureFile.delete()
    }

    fun cameraUnavailable() = mutable.update { it.copy(notice = "Aplikasi kamera tidak ditemukan. Pilih video dari galeri.") }

    /** Port `sendVideoMessage`: kompres (fail-closed), unggah video, thumbnail best effort, lalu pesan `video`. */
    private fun sendVideo(uri: Uri, deleteAfter: Boolean = false) = uploadMedia(processing = "Memproses video…", onDone = { if (deleteAfter) captureFile.delete() }) {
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

    private fun uploadMedia(processing: String = "Mengunggah…", onDone: () -> Unit = {}, build: suspend () -> SendMessageRequest) {
        if (mutable.value.mediaStatus != null) return
        mutable.update { it.copy(mediaStatus = processing) }
        viewModelScope.launch {
            try {
                val reply = mutable.value.replyTo
                enqueue(build().copy(replyToMessageId = reply?.id), reply)
            } catch (e: ApiException) {
                fail(e)
            } catch (e: IOException) {
                mutable.update { it.copy(notice = e.message ?: "Media tidak bisa diproses.") }
            } finally {
                onDone()
                mutable.update { it.copy(mediaStatus = null) }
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
        mutable.update { it.copy(messages = it.messages + ChatMessage(local, SendStatus.Sending), replyTo = null, unreadDivider = null) }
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
            e.code == "COMMUNITY_MEMBERSHIP_REQUIRED" -> it.copy(notice = "Gabung komunitas dulu untuk mengirim pesan.")
            e.statusCode == 0 -> it.copy(notice = "Tidak ada koneksi internet. Pesan belum terkirim.")
            else -> it.copy(notice = e.message)
        }
    }

    fun canDelete(message: CommunityMessageDto): Boolean {
        val me = myUserId ?: return false
        return !message.isDeleted && !message.id.startsWith(LOCAL_ID_PREFIX) && (message.senderId == me || mutable.value.community?.ownerId == me)
    }

    fun delete(message: CommunityMessageDto) {
        viewModelScope.launch {
            try {
                repository.deleteMessage(message.id)
                markDeleted(message.id)
            } catch (e: ApiException) {
                mutable.update { it.copy(notice = e.message) }
            }
        }
    }

    fun report(message: CommunityMessageDto, reason: String, details: String?) {
        viewModelScope.launch {
            val notice = try {
                social.report(ReportTarget.CommunityMessage, message.id, reason, details, reportedUserId = message.senderId, communityId = communityId, excerpt = message.content)
                "Laporan terkirim. Terima kasih."
            } catch (e: ApiException) {
                e.message
            } catch (e: IllegalArgumentException) {
                e.message
            }
            mutable.update { it.copy(notice = notice) }
        }
    }

    fun join() {
        viewModelScope.launch {
            try {
                repository.join(communityId)
                mutable.update { it.copy(community = repository.cached(communityId)) }
                mutable.update { it.copy(members = repository.members(communityId)) }
            } catch (e: ApiException) {
                mutable.update { it.copy(notice = e.message) }
            }
        }
    }

    fun muteChoiceNow(): MuteChoice = muteChoice(mutes.until("community", communityId), Instant.now())

    fun setMute(choice: MuteChoice) {
        viewModelScope.launch { mutes.setMutedUntil("community", communityId, muteUntil(choice, Instant.now())) }
    }
}
