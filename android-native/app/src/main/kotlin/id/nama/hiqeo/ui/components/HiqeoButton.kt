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
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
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
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.ui.glass.GlassTier
import id.nama.hiqeo.ui.glass.LiquidGlassSurface
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.HiqeoColors
import id.nama.hiqeo.ui.theme.HiqeoMetrics
import id.nama.hiqeo.ui.theme.HiqeoMotion
import id.nama.hiqeo.ui.theme.HiqeoRadius
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText

/** [Destructive] = aksi yang menghapus data; [DestructiveQuiet] = aksi itu sebagai pilihan kedua. Keduanya tidak ada di Flutter. */
enum class HiqeoButtonVariant { Primary, Secondary, Inverse, Destructive, DestructiveQuiet }

/** Aksi utama dan aksi hapus bergetar saat diketuk; tombol lain diam. */
private val HiqeoButtonVariant.confirms get() = this == HiqeoButtonVariant.Primary || this == HiqeoButtonVariant.Destructive

/** `_fillFor` Flutter. */
internal fun HiqeoButtonVariant.fill(c: HiqeoColors): Color = when (this) {
    HiqeoButtonVariant.Primary -> c.primary
    HiqeoButtonVariant.Secondary -> c.secondary
    HiqeoButtonVariant.Inverse -> c.onPrimary
    HiqeoButtonVariant.Destructive -> c.warning
    HiqeoButtonVariant.DestructiveQuiet -> c.secondary
}

/** `_foregroundFor` Flutter. */
internal fun HiqeoButtonVariant.foreground(c: HiqeoColors): Color = when (this) {
    HiqeoButtonVariant.Primary -> c.onPrimary
    HiqeoButtonVariant.Secondary -> c.textPrimary
    HiqeoButtonVariant.Inverse -> c.primary
    HiqeoButtonVariant.Destructive -> c.onPrimary
    HiqeoButtonVariant.DestructiveQuiet -> c.warningText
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
 * [loading] menonaktifkan tombol dan mengganti [leading] dengan spinner 18 dp. Haptik konfirmasi hanya untuk Primary dan Destructive.
 */
@Composable
fun HiqeoButton(
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    variant: HiqeoButtonVariant = HiqeoButtonVariant.Primary,
    enabled: Boolean = true,
    loading: Boolean = false,
    minHeight: Dp = BUTTON_HEIGHT,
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
            .heightIn(min = minHeight)
            .pressFeedback(interaction, active)
            .clip(CircleShape)
            .background(variant.fill(colors))
            .clickable(interaction, indication = null, enabled = active, role = Role.Button) {
                if (variant.confirms) haptic.performHapticFeedback(HapticFeedbackType.Confirm)
                onClick()
            }
            .padding(horizontal = HiqeoSpacing.lg, vertical = HiqeoSpacing.sm),
        contentAlignment = Alignment.Center,
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md)) {
            if (loading) {
                CircularProgressIndicator(Modifier.size(18.dp), color = fg, strokeWidth = 2.dp)
            } else {
                // Ikon tanpa tint eksplisit ikut warna label, seperti `IconTheme` tombol Flutter.
                leading?.let { CompositionLocalProvider(LocalContentColor provides fg, content = it) }
            }
            Text(label, style = MaterialTheme.typography.titleSmall, color = fg, maxLines = 2, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center)
        }
    }
}

/** `FilledButton.tonal` kecil Flutter: pil selebar label (minimal 76×44 dp) untuk aksi di dalam baris. */
@Composable
fun HiqeoPillButton(
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    variant: HiqeoButtonVariant = HiqeoButtonVariant.Secondary,
    enabled: Boolean = true,
    leading: (@Composable () -> Unit)? = null,
) {
    val colors = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    val interaction = remember { MutableInteractionSource() }
    val fg = variant.foreground(colors)
    Row(
        modifier
            .minimumInteractiveComponentSize()
            .pressFeedback(interaction, enabled)
            .defaultMinSize(76.dp, HiqeoMetrics.minTouchTarget)
            .clip(CircleShape)
            .background(variant.fill(colors))
            .clickable(interaction, indication = null, enabled = enabled, role = Role.Button) {
                if (variant.confirms) haptic.performHapticFeedback(HapticFeedbackType.Confirm)
                onClick()
            }
            .padding(horizontal = 18.dp),
        horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        leading?.let { CompositionLocalProvider(LocalContentColor provides fg, content = it) }
        Text(label, style = hiqeoText(14.0, FontWeight.Bold, height = 1.3, spacing = 0.1), color = fg, maxLines = 1)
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
    LiquidGlassSurface(modifier.minimumInteractiveComponentSize().size(HiqeoMetrics.minTouchTarget), HiqeoRadius.pill, overMap = tier == GlassTier.OverMap, onClick = onClick) {
        Icon(painterResource(icon), contentDescription, Modifier.align(Alignment.Center).size(20.dp), tint = tint)
    }
}

private val BUTTON_HEIGHT = 56.dp

/** `TextButton` Flutter (`textButtonTheme` Hiqeo): teks `textPrimary`, `labelLarge` (atau [style]), tinggi minimal 44 dp. */
@Composable
fun HiqeoTextButton(
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    color: Color = LocalHiqeoColors.current.textPrimary,
    contentPadding: PaddingValues = PaddingValues(horizontal = 12.dp, vertical = 8.dp),
    style: TextStyle = MaterialTheme.typography.labelLarge,
) = TextButton(onClick, modifier.heightIn(min = 44.dp), enabled = enabled, colors = ButtonDefaults.textButtonColors(contentColor = color), contentPadding = contentPadding) {
    Text(label, style = style)
}
