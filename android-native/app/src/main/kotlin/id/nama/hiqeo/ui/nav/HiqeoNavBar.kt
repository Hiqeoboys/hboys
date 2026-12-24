package id.nama.hiqeo.ui.nav

import android.graphics.BlurMaskFilter
import android.os.Build
import androidx.annotation.DrawableRes
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import id.nama.hiqeo.ui.glass.LiquidGlassSurface
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.FlutterTextMotion
import id.nama.hiqeo.ui.theme.HiqeoColors
import id.nama.hiqeo.ui.theme.HiqeoMetrics
import id.nama.hiqeo.ui.theme.HiqeoMotion
import id.nama.hiqeo.ui.theme.HiqeoRadius
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.PlusJakartaSans
import kotlin.math.roundToInt
import kotlinx.coroutines.launch

/** [badge]: titik merah "ada yang belum dibaca" di pojok ikon, ikut dibacakan pembaca layar. */
data class NavBarItem(val label: String, @param:DrawableRes val icon: Int, val badge: Boolean = false)

/** Cincin yang tertinggal di posisi lensa lama; memudar dalam 500 ms. */
private class ResidualRing(val center: Float) {
    val progress = Animatable(0f)
}

/**
 * Port `HiqeoNavBar`: kaca cair 64 dp dengan lensa yang menyusut, meluncur, lalu melebar di tab tujuan. Semua gerak
 * dibaca di fase layout/gambar, jadi perpindahan tab tidak merekomposisi isi.
 */
@Composable
fun HiqeoNavBar(items: List<NavBarItem>, selected: Int, onSelect: (Int) -> Unit, modifier: Modifier = Modifier) {
    val colors = LocalHiqeoColors.current
    val policy = LocalVisualEffectPolicy.current
    val reduceMotion = policy.reduceMotion
    val base = LocalDensity.current
    // Blur `Paint` di kanvas perangkat keras baru didukung API 28; di bawahnya bayangan dilewati daripada tampil keras.
    val lensShadow = remember(colors, base.density, policy.layeredShadows) {
        if (!policy.layeredShadows || Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return@remember null
        android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
            color = colors.glassShadow.toArgb()
            maskFilter = BlurMaskFilter((7 * base.density - 0.5f) / 0.57735f, BlurMaskFilter.Blur.NORMAL)
        }
    }
    // Label dibatasi 1,3x agar lima tab tetap muat 44 dp saat ukuran teks sistem dibesarkan.
    val density = Density(base.density, base.fontScale.coerceAtMost(1.3f))
    val measurer = rememberTextMeasurer()
    val labels = remember(items.map { it.label }, density) { items.map { measurer.measure(it.label, NAV_LABEL, maxLines = 1, density = density) } }
    // Seperti `TextPainter` Flutter: lebar lensa diukur pada skala teks 1 (atau lebih besar) dan tanpa letterSpacing.
    val labelWidths = remember(items.map { it.label }, density) {
        val measure = Density(density.density, density.fontScale.coerceAtLeast(1f))
        items.map { measurer.measure(it.label, NAV_LABEL.copy(letterSpacing = 0.sp), maxLines = 1, density = measure).size.width / density.density }
    }
    val icons = items.map { painterResource(it.icon) }
    LiquidGlassSurface(
        modifier
            .fillMaxWidth()
            .padding(horizontal = HiqeoMetrics.navbarInset)
            .padding(bottom = HiqeoMetrics.navbarBottomMargin)
            .height(HiqeoMetrics.navbarHeight),
        radius = HiqeoRadius.navbar,
    ) {
        BoxWithConstraints(Modifier.fillMaxSize()) {
            val pillWidth = maxWidth.value
            fun layoutFor(active: Int) = computeNavBarLayout(pillWidth, active, items.size, labelWidths[active])

            val scope = rememberCoroutineScope()
            val progress = remember { Animatable(1f) }
            val rings = remember { mutableStateListOf<ResidualRing>() }
            var morph by remember(pillWidth, labels) { mutableStateOf(NavBarMorph.settled(layoutFor(selected), selected)) }
            LaunchedEffect(selected, pillWidth, labels) {
                if (morph.active == selected) return@LaunchedEffect
                if (reduceMotion) {
                    morph = NavBarMorph.settled(layoutFor(selected), selected)
                    progress.snapTo(1f)
                    return@LaunchedEffect
                }
                val t = progress.value
                val center = morph.lensCenter(t)
                val next = NavBarMorph(morph.slots(t), layoutFor(selected), center, morph.lensWidth(t), previous = morph.active, active = selected)
                scope.launch {
                    val ring = ResidualRing(center).also(rings::add)
                    ring.progress.animateTo(1f, tween(RING_MS, easing = LinearEasing))
                    rings.remove(ring)
                }
                progress.snapTo(0f)
                morph = next
                progress.animateTo(1f, tween(HiqeoMotion.NAVBAR_SLIDE_MS, easing = LinearEasing))
            }
            val interactions = remember(items.size) { List(items.size) { MutableInteractionSource() } }
            val presses = interactions.mapIndexed { i, source -> pressProgress(source, enabled = i != selected) }

            Spacer(
                Modifier.fillMaxSize().drawBehind {
                    val t = progress.value
                    val slots = morph.slots(t)
                    drawLensLayer(colors, lensShadow, morph, t, slots, rings, presses.map { it.value })
                    items.forEachIndexed { i, item ->
                        val slot = slots[i]
                        val active = i == morph.active
                        val fading = i == morph.previous && !active
                        val shift = (t * HiqeoMotion.NAVBAR_SLIDE_MS / ICON_COLOR_MS).coerceIn(0f, 1f)
                        val tint = when {
                            active -> lerp(colors.textSecondary, colors.textPrimary, shift)
                            fading -> lerp(colors.textPrimary, colors.textSecondary, shift)
                            else -> colors.textSecondary
                        }
                        val iconX = (slot.left + slot.iconX).dp.toPx()
                        val iconY = (size.height - ICON.dp.toPx()) / 2
                        translate(iconX, iconY) {
                            with(icons[i]) { draw(Size(ICON.dp.toPx(), ICON.dp.toPx()), colorFilter = ColorFilter.tint(tint)) }
                        }
                        if (item.badge) {
                            val c = Offset(iconX + (ICON - 4.5f).dp.toPx(), iconY + 4.5.dp.toPx())
                            drawCircle(colors.surface, 4.5.dp.toPx(), c)
                            drawCircle(colors.notificationBadge, 3.dp.toPx(), c)
                        }
                        val alpha = labelAlpha(active, fading, t)
                        if (alpha > 0f) drawLabel(labels[i], colors.textPrimary.copy(alpha = alpha), (slot.left + slot.labelX).dp.toPx())
                    }
                },
            )
            val haptic = LocalHapticFeedback.current
            Layout(
                content = {
                    items.forEachIndexed { i, item ->
                        Box(
                            Modifier
                                .semantics { contentDescription = if (item.badge) "${item.label}, ada pesan belum dibaca" else item.label }
                                .selectable(selected = i == selected, interactionSource = interactions[i], indication = null, role = Role.Tab) {
                                    haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                                    onSelect(i)
                                },
                        )
                    }
                },
                modifier = Modifier.fillMaxSize().selectableGroup(),
            ) { tabs, constraints ->
                // Area sentuh mengikuti posisi akhir, bukan gerak antara, agar ketukan beruntun tidak meleset.
                val slots = morph.target
                val placeables = tabs.mapIndexed { i, tab -> tab.measure(Constraints.fixed(slots[i].width.dp.roundToPx().coerceAtLeast(0), constraints.maxHeight)) }
                layout(constraints.maxWidth, constraints.maxHeight) { placeables.forEachIndexed { i, p -> p.place(slots[i].left.dp.toPx().roundToInt(), 0) } }
            }
        }
    }
}

/** Efek tekan tab tidak aktif: 140 ms masuk, 160 ms keluar. */
@Composable
private fun pressProgress(source: MutableInteractionSource, enabled: Boolean): Animatable<Float, *> {
    val pressed by source.collectIsPressedAsState()
    val value = remember { Animatable(0f) }
    LaunchedEffect(pressed, enabled) {
        if (pressed && enabled) value.animateTo(1f, tween(140, easing = EaseOut)) else value.animateTo(0f, tween(160, easing = EaseOut))
    }
    return value
}

private fun labelAlpha(active: Boolean, fading: Boolean, t: Float): Float {
    val ms = t * HiqeoMotion.NAVBAR_SLIDE_MS
    return when {
        active -> EaseOut.transform(((ms - 160f) / 140f).coerceIn(0f, 1f))
        fading && ms <= 100f -> 1f - EaseIn.transform(ms / 100f)
        else -> 0f
    }
}

private fun DrawScope.drawLabel(layout: TextLayoutResult, color: Color, x: Float) =
    drawText(layout, color, Offset(x, (size.height - layout.size.height) / 2))

/** `_NavBarLensPainter`: cincin sisa, lingkaran tekan, lalu lensa aktif beserta bayangannya. */
private fun DrawScope.drawLensLayer(colors: HiqeoColors, shadow: android.graphics.Paint?, morph: NavBarMorph, t: Float, slots: List<NavSlot>, rings: List<ResidualRing>, presses: List<Float>) {
    val lensFill = Color.White.copy(alpha = if (colors.isDark) 0.18f else 0.42f)
    val lensBorder = Color.White.copy(alpha = if (colors.isDark) 0.24f else 0.62f)
    val radius = (LENS_HEIGHT / 2).dp.toPx()
    val cy = size.height / 2

    fun disc(cx: Float, r: Float, alpha: Float, border: Color, stroke: Float) {
        val center = Offset(cx, cy)
        drawCircle(lensFill.copy(alpha = lensFill.alpha * alpha), r, center)
        drawCircle(border.copy(alpha = border.alpha * alpha), (r - stroke / 2).coerceAtLeast(0f), center, style = Stroke(stroke))
    }
    rings.forEach { ring ->
        val p = ((ring.progress.value - 0.12f) / 0.88f).coerceIn(0f, 1f)
        val eased = EaseOut.transform(p)
        disc(ring.center.dp.toPx(), radius * lerp(1f, 1.14f, eased), 0.95f * (1f - eased), lensBorder, 1.2.dp.toPx())
    }
    presses.forEachIndexed { i, p ->
        if (p > 0f) disc((slots[i].left + slots[i].iconX + ICON / 2).dp.toPx(), radius * lerp(0.6f, 1f, p), p, colors.hairline, 1.dp.toPx())
    }

    val width = morph.lensWidth(t).dp.toPx()
    val left = morph.lensCenter(t).dp.toPx() - width / 2
    val top = cy - radius
    if (shadow != null) {
        val dy = 4.dp.toPx()
        drawContext.canvas.nativeCanvas.drawRoundRect(left, top + dy, left + width, top + dy + 2 * radius, radius, radius, shadow)
    }
    drawRoundRect(lensFill, Offset(left, top), Size(width, 2 * radius), CornerRadius(radius))
    val half = 0.5.dp.toPx()
    drawRoundRect(lensBorder, Offset(left + half, top + half), Size(width - 2 * half, 2 * (radius - half)), CornerRadius(radius - half), Stroke(2 * half))
}

private val NAV_LABEL = TextStyle(textMotion = FlutterTextMotion, fontFamily = PlusJakartaSans, fontSize = 12.sp, fontWeight = FontWeight.Bold, lineHeight = 14.4.sp, letterSpacing = 0.25.sp)
private const val RING_MS = 500
private const val ICON_COLOR_MS = 120f

/** Flutter `Curves.easeOut` dan `Curves.easeIn`. */
private val EaseOut = CubicBezierEasing(0f, 0f, 0.58f, 1f)
private val EaseIn = CubicBezierEasing(0.42f, 0f, 1f, 1f)

/** Ruang yang harus disisakan konten tab agar tidak tertutup navbar (`AppLayout.bottomInset`, tanpa inset sistem). */
val NavBarReservedHeight = HiqeoMetrics.navbarHeight + HiqeoMetrics.navbarBottomMargin + HiqeoSpacing.lg
