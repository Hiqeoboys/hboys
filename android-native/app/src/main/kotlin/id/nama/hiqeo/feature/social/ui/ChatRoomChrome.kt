package id.nama.hiqeo.feature.social.ui

import androidx.activity.compose.BackHandler
import androidx.annotation.DrawableRes
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.R
import id.nama.hiqeo.ui.glass.LiquidGlassSurface
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.HiqeoColors
import id.nama.hiqeo.ui.theme.HiqeoMotion
import id.nama.hiqeo.ui.theme.HiqeoRadius
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.accentTeal
import id.nama.hiqeo.ui.theme.emerald
import id.nama.hiqeo.ui.theme.hiqeoText
import kotlinx.coroutines.delay

/** Port `ChatRoomTheme`: palet khusus ruang chat. */
@Immutable
internal class ChatRoomColors(
    val outgoingFill: Color,
    val outgoingText: Color,
    val outgoingMeta: Color,
    val outgoingCheck: Color,
    val incomingFill: Color,
    val incomingBorder: Color,
    val incomingText: Color,
    val incomingMeta: Color,
    val badgeText: Color,
    val badgeSurface: Color,
    val badgeBorder: Color,
    val unreadFill: Color,
    val unreadBorder: Color,
    val unreadText: Color,
    val dateFill: Color,
    val dateBorder: Color,
    val menuDivider: Color,
    val destructive: Color,
    val success: Color,
    val replyAccent: Color,
    val mentionOutgoing: Color,
    val mentionIncoming: Color,
    val highlight: Color,
    val headerFill: Color,
    val headerBorder: Color,
    val headerTextShadow: Boolean,
    val overlayFill: Color,
    val overlayBorder: Color,
    val composerFill: Color,
    val composerBorder: Color,
    val composerText: Color,
    val composerHint: Color,
    val composerIcon: Color,
    val composerShadow: Shadow,
    val sendFill: Color,
    val sendActive: Color,
    val sendDisabled: Color,
    val senderHues: List<Color>,
)

private val DarkRoom = ChatRoomColors(
    outgoingFill = Color(0xFFF2EFE9),
    outgoingText = Color(0xFF121622),
    outgoingMeta = Color(0xB3121622),
    outgoingCheck = Color(0xFF64748B),
    incomingFill = Color(0xFF161D2B),
    incomingBorder = Color(0x21FFFFFF),
    incomingText = Color(0xFFF5F7FA),
    incomingMeta = Color(0x99F5F7FA),
    badgeText = Color(0xFF7DD3FC),
    badgeSurface = Color(0x14FFFFFF),
    badgeBorder = Color(0x22FFFFFF),
    unreadFill = Color(0x29A7F3D0),
    unreadBorder = Color(0x73A7F3D0),
    unreadText = Color(0xFFA7F3D0),
    dateFill = Color(0x17FFFFFF),
    dateBorder = Color(0x1FFFFFFF),
    menuDivider = Color(0x1FFFFFFF),
    destructive = Color(0xFFF87171),
    success = HiqeoColors.Dark.emerald,
    replyAccent = Color(0xFF7DD3FC),
    mentionOutgoing = Color(0xFF1D4ED8),
    mentionIncoming = Color(0xFF7DD3FC),
    highlight = Color(0xFF38BDF8),
    headerFill = Color(0xB8161D2B),
    headerBorder = Color(0x28FFFFFF),
    headerTextShadow = true,
    overlayFill = Color(0xE0141B29),
    overlayBorder = Color(0x26FFFFFF),
    composerFill = Color(0xFF161D2B),
    composerBorder = Color(0x26FFFFFF),
    composerText = Color(0xFFF5F7FA),
    composerHint = Color(0xFF9BA6B8),
    composerIcon = Color(0xFFF5F7FA),
    composerShadow = Shadow(radius = 16.dp, color = Color(0x52000000), offset = DpOffset(0.dp, 6.dp)),
    sendFill = Color(0xFFF4F1EA),
    sendActive = Color(0xFF121622),
    sendDisabled = Color(0x66121622),
    senderHues = listOf(
        Color(0xFF93C5FD), Color(0xFF86EFAC), Color(0xFFFDE68A), Color(0xFFF9A8D4),
        Color(0xFFC4B5FD), Color(0xFF67E8F9), Color(0xFFFDBA74), Color(0xFFA7F3D0),
    ),
)

private val LightRoom = ChatRoomColors(
    outgoingFill = Color(0xFF182032),
    outgoingText = Color(0xFFF8FAFC),
    outgoingMeta = Color(0xB8F8FAFC),
    outgoingCheck = Color(0xFF94A3B8),
    incomingFill = Color(0xFFFFFFFF),
    incomingBorder = Color(0x180F172A),
    incomingText = Color(0xFF111827),
    incomingMeta = Color(0xFF64748B),
    badgeText = HiqeoColors.Light.accentTeal,
    badgeSurface = Color(0x0F0F172A),
    badgeBorder = Color(0x1A0F172A),
    unreadFill = Color(0x140F766E),
    unreadBorder = Color(0x470F766E),
    unreadText = Color(0xFF0F766E),
    dateFill = Color(0xD9FFFFFF),
    dateBorder = Color(0x1A0F172A),
    menuDivider = Color(0x1A0F172A),
    destructive = Color(0xFFDC2626),
    success = HiqeoColors.Light.emerald,
    replyAccent = HiqeoColors.Light.accentTeal,
    mentionOutgoing = Color(0xFF93C5FD),
    mentionIncoming = Color(0xFF0F766E),
    highlight = Color(0xFF0F766E),
    headerFill = Color(0xDBFFFFFF),
    headerBorder = Color(0x220F172A),
    headerTextShadow = false,
    overlayFill = Color(0xEBFFFFFF),
    overlayBorder = Color(0x1E0F172A),
    composerFill = Color(0xFFFFFFFF),
    composerBorder = Color(0x1E0F172A),
    composerText = Color(0xFF111827),
    composerHint = Color(0xFF64748B),
    composerIcon = Color(0xFF182032),
    composerShadow = Shadow(radius = 14.dp, color = Color(0x140F172A), offset = DpOffset(0.dp, 4.dp)),
    sendFill = Color(0xFF182032),
    sendActive = Color(0xFFF8FAFC),
    sendDisabled = Color(0x73F8FAFC),
    senderHues = listOf(
        Color(0xFF1D4ED8), Color(0xFF0F766E), Color(0xFFB45309), Color(0xFFBE185D),
        Color(0xFF6D28D9), Color(0xFF0E7490), Color(0xFFC2410C), Color(0xFF15803D),
    ),
)

@Composable
@ReadOnlyComposable
internal fun chatRoomColors(): ChatRoomColors = if (LocalHiqeoColors.current.isDark) DarkRoom else LightRoom

/** Ukuran `ChatRoomHeaderBar`, dihitung dari tepi bawah status bar. */
internal val CHAT_SIDE = 14.dp
private val HEADER_TOP = 8.dp
private val HEADER_HEIGHT = 56.dp
internal val CHAT_LIST_TOP = HEADER_TOP + HEADER_HEIGHT + 16.dp
internal val CHAT_DROPDOWN_TOP = HEADER_TOP + HEADER_HEIGHT + 12.dp

/** `blurSigma` 8 dan 10 sebagai radius Haze (lihat `HiqeoGlass.blurRadius`). */
private val HEADER_BLUR = 13.dp
private val JUMP_BLUR = 16.45.dp

/** Baris header ruang chat dan penampil media: tombol kembali, pil di tengah, dan tombol menu. */
@Composable
internal fun ChatHeaderBar(onBack: () -> Unit, menuLabel: String, onMenu: () -> Unit, modifier: Modifier = Modifier, pill: @Composable RowScope.() -> Unit) {
    Row(modifier.padding(start = CHAT_SIDE, top = HEADER_TOP, end = CHAT_SIDE).fillMaxWidth().height(HEADER_HEIGHT), verticalAlignment = Alignment.CenterVertically) {
        ChatGlassButton(R.drawable.ic_lucide_chevron_left, "Kembali", onBack)
        Spacer(Modifier.width(10.dp))
        pill()
        Spacer(Modifier.width(10.dp))
        ChatGlassButton(R.drawable.ic_material_menu, menuLabel, onMenu)
    }
}

@Composable
private fun ChatGlassButton(@DrawableRes icon: Int, label: String, onClick: () -> Unit) {
    LiquidGlassSurface(Modifier.size(44.dp), HiqeoRadius.pill, blurRadius = HEADER_BLUR, onClick = onClick) {
        Icon(painterResource(icon), label, Modifier.align(Alignment.Center).size(20.dp), tint = LocalHiqeoColors.current.textPrimary)
    }
}

/** Pil judul ruang komunitas; ketukan membuka info. */
@Composable
internal fun ChatTitlePill(title: String, subtitle: String, avatarUrl: String?, muted: Boolean, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val c = LocalHiqeoColors.current
    val room = chatRoomColors()
    val density = LocalDensity.current
    val shadow = remember(density, room) {
        with(density) { androidx.compose.ui.graphics.Shadow(Color(0x73000000), Offset(0f, 1.dp.toPx()), 4.dp.toPx()) }.takeIf { room.headerTextShadow }
    }
    fun TextStyle.onGlass() = copy(shadow = shadow)
    LiquidGlassSurface(modifier, 28.dp, fill = room.headerFill, border = room.headerBorder, blurRadius = HEADER_BLUR, onClick = onClick, onClickLabel = "Info komunitas") {
        Row(Modifier.fillMaxWidth().padding(horizontal = 10.dp, vertical = 7.dp), verticalAlignment = Alignment.CenterVertically) {
            CommunityAvatar(avatarUrl, 34.dp, R.drawable.ic_material_groups, iconSize = 17.dp, fill = room.badgeSurface)
            Spacer(Modifier.width(10.dp))
            Column(Modifier.weight(1f)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(title, Modifier.weight(1f, fill = false), style = hiqeoText(14.5, FontWeight.Bold, height = 1.2).onGlass(), color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    if (muted) Icon(painterResource(R.drawable.ic_material_notifications_off), "Notifikasi dibisukan", Modifier.padding(start = 6.dp).size(14.dp), tint = c.textSecondary)
                }
                Spacer(Modifier.height(2.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(subtitle, Modifier.weight(1f, fill = false), style = hiqeoText(11.5, height = 1.2).onGlass(), color = c.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Spacer(Modifier.width(6.dp))
                    Row(
                        Modifier.background(room.badgeSurface, CircleShape).border(0.7.dp, room.badgeBorder, CircleShape).padding(horizontal = 6.7.dp, vertical = 2.2.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Icon(painterResource(R.drawable.ic_material_public), contentDescription = null, Modifier.size(9.5.dp), tint = room.badgeText)
                        Spacer(Modifier.width(3.dp))
                        Text("Komunitas", style = hiqeoText(9.5, FontWeight.Bold, height = 1.1, spacing = 0.2).onGlass(), color = room.badgeText, maxLines = 1)
                    }
                }
            }
        }
    }
}

/** Satu baris [ChatDropdown]. */
internal class ChatMenuEntry(@param:DrawableRes val icon: Int, val label: String, val subtitle: String? = null, val destructive: Boolean = false, val onClick: () -> Unit)

/**
 * Port `ChatRoomDropdownMenu`: panel kaca 236 dp di bawah header, rata kanan. Null di [entries] = garis pemisah.
 * Ketukan di luar dan tombol Back menutupnya.
 */
@Composable
internal fun BoxScope.ChatDropdown(title: String, entries: List<ChatMenuEntry?>, statusBar: Dp, onDismiss: () -> Unit) {
    val c = LocalHiqeoColors.current
    val room = chatRoomColors()
    BackHandler(onBack = onDismiss)
    Box(Modifier.fillMaxSize().clickable(remember { MutableInteractionSource() }, indication = null, onClickLabel = "Tutup menu", onClick = onDismiss))
    LiquidGlassSurface(
        Modifier.align(Alignment.TopEnd).padding(top = statusBar + CHAT_DROPDOWN_TOP, end = CHAT_SIDE).width(236.dp).semantics { paneTitle = title },
        20.dp,
        fill = room.overlayFill,
        border = room.overlayBorder,
    ) {
        Column(Modifier.padding(vertical = 6.dp)) {
            entries.forEach { entry ->
                if (entry == null) {
                    Box(Modifier.padding(horizontal = 14.dp, vertical = 4.dp).fillMaxWidth().height(1.dp).background(room.menuDivider))
                } else {
                    val ink = if (entry.destructive) room.destructive else c.textPrimary
                    Row(
                        Modifier.fillMaxWidth().heightIn(min = 46.dp).clickable(role = Role.Button) { onDismiss(); entry.onClick() }.padding(horizontal = 16.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Icon(painterResource(entry.icon), contentDescription = null, Modifier.size(18.dp), tint = ink)
                        Spacer(Modifier.width(12.dp))
                        Column(Modifier.weight(1f)) {
                            Text(entry.label, style = hiqeoText(14.0, FontWeight.SemiBold), color = ink)
                            if (entry.subtitle != null) Text(entry.subtitle, Modifier.padding(top = 1.5.dp), style = hiqeoText(11.0), color = c.textSecondary)
                        }
                    }
                }
            }
        }
    }
}

/** Pil tanggal di antara pesan. */
@Composable
internal fun ChatDatePill(label: String, modifier: Modifier = Modifier) {
    val room = chatRoomColors()
    CenterPill(label, modifier, room.dateFill, room.dateBorder, 0.8.dp, LocalHiqeoColors.current.textSecondary, FontWeight.SemiBold, 12.dp, 4.5.dp)
}

/** Pil "N pesan belum dibaca". */
@Composable
internal fun ChatUnreadPill(count: Int, modifier: Modifier = Modifier) {
    val room = chatRoomColors()
    CenterPill("$count pesan belum dibaca", modifier, room.unreadFill, room.unreadBorder, 0.9.dp, room.unreadText, FontWeight.Bold, 14.dp, 5.dp)
}

@Composable
private fun CenterPill(text: String, modifier: Modifier, fill: Color, border: Color, stroke: Dp, ink: Color, weight: FontWeight, horizontal: Dp, vertical: Dp) {
    Box(modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
        Text(
            text,
            Modifier.background(fill, CircleShape).border(stroke, border, CircleShape).padding(horizontal = horizontal + stroke, vertical = vertical + stroke),
            style = hiqeoText(11.5, weight),
            color = ink,
        )
    }
}

/** Pesan melayang di bawah header; hilang setelah 4 detik atau saat diketuk. */
@Composable
internal fun BoxScope.ChatToast(notice: ChatNotice?, statusBar: Dp, onDismiss: () -> Unit) {
    if (notice == null) return
    val c = LocalHiqeoColors.current
    val room = chatRoomColors()
    val dismiss by rememberUpdatedState(onDismiss)
    LaunchedEffect(notice) {
        delay(TOAST_MS)
        dismiss()
    }
    LiquidGlassSurface(
        Modifier.align(Alignment.TopCenter).padding(start = 16.dp, top = statusBar + CHAT_DROPDOWN_TOP, end = 16.dp).fillMaxWidth().semantics { liveRegion = LiveRegionMode.Polite },
        18.dp,
        fill = room.overlayFill,
        border = room.overlayBorder,
        onClick = onDismiss,
        onClickLabel = "Tutup pemberitahuan",
    ) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(
                painterResource(if (notice.isError) R.drawable.ic_material_error_outline else R.drawable.ic_material_check_circle_outline),
                contentDescription = null,
                Modifier.size(18.dp),
                tint = if (notice.isError) room.destructive else room.success,
            )
            Spacer(Modifier.width(10.dp))
            Text(notice.text, Modifier.weight(1f), style = hiqeoText(12.5, FontWeight.SemiBold), color = c.textPrimary)
            Spacer(Modifier.width(10.dp))
            Icon(painterResource(R.drawable.ic_material_close), contentDescription = null, Modifier.size(16.dp), tint = c.textSecondary)
        }
    }
}

/** Tombol "ke chat terbaru" beserta jumlah pesan baru; membesar dari nol saat muncul. */
@Composable
internal fun ChatJumpButton(visible: Boolean, unread: Int, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val c = LocalHiqeoColors.current
    val room = chatRoomColors()
    val reduce = LocalVisualEffectPolicy.current.reduceMotion
    val scale by animateFloatAsState(if (visible) 1f else 0f, tween(if (reduce) 0 else 180, easing = if (visible) HiqeoMotion.easeOutBack else HiqeoMotion.standard), label = "jumpScale")
    if (!visible && scale <= 0f) return
    val label = if (unread > 0) "Ke chat terbaru, $unread pesan baru" else "Ke chat terbaru"
    Box(
        modifier
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
            }
            .clearAndSetSemantics {
                contentDescription = label
                role = Role.Button
                onClick { onClick(); true }
            },
    ) {
        LiquidGlassSurface(
            Modifier.size(44.dp).dropShadow(CircleShape, room.composerShadow),
            HiqeoRadius.pill,
            fill = room.headerFill,
            border = c.glassBorder,
            blurRadius = JUMP_BLUR,
            onClick = onClick,
        ) { Icon(painterResource(R.drawable.ic_lucide_chevron_down), contentDescription = null, Modifier.align(Alignment.Center).size(20.dp), tint = c.textPrimary) }
        if (unread > 0) {
            Text(
                if (unread > 99) "99+" else "$unread",
                Modifier
                    .align(Alignment.TopEnd)
                    .offset(x = 3.dp, y = (-5).dp)
                    .background(c.primary, CircleShape)
                    .border(1.5.dp, c.background, CircleShape)
                    .padding(horizontal = 7.5.dp, vertical = 3.5.dp),
                style = hiqeoText(10.0, FontWeight.ExtraBold),
                color = c.onPrimary,
            )
        }
    }
}

private const val TOAST_MS = 4_000L
