package id.nama.hiqeo.feature.social.ui

import android.net.Uri
import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.R
import id.nama.hiqeo.core.network.dto.CommunityDto
import id.nama.hiqeo.core.network.dto.CommunityMemberDto
import id.nama.hiqeo.core.network.dto.FriendshipDto
import id.nama.hiqeo.feature.profile.ui.FRIEND_AWAITS_ME
import id.nama.hiqeo.feature.social.domain.MuteChoice
import id.nama.hiqeo.feature.social.domain.chatFullDate
import id.nama.hiqeo.feature.social.domain.parseServerInstant
import id.nama.hiqeo.ui.components.Avatar
import id.nama.hiqeo.ui.components.GlassSheetPanel
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.HiqeoDialog
import id.nama.hiqeo.ui.components.HiqeoOutlinedField
import id.nama.hiqeo.ui.components.OfficialBadge
import id.nama.hiqeo.ui.components.SheetHandle
import id.nama.hiqeo.ui.components.insetBorder
import id.nama.hiqeo.ui.glass.LiquidGlassSurface
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import java.time.ZoneId

/** Panel sheet ruang chat: kaca `surfaceOverlay` mengambang 16 dp dari tepi, dengan gagang. Dipakai di dalam `GlassSheetHost`. */
@Composable
private fun ChatSheetPanel(padding: PaddingValues, radius: Dp = 28.dp, content: @Composable ColumnScope.() -> Unit) {
    val room = chatRoomColors()
    LiquidGlassSurface(
        Modifier.navigationBarsPadding().padding(start = 16.dp, end = 16.dp, bottom = 16.dp).fillMaxWidth().pointerInput(Unit) {},
        radius,
        fill = room.overlayFill,
        border = room.overlayBorder,
    ) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(padding)) {
            SheetHandle(Modifier.align(Alignment.CenterHorizontally))
            content()
        }
    }
}

/** `ListTile` Flutter: tinggi 56 dp, tepi 16 dp, `bodyLarge`. [onClick] null = nonaktif. */
@Composable
private fun SheetAction(@DrawableRes icon: Int, label: String, onClick: (() -> Unit)?, ink: Color, tint: Color = ink, iconSize: Dp = 24.dp, weight: FontWeight = FontWeight.SemiBold) {
    Row(
        Modifier.fillMaxWidth().heightIn(min = 56.dp).clickable(enabled = onClick != null, role = Role.Button) { onClick?.invoke() }.padding(horizontal = 16.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(16.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(painterResource(icon), contentDescription = null, Modifier.size(iconSize), tint = tint)
        Text(label, Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge.copy(fontWeight = weight), color = ink)
    }
}

/** Port sheet "Info komunitas" di Flutter (tanpa daftar anggota). */
@Composable
internal fun CommunityInfoSheet(community: CommunityDto, members: List<CommunityMemberDto>, isOwner: Boolean, onEdit: () -> Unit, onReport: () -> Unit) {
    val c = LocalHiqeoColors.current
    val owner = members.firstOrNull { it.userId == community.ownerId }
    val created = parseServerInstant(community.createdAt)?.let { chatFullDate(it, ZoneId.systemDefault()) }
    val username = owner?.username?.trim()?.trimStart('@')?.takeIf { it.isNotEmpty() }
    val origin = when {
        owner != null -> listOfNotNull("Dibuat oleh ${owner.label}" + if (username != null && owner.label != "@$username") " (@$username)" else "", created).joinToString(" · ")
        created != null -> "Dibuat $created"
        else -> null
    }
    GlassSheetPanel(Modifier.navigationBarsPadding().padding(start = 16.dp, end = 16.dp, bottom = 16.dp)) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(start = 20.dp, top = 12.dp, end = 20.dp, bottom = 20.dp)) {
            SheetHandle(Modifier.align(Alignment.CenterHorizontally))
            Spacer(Modifier.height(14.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                CommunityAvatar(community.avatarUrl, 48.dp, R.drawable.ic_material_groups)
                Spacer(Modifier.width(12.dp))
                Column(Modifier.weight(1f)) {
                    Text(community.name, Modifier.semantics { heading() }, style = hiqeoText(17.0, FontWeight.ExtraBold), color = c.textPrimary, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    Spacer(Modifier.height(2.dp))
                    Text("${community.memberCount} anggota · Komunitas", style = hiqeoText(12.5), color = c.textSecondary)
                    if (origin != null) {
                        Row(Modifier.padding(top = 2.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text(origin, Modifier.weight(1f, fill = false), style = hiqeoText(11.5), color = c.textSecondary, maxLines = 2, overflow = TextOverflow.Ellipsis)
                            if (owner?.isOfficial == true) OfficialBadge(Modifier.padding(start = 4.dp), size = 13.dp)
                        }
                    }
                }
            }
            community.description?.trim()?.takeIf { it.isNotEmpty() }?.let {
                Text(it, Modifier.padding(top = 12.dp), style = hiqeoText(13.5, height = 1.4), color = c.textPrimary)
            }
            Spacer(Modifier.height(16.dp))
            if (isOwner) {
                HiqeoButton("Edit komunitas", onEdit, variant = HiqeoButtonVariant.Secondary)
                Spacer(Modifier.height(8.dp))
            }
            HiqeoButton("Laporkan komunitas", onReport, variant = HiqeoButtonVariant.Secondary)
        }
    }
}

private val MuteChoice.hint: String
    get() = when (this) {
        MuteChoice.Off -> "Notifikasi aktif seperti biasa"
        MuteChoice.OneDay -> "Bisukan selama 24 jam"
        MuteChoice.OneWeek -> "Bisukan selama 7 hari"
        MuteChoice.Forever -> "Dibisukan sampai kamu mengubahnya kembali"
    }

/** Port `chat_mute_sheet.dart`: ketukan langsung menerapkan pilihan. */
@Composable
internal fun ChatMuteSheet(roomName: String, current: MuteChoice, onPick: (MuteChoice) -> Unit) {
    val c = LocalHiqeoColors.current
    val room = chatRoomColors()
    val haptic = LocalHapticFeedback.current
    ChatSheetPanel(PaddingValues(start = 20.dp, top = 12.dp, end = 20.dp, bottom = 18.dp)) {
        Spacer(Modifier.height(14.dp))
        Text("Bisukan notifikasi", Modifier.semantics { heading() }, style = hiqeoText(17.0, FontWeight.ExtraBold), color = c.textPrimary)
        Spacer(Modifier.height(3.dp))
        Text("Atur notifikasi untuk \"$roomName\". Sinyal darurat SOS tetap masuk.", style = hiqeoText(12.5, height = 1.35), color = c.textSecondary)
        Spacer(Modifier.height(14.dp))
        Column(Modifier.selectableGroup(), Arrangement.spacedBy(8.dp)) {
            MuteChoice.entries.forEach { option ->
                val selected = option == current
                val shape = RoundedCornerShape(16.dp)
                Row(
                    Modifier
                        .fillMaxWidth()
                        .heightIn(min = 52.dp)
                        .clip(shape)
                        .background(if (selected) c.primary.copy(alpha = 0.14f) else room.badgeSurface)
                        .selectable(selected, role = Role.RadioButton) {
                            haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                            onPick(option)
                        }
                        .insetBorder(if (selected) 1.4.dp else 1.dp, if (selected) c.primary else room.badgeBorder, shape)
                        .padding(horizontal = 14.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(Modifier.weight(1f)) {
                        Text(option.label, style = hiqeoText(14.5, FontWeight.Bold), color = c.textPrimary)
                        Spacer(Modifier.height(2.dp))
                        Text(option.hint, style = hiqeoText(12.0), color = c.textSecondary)
                    }
                    Icon(
                        painterResource(if (selected) R.drawable.ic_material_radio_button_checked else R.drawable.ic_material_radio_button_off),
                        contentDescription = null,
                        Modifier.size(20.dp),
                        tint = if (selected) c.primary else c.textSecondary,
                    )
                }
            }
        }
    }
}

/** Sheet pengirim pesan: profil, pertemanan (paket penuh), dan laporan. [friendships] null = status belum diketahui. */
@Composable
internal fun ChatSenderSheet(sender: ChatSender, myUserId: String?, friendships: List<FriendshipDto>?, canAddFriend: Boolean, onProfile: () -> Unit, onAddFriend: () -> Unit, onOpenFriends: () -> Unit, onReport: () -> Unit, onBlock: () -> Unit) {
    val c = LocalHiqeoColors.current
    val relation = friendships?.firstOrNull { it.otherId == sender.id || setOf(it.requesterId, it.addresseeId) == setOf(myUserId, sender.id) }
    val isFriend = relation?.status == "accepted"
    ChatSheetPanel(PaddingValues(vertical = 10.dp)) {
        Spacer(Modifier.height(8.dp))
        Row(Modifier.padding(start = 16.dp, top = 4.dp, end = 16.dp, bottom = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Avatar(sender.avatarUrl, sender.name, 40.dp, plusRim = sender.plusRim, planId = sender.planId, fill = c.hairline)
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(sender.name, Modifier.weight(1f, fill = false).semantics { heading() }, style = hiqeoText(15.0, FontWeight.Bold), color = c.textPrimary)
                    if (sender.official) OfficialBadge(Modifier.padding(start = 5.dp), 15.dp)
                }
                if (sender.username != null) Text("@${sender.username}", style = hiqeoText(12.5), color = c.textSecondary)
            }
        }
        Box(Modifier.fillMaxWidth().height(1.dp).background(c.hairline))
        SheetAction(R.drawable.ic_lucide_user, "Cek profil", onProfile, c.textPrimary, iconSize = 20.dp)
        if (canAddFriend) {
            SheetAction(
                if (isFriend) R.drawable.ic_material_check_circle_outline else R.drawable.ic_material_person_add_alt_1,
                when {
                    isFriend -> "Sudah berteman"
                    relation == null -> "Tambahkan teman"
                    relation.requesterId == myUserId -> "Permintaan terkirim"
                    else -> FRIEND_AWAITS_ME
                },
                when {
                    friendships == null || isFriend -> null
                    relation == null -> onAddFriend
                    else -> onOpenFriends.takeIf { relation.requesterId != myUserId }
                },
                c.textPrimary,
                tint = if (isFriend) c.textSecondary else c.primary,
            )
        }
        SheetAction(R.drawable.ic_material_flag, "Laporkan pesan", onReport, c.warningText)
        SheetAction(R.drawable.ic_material_block, "Blokir ${sender.name}", onBlock, c.warningText)
    }
}

/** Sheet tekan lama pada pesan yang boleh dihapus. */
@Composable
internal fun ChatDeleteSheet(onDelete: () -> Unit) {
    ChatSheetPanel(PaddingValues(horizontal = 8.dp, vertical = 10.dp), radius = 24.dp) {
        Spacer(Modifier.height(8.dp))
        SheetAction(R.drawable.ic_material_delete_outline, "Hapus pesan", onDelete, chatRoomColors().destructive, weight = FontWeight.Bold)
    }
}

/** Pengganti kamera di dalam aplikasi Flutter: kamera sistem (tanpa izin `CAMERA`) atau galeri. */
@Composable
internal fun ChatMediaSourceSheet(onPhoto: () -> Unit, onVideo: () -> Unit, onGallery: () -> Unit) {
    val c = LocalHiqeoColors.current
    ChatSheetPanel(PaddingValues(horizontal = 8.dp, vertical = 10.dp), radius = 24.dp) {
        Spacer(Modifier.height(8.dp))
        SheetAction(R.drawable.ic_material_photo_camera, "Ambil foto", onPhoto, c.textPrimary)
        SheetAction(R.drawable.ic_material_videocam_outlined, "Rekam video (maks. 60 detik)", onVideo, c.textPrimary)
        SheetAction(R.drawable.ic_material_photo_library, "Pilih dari galeri", onGallery, c.textPrimary)
    }
}

@Composable
internal fun EditCommunityDialog(community: CommunityDto, busy: Boolean, error: String?, onDismiss: () -> Unit, onSave: (String, String, Uri?) -> Unit) {
    var name by rememberSaveable { mutableStateOf(community.name) }
    var description by rememberSaveable { mutableStateOf(community.description.orEmpty()) }
    var photo by rememberSaveable { mutableStateOf<Uri?>(null) }
    HiqeoDialog(
        title = "Edit komunitas",
        message = null,
        confirmLabel = if (busy) "Menyimpan…" else "Simpan",
        onConfirm = { if (name.isNotBlank()) onSave(name, description, photo) },
        onDismiss = onDismiss,
        busy = busy,
    ) {
        CommunityPhotoPicker(photo ?: community.avatarUrl, 76.dp, R.drawable.ic_material_groups, 32.dp, LocalHiqeoColors.current.textSecondary, "Ubah foto profil komunitas", !busy) { photo = it }
        Spacer(Modifier.height(16.dp))
        HiqeoOutlinedField(name, { name = it }, "Nama komunitas", 80, enabled = !busy, capitalization = KeyboardCapitalization.Words, imeAction = ImeAction.Next)
        Spacer(Modifier.height(12.dp))
        HiqeoOutlinedField(description, { description = it }, "Deskripsi", 300, lines = 3, enabled = !busy)
        if (error != null) DialogError(error)
    }
}

/** Konfirmasi keluar, hapus komunitas, dan hapus pesan. */
@Composable
internal fun ChatConfirmDialog(title: String, message: String, confirmLabel: String, busy: Boolean, error: String?, onDismiss: () -> Unit, onConfirm: () -> Unit) {
    HiqeoDialog(title, message, confirmLabel, onConfirm, onDismiss, destructive = true, busy = busy, content = error?.let { { DialogError(it) } })
}
