package id.nama.hiqeo.feature.social.ui

import androidx.annotation.DrawableRes
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.isSpecified
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import id.nama.hiqeo.R
import id.nama.hiqeo.core.network.dto.CommunityMessageDto
import id.nama.hiqeo.feature.social.domain.ChatSlot
import id.nama.hiqeo.feature.social.domain.mediaBoxSize
import id.nama.hiqeo.feature.social.domain.mentionRanges
import id.nama.hiqeo.feature.social.domain.senderHueIndex
import id.nama.hiqeo.feature.social.domain.videoDuration
import id.nama.hiqeo.ui.components.Avatar
import id.nama.hiqeo.ui.components.HiqeoTextButton
import id.nama.hiqeo.ui.components.OfficialBadge
import id.nama.hiqeo.ui.theme.HiqeoMotion
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import kotlin.math.roundToInt
import kotlinx.coroutines.launch

/** Pengirim setelah dilengkapi dari daftar anggota (event WebSocket tidak membawa lencana dan paket). */
internal data class ChatSender(val id: String, val name: String, val username: String?, val avatarUrl: String?, val official: Boolean, val plusRim: Boolean, val planId: String?)

/** Kutipan balasan yang siap digambar. */
internal data class ChatQuote(val targetId: String, val sender: String, val snippet: String, @param:DrawableRes val icon: Int?, val thumbUrl: String?, val deleted: Boolean)

/** Aksi satu pesan; null berarti tidak tersedia untuk pesan itu. */
internal class ChatRowActions(
    val onReply: (() -> Unit)?,
    val onDelete: (() -> Unit)?,
    val onSender: () -> Unit,
    /** Posisi putar video di gelembung (ms), dilanjutkan di layar penuh. */
    val onOpenMedia: (Long) -> Unit,
    val onQuote: () -> Unit,
    val onRetry: () -> Unit,
    val onDiscard: () -> Unit,
)

/** Port `chatBubbleDecoration`: sudut 18 dp, 8 dp di sisi pengirim dalam klaster, dan ekor 5 dp di pesan terakhir. */
private fun bubbleShape(mine: Boolean, slot: ChatSlot): RoundedCornerShape {
    val top = if (slot.first) 18.dp else 8.dp
    val bottom = if (slot.last) 5.dp else 8.dp
    return if (mine) RoundedCornerShape(18.dp, top, bottom, 18.dp) else RoundedCornerShape(top, 18.dp, 18.dp, bottom)
}

/** Satu baris pesan: avatar 44 dp + celah 8 dp untuk orang lain, gelembung, geser kanan untuk membalas, dan sorotan lompat. */
@Composable
internal fun ChatMessageRow(
    message: ChatMessage,
    slot: ChatSlot,
    sender: ChatSender,
    quote: ChatQuote?,
    mine: Boolean,
    time: String,
    highlighted: Boolean,
    actions: ChatRowActions,
) {
    val room = chatRoomColors()
    val haptic = LocalHapticFeedback.current
    val longPress = actions.onDelete?.let { delete ->
        {
            haptic.performHapticFeedback(HapticFeedbackType.LongPress)
            delete()
        }
    }
    // Geser dan tekan lama tidak terjangkau TalkBack, jadi aksinya juga ada di menu tindakan.
    val spoken = listOfNotNull(
        actions.onReply?.let { CustomAccessibilityAction("Balas") { it(); true } },
        actions.onDelete?.let { CustomAccessibilityAction("Hapus pesan") { it(); true } },
        CustomAccessibilityAction("Aksi untuk ${sender.name}") { actions.onSender(); true }.takeIf { !mine },
    )
    SwipeToReply(actions.onReply, Modifier.padding(bottom = if (slot.last) 11.dp else 3.5.dp).semantics { customActions = spoken }) {
        val shape = RoundedCornerShape(18.dp)
        BoxWithConstraints(
            Modifier.fillMaxWidth().then(
                if (highlighted) {
                    Modifier.background(room.highlight.copy(alpha = 0.16f), shape).border(1.dp, room.highlight.copy(alpha = 0.45f), shape).padding(horizontal = 1.dp, vertical = 4.dp)
                } else Modifier,
            ),
        ) {
            // Lebar layar penuh: batas gelembung Flutter dihitung dari layar, bukan dari baris.
            val screen = maxWidth + CHAT_SIDE * 2
            Column(Modifier.fillMaxWidth(), horizontalAlignment = if (mine) Alignment.End else Alignment.Start) {
                Row(verticalAlignment = Alignment.Bottom) {
                    if (!mine) {
                        SenderAvatar(sender, visible = slot.last, onClick = actions.onSender)
                        Spacer(Modifier.width(8.dp))
                    }
                    Bubble(message, slot, sender, quote, mine, time, screen, actions, longPress)
                }
                if (message.status == SendStatus.Failed) {
                    Row {
                        HiqeoTextButton("Ulangi", actions.onRetry, style = hiqeoText(12.5, FontWeight.Bold))
                        HiqeoTextButton("Buang", actions.onDiscard, color = room.destructive, style = hiqeoText(12.5, FontWeight.Bold))
                    }
                }
            }
        }
    }
}

@Composable
private fun SenderAvatar(sender: ChatSender, visible: Boolean, onClick: () -> Unit) {
    if (!visible) return Spacer(Modifier.width(44.dp))
    val hue = senderHue(sender.id)
    Box(
        Modifier.size(44.dp).clip(CircleShape).clickable(onClickLabel = "Aksi untuk ${sender.name}", role = Role.Button, onClick = onClick),
        contentAlignment = Alignment.BottomCenter,
    ) { Avatar(sender.avatarUrl, sender.name, 30.dp, plusRim = sender.plusRim, planId = sender.planId, fill = hue.copy(alpha = 0.16f), ink = hue) }
}

@Composable
private fun senderHue(senderId: String): Color = chatRoomColors().senderHues.let { it[senderHueIndex(senderId, it.size)] }

@Composable
private fun Bubble(
    message: ChatMessage,
    slot: ChatSlot,
    sender: ChatSender,
    quote: ChatQuote?,
    mine: Boolean,
    time: String,
    screen: Dp,
    actions: ChatRowActions,
    onLongPress: (() -> Unit)?,
) {
    val room = chatRoomColors()
    val dto = message.dto
    val shape = bubbleShape(mine, slot)
    val metaColor = if (mine) room.outgoingMeta else room.incomingMeta
    val frame = Modifier.clip(shape).background(if (mine) room.outgoingFill else room.incomingFill).then(if (mine) Modifier else Modifier.border(1.dp, room.incomingBorder, shape))
    val showName = !mine && slot.first
    val mediaUrl = safeMediaUrl(dto.mediaUrl).takeIf { !dto.isDeleted && dto.messageType != "text" }
    val caption = dto.content?.trim()?.takeIf { it.isNotEmpty() && !dto.isDeleted }
    if (mediaUrl != null) {
        val width = (screen * 0.68f).coerceIn(210.dp, 290.dp)
        val framed = showName || quote != null || caption != null
        Column(if (framed) frame.width(width) else Modifier.widthIn(max = width)) {
            if (showName) SenderName(sender, actions.onSender, Modifier.padding(start = 10.dp, top = 6.dp, end = 10.dp, bottom = 4.dp))
            if (quote != null) QuoteBox(quote, mine, actions.onQuote, onLongPress, Modifier.padding(start = 8.dp, top = 3.dp, end = 8.dp, bottom = 4.dp).fillMaxWidth())
            val padding = if (framed) Modifier.padding(start = 4.dp, top = 4.dp, end = 4.dp, bottom = if (caption != null) 0.dp else 4.dp) else Modifier
            MediaCard(message, mediaUrl, if (framed) width - 8.dp else width, framed, mine, time.takeIf { caption == null }, actions.onOpenMedia, onLongPress, padding)
            if (caption != null) {
                Column(Modifier.fillMaxWidth().padding(horizontal = 10.dp, vertical = 8.dp)) {
                    MessageText(caption, 13.8, 1.35, mine)
                    Spacer(Modifier.height(4.dp))
                    MetaRow(message.status, time, mine, metaColor, Modifier.align(Alignment.End))
                }
            }
        }
        return
    }
    Column(
        Modifier
            .widthIn(max = screen * 0.76f)
            .then(frame)
            .then(if (onLongPress != null) Modifier.combinedClickable(remember { MutableInteractionSource() }, indication = null, onLongClickLabel = "Hapus pesan", onLongClick = onLongPress, onClick = {}) else Modifier)
            .padding(start = 13.dp, top = 9.dp, end = 13.dp, bottom = 8.dp)
            .width(IntrinsicSize.Max),
    ) {
        if (showName) SenderName(sender, actions.onSender, Modifier.padding(bottom = 3.dp))
        when {
            dto.isDeleted -> Text("Pesan telah dihapus", style = hiqeoText(13.5, height = 1.35).copy(fontStyle = FontStyle.Italic), color = metaColor)
            else -> {
                if (quote != null) QuoteBox(quote, mine, actions.onQuote, onLongPress, Modifier.padding(bottom = 6.dp))
                // Media tanpa URL https tidak dimuat; pesannya tetap terbaca sebagai teks.
                (caption ?: mediaFallback(dto))?.let { MessageText(it, 14.2, 1.38, mine) }
            }
        }
        Spacer(Modifier.height(3.dp))
        MetaRow(message.status, time, mine, metaColor, Modifier.align(Alignment.End))
    }
}

private fun mediaFallback(dto: CommunityMessageDto): String? = when (dto.messageType) {
    "image" -> "Foto tidak tersedia"
    "video" -> "Video tidak tersedia"
    else -> null
}

@Composable
private fun SenderName(sender: ChatSender, onClick: () -> Unit, modifier: Modifier) {
    Row(Modifier.clickable(remember { MutableInteractionSource() }, indication = null, onClickLabel = "Aksi pengirim", onClick = onClick).then(modifier), verticalAlignment = Alignment.CenterVertically) {
        Text(sender.name, Modifier.weight(1f, fill = false), style = hiqeoText(12.0, FontWeight.Bold), color = senderHue(sender.id), maxLines = 1, overflow = TextOverflow.Ellipsis)
        if (sender.official) OfficialBadge(Modifier.padding(start = 4.dp), size = 13.dp)
    }
}

/** Isi pesan dengan token `@username` ditebalkan (port `buildHighlightedMentionSpans`). */
@Composable
private fun MessageText(text: String, size: Double, height: Double, mine: Boolean) {
    val room = chatRoomColors()
    val accent = if (mine) room.mentionOutgoing else room.mentionIncoming
    val annotated = remember(text, accent) {
        buildAnnotatedString {
            append(text)
            mentionRanges(text).forEach { addStyle(SpanStyle(color = accent, fontWeight = FontWeight.Bold), it.first, it.last + 1) }
        }
    }
    Text(annotated, style = hiqeoText(size, height = height), color = if (mine) room.outgoingText else room.incomingText)
}

@Composable
private fun MetaRow(status: SendStatus, time: String, mine: Boolean, color: Color, modifier: Modifier) {
    Row(modifier, verticalAlignment = Alignment.CenterVertically) {
        Text(
            when (status) {
                SendStatus.Sending -> "Mengirim…"
                SendStatus.Failed -> "Gagal terkirim"
                SendStatus.Sent -> time
            },
            style = hiqeoText(11.0, FontWeight.Medium),
            color = color,
            maxLines = 1,
        )
        if (mine && status == SendStatus.Sent) {
            Icon(painterResource(R.drawable.ic_lucide_check), "Terkirim", Modifier.padding(start = 4.dp).size(14.dp), tint = chatRoomColors().outgoingCheck)
        }
    }
}

/** Port `CommunityReplyQuoteBox`: garis aksen 3 dp, nama, cuplikan, dan thumbnail; ketukan melompat ke pesan asli. */
@Composable
private fun QuoteBox(quote: ChatQuote, mine: Boolean, onClick: () -> Unit, onLongPress: (() -> Unit)?, modifier: Modifier) {
    val room = chatRoomColors()
    val dark = LocalHiqeoColors.current.isDark
    val accent = if (mine) room.mentionOutgoing else room.replyAccent
    val fill = if (mine) room.outgoingText.copy(alpha = 0.10f) else (if (dark) Color.White else Color.Black).copy(alpha = 0.06f)
    val meta = if (mine) room.outgoingMeta else room.incomingMeta
    Row(
        modifier
            .clip(RoundedCornerShape(10.dp))
            .background(fill)
            .drawBehind { drawRect(accent, size = Size(3.dp.toPx(), size.height)) }
            .combinedClickable(onClickLabel = "Lihat pesan asli", role = Role.Button, onLongClick = onLongPress, onClick = onClick)
            .padding(start = 11.dp, top = 6.dp, end = 8.dp, bottom = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f, fill = false)) {
            Text(quote.sender, style = hiqeoText(11.5, FontWeight.Bold), color = accent, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Spacer(Modifier.height(1.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (quote.icon != null && !quote.deleted) Icon(painterResource(quote.icon), contentDescription = null, Modifier.padding(end = 4.dp).size(13.5.dp), tint = meta)
                Text(
                    quote.snippet,
                    Modifier.weight(1f, fill = false),
                    style = hiqeoText(12.0).copy(fontStyle = if (quote.deleted) FontStyle.Italic else FontStyle.Normal),
                    color = meta,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
        QuoteThumb(quote.thumbUrl, 34.dp, 6.dp)
    }
}

/** Thumbnail kecil di kutipan dan bilah balasan. */
@Composable
internal fun QuoteThumb(url: String?, size: Dp, radius: Dp) {
    if (url != null) AsyncImage(url, contentDescription = null, Modifier.padding(start = 8.dp).size(size).clip(RoundedCornerShape(radius)), contentScale = ContentScale.Crop)
}

/** Foto atau video di gelembung; ukurannya mengikuti rasio setelah media termuat. [time] null bila waktu tampil di bawah keterangan. */
@Composable
private fun MediaCard(message: ChatMessage, url: String, maxWidth: Dp, fillWidth: Boolean, mine: Boolean, time: String?, onOpen: (Long) -> Unit, onLongPress: (() -> Unit)?, modifier: Modifier) {
    val dto = message.dto
    val isVideo = dto.messageType == "video"
    var ratio by rememberSaveable(url) { mutableStateOf<Float?>(null) }
    // Pemutar baru dibuat saat tombol putar ditekan; daftar panjang tidak menyiapkan ExoPlayer per pesan.
    var opened by remember(url) { mutableStateOf(false) }
    val player = if (opened) rememberChatPlayer(url, dto.mediaDurationSec) else null
    val (width, height) = mediaBoxSize(ratio, maxWidth.value, fillWidth)
    Box(
        modifier
            .size(width.dp, height.dp)
            .clip(RoundedCornerShape(if (fillWidth) 12.dp else 16.dp))
            .background(MEDIA_BACKDROP)
            .combinedClickable(onClickLabel = if (isVideo) "Buka video" else "Buka foto", role = Role.Button, onLongClick = onLongPress, onLongClickLabel = "Hapus pesan", onClick = { onOpen(player?.positionMs ?: 0L) }),
        contentAlignment = Alignment.Center,
    ) {
        val still = if (isVideo) safeMediaUrl(dto.mediaThumbnailUrl) else url
        MediaStill(still, if (isVideo) "Video di chat" else "Foto di chat", placeholder = !isVideo) { ratio = it }
        if (isVideo) {
            if (player != null) ChatPlayerSurface(player, Modifier.fillMaxSize(), crop = true)
            val playing = player?.playing == true
            if (!playing) {
                Box(Modifier.size(48.dp).background(MEDIA_CHIP, CircleShape).border(1.3.dp, Color.White.copy(alpha = 0.7f), CircleShape), contentAlignment = Alignment.Center) {
                    Icon(painterResource(R.drawable.ic_material_play_arrow), contentDescription = null, Modifier.size(30.dp), tint = Color.White)
                }
            }
            InlinePlayButton(playing) { if (player != null) player.toggle() else opened = true }
            (player?.remainingSec ?: dto.mediaDurationSec)?.let {
                MediaChip(Modifier.align(Alignment.TopStart)) {
                    Icon(painterResource(R.drawable.ic_material_videocam), contentDescription = null, Modifier.size(12.dp), tint = Color.White)
                    Spacer(Modifier.width(4.dp))
                    MediaChipText(if (player?.failed == true) "Gagal diputar" else videoDuration(it))
                }
            }
        }
        if (time != null) {
            MediaChip(Modifier.align(Alignment.BottomEnd)) {
                MediaChipText(
                    when (message.status) {
                        SendStatus.Sending -> "Mengirim…"
                        SendStatus.Failed -> "Gagal terkirim"
                        SendStatus.Sent -> time
                    },
                )
                if (mine && message.status == SendStatus.Sent) {
                    Icon(painterResource(R.drawable.ic_material_check), "Terkirim", Modifier.padding(start = 3.dp).size(13.dp), tint = Color(0xFFE2E8F0))
                }
            }
        }
    }
}

@Composable
private fun MediaStill(url: String?, description: String, placeholder: Boolean, onRatio: (Float) -> Unit) {
    var attempt by remember(url) { mutableIntStateOf(0) }
    var loaded by remember(url) { mutableStateOf(false) }
    var broken by remember(url, attempt) { mutableStateOf(false) }
    if (!loaded && placeholder) {
        Box(Modifier.fillMaxSize().background(if (broken) MEDIA_BACKDROP else Color(0xFF1A2030)), contentAlignment = Alignment.Center) {
            if (!broken) Icon(painterResource(R.drawable.ic_material_image), contentDescription = null, Modifier.size(28.dp), tint = Color(0x66F2EFE9))
        }
    }
    if (url != null) key(attempt) {
        AsyncImage(
            url,
            description,
            Modifier.fillMaxSize(),
            contentScale = ContentScale.Crop,
            onSuccess = {
                loaded = true
                val size = it.painter.intrinsicSize
                if (size.isSpecified && size.height > 0f) onRatio(size.width / size.height)
            },
            onError = { broken = true },
        )
    }
    if (broken && placeholder) {
        Column(
            Modifier.clip(RoundedCornerShape(14.dp)).clickable(role = Role.Button) { attempt++ }.heightIn(min = 48.dp).padding(horizontal = 14.dp, vertical = 8.dp),
            Arrangement.spacedBy(6.dp, Alignment.CenterVertically),
            Alignment.CenterHorizontally,
        ) {
            Icon(painterResource(R.drawable.ic_material_broken_image), "Foto gagal dimuat", Modifier.size(24.dp), tint = Color.White.copy(alpha = 0.8f))
            Text("Coba lagi", style = hiqeoText(12.5, FontWeight.Bold), color = Color.White)
        }
    }
}

@Composable
private fun BoxScope.InlinePlayButton(playing: Boolean, onClick: () -> Unit) {
    // Lingkaran 28 dp di 8 dp dari sudut, area sentuhnya 44 dp.
    Box(
        Modifier.align(Alignment.BottomStart).size(44.dp).clickable(remember { MutableInteractionSource() }, indication = null, role = Role.Button, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Box(Modifier.size(28.dp).background(MEDIA_CHIP, CircleShape), contentAlignment = Alignment.Center) {
            Icon(painterResource(if (playing) R.drawable.ic_material_pause else R.drawable.ic_material_play_arrow), if (playing) "Jeda video" else "Putar video di sini", Modifier.size(16.dp), tint = Color.White)
        }
    }
}

@Composable
private fun MediaChip(modifier: Modifier, content: @Composable () -> Unit) {
    Row(modifier.padding(8.dp).background(MEDIA_CHIP, CircleShape).padding(horizontal = 8.dp, vertical = 3.dp), verticalAlignment = Alignment.CenterVertically) { content() }
}

@Composable
private fun MediaChipText(text: String) = Text(text, style = hiqeoText(11.0, FontWeight.SemiBold), color = Color.White, maxLines = 1)

/** Port `SwipeToReplyWrapper`: tarik ke kanan sampai 64 dp, lewat 44 dp membalas dengan satu haptik ringan. */
@Composable
private fun SwipeToReply(onReply: (() -> Unit)?, modifier: Modifier, content: @Composable () -> Unit) {
    if (onReply == null) return Box(modifier) { content() }
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    val scope = rememberCoroutineScope()
    val offset = remember { Animatable(0f) }
    var drag by remember { mutableFloatStateOf(0f) }
    val density = LocalDensity.current
    val max = with(density) { 64.dp.toPx() }
    val trigger = with(density) { 44.dp.toPx() }
    Box(
        modifier.draggable(
            rememberDraggableState { dx ->
                val next = (drag + dx).coerceIn(0f, max)
                if (drag < trigger && next >= trigger) haptic.performHapticFeedback(HapticFeedbackType.GestureThresholdActivate)
                drag = next
                scope.launch { offset.snapTo(next) }
            },
            Orientation.Horizontal,
            onDragStopped = {
                if (drag >= trigger) onReply()
                drag = 0f
                offset.animateTo(0f, tween(180, easing = HiqeoMotion.standard))
            },
        ),
        contentAlignment = Alignment.CenterStart,
    ) {
        if (drag > 0f || offset.isRunning) {
            val progress = { (offset.value / trigger).coerceIn(0f, 1f) }
            Box(
                Modifier
                    .padding(start = 4.dp)
                    .size(30.dp)
                    .drawBehind { drawCircle((if (c.isDark) Color.White else Color.Black).copy(alpha = 0.12f * progress())) },
                contentAlignment = Alignment.Center,
            ) {
                Icon(painterResource(R.drawable.ic_material_reply), contentDescription = null, Modifier.size(17.dp).graphicsLayer { alpha = progress().coerceAtLeast(0.25f) }, tint = c.textPrimary)
            }
        }
        Box(Modifier.offset { IntOffset(offset.value.roundToInt(), 0) }) { content() }
    }
}

private val MEDIA_BACKDROP = Color(0xFF141926)
private val MEDIA_CHIP = Color(0x99121724)
