package id.nama.hiqeo.ui.components

import androidx.annotation.DrawableRes
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.InteractionSource
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.ui.glass.GlassSurface
import id.nama.hiqeo.ui.glass.GlassTier
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.HiqeoColors
import id.nama.hiqeo.ui.theme.HiqeoMetrics
import id.nama.hiqeo.ui.theme.HiqeoMotion
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors

enum class HiqeoButtonVariant { Primary, Secondary, Inverse }

/** `_fillFor` Flutter. */
internal fun HiqeoButtonVariant.fill(c: HiqeoColors): Color = when (this) {
    HiqeoButtonVariant.Primary -> c.primary
    HiqeoButtonVariant.Secondary -> c.secondary
    HiqeoButtonVariant.Inverse -> c.onPrimary
}

/** `_foregroundFor` Flutter. */
internal fun HiqeoButtonVariant.foreground(c: HiqeoColors): Color = when (this) {
    HiqeoButtonVariant.Primary -> c.onPrimary
    HiqeoButtonVariant.Secondary -> c.textPrimary
    HiqeoButtonVariant.Inverse -> c.primary
}

internal const val PRESSED_SCALE = 0.97f
internal const val PRESSED_ALPHA = 0.92f
internal const val DISABLED_ALPHA = 0.6f

/** Skala dan opasitas `_PressablePill`: tekan 0,97/0,92, nonaktif 0,6. */
internal fun pressTarget(pressed: Boolean, enabled: Boolean): Pair<Float, Float> = when {
    !enabled -> 1f to DISABLED_ALPHA
    pressed -> PRESSED_SCALE to PRESSED_ALPHA
    else -> 1f to 1f
}

/**
 * Umpan balik tekan lewat `graphicsLayer`, jadi batas layout tidak bergeser. Durasi [HiqeoMotion.PRESS_MS],
 * langsung (0 ms) saat reduce motion.
 */
@Composable
fun Modifier.pressFeedback(interaction: InteractionSource, enabled: Boolean = true): Modifier {
    val pressed by interaction.collectIsPressedAsState()
    val (scaleTarget, alphaTarget) = pressTarget(pressed, enabled)
    val spec = tween<Float>(if (LocalVisualEffectPolicy.current.reduceMotion) 0 else HiqeoMotion.PRESS_MS, easing = HiqeoMotion.standard)
    val scale by animateFloatAsState(scaleTarget, spec, label = "pressScale")
    val alpha by animateFloatAsState(alphaTarget, spec, label = "pressAlpha")
    return graphicsLayer {
        scaleX = scale
        scaleY = scale
        this.alpha = alpha
    }
}

/**
 * Port `HiqeoButton`: pil solid tinggi minimal 56 dp selebar induk. Label boleh 2 baris saat teks sistem besar.
 * [loading] menonaktifkan tombol dan mengganti [leading] dengan spinner 18 dp. Haptik konfirmasi hanya untuk Primary.
 */
@Composable
fun HiqeoButton(
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    variant: HiqeoButtonVariant = HiqeoButtonVariant.Primary,
    enabled: Boolean = true,
    loading: Boolean = false,
    leading: (@Composable () -> Unit)? = null,
) {
    val colors = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    val interaction = remember { MutableInteractionSource() }
    val active = enabled && !loading
    val fg = variant.foreground(colors)
    Box(
        modifier
            .fillMaxWidth()
            .heightIn(min = BUTTON_HEIGHT)
            .pressFeedback(interaction, active)
            .clip(CircleShape)
            .background(variant.fill(colors))
            .clickable(interaction, indication = null, enabled = active, role = Role.Button) {
                if (variant == HiqeoButtonVariant.Primary) haptic.performHapticFeedback(HapticFeedbackType.Confirm)
                onClick()
            }
            .padding(horizontal = HiqeoSpacing.lg, vertical = HiqeoSpacing.sm),
        contentAlignment = Alignment.Center,
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md)) {
            if (loading) {
                CircularProgressIndicator(Modifier.size(18.dp), color = fg, strokeWidth = 2.dp)
            } else {
                leading?.invoke()
            }
            Text(label, style = MaterialTheme.typography.titleSmall, color = fg, maxLines = 2, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center)
        }
    }
}

/** Port `HiqeoButtonPair`: dua pil sama lebar, jarak [HiqeoMetrics.buttonPairGap]. */
@Composable
fun HiqeoButtonPair(
    leftLabel: String,
    onLeft: () -> Unit,
    rightLabel: String,
    onRight: () -> Unit,
    modifier: Modifier = Modifier,
    leftVariant: HiqeoButtonVariant = HiqeoButtonVariant.Secondary,
    rightVariant: HiqeoButtonVariant = HiqeoButtonVariant.Primary,
) {
    Row(modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(HiqeoMetrics.buttonPairGap)) {
        HiqeoButton(leftLabel, onLeft, Modifier.weight(1f), leftVariant)
        HiqeoButton(rightLabel, onRight, Modifier.weight(1f), rightVariant)
    }
}

/**
 * Port `HiqeoGlassCircleButton`: kaca bulat 44 dp dengan area sentuh minimal 48 dp. [contentDescription] wajib
 * karena tombol ini hanya berisi ikon.
 */
@Composable
fun HiqeoIconButton(
    @DrawableRes icon: Int,
    contentDescription: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    tier: GlassTier = GlassTier.Panel,
    tint: Color = LocalHiqeoColors.current.textPrimary,
) {
    GlassSurface(modifier.minimumInteractiveComponentSize().size(HiqeoMetrics.minTouchTarget), tier = tier, shape = CircleShape, onClick = onClick) {
        Icon(painterResource(icon), contentDescription, Modifier.align(Alignment.Center).size(20.dp), tint = tint)
    }
}

private val BUTTON_HEIGHT = 56.dp
