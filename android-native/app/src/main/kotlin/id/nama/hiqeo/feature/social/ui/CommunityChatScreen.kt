package id.nama.hiqeo.feature.social.ui

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.MediaStore
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.scrollBy
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.core.media.CHAT_VIDEO_MAX_SECONDS
import id.nama.hiqeo.core.network.dto.CommunityMessageDto
import id.nama.hiqeo.feature.social.domain.MuteChoice
import id.nama.hiqeo.feature.social.domain.activeMentionQuery
import id.nama.hiqeo.feature.social.domain.communitySnippet
import id.nama.hiqeo.feature.social.domain.mentionCandidates
import id.nama.hiqeo.feature.social.domain.mentionRanges
import id.nama.hiqeo.feature.social.domain.parseServerInstant
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.theme.HiqeoColors
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import java.time.ZoneId
import java.time.format.DateTimeFormatter

private val TIME = DateTimeFormatter.ofPattern("HH:mm")

/** Kamera sistem (tanpa izin CAMERA) dengan batas 60 detik; aplikasi kamera yang mengabaikan batas dicek lagi saat kompres. */
private object CaptureVideoUpTo60s : ActivityResultContracts.CaptureVideo() {
    override fun createIntent(context: Context, input: Uri): Intent =
        super.createIntent(context, input).putExtra(MediaStore.EXTRA_DURATION_LIMIT, CHAT_VIDEO_MAX_SECONDS)
}

@Composable
fun CommunityChatScreen(onBack: () -> Unit, onOpenInfo: (String) -> Unit, viewModel: ChatViewModel = hiltViewModel()) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val muteLabel by viewModel.muteLabel.collectAsStateWithLifecycle()
    val colors = LocalHiqeoColors.current
    val listState = rememberLazyListState()
    val newestFirst = remember(state.messages) { state.messages.asReversed() }
    var actionsFor by remember { mutableStateOf<CommunityMessageDto?>(null) }
    var reporting by remember { mutableStateOf<CommunityMessageDto?>(null) }
    var viewing by remember { mutableStateOf<CommunityMessageDto?>(null) }
    var muting by rememberSaveable { mutableStateOf(false) }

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
            val viewport = listState.layoutInfo.viewportSize.height
            val itemSize = listState.layoutInfo.visibleItemsInfo.firstOrNull { it.index == index }?.size ?: 0
            listState.scrollBy(-(viewport * 5 / 6 - itemSize).coerceAtLeast(0).toFloat())
        }
        placed = true
    }
    val atBottom by remember { derivedStateOf { listState.firstVisibleItemIndex == 0 } }
    LaunchedEffect(atBottom, newestFirst.firstOrNull()?.dto?.id, placed) {
        if (placed && atBottom && newestFirst.isNotEmpty()) {
            viewModel.onLatestVisible()
            listState.animateScrollToItem(0)
        }
    }
    val nearTop by remember { derivedStateOf { listState.layoutInfo.visibleItemsInfo.lastOrNull()?.index?.let { it >= newestFirst.size - 5 } == true } }
    LaunchedEffect(nearTop) { if (nearTop) viewModel.loadOlder() }

    Column(Modifier.fillMaxSize().safeDrawingPadding().imePadding()) {
        BackTopBar(state.community?.name ?: "Komunitas", onBack)
        Row(Modifier.fillMaxWidth().padding(horizontal = HiqeoSpacing.lg), verticalAlignment = Alignment.CenterVertically) {
            Text(
                listOfNotNull(state.community?.let { "${it.memberCount} anggota" }, muteLabel.ifEmpty { null }, "Pesan tersimpan".takeIf { state.fromCache }).joinToString(" · "),
                Modifier.weight(1f),
                style = MaterialTheme.typography.bodySmall,
                color = colors.textSecondary,
            )
            TextButton(onClick = { muting = true }) { Text("Bisukan") }
            TextButton(onClick = { onOpenInfo(viewModel.communityId) }) { Text("Info") }
        }
        state.notice?.let { notice ->
            Row(Modifier.fillMaxWidth().background(colors.surface).padding(horizontal = HiqeoSpacing.lg), verticalAlignment = Alignment.CenterVertically) {
                Text(notice, Modifier.weight(1f), style = MaterialTheme.typography.bodySmall)
                TextButton(onClick = viewModel::dismissNotice) { Text("Tutup") }
            }
        }
        LazyColumn(
            state = listState,
            reverseLayout = true,
            modifier = Modifier.weight(1f).fillMaxWidth(),
            contentPadding = PaddingValues(HiqeoSpacing.md),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm),
        ) {
            items(newestFirst, key = { it.dto.id }) { message ->
                Column(verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
                    state.unreadDivider?.takeIf { it.firstUnreadId == message.dto.id }?.let { UnreadDivider(it.count) }
                    MessageBubble(
                        message = message,
                        mine = message.dto.senderId == viewModel.myUserId,
                        onLongPress = { actionsFor = message.dto },
                        onOpenMedia = { viewing = message.dto },
                        onRetry = { viewModel.retry(message.dto.id) },
                        onDiscard = { viewModel.discard(message.dto.id) },
                    )
                }
            }
            if (state.loadingOlder || state.loading) item { Text("Memuat…", color = colors.textSecondary, modifier = Modifier.padding(HiqeoSpacing.md)) }
            if (!state.loading && state.messages.isEmpty()) item { Text("Belum ada pesan. Sapa anggota lain!", color = colors.textSecondary) }
        }
        when {
            state.community?.isMember == false -> Row(Modifier.fillMaxWidth().padding(HiqeoSpacing.lg), verticalAlignment = Alignment.CenterVertically) {
                Text("Gabung untuk ikut mengobrol.", Modifier.weight(1f))
                Button(onClick = viewModel::join) { Text("Gabung") }
            }
            !viewModel.canSend || state.plusRequired -> Text(
                "Mengirim pesan komunitas butuh Hiqeo Plus (paket Pelajar, Tahunan, atau Lifetime). Kamu tetap bisa membaca.",
                Modifier.fillMaxWidth().padding(HiqeoSpacing.lg),
                style = MaterialTheme.typography.bodySmall,
                color = colors.textSecondary,
            )
            else -> Composer(viewModel, state)
        }
    }

    actionsFor?.let { message ->
        MessageActionsDialog(
            message = message,
            canDelete = viewModel.canDelete(message),
            canReport = message.senderId != viewModel.myUserId && !message.id.startsWith("local-"),
            onDismiss = { actionsFor = null },
            onReply = { viewModel.setReply(message) },
            onDelete = { viewModel.delete(message) },
            onReport = { reporting = message },
        )
    }
    reporting?.let { message ->
        ReportDialog(title = "Laporkan pesan", onDismiss = { reporting = null }) { reason, details ->
            viewModel.report(message, reason, details)
            reporting = null
        }
    }
    viewing?.let { message ->
        safeMediaUrl(message.mediaUrl)?.let { url -> ChatMediaViewer(url, message.messageType == "video") { viewing = null } }
    }
    if (muting) MuteDialog(viewModel.muteChoiceNow(), onDismiss = { muting = false }) { viewModel.setMute(it); muting = false }
}

@Composable
private fun Composer(viewModel: ChatViewModel, state: ChatUiState) {
    val colors = LocalHiqeoColors.current
    var field by remember { mutableStateOf(TextFieldValue("")) }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri -> uri?.let(viewModel::sendMedia) }
    val recorder = rememberLauncherForActivityResult(CaptureVideoUpTo60s, viewModel::onVideoCaptured)
    val mention = activeMentionQuery(field.text, field.selection.end)
    val suggestions = mention?.let { mentionCandidates(state.members, it.query, viewModel.myUserId) }.orEmpty()
    Column(Modifier.fillMaxWidth().padding(horizontal = HiqeoSpacing.md, vertical = HiqeoSpacing.sm)) {
        state.replyTo?.let { reply ->
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    "Membalas ${reply.senderName ?: "Pendaki"}: ${communitySnippet(null, reply.messageType, reply.content, reply.isDeleted)}",
                    Modifier.weight(1f),
                    style = MaterialTheme.typography.bodySmall,
                    color = colors.textSecondary,
                    maxLines = 1,
                )
                TextButton(onClick = { viewModel.setReply(null) }) { Text("Batal") }
            }
        }
        if (mention != null && suggestions.isNotEmpty()) {
            Column(Modifier.fillMaxWidth().heightIn(max = 220.dp)) {
                suggestions.forEach { member ->
                    val username = member.username!!.trim().trimStart('@')
                    Text(
                        "@$username · ${member.label}",
                        Modifier.fillMaxWidth().clickable(role = Role.Button) {
                            val text = field.text.replaceRange(mention.start, mention.end, "@$username ")
                            field = TextFieldValue(text, TextRange(mention.start + username.length + 2))
                        }.padding(vertical = HiqeoSpacing.sm),
                    )
                }
            }
        }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
            if (state.mediaStatus != null) {
                Text(state.mediaStatus, style = MaterialTheme.typography.bodySmall, color = colors.textSecondary)
            } else {
                TextButton(onClick = { picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageAndVideo)) }) { Text("Media") }
                TextButton(onClick = {
                    try {
                        recorder.launch(viewModel.newCaptureUri())
                    } catch (_: ActivityNotFoundException) {
                        viewModel.cameraUnavailable()
                    }
                }) { Text("Rekam") }
            }
            OutlinedTextField(field, { field = it }, Modifier.weight(1f), placeholder = { Text("Tulis pesan…") }, maxLines = 5)
            TextButton(
                onClick = {
                    viewModel.sendText(field.text)
                    field = TextFieldValue("")
                },
                enabled = field.text.isNotBlank(),
            ) { Text("Kirim") }
        }
    }
}

/** Aksen chat dari palet Flutter; terang digelapkan ke teal-800 agar tetap ≥ 4,5:1 di bubble sendiri. */
private fun chatAccent(colors: HiqeoColors): Color = if (colors.isDark) Color(0xFFA7F3D0) else Color(0xFF115E59)

@Composable
private fun UnreadDivider(count: Int) {
    val colors = LocalHiqeoColors.current
    val accent = chatAccent(colors)
    val shape = RoundedCornerShape(50)
    Row(Modifier.fillMaxWidth().padding(vertical = HiqeoSpacing.xs), verticalAlignment = Alignment.CenterVertically) {
        HorizontalDivider(Modifier.weight(1f), color = colors.hairline)
        Text(
            "$count pesan belum dibaca",
            Modifier
                .padding(horizontal = HiqeoSpacing.sm)
                .background(accent.copy(alpha = 0.12f), shape)
                .border(1.dp, accent.copy(alpha = 0.45f), shape)
                .padding(horizontal = HiqeoSpacing.md, vertical = HiqeoSpacing.xs),
            style = MaterialTheme.typography.labelMedium,
            color = accent,
        )
        HorizontalDivider(Modifier.weight(1f), color = colors.hairline)
    }
}

/** Isi pesan dengan token `@username` disorot (port `buildHighlightedMentionSpans`). */
@Composable
private fun MessageText(text: String) {
    val accent = chatAccent(LocalHiqeoColors.current)
    val annotated = remember(text, accent) {
        buildAnnotatedString {
            append(text)
            mentionRanges(text).forEach { addStyle(SpanStyle(color = accent, fontWeight = FontWeight.SemiBold), it.first, it.last + 1) }
        }
    }
    Text(annotated, style = MaterialTheme.typography.bodyMedium)
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun MessageBubble(message: ChatMessage, mine: Boolean, onLongPress: () -> Unit, onOpenMedia: () -> Unit, onRetry: () -> Unit, onDiscard: () -> Unit) {
    val colors = LocalHiqeoColors.current
    val dto = message.dto
    val time = parseServerInstant(dto.createdAt)?.atZone(ZoneId.systemDefault())?.format(TIME).orEmpty()
    Row(Modifier.fillMaxWidth(), horizontalArrangement = if (mine) Arrangement.End else Arrangement.Start) {
        Column(
            Modifier
                .widthIn(max = 300.dp)
                .clip(RoundedCornerShape(14.dp))
                .background(if (mine) colors.primary.copy(alpha = 0.18f) else colors.surface)
                .combinedClickable(onLongClickLabel = "Aksi pesan", onLongClick = onLongPress, onClick = {})
                .padding(HiqeoSpacing.md),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.xs),
        ) {
            if (!mine) Text(dto.senderName ?: "Pendaki", style = MaterialTheme.typography.labelMedium, color = colors.primary)
            if (dto.replyToMessageId != null) {
                Text(
                    "↪ ${dto.replySenderName ?: "Pesan"}: ${if (dto.replyIsDeleted == true) "Pesan telah dihapus" else dto.replyContent ?: "Media"}",
                    style = MaterialTheme.typography.bodySmall,
                    color = colors.textSecondary,
                    maxLines = 2,
                )
            }
            val media = safeMediaUrl(dto.mediaUrl)
            when {
                dto.isDeleted -> Text("Pesan telah dihapus", style = MaterialTheme.typography.bodyMedium, color = colors.textSecondary)
                dto.messageType == "image" && media != null -> ChatImageThumb(media, Modifier.heightIn(max = 260.dp).clip(RoundedCornerShape(10.dp)).clickable(onClickLabel = "Buka foto", onClick = onOpenMedia))
                dto.messageType == "video" && media != null -> Column(Modifier.clickable(onClickLabel = "Putar video", onClick = onOpenMedia)) {
                    safeMediaUrl(dto.mediaThumbnailUrl)?.let { ChatImageThumb(it, Modifier.heightIn(max = 220.dp).clip(RoundedCornerShape(10.dp))) }
                    Text(
                        "▶ Putar video" + (dto.mediaDurationSec?.let { " (${it / 60}:${"%02d".format(it % 60)})" } ?: ""),
                        style = MaterialTheme.typography.labelLarge,
                        color = colors.primary,
                        modifier = Modifier.padding(vertical = HiqeoSpacing.xs),
                    )
                }
            }
            if (!dto.isDeleted && !dto.content.isNullOrBlank()) MessageText(dto.content)
            Row(horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm), verticalAlignment = Alignment.CenterVertically) {
                Text(
                    when (message.status) {
                        SendStatus.Sending -> "Mengirim…"
                        SendStatus.Failed -> "Gagal terkirim"
                        SendStatus.Sent -> time
                    },
                    style = MaterialTheme.typography.labelSmall,
                    color = colors.textSecondary,
                )
                if (message.status == SendStatus.Failed) {
                    TextButton(onClick = onRetry) { Text("Ulangi") }
                    TextButton(onClick = onDiscard) { Text("Buang") }
                }
            }
        }
    }
}

@Composable
private fun MessageActionsDialog(
    message: CommunityMessageDto,
    canDelete: Boolean,
    canReport: Boolean,
    onDismiss: () -> Unit,
    onReply: () -> Unit,
    onDelete: () -> Unit,
    onReport: () -> Unit,
) {
    var confirmDelete by remember { mutableStateOf(false) }
    if (confirmDelete) {
        AlertDialog(
            onDismissRequest = onDismiss,
            title = { Text("Hapus pesan?") },
            text = { Text("Pesan ini akan diganti tulisan \"Pesan telah dihapus\" untuk semua anggota.") },
            confirmButton = { TextButton(onClick = { onDelete(); onDismiss() }) { Text("Hapus") } },
            dismissButton = { TextButton(onClick = onDismiss) { Text("Batal") } },
        )
        return
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Pesan") },
        text = {
            Column {
                if (!message.isDeleted && !message.id.startsWith("local-")) {
                    TextButton(onClick = { onReply(); onDismiss() }) { Text("Balas") }
                }
                if (canDelete) TextButton(onClick = { confirmDelete = true }) { Text("Hapus") }
                if (canReport) TextButton(onClick = { onReport(); onDismiss() }) { Text("Laporkan") }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text("Tutup") } },
    )
}

@Composable
private fun MuteDialog(current: MuteChoice, onDismiss: () -> Unit, onPick: (MuteChoice) -> Unit) {
    var choice by remember { mutableStateOf(current) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Bisukan notifikasi") },
        text = {
            Column {
                MuteChoice.entries.forEach { option ->
                    Row(Modifier.fillMaxWidth().clickable(role = Role.RadioButton) { choice = option }, verticalAlignment = Alignment.CenterVertically) {
                        RadioButton(selected = choice == option, onClick = null)
                        Text(option.label, Modifier.padding(start = HiqeoSpacing.sm))
                    }
                }
            }
        },
        confirmButton = { TextButton(onClick = { onPick(choice) }) { Text("Simpan") } },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Batal") } },
    )
}
