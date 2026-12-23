package id.nama.hiqeo.feature.map.ui

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.ui.components.pressFeedback
import id.nama.hiqeo.ui.theme.HiqeoColors
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText

/** Kontrol di atas peta selalu memakai palet gelap: warna ubin peta tidak mengikuti tema aplikasi. */
@Composable
internal fun MapOverlayTheme(content: @Composable () -> Unit) =
    CompositionLocalProvider(LocalHiqeoColors provides HiqeoColors.Dark, LocalContentColor provides Color.White, content = content)

/** Port `map_liquid_glass.dart`: isian pekat, kilau dari kiri atas, garis tepi, dan bayangan. Tidak pernah di-blur. */
@Composable
internal fun MapGlass(
    modifier: Modifier = Modifier,
    shape: Shape = RoundedCornerShape(28.dp),
    highlighted: Boolean = false,
    content: @Composable BoxScope.() -> Unit,
) {
    Box(
        modifier
            .dropShadow(shape, Shadow(radius = 14.dp, color = Color(0x42000000), offset = DpOffset(0.dp, 6.dp)))
            .clip(shape)
            .background(if (highlighted) Color(0xEB182233) else Color(0xDE101622))
            .background(Brush.linearGradient(listOf(Color.White.copy(alpha = if (highlighted) 0.16f else 0.09f), Color.Transparent)))
            .border(if (highlighted) 1.3.dp else 1.dp, if (highlighted) Color(0xB8FFFFFF) else Color(0x47FFFFFF), shape)
            // Ketukan di area kosong panel tidak boleh tembus dan menggeser peta.
            .pointerInput(Unit) {},
        content = content,
    )
}

/** Tombol bulat 44 dp dengan area sentuh 48 dp; [active] = garis tepi terang untuk kontrol yang sedang menyala. */
@Composable
internal fun MapCircleButton(
    description: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    active: Boolean? = null,
    content: @Composable BoxScope.() -> Unit,
) {
    val interaction = remember { MutableInteractionSource() }
    val haptic = LocalHapticFeedback.current
    Box(
        modifier
            .size(48.dp)
            .pressFeedback(interaction)
            .clickable(interaction, indication = null, role = Role.Button) {
                haptic.performHapticFeedback(HapticFeedbackType.ContextClick)
                onClick()
            }
            .semantics {
                contentDescription = description
                if (active != null) stateDescription = if (active) "Aktif" else "Tidak aktif"
            },
        contentAlignment = Alignment.Center,
    ) {
        MapGlass(Modifier.size(44.dp).clearAndSetSemantics {}, CircleShape, active == true) {
            Box(Modifier.matchParentSize(), contentAlignment = Alignment.Center, content = content)
        }
    }
}

@Composable
internal fun MapIconButton(@DrawableRes icon: Int, description: String, onClick: () -> Unit, modifier: Modifier = Modifier, active: Boolean? = null) =
    MapCircleButton(description, onClick, modifier, active) { Icon(painterResource(icon), contentDescription = null, Modifier.size(20.dp), tint = Color.White) }

/** Pil 48 dp di dalam panel kaca ("Naik", "Turun") atau aksi ringkas; [primary] lebih terang. */
@Composable
internal fun MapPill(
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    primary: Boolean = false,
    enabled: Boolean = true,
    @DrawableRes icon: Int? = null,
) {
    val interaction = remember { MutableInteractionSource() }
    val haptic = LocalHapticFeedback.current
    Row(
        modifier
            .pressFeedback(interaction, enabled)
            .alpha(if (enabled) 1f else 0.52f)
            .clip(CircleShape)
            .background(Color.White.copy(alpha = if (primary) 0.24f else 0.16f))
            .border(1.dp, Color.White.copy(alpha = if (primary) 0.56f else 0.42f), CircleShape)
            .clickable(interaction, indication = null, enabled = enabled, role = Role.Button) {
                haptic.performHapticFeedback(HapticFeedbackType.ContextClick)
                onClick()
            }
            .heightIn(min = 48.dp)
            .padding(horizontal = 14.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (icon != null) Icon(painterResource(icon), contentDescription = null, Modifier.size(17.dp), tint = Color.White)
        Text(label, style = hiqeoText(14.5, FontWeight.Bold, height = 1.3, spacing = 0.1), color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** Pil kaca mengambang di atas peta (sinyal GPS, "Lihat jalur"). */
@Composable
internal fun MapFloatingPill(label: String, modifier: Modifier = Modifier, onClick: (() -> Unit)? = null, leading: @Composable () -> Unit) {
    val haptic = LocalHapticFeedback.current
    MapGlass(modifier, CircleShape) {
        Row(
            Modifier
                .then(
                    if (onClick != null) {
                        Modifier.clickable(role = Role.Button) {
                            haptic.performHapticFeedback(HapticFeedbackType.ContextClick)
                            onClick()
                        }
                    } else {
                        Modifier
                    },
                )
                .heightIn(min = if (onClick != null) 44.dp else 36.dp)
                .padding(horizontal = 14.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            leading()
            Text(label, style = hiqeoText(12.5, FontWeight.Bold, height = 1.3), color = Color.White)
        }
    }
}
