package id.nama.hiqeo.ui.glass

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import dev.chrisbanes.haze.HazeState
import dev.chrisbanes.haze.HazeStyle
import dev.chrisbanes.haze.HazeTint
import dev.chrisbanes.haze.hazeEffect
import id.nama.hiqeo.ui.theme.HiqeoColors
import id.nama.hiqeo.ui.theme.HiqeoGlass
import id.nama.hiqeo.ui.theme.HiqeoRadius
import id.nama.hiqeo.ui.theme.LocalHiqeoColors

enum class GlassTier { Navbar, Panel, OverMap, Card }

/** Sumber blur bersama (konten di belakang kaca memakai `hazeSource`). Null berarti tidak ada blur. */
val LocalHazeState = staticCompositionLocalOf<HazeState?> { null }

private fun GlassTier.defaultShape(): Shape = RoundedCornerShape(
    when (this) {
        GlassTier.Navbar -> HiqeoRadius.navbar
        GlassTier.Panel, GlassTier.OverMap -> HiqeoRadius.hero
        GlassTier.Card -> 24.dp
    },
)

/** Hanya navbar dan panel yang di-blur; di atas peta tidak pernah (sama dengan `enableOverMapBlur = false`). */
private fun GlassTier.fill(colors: HiqeoColors, blur: Boolean): Color = when (this) {
    GlassTier.Navbar, GlassTier.Panel -> if (blur) colors.glassFill else colors.glassFillSafe
    GlassTier.OverMap -> colors.glassFillMap
    GlassTier.Card -> colors.surface
}

/**
 * Port GlassSurface: fill, pantulan vertikal (alfa 0,10 ke 0 di 60%), border 1 dp, dan bayangan.
 * [onClick] dipasang setelah `clip` agar ripple mengikuti sudut bulat (bukan `Modifier.clickable` dari pemanggil).
 */
@Composable
fun GlassSurface(
    modifier: Modifier = Modifier,
    tier: GlassTier = GlassTier.Panel,
    shape: Shape = tier.defaultShape(),
    onClick: (() -> Unit)? = null,
    onClickLabel: String? = null,
    content: @Composable BoxScope.() -> Unit,
) {
    val colors = LocalHiqeoColors.current
    val policyBlur = LocalVisualEffectPolicy.current.glassBlur
    val haze = LocalHazeState.current?.takeIf { policyBlur && (tier == GlassTier.Navbar || tier == GlassTier.Panel) }
    val fill = tier.fill(colors, blur = haze != null)
    val reflection = if (colors.isDark) HiqeoColors.Dark.textPrimary else HiqeoColors.Light.glassHighlight

    Box(
        modifier
            .then(if (tier != GlassTier.Card) Modifier.shadow(HiqeoGlass.shadowOffsetY, shape, ambientColor = colors.glassShadow, spotColor = colors.glassShadow) else Modifier)
            .clip(shape)
            .then(if (onClick != null) Modifier.clickable(onClickLabel = onClickLabel, role = Role.Button, onClick = onClick) else Modifier)
            .then(
                if (haze != null) {
                    Modifier.hazeEffect(haze, HazeStyle(backgroundColor = colors.background, tint = HazeTint(fill), blurRadius = HiqeoGlass.blurRadius, noiseFactor = 0f))
                } else {
                    Modifier.background(fill)
                },
            )
            .then(
                if (tier != GlassTier.Card) {
                    Modifier.background(Brush.verticalGradient(0f to reflection.copy(alpha = 0.10f), 0.6f to Color.Transparent))
                } else Modifier,
            )
            .border(HiqeoGlass.border, colors.glassBorder, shape),
        content = content,
    )
}
