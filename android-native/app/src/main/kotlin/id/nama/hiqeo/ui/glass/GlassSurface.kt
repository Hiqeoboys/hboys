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
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import dev.chrisbanes.haze.HazeState
import dev.chrisbanes.haze.HazeStyle
import dev.chrisbanes.haze.HazeTint
import dev.chrisbanes.haze.hazeEffect
import dev.chrisbanes.haze.hazeSource
import id.nama.hiqeo.ui.theme.HiqeoColors
import id.nama.hiqeo.ui.theme.HiqeoGlass
import id.nama.hiqeo.ui.theme.HiqeoRadius
import id.nama.hiqeo.ui.theme.LocalHiqeoColors

enum class GlassTier { Panel, OverMap, Card }

/** Sumber blur bersama (konten di belakang kaca memakai `hazeSource`). Null berarti tidak ada blur. */
val LocalHazeState = staticCompositionLocalOf<HazeState?> { null }

private fun GlassTier.defaultShape(): Shape = RoundedCornerShape(
    when (this) {
        GlassTier.Panel, GlassTier.OverMap -> HiqeoRadius.hero
        GlassTier.Card -> 24.dp
    },
)

/** Hanya navbar dan panel yang di-blur; di atas peta tidak pernah (sama dengan `enableOverMapBlur = false`). */
private fun GlassTier.fill(colors: HiqeoColors, blur: Boolean): Color = when (this) {
    GlassTier.Panel -> if (blur) colors.glassFill else colors.glassFillSafe
    GlassTier.OverMap -> colors.glassFillMap
    GlassTier.Card -> colors.surface
}

private fun hazeStyle(colors: HiqeoColors, scrim: Color, fill: Color, blurRadius: Dp = HiqeoGlass.blurRadius) = HazeStyle(
    backgroundColor = colors.background,
    // Urutan sama dengan Flutter: latar, tirai sheet (bila ada), lalu fill kaca.
    tints = listOf(HazeTint(scrim), HazeTint(fill)),
    blurRadius = blurRadius,
    noiseFactor = 0f,
)

/** Sumber blur untuk kaca di atasnya. Tanpa blur kaca, isinya tidak perlu direkam ke lapisan terpisah di setiap frame. */
@Composable
fun Modifier.glassSource(state: HazeState): Modifier = if (LocalVisualEffectPolicy.current.glassBlur) hazeSource(state) else this

/** Tirai di antara konten dan sheet kaca; ikut masuk ke blur seperti `BackdropFilter` di atas `ModalBarrier`. */
val LocalGlassScrim = staticCompositionLocalOf { Color.Transparent }

/**
 * Port `HiqeoLiquidGlassSurface` (navbar dan tombol bulat): blur sigma 14, kilau atas yang hilang di 55%, border 1 dp,
 * dan garis dalam 0,75 dp. Tanpa bayangan luar. [radius] 999 dp menghasilkan lingkaran/pil. [fill], [border], [blur], dan
 * [blurRadius] = `fillColor`, `borderColor`, `enableBlur`, dan `blurSigma` (chrome ruang chat).
 */
@Composable
fun LiquidGlassSurface(
    modifier: Modifier = Modifier,
    radius: Dp = 24.dp,
    overMap: Boolean = false,
    fill: Color? = null,
    border: Color? = null,
    blur: Boolean = true,
    blurRadius: Dp = HiqeoGlass.blurRadius,
    onClick: (() -> Unit)? = null,
    onClickLabel: String? = null,
    content: @Composable BoxScope.() -> Unit,
) {
    val colors = LocalHiqeoColors.current
    val policyBlur = LocalVisualEffectPolicy.current.glassBlur
    val haze = LocalHazeState.current?.takeIf { policyBlur && blur && !overMap }
    val scrim = LocalGlassScrim.current
    val white = { dark: Float, light: Float -> Color.White.copy(alpha = if (colors.isDark) dark else light) }
    val base = when {
        // Isian ini dirancang di atas blur; tanpa blur, teks di belakangnya terbaca tembus.
        fill != null && !policyBlur && blur && !overMap -> fill.compositeOver(colors.glassFillFallback)
        fill != null -> fill
        haze != null -> white(0.16f, 0.22f)
        overMap -> colors.glassFillMap
        else -> colors.glassFillFallback
    }
    val edge = border ?: white(0.24f, 0.62f)
    val innerHighlight = white(0.18f, 0.48f)
    Box(
        modifier
            .clip(RoundedCornerShape(radius))
            .then(if (onClick != null) Modifier.clickable(onClickLabel = onClickLabel, role = Role.Button, onClick = onClick) else Modifier)
            .then(
                if (haze != null) {
                    Modifier
                        .hazeEffect(haze, hazeStyle(colors, scrim, Color.Transparent, blurRadius))
                        .background(Brush.verticalGradient(0f to onDevice(white(0.12f, 0.28f).compositeOver(base)), 0.55f to onDevice(base), 1f to onDevice(base)))
                } else {
                    Modifier.background(base)
                },
            )
            .drawWithContent {
                drawContent()
                strokeInside(edge, width = 1.dp.toPx(), radius = radius.toPx())
                strokeInside(innerHighlight, width = 0.75.dp.toPx(), radius = radius.toPx() - 1.dp.toPx())
            },
        content = content,
    )
}

/**
 * Gradien `HiqeoLiquidGlassSurface` di atas blur tampil di HP sebesar kuadrat alfanya: 0,16 menjadi ±0,026 (navbar) dan 0,72
 * menjadi ±0,52 (pil header chat), diukur dari screenshot.
 */
private fun onDevice(color: Color) = color.copy(alpha = color.alpha * color.alpha)

/** Garis selebar [width] yang seluruhnya berada di dalam tepi, seperti `Border.all` Flutter. */
private fun DrawScope.strokeInside(color: Color, width: Float, radius: Float) {
    val d = width / 2
    val r = (radius - d).coerceIn(0f, size.minDimension / 2 - d)
    drawRoundRect(color, Offset(d, d), Size(size.width - 2 * d, size.height - 2 * d), CornerRadius(r), Stroke(width))
}

/**
 * Port GlassSurface: fill, pantulan vertikal (alfa 0,10 ke 0 di 60%), border 1 dp, garis kilau atas 1 dp, dan bayangan.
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
    val haze = LocalHazeState.current?.takeIf { policyBlur && tier == GlassTier.Panel }
    val scrim = LocalGlassScrim.current
    // Di atas tirai sheet, isian terang 0,60 Flutter menjadi abu-abu dan teks sekunder turun ke 4,4:1.
    val overScrim = haze != null && scrim.alpha > 0f && !colors.isDark
    val fill = tier.fill(colors, blur = haze != null).let { if (overScrim) it.copy(alpha = 0.84f) else it }
    val reflection = if (colors.isDark) HiqeoColors.Dark.textPrimary else HiqeoColors.Light.glassHighlight

    Box(
        modifier
            .then(if (tier != GlassTier.Card) Modifier.dropShadow(shape, Shadow(radius = HiqeoGlass.shadowBlur, color = colors.glassShadow, offset = DpOffset(0.dp, HiqeoGlass.shadowOffsetY))) else Modifier)
            .clip(shape)
            .then(if (onClick != null) Modifier.clickable(onClickLabel = onClickLabel, role = Role.Button, onClick = onClick) else Modifier)
            .then(
                if (haze != null) {
                    Modifier.hazeEffect(haze, hazeStyle(colors, scrim, fill))
                } else {
                    Modifier.background(fill)
                },
            )
            .then(
                if (tier != GlassTier.Card) {
                    Modifier.background(Brush.verticalGradient(0f to reflection.copy(alpha = 0.10f), 0.6f to reflection.copy(alpha = 0f)))
                } else Modifier,
            )
            .border(HiqeoGlass.border, colors.glassBorder, shape)
            .drawBehind { drawRect(colors.glassHighlight, size = Size(size.width, 1.dp.toPx())) },
        content = content,
    )
}
