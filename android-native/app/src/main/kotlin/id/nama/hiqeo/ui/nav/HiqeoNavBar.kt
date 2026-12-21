package id.nama.hiqeo.ui.nav

import androidx.annotation.DrawableRes
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import id.nama.hiqeo.ui.glass.GlassSurface
import id.nama.hiqeo.ui.glass.GlassTier
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.HiqeoMetrics
import id.nama.hiqeo.ui.theme.HiqeoMotion
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.PlusJakartaSans

/** [badge]: titik merah "ada yang belum dibaca" di pojok ikon, ikut dibacakan pembaca layar. */
data class NavBarItem(val label: String, @param:DrawableRes val icon: Int, val badge: Boolean = false)

/**
 * Navbar kaca 64 dp: tab aktif memakai lensa (putih 42%/18%) berisi ikon + label, tab lain hanya ikon.
 * shortcut: animasi lensa morph + cincin sisa Flutter diganti animateContentSize; port penuh bila desain menuntut.
 */
@Composable
fun HiqeoNavBar(items: List<NavBarItem>, selected: Int, onSelect: (Int) -> Unit, modifier: Modifier = Modifier) {
    val colors = LocalHiqeoColors.current
    val reduceMotion = LocalVisualEffectPolicy.current.reduceMotion
    val slideMs = if (reduceMotion) HiqeoMotion.NAVBAR_SLIDE_REDUCED_MS else HiqeoMotion.NAVBAR_SLIDE_MS
    val lensFill = Color.White.copy(alpha = if (colors.isDark) 0.18f else 0.42f)
    GlassSurface(
        modifier
            .fillMaxWidth()
            .padding(horizontal = HiqeoMetrics.navbarInset)
            .padding(bottom = HiqeoMetrics.navbarBottomMargin)
            .height(HiqeoMetrics.navbarHeight),
        tier = GlassTier.Navbar,
    ) {
        Row(
            Modifier.fillMaxWidth().padding(horizontal = 6.dp).align(Alignment.Center),
            horizontalArrangement = Arrangement.SpaceEvenly,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            items.forEachIndexed { index, item ->
                val active = index == selected
                val iconColor by animateColorAsState(if (active) colors.textPrimary else colors.textSecondary, tween(200), label = "navIcon")
                val lensShape = RoundedCornerShape(HiqeoMetrics.navbarPillHeight / 2)
                Row(
                    Modifier
                        .height(HiqeoMetrics.navbarPillHeight)
                        .widthIn(min = HiqeoMetrics.navbarPillHeight)
                        .clip(lensShape)
                        .then(if (active) Modifier.background(lensFill).border(1.dp, colors.glassBorder, lensShape) else Modifier)
                        .selectable(selected = active, role = Role.Tab, onClick = { onSelect(index) })
                        .animateContentSize(tween(slideMs, easing = HiqeoMotion.standard))
                        .padding(horizontal = HiqeoSpacing.md),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.Center,
                ) {
                    Box {
                        Icon(
                            painterResource(item.icon),
                            contentDescription = if (item.badge) "${item.label}, ada pesan belum dibaca" else item.label,
                            tint = iconColor,
                            modifier = Modifier.size(24.dp),
                        )
                        if (item.badge) {
                            Box(
                                Modifier
                                    .align(Alignment.TopEnd)
                                    .size(9.dp)
                                    .background(colors.notificationBadge, CircleShape)
                                    .border(1.5.dp, colors.surface, CircleShape),
                            )
                        }
                    }
                    AnimatedVisibility(active, enter = fadeIn(tween(200, delayMillis = if (reduceMotion) 0 else 320)), exit = fadeOut(tween(100))) {
                        Row {
                            Spacer(Modifier.width(6.dp))
                            Text(
                                item.label,
                                maxLines = 1,
                                overflow = TextOverflow.Clip,
                                style = TextStyle(fontFamily = PlusJakartaSans, fontSize = 12.sp, fontWeight = FontWeight.Bold, lineHeight = 14.4.sp, color = colors.textPrimary),
                            )
                        }
                    }
                }
            }
        }
    }
}

/** Ruang yang harus disisakan konten tab agar tidak tertutup navbar. */
val NavBarReservedHeight = HiqeoMetrics.navbarHeight + HiqeoMetrics.navbarBottomMargin + HiqeoSpacing.sm
