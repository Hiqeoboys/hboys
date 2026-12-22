package id.nama.hiqeo.feature.social.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.R
import id.nama.hiqeo.core.network.dto.CommunityMemberDto
import id.nama.hiqeo.feature.social.domain.activeMentionQuery
import id.nama.hiqeo.feature.social.domain.dropDuplicateMentions
import id.nama.hiqeo.feature.social.domain.mentionCandidates
import id.nama.hiqeo.feature.social.domain.mentionedUsernames
import id.nama.hiqeo.ui.components.Avatar
import id.nama.hiqeo.ui.components.OfficialBadge
import id.nama.hiqeo.ui.glass.LiquidGlassSurface
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText

/** Batas teks composer Flutter (`maxLength`). */
private const val MESSAGE_MAX = 2000

/** Composer ruang chat: saran sebutan, bilah balasan, lalu pil teks + kamera dan tombol kirim. */
@Composable
internal fun ChatComposer(
    field: TextFieldValue,
    onField: (TextFieldValue) -> Unit,
    members: List<CommunityMemberDto>,
    myUserId: String?,
    reply: ChatQuote?,
    onCancelReply: () -> Unit,
    /** Teks progres unggahan media; null bila tidak ada. */
    busy: String?,
    focus: FocusRequester,
    onCamera: () -> Unit,
    onSend: () -> Unit,
    /** Tinggi baris teks (px) tanpa panel sebutan dan bilah balasan, untuk ruang bawah daftar pesan. */
    onRowHeight: (Int) -> Unit,
    modifier: Modifier = Modifier,
) {
    val room = chatRoomColors()
    val mention = activeMentionQuery(field.text, field.selection.end)
    val suggestions = mention?.let { mentionCandidates(members, it.query, myUserId, excludeUsernames = mentionedUsernames(field.text, excludeStart = it.start)) }.orEmpty()
    Column(modifier.fillMaxWidth()) {
        if (mention != null && suggestions.isNotEmpty()) {
            MentionPanel(suggestions, Modifier.padding(bottom = 8.dp)) { username ->
                val text = field.text.replaceRange(mention.start, mention.end, "@$username ")
                onField(TextFieldValue(text, TextRange(mention.start + username.length + 2)))
            }
        }
        if (reply != null) ReplyBar(reply, onCancelReply, Modifier.padding(bottom = 8.dp))
        Row(Modifier.onSizeChanged { onRowHeight(it.height) }, verticalAlignment = Alignment.Bottom) {
            ChatInputPill(
                field,
                { next ->
                    val (text, cursor) = dropDuplicateMentions(next.text, next.selection.end)
                    onField(if (text == next.text) next else TextFieldValue(text, TextRange(cursor)))
                },
                hint = "Tulis pesan komunitas…",
                maxLength = MESSAGE_MAX,
                modifier = Modifier.weight(1f),
                focus = focus,
            ) {
                Box(Modifier.size(44.dp).clip(CircleShape).clickable(enabled = busy == null, role = Role.Button, onClick = onCamera), contentAlignment = Alignment.Center) {
                    Icon(painterResource(R.drawable.ic_material_camera_alt), "Buka kamera komunitas", Modifier.size(22.dp), tint = room.composerIcon)
                }
            }
            Spacer(Modifier.width(8.dp))
            ChatSendButton("Kirim pesan komunitas", enabled = field.text.isNotBlank(), busy = busy, onClick = onSend)
        }
    }
}

/** Port `ChatSolidComposerPill` + `TextField`: pil pekat r26, 1–4 baris, tanpa penghitung karakter. */
@Composable
internal fun ChatInputPill(
    field: TextFieldValue,
    onField: (TextFieldValue) -> Unit,
    hint: String,
    maxLength: Int,
    modifier: Modifier = Modifier,
    focus: FocusRequester? = null,
    fill: Color? = null,
    endPadding: Dp = 6.dp,
    trailing: @Composable RowScope.() -> Unit = {},
) {
    val room = chatRoomColors()
    val shape = RoundedCornerShape(26.dp)
    Row(
        modifier
            .dropShadow(shape, room.composerShadow)
            .background(fill ?: room.composerFill, shape)
            .border(1.1.dp, room.composerBorder, shape)
            .heightIn(min = 50.dp)
            .padding(start = 16.dp, end = endPadding),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        BasicTextField(
            field,
            { next -> onField(if (next.text.length <= maxLength) next else next.copy(text = next.text.take(maxLength), selection = TextRange(next.selection.end.coerceAtMost(maxLength)))) },
            Modifier.weight(1f).then(if (focus != null) Modifier.focusRequester(focus) else Modifier).semantics { contentDescription = hint },
            textStyle = hiqeoText(14.5).copy(color = room.composerText),
            cursorBrush = SolidColor(room.composerText),
            maxLines = 4,
            keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
            decorationBox = { inner ->
                Box(Modifier.padding(vertical = 12.dp), contentAlignment = Alignment.CenterStart) {
                    if (field.text.isEmpty()) Text(hint, style = hiqeoText(14.0), color = room.composerHint, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    inner()
                }
            },
        )
        trailing()
    }
}

/** Port `ChatSolidSendButton`: lingkaran pekat 50 dp; [busy] menggantinya dengan spinner dan dibacakan TalkBack. */
@Composable
internal fun ChatSendButton(label: String, enabled: Boolean, busy: String?, onClick: () -> Unit) {
    val room = chatRoomColors()
    Box(
        Modifier
            .size(50.dp)
            .dropShadow(CircleShape, room.composerShadow)
            .clip(CircleShape)
            .background(room.sendFill)
            .border(1.dp, room.composerBorder, CircleShape)
            .clickable(enabled = enabled && busy == null, role = Role.Button, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        if (busy != null) {
            CircularProgressIndicator(
                Modifier.size(24.dp).semantics {
                    contentDescription = busy
                    liveRegion = LiveRegionMode.Polite
                },
                color = room.sendActive,
                strokeWidth = 2.dp,
            )
        } else {
            Icon(painterResource(R.drawable.ic_material_send), label, Modifier.size(20.dp), tint = if (enabled) room.sendActive else room.sendDisabled)
        }
    }
}

/** Port `CommunityMentionSuggestionsOverlay`. */
@Composable
private fun MentionPanel(members: List<CommunityMemberDto>, modifier: Modifier, onPick: (String) -> Unit) {
    val c = LocalHiqeoColors.current
    val room = chatRoomColors()
    LiquidGlassSurface(modifier.fillMaxWidth(), 18.dp, fill = room.overlayFill, border = room.overlayBorder, blur = false) {
        Column(Modifier.padding(vertical = 6.dp).heightIn(max = 220.dp).verticalScroll(rememberScrollState())) {
            members.forEach { member ->
                val username = member.username.orEmpty().trim().trimStart('@')
                Row(
                    Modifier.fillMaxWidth().heightIn(min = 48.dp).clickable(onClickLabel = "Sebut $username", role = Role.Button) { onPick(username) }.padding(horizontal = 12.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Avatar(member.avatarUrl, member.label, 32.dp, plusRim = member.hasPlusRim, planId = member.plusPlanId, fill = room.badgeSurface)
                    Spacer(Modifier.width(10.dp))
                    Column(Modifier.weight(1f)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(member.label, Modifier.weight(1f, fill = false), style = hiqeoText(13.5, FontWeight.Bold), color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            if (member.isOfficial) OfficialBadge(Modifier.padding(start = 4.dp), size = 14.dp)
                        }
                        Text("@$username", style = hiqeoText(11.5), color = c.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }
            }
        }
    }
}

/** Port `CommunityReplyPreviewBar`. */
@Composable
private fun ReplyBar(reply: ChatQuote, onCancel: () -> Unit, modifier: Modifier) {
    val c = LocalHiqeoColors.current
    val room = chatRoomColors()
    LiquidGlassSurface(modifier.fillMaxWidth(), 18.dp, fill = room.overlayFill, border = room.overlayBorder, blur = false) {
        Row(Modifier.fillMaxWidth().padding(start = 12.dp, top = 8.dp, end = 6.dp, bottom = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(3.dp, 34.dp).background(room.replyAccent, RoundedCornerShape(2.dp)))
            Spacer(Modifier.width(10.dp))
            Column(Modifier.weight(1f)) {
                Text("Membalas ${reply.sender}", style = hiqeoText(12.0, FontWeight.Bold), color = room.replyAccent, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Row(Modifier.padding(top = 1.dp), verticalAlignment = Alignment.CenterVertically) {
                    if (reply.icon != null) Icon(painterResource(reply.icon), contentDescription = null, Modifier.padding(end = 4.dp).size(14.dp), tint = c.textSecondary)
                    Text(reply.snippet, style = hiqeoText(12.5), color = c.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
            QuoteThumb(reply.thumbUrl, 36.dp, 8.dp)
            Spacer(Modifier.width(4.dp))
            Box(Modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button, onClick = onCancel), contentAlignment = Alignment.Center) {
                Icon(painterResource(R.drawable.ic_material_close), "Batalkan balasan", Modifier.size(18.dp), tint = c.textSecondary)
            }
        }
    }
}
