package id.nama.hiqeo.feature.social.ui

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.MediaStore
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.gestures.scrollBy
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.ui.glass.glassSource
import dev.chrisbanes.haze.rememberHazeState
import id.nama.hiqeo.R
import id.nama.hiqeo.core.media.CHAT_VIDEO_MAX_SECONDS
import id.nama.hiqeo.core.media.canSaveToGallery
import id.nama.hiqeo.core.network.dto.CommunityMemberDto
import id.nama.hiqeo.core.network.dto.CommunityMessageDto
import id.nama.hiqeo.feature.plus.ui.FULL_PLAN_LABEL
import id.nama.hiqeo.feature.plus.ui.GATEWAY_PIKO_OFFSET
import id.nama.hiqeo.feature.plus.ui.PlusGatewaySheet
import id.nama.hiqeo.feature.social.data.CommunityRepository.Companion.LOCAL_ID_PREFIX
import id.nama.hiqeo.feature.social.domain.chatDayLabel
import id.nama.hiqeo.feature.social.domain.chatSlots
import id.nama.hiqeo.feature.social.domain.chatTime
import id.nama.hiqeo.feature.social.domain.dropDuplicateMentions
import id.nama.hiqeo.feature.social.domain.parseServerInstant
import id.nama.hiqeo.ui.components.GlassSheetHost
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.HiqeoTextButton
import id.nama.hiqeo.ui.components.SkeletonBlock
import id.nama.hiqeo.ui.glass.LiquidGlassSurface
import id.nama.hiqeo.ui.glass.LocalHazeState
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Kamera sistem (tanpa izin CAMERA) dengan batas 60 detik; aplikasi kamera yang mengabaikan batas dicek lagi saat kompres. */
private object CaptureVideoUpTo60s : ActivityResultContracts.CaptureVideo() {
    override fun createIntent(context: Context, input: Uri): Intent =
        super.createIntent(context, input).putExtra(MediaStore.EXTRA_DURATION_LIMIT, CHAT_VIDEO_MAX_SECONDS)
}

/** Sheet dan dialog ruang chat; hanya satu yang terbuka. Pesan sasarannya disimpan terpisah lewat id. */
private enum class ChatPanel(val title: String, val isSheet: Boolean) {
    Info("Info komunitas", true),
    Mute("Bisukan notifikasi", true),
    Source("Kirim media", true),
    Gate("Obrolan Komunitas di Hiqeo Plus", true),
    Sender("Aksi pengirim", true),
    DeleteMessage("Aksi pesan", true),
    Edit("Edit komunitas", false),
    Leave("Keluar komunitas?", false),
    DeleteRoom("Hapus komunitas?", false),
    ConfirmDelete("Hapus pesan?", false),
    ReportRoom("Laporkan komunitas", false),
    ReportMessage("Laporkan pesan", false),
    ReportMedia("Laporkan media", false),
    Block("Blokir pengguna", false),
}

private fun senderOf(dto: CommunityMessageDto, member: CommunityMemberDto?) = ChatSender(
    id = dto.senderId,
    name = member?.label?.takeIf { it != "Pendaki" } ?: dto.senderName?.trim()?.takeIf { it.isNotEmpty() } ?: "Pendaki",
    username = member?.username?.trim()?.trimStart('@')?.takeIf { it.isNotEmpty() },
    avatarUrl = member?.avatarUrl ?: dto.senderAvatar,
    official = dto.senderIsOfficial || member?.isOfficial == true,
    plusRim = dto.senderHasPlusRim || member?.hasPlusRim == true,
    planId = dto.senderPlusPlanId ?: member?.plusPlanId,
)

/** Cuplikan [target], atau data balasan yang ikut di [dto] bila pesan aslinya belum termuat. */
private fun quoteOf(targetId: String, target: CommunityMessageDto?, senderName: String?, dto: CommunityMessageDto?): ChatQuote {
    val type = target?.messageType ?: "text"
    val deleted = target?.isDeleted ?: (dto?.replyIsDeleted == true)
    val content = (if (target != null) target.content else dto?.replyContent)?.trim()?.takeIf { it.isNotEmpty() }
    return ChatQuote(
        targetId = targetId,
        sender = senderName ?: dto?.replySenderName?.trim()?.takeIf { it.isNotEmpty() } ?: "Pendaki",
        snippet = when {
            deleted -> "Pesan telah dihapus"
            content != null -> content
            type == "image" -> "Foto"
            type == "video" -> "Video"
            else -> "Pesan"
        },
        icon = when (type) {
            "image" -> R.drawable.ic_material_photo_camera
            "video" -> R.drawable.ic_material_videocam_outlined
            else -> null
        },
        thumbUrl = target?.takeIf { !it.isDeleted && it.messageType != "text" }?.let { safeMediaUrl(if (it.messageType == "video") it.mediaThumbnailUrl else it.mediaUrl) },
        deleted = deleted,
    )
}

/**
 * Jarak dari pesan terbaru. shortcut: pesan yang sudah lewat dihitung ±45 dp per baris, ganti dengan tinggi terukur bila
 * tombol "ke bawah" muncul terlalu cepat atau lambat.
 */
private fun LazyListState.distanceFromLatest(rowPx: Float): Float = firstVisibleItemIndex * rowPx + firstVisibleItemScrollOffset

@Composable
fun CommunityChatScreen(
    onBack: () -> Unit,
    onOpenProfile: (String) -> Unit,
    onSignIn: () -> Unit,
    onOpenPaywall: () -> Unit,
    onOpenFriends: () -> Unit,
    viewModel: ChatViewModel = hiltViewModel(),
) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val muteLabel by viewModel.muteLabel.collectAsStateWithLifecycle()
    val access by viewModel.access.collectAsStateWithLifecycle()
    val c = LocalHiqeoColors.current
    val density = LocalDensity.current
    val context = LocalContext.current
    val focusManager = LocalFocusManager.current
    val keyboard = LocalSoftwareKeyboardController.current
    val scope = rememberCoroutineScope()
    val listState = rememberLazyListState()
    val zone = remember { ZoneId.systemDefault() }
    val community = state.community
    val me = viewModel.myUserId
    val canChat = community?.isMember == true && viewModel.canSend && !state.plusRequired

    var panel by rememberSaveable { mutableStateOf<ChatPanel?>(null) }
    var targetId by rememberSaveable { mutableStateOf<String?>(null) }
    var menu by remember { mutableStateOf(false) }
    var viewingId by rememberSaveable { mutableStateOf<String?>(null) }
    var viewingFrom by rememberSaveable { mutableLongStateOf(0L) }
    var preview by rememberSaveable { mutableStateOf<Uri?>(null) }
    var field by rememberSaveable(stateSaver = TextFieldValue.Saver) { mutableStateOf(TextFieldValue("")) }
    val composerFocus = remember { FocusRequester() }

    val newestFirst = remember(state.messages) { state.messages.asReversed() }
    val slots = remember(state.messages, state.unreadDivider) { chatSlots(state.messages.map { it.dto }, state.unreadDivider?.firstUnreadId, zone).asReversed() }
    val byId = remember(state.messages) { state.messages.associate { it.dto.id to it.dto } }
    val members = remember(state.members) { state.members.associateBy { it.userId } }
    val sender = { dto: CommunityMessageDto -> senderOf(dto, members[dto.senderId]) }
    val open = { next: ChatPanel, message: String? ->
        targetId = message
        panel = next
    }
    val closePanel = {
        panel = null
        viewModel.clearActionError()
    }

    LaunchedEffect(state.gone) { if (state.gone) onBack() }
    LifecycleResumeEffect(viewModel.communityId) {
        viewModel.setVisible(true)
        onPauseOrDispose { viewModel.setVisible(false) }
    }

    // Posisi awal sekali per ruang: pemisah unread diletakkan dekat tepi atas; markRead ditunda sampai posisi ini selesai.
    var placed by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(state.loading, newestFirst.isNotEmpty()) {
        if (placed || state.loading || newestFirst.isEmpty()) return@LaunchedEffect
        val index = state.unreadDivider?.let { d -> newestFirst.indexOfFirst { it.dto.id == d.firstUnreadId } } ?: -1
        if (index > 0) {
            // Daftar terbalik menaruh item tujuan di tepi bawah; mundur hampir satu layar agar pemisah tampil di atas.
            listState.scrollToItem(index)
            val layout = listState.layoutInfo
            val room = layout.viewportSize.height - layout.beforeContentPadding - layout.afterContentPadding
            val itemSize = layout.visibleItemsInfo.firstOrNull { it.index == index }?.size ?: 0
            listState.scrollBy(-(room * 5 / 6 - itemSize).coerceAtLeast(0).toFloat())
        }
        placed = true
    }

    val rowPx = with(density) { 45.dp.toPx() }
    val nearLatest by remember(rowPx) { derivedStateOf { listState.distanceFromLatest(rowPx) <= with(density) { 80.dp.toPx() } } }
    val farFromLatest by remember(rowPx) { derivedStateOf { listState.distanceFromLatest(rowPx) > with(density) { 220.dp.toPx() } } }
    var showJump by remember { mutableStateOf(false) }
    LaunchedEffect(farFromLatest, nearLatest) { if (farFromLatest) showJump = true else if (nearLatest) showJump = false }
    var newestSeen by remember { mutableStateOf<String?>(null) }
    var newCount by rememberSaveable { mutableIntStateOf(0) }
    val newest = newestFirst.firstOrNull()?.dto
    LaunchedEffect(nearLatest, newest?.id, placed) {
        if (!placed || newest == null) return@LaunchedEffect
        val previous = newestSeen
        newestSeen = newest.id
        val arrived = newest.id != previous
        if (nearLatest || (arrived && newest.senderId == me)) {
            newCount = 0
            viewModel.onLatestVisible()
            if (arrived) listState.animateScrollToItem(0)
        } else if (arrived && previous != null) {
            newCount += newestFirst.indexOfFirst { it.dto.id == previous }.coerceAtLeast(1)
        }
    }
    val nearOldest by remember { derivedStateOf { listState.layoutInfo.let { info -> info.visibleItemsInfo.lastOrNull()?.index?.let { it >= info.totalItemsCount - 5 } == true } } }
    LaunchedEffect(nearOldest) { if (nearOldest) viewModel.loadOlder() }

    var highlighted by remember { mutableStateOf<String?>(null) }
    val jumpTo = { id: String ->
        val index = newestFirst.indexOfFirst { it.dto.id == id }
        if (index < 0) {
            viewModel.quoteNotFound()
        } else {
            scope.launch {
                val layout = listState.layoutInfo
                val room = layout.viewportSize.height - layout.beforeContentPadding - layout.afterContentPadding
                listState.animateScrollToItem(index, -(room * 0.6f).toInt())
                highlighted = id
                delay(HIGHLIGHT_MS)
                if (highlighted == id) highlighted = null
            }
        }
    }

    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri -> if (uri != null) preview = uri }
    val photoCamera = rememberLauncherForActivityResult(ActivityResultContracts.TakePicture()) { ok -> viewModel.photoUri().let { if (ok) preview = it else viewModel.discardCapture(it) } }
    val videoCamera = rememberLauncherForActivityResult(CaptureVideoUpTo60s) { ok -> viewModel.videoUri().let { if (ok) preview = it else viewModel.discardCapture(it) } }
    val openCamera = { launch: () -> Unit ->
        closePanel()
        try {
            launch()
        } catch (_: ActivityNotFoundException) {
            viewModel.cameraUnavailable()
        }
    }

    val safe = WindowInsets.safeDrawing.asPaddingValues()
    val statusBar = safe.calculateTopPadding()
    // `safeDrawing` sudah mencakup keyboard, jadi nilainya keyboard atau bilah navigasi, mana yang lebih tinggi.
    val barBottom = safe.calculateBottomPadding() + 10.dp
    var barHeight by remember { mutableStateOf(BAR_HEIGHT) }
    val listBottom = barBottom + maxOf(barHeight, BAR_HEIGHT) + 12.dp + if (state.replyTo != null && canChat) REPLY_BAR_SPACE else 0.dp
    val roomHaze = rememberHazeState()
    val screenHaze = rememberHazeState()
    val viewing = viewingId?.let(byId::get)
    val covered = viewing != null || preview != null
    val target = targetId?.let(byId::get)

    Box(Modifier.fillMaxSize()) {
        GlassSheetHost(
            sheet = panel?.takeIf { it.isSheet && community != null }?.let { shown ->
                {
                    ChatSheet(shown, state, target?.let(sender), viewModel, onSignIn, onOpenPaywall, onOpenProfile, onOpenFriends, open, closePanel, targetId) { source ->
                        when (source) {
                            MediaSource.Photo -> openCamera { photoCamera.launch(viewModel.photoUri()) }
                            MediaSource.Video -> openCamera { videoCamera.launch(viewModel.videoUri()) }
                            MediaSource.Gallery -> openCamera { picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageAndVideo)) }
                        }
                    }
                }
            },
            title = panel?.title.orEmpty(),
            onDismiss = closePanel,
            modifier = if (covered) Modifier.clearAndSetSemantics {} else Modifier,
            panelPadding = if (panel == ChatPanel.Gate) GATEWAY_PIKO_OFFSET else 0.dp,
        ) {
            Box(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Horizontal))) {
                Box(Modifier.fillMaxSize().glassSource(screenHaze).then(if (menu) Modifier.clearAndSetSemantics {} else Modifier)) {
                    LazyColumn(
                        state = listState,
                        reverseLayout = true,
                        modifier = Modifier.fillMaxSize().glassSource(roomHaze),
                        contentPadding = PaddingValues(start = CHAT_SIDE, top = statusBar + CHAT_LIST_TOP, end = CHAT_SIDE, bottom = listBottom),
                    ) {
                        itemsIndexed(newestFirst, key = { _, it -> it.dto.id }) { index, message ->
                            val dto = message.dto
                            val slot = slots[index]
                            val local = dto.id.startsWith(LOCAL_ID_PREFIX)
                            val replyId = dto.replyToMessageId?.takeIf { it.isNotEmpty() }
                            Column {
                                slot.dayHeader?.let { ChatDatePill(chatDayLabel(it, LocalDate.now(zone)), Modifier.padding(top = if (index == newestFirst.lastIndex) 0.dp else 8.dp, bottom = 10.dp)) }
                                state.unreadDivider?.takeIf { it.firstUnreadId == dto.id }?.let { ChatUnreadPill(it.count, Modifier.padding(top = 4.dp, bottom = 10.dp)) }
                                ChatMessageRow(
                                    message = message,
                                    slot = slot,
                                    sender = sender(dto),
                                    quote = replyId?.let { id -> byId[id].let { original -> quoteOf(id, original, original?.let { sender(it).name }, dto) } },
                                    mine = dto.senderId == me,
                                    time = parseServerInstant(dto.createdAt)?.let { chatTime(it, zone) }.orEmpty(),
                                    highlighted = highlighted == dto.id,
                                    actions = ChatRowActions(
                                        onReply = {
                                            viewModel.setReply(dto)
                                            composerFocus.requestFocus()
                                            keyboard?.show()
                                            Unit
                                        }.takeIf { canChat && !dto.isDeleted && !local },
                                        onDelete = { open(ChatPanel.DeleteMessage, dto.id) }.takeIf { viewModel.canDelete(dto) },
                                        onSender = {
                                            viewModel.loadFriendships()
                                            open(ChatPanel.Sender, dto.id)
                                        },
                                        onOpenMedia = { position ->
                                            focusManager.clearFocus()
                                            viewingFrom = position
                                            viewingId = dto.id
                                        },
                                        onQuote = { replyId?.let(jumpTo) },
                                        onRetry = { viewModel.retry(dto.id) },
                                        onDiscard = { viewModel.discard(dto.id) },
                                    ),
                                )
                            }
                        }
                        if (newestFirst.isNotEmpty() && !state.reachedStart) {
                            item(key = "older") {
                                Box(Modifier.fillMaxWidth().padding(bottom = 8.dp).height(44.dp), contentAlignment = Alignment.Center) {
                                    if (state.loadingOlder) {
                                        CircularProgressIndicator(Modifier.size(18.dp).semantics { contentDescription = "Memuat pesan sebelumnya" }, color = c.textPrimary, strokeWidth = 2.dp)
                                    } else {
                                        HiqeoTextButton("Muat pesan sebelumnya", viewModel::loadOlder)
                                    }
                                }
                            }
                        }
                    }
                    if (newestFirst.isEmpty()) EmptyRoom(state, canChat, viewModel::reload, Modifier.padding(top = statusBar + CHAT_LIST_TOP, bottom = listBottom))
                    CompositionLocalProvider(LocalHazeState provides roomHaze) {
                        ChatHeaderBar(onBack, "Menu komunitas", { menu = true }, Modifier.align(Alignment.TopCenter).padding(top = statusBar)) {
                            ChatTitlePill(
                                community?.name ?: "Komunitas",
                                if (state.fromCache) "Versi offline" else community?.let { "${it.memberCount} anggota" }.orEmpty(),
                                community?.avatarUrl,
                                muted = muteLabel.isNotEmpty(),
                                onClick = { if (community != null) open(ChatPanel.Info, null) },
                                modifier = Modifier.weight(1f),
                            )
                        }
                        ChatJumpButton(
                            showJump && newestFirst.isNotEmpty(),
                            newCount,
                            { scope.launch { listState.animateScrollToItem(0) } },
                            Modifier.align(Alignment.BottomEnd).padding(end = 16.dp, bottom = listBottom),
                        )
                        val bar = Modifier.align(Alignment.BottomCenter).padding(start = CHAT_SIDE, end = CHAT_SIDE, bottom = barBottom)
                        val measured = Modifier.onSizeChanged { barHeight = with(density) { it.height.toDp() } }
                        when {
                            community == null -> Unit
                            !community.isMember -> JoinBar(state.busy, bar.then(measured)) { viewModel.join { if (!viewModel.canSend) open(ChatPanel.Gate, null) } }
                            !canChat -> LockedBar(access.isGrace, bar.then(measured)) { if (access.isGrace) onOpenPaywall() else open(ChatPanel.Gate, null) }
                            else -> ChatComposer(
                                field = field,
                                onField = { field = it },
                                members = state.members,
                                myUserId = me,
                                reply = state.replyTo?.let { quoteOf(it.id, it, sender(it).name, null) },
                                onCancelReply = { viewModel.setReply(null) },
                                busy = state.mediaStatus,
                                focus = composerFocus,
                                onCamera = {
                                    focusManager.clearFocus()
                                    open(ChatPanel.Source, null)
                                },
                                onSend = {
                                    viewModel.sendText(dropDuplicateMentions(field.text, 0).first)
                                    field = TextFieldValue("")
                                },
                                onRowHeight = { barHeight = with(density) { it.toDp() } },
                                modifier = bar,
                            )
                        }
                        ChatToast(state.notice.takeIf { viewing == null }, statusBar, viewModel::dismissNotice)
                    }
                }
                if (menu && community != null) {
                    CompositionLocalProvider(LocalHazeState provides screenHaze) {
                        ChatDropdown(
                            "Menu komunitas",
                            buildList {
                                if (viewModel.isOwner) add(ChatMenuEntry(R.drawable.ic_material_edit, "Edit komunitas") { open(ChatPanel.Edit, null) })
                                add(
                                    ChatMenuEntry(
                                        if (muteLabel.isEmpty()) R.drawable.ic_material_notifications else R.drawable.ic_material_notifications_off,
                                        "Bisukan notifikasi",
                                        muteLabel.ifEmpty { null },
                                    ) { open(ChatPanel.Mute, null) },
                                )
                                add(ChatMenuEntry(R.drawable.ic_material_flag, "Laporkan komunitas") { open(ChatPanel.ReportRoom, null) })
                                if (community.isMember || viewModel.isOwner) add(null)
                                if (community.isMember) add(ChatMenuEntry(R.drawable.ic_material_logout, "Keluar komunitas", destructive = true) { open(ChatPanel.Leave, null) })
                                if (viewModel.isOwner) add(ChatMenuEntry(R.drawable.ic_material_delete_outline, "Hapus komunitas", destructive = true) { open(ChatPanel.DeleteRoom, null) })
                            },
                            statusBar,
                        ) { menu = false }
                    }
                }
            }
        }
        if (viewing != null) {
            val at = parseServerInstant(viewing.createdAt)
            ChatMediaViewer(
                message = viewing,
                senderName = sender(viewing).name,
                time = at?.let { "${chatDayLabel(it.atZone(zone).toLocalDate(), LocalDate.now(zone))} · ${chatTime(it, zone)}" }.orEmpty(),
                startMs = viewingFrom,
                statusBar = statusBar,
                navigationBar = safe.calculateBottomPadding(),
                notice = state.notice,
                onDismissNotice = viewModel::dismissNotice,
                onSave = if (canSaveToGallery) ({ viewModel.saveMedia(viewing) }) else null,
                onShare = { viewModel.shareMedia(viewing, context::startActivity) },
                onReport = { open(ChatPanel.ReportMedia, viewing.id) }.takeIf { viewing.senderId != me },
                onClose = { viewingId = null },
            )
        }
        preview?.let { uri ->
            ChatMediaPreview(
                uri,
                isVideo = remember(uri) { viewModel.isVideo(uri) },
                statusBar = statusBar,
                bottomInset = safe.calculateBottomPadding(),
                onClose = {
                    viewModel.discardCapture(uri)
                    preview = null
                },
                onSend = { caption ->
                    focusManager.clearFocus()
                    viewModel.sendMedia(uri, caption)
                    preview = null
                },
            )
        }
    }
    if (community != null) ChatDialogs(panel, community.name, target, target?.let { sender(it).name }, state, viewModel, closePanel)
}

private enum class MediaSource { Photo, Video, Gallery }

@Composable
private fun BoxScope.ChatSheet(
    panel: ChatPanel,
    state: ChatUiState,
    sender: ChatSender?,
    viewModel: ChatViewModel,
    onSignIn: () -> Unit,
    onOpenPaywall: () -> Unit,
    onOpenProfile: (String) -> Unit,
    onOpenFriends: () -> Unit,
    open: (ChatPanel, String?) -> Unit,
    close: () -> Unit,
    targetId: String?,
    onSource: (MediaSource) -> Unit,
) {
    val community = state.community ?: return
    when (panel) {
        ChatPanel.Info -> CommunityInfoSheet(community, state.members, viewModel.isOwner, { open(ChatPanel.Edit, null) }, { open(ChatPanel.ReportRoom, null) })
        ChatPanel.Mute -> ChatMuteSheet(community.name, viewModel.muteChoiceNow()) {
            viewModel.setMute(it)
            close()
        }
        ChatPanel.Source -> ChatMediaSourceSheet({ onSource(MediaSource.Photo) }, { onSource(MediaSource.Video) }, { onSource(MediaSource.Gallery) })
        ChatPanel.Gate -> PlusGatewaySheet(
            feature = "Obrolan Komunitas",
            signedIn = viewModel.myUserId != null,
            onSignIn = { close(); onSignIn() },
            onOpenPlans = { close(); onOpenPaywall() },
            onDismiss = close,
            summary = "Kirim pesan, foto, dan interaksi penuh di komunitas khusus untuk pelanggan Hiqeo Plus Mahasiswa atau Tahunan.",
            subtitle = FULL_PLAN_LABEL,
        )
        ChatPanel.Sender -> if (sender != null) {
            ChatSenderSheet(
                sender,
                viewModel.myUserId,
                state.friendships,
                canAddFriend = viewModel.canSend,
                onProfile = { close(); onOpenProfile(sender.id) },
                onAddFriend = { close(); viewModel.addFriend(sender.id, sender.name) },
                onOpenFriends = { close(); onOpenFriends() },
                onReport = { open(ChatPanel.ReportMessage, targetId) },
                onBlock = { open(ChatPanel.Block, targetId) },
            )
        }
        ChatPanel.DeleteMessage -> ChatDeleteSheet { open(ChatPanel.ConfirmDelete, targetId) }
        else -> Unit
    }
}

@Composable
private fun ChatDialogs(panel: ChatPanel?, roomName: String, target: CommunityMessageDto?, senderName: String?, state: ChatUiState, viewModel: ChatViewModel, close: () -> Unit) {
    when (panel) {
        ChatPanel.Edit -> state.community?.let { EditCommunityDialog(it, state.busy, state.actionError, close) { name, description, photo -> viewModel.save(name, description, photo, close) } }
        ChatPanel.Leave -> ChatConfirmDialog(
            panel.title, "Kamu akan keluar dari \"$roomName\", namun komunitas ini tetap aktif untuk anggota lain.",
            "Keluar komunitas", state.busy, state.actionError, close, viewModel::leave,
        )
        ChatPanel.DeleteRoom -> ChatConfirmDialog(
            panel.title, "Komunitas \"$roomName\" dan seluruh pesannya akan dihapus secara permanen.",
            "Hapus", state.busy, state.actionError, close, viewModel::deleteCommunity,
        )
        ChatPanel.ConfirmDelete -> if (target != null) {
            ChatConfirmDialog(panel.title, "Pesan ini akan dihapus untuk semua anggota komunitas.", "Hapus", busy = false, error = null, close) {
                close()
                viewModel.delete(target)
            }
        }
        ChatPanel.ReportRoom -> ReportDialog(panel.title, "Pilih alasan pelaporan untuk komunitas \"$roomName\".", close) { reason, details, _ -> viewModel.reportCommunity(reason, details) }
        ChatPanel.ReportMessage, ChatPanel.ReportMedia -> if (target != null) {
            val what = if (panel == ChatPanel.ReportMedia) "media" else "pesan"
            ReportDialog(panel.title, "Laporkan $what dari $senderName ke tim moderasi.", close, blockName = senderName) { reason, details, alsoBlock -> viewModel.report(target, reason, details, alsoBlock, senderName.orEmpty()) }
        }
        ChatPanel.Block -> if (target != null) BlockDialog(senderName ?: "Pendaki", close) { viewModel.block(target.senderId, senderName ?: "Pendaki") }
        else -> Unit
    }
}

/** Isi ruang tanpa pesan: memuat, gagal, atau belum ada percakapan. */
@Composable
private fun EmptyRoom(state: ChatUiState, canChat: Boolean, onRetry: () -> Unit, modifier: Modifier) {
    if (state.loading) return ChatSkeleton(modifier)
    Box(modifier.fillMaxSize().padding(horizontal = 24.dp), contentAlignment = Alignment.Center) {
        when {
            state.loadFailed -> HiqeoStateView(R.drawable.ic_material_wifi_off, "Pesan belum bisa dimuat", "Periksa koneksi internetmu lalu coba lagi.", actionLabel = "Coba lagi", onAction = onRetry, isError = true)
            else -> HiqeoStateView(
                R.drawable.ic_lucide_message_square,
                "Belum ada pesan",
                if (canChat) "Tulis pesan pertama untuk memulai obrolan di komunitas ini." else "Obrolan anggota komunitas akan tampil di sini.",
            )
        }
    }
}

@Composable
private fun JoinBar(busy: Boolean, modifier: Modifier, onJoin: () -> Unit) {
    val c = LocalHiqeoColors.current
    val room = chatRoomColors()
    LiquidGlassSurface(modifier.fillMaxWidth(), 26.dp, fill = room.overlayFill, border = room.overlayBorder, onClick = { if (!busy) onJoin() }) {
        Box(Modifier.fillMaxWidth().padding(horizontal = 18.dp, vertical = 14.dp), contentAlignment = Alignment.Center) {
            if (busy) {
                CircularProgressIndicator(Modifier.size(20.dp).semantics { contentDescription = "Sedang bergabung" }, color = c.textPrimary, strokeWidth = 2.dp)
            } else {
                Text("Gabung / Ikuti komunitas", style = hiqeoText(15.0, FontWeight.Bold), color = c.textPrimary)
            }
        }
    }
}

/** Anggota tanpa paket penuh: boleh membaca, tidak boleh mengirim. */
@Composable
private fun LockedBar(grace: Boolean, modifier: Modifier, onUpgrade: () -> Unit) {
    val c = LocalHiqeoColors.current
    val room = chatRoomColors()
    LiquidGlassSurface(modifier.fillMaxWidth(), 24.dp, fill = room.overlayFill, border = room.overlayBorder) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(
                if (grace) {
                    "Langganan Hiqeo Plus berakhir. Obrolan Komunitas langsung terkunci selama masa tenggang."
                } else {
                    "Kirim pesan komunitas khusus Hiqeo Plus Mahasiswa atau Tahunan."
                },
                Modifier.weight(1f),
                style = hiqeoText(12.0),
                color = c.textSecondary,
            )
            Spacer(Modifier.width(8.dp))
            HiqeoTextButton(if (grace) "Berlangganan lagi" else "Hiqeo Plus", onUpgrade, style = MaterialTheme.typography.labelLarge.copy(fontWeight = FontWeight.Bold))
        }
    }
}

private val BAR_HEIGHT: Dp = 52.dp
private val REPLY_BAR_SPACE = 64.dp
private const val HIGHLIGHT_MS = 1_600L

/** Gelembung kosong dari bawah, tempat pesan terbaru akan muncul. */
@Composable
private fun ChatSkeleton(modifier: Modifier) {
    val room = chatRoomColors()
    Box(modifier.fillMaxSize().padding(horizontal = CHAT_SIDE), contentAlignment = Alignment.BottomCenter) {
        HiqeoSkeleton(spacing = 11.dp) {
            SKELETON_BUBBLES.forEach { (mine, width, height) ->
                if (mine) {
                    SkeletonBlock(Modifier.align(Alignment.End).fillMaxWidth(width).height(height), color = room.outgoingFill)
                } else {
                    Row(verticalAlignment = Alignment.Bottom) {
                        SkeletonBlock(Modifier.padding(horizontal = 7.dp).size(30.dp), 15.dp, room.incomingFill)
                        Spacer(Modifier.width(8.dp))
                        SkeletonBlock(Modifier.fillMaxWidth(width).height(height), color = room.incomingFill)
                    }
                }
            }
        }
    }
}

/** Pesan sendiri atau bukan, porsi lebar, dan tinggi. */
private val SKELETON_BUBBLES = listOf(
    Triple(false, 0.62f, 74.dp),
    Triple(true, 0.46f, 46.dp),
    Triple(false, 0.74f, 92.dp),
    Triple(false, 0.5f, 56.dp),
    Triple(true, 0.68f, 66.dp),
)
