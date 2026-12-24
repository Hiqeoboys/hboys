package id.nama.hiqeo.ui.components

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.text.BasicText
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorProducer
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathOperation
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.util.lerp
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.HiqeoMotion
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

/** Kepala gumpalan: `easeOutBack` dengan pantulan dibatasi 45% (≈ 4,4% jarak). */
internal fun gooeyHead(t: Float) = 1 + (HiqeoMotion.easeOutBack.transform(t) - 1) * 0.45f

/** Ekor menyusul: `Interval(0.12, 1, easeOutCubic)`. */
internal fun gooeyTail(t: Float) = HiqeoMotion.standard.transform(((t - 0.12f) / 0.88f).coerceIn(0f, 1f))

/** Bagian teks/opsi yang tertutup indikator, untuk mewarnai label sesuai posisi gumpalan. */
internal fun coverage(item: ClosedFloatingPointRange<Float>, head: ClosedFloatingPointRange<Float>, tail: ClosedFloatingPointRange<Float>): Float {
    val left = max(item.start, min(head.start, tail.start))
    val right = min(item.endInclusive, max(head.endInclusive, tail.endInclusive))
    val width = item.endInclusive - item.start
    return if (width <= 0f) 0f else ((right - left) / width).coerceIn(0f, 1f)
}

/** Kepala dan ekor disatukan leher yang menipis maksimal 15%; saat diam hanya kepala yang digambar. */
private fun DrawScope.drawGooey(head: Rect, tail: Rect, radius: Float, color: Color, morphing: Boolean, maxSeparation: Float, stretchAt: Float) {
    fun rounded(r: Rect) = RoundRect(r, CornerRadius(min(radius, r.minDimension / 2)))
    if (!morphing) {
        val r = min(radius, head.minDimension / 2)
        return drawRoundRect(color, head.topLeft, head.size, CornerRadius(r))
    }
    val path = Path.combine(PathOperation.Union, Path().apply { addRoundRect(rounded(head)) }, Path().apply { addRoundRect(rounded(tail)) })
    val separation = abs(head.center.x - tail.center.x)
    if (separation <= 0.5f) return drawPath(path, color)
    val stretch = if (maxSeparation <= 0f) 0f else (separation / (maxSeparation * stretchAt)).coerceIn(0f, 1f)
    val neck = min(head.height, tail.height) * (1 - 0.15f * stretch)
    val bridge = Rect(min(head.center.x, tail.center.x), head.center.y - neck / 2, max(head.center.x, tail.center.x), head.center.y + neck / 2)
    drawPath(Path.combine(PathOperation.Union, path, Path().apply { addRoundRect(RoundRect(bridge, CornerRadius(neck / 2))) }), color)
}

/** Gerak satu dimensi kepala + ekor; [target] baru memulai dari posisi saat ini. */
private class GooeyMotion(initial: Float) {
    val t = Animatable(1f)
    var headFrom by mutableFloatStateOf(initial)
    var tailFrom by mutableFloatStateOf(initial)
    var to by mutableFloatStateOf(initial)
    var reduced by mutableStateOf(false)
    val head get() = headFrom + (to - headFrom) * if (reduced) t.value else gooeyHead(t.value)
    val tail get() = tailFrom + (to - tailFrom) * if (reduced) t.value else gooeyTail(t.value)

    suspend fun moveTo(target: Float, durationMs: Int, reduce: Boolean) {
        if (target == to) return
        val h = head
        val l = tail
        t.snapTo(0f)
        headFrom = h
        tailFrom = l
        to = target
        reduced = reduce
        t.animateTo(1f, tween(if (reduce) 150 else durationMs, easing = LinearEasing))
    }
}

/**
 * Port `GooeySelector`: indikator `primary` yang memanjang dan menyusut seperti gumpalan (480 ms), warna label mengikuti
 * bagian yang tertutup indikator. Semua opsi sama lebar, tinggi minimal [itemHeight], area sentuh minimal 44 dp.
 * [scrollable]: lebar tiap opsi mengikuti labelnya dan baris bergulir mendatar (tab hari Cuaca rute).
 * [dot]: titik 7 dp "belum dibaca" di kanan label (tab Komunitas).
 */
@Composable
fun <T> GooeySelector(
    options: List<T>,
    selected: T,
    onSelect: (T) -> Unit,
    label: (T) -> String,
    modifier: Modifier = Modifier,
    itemHeight: Dp = 44.dp,
    gap: Dp = 0.dp,
    textStyle: TextStyle = MaterialTheme.typography.labelLarge,
    itemPadding: PaddingValues = PaddingValues(horizontal = 16.dp, vertical = 8.dp),
    scrollable: Boolean = false,
    dot: (T) -> Boolean = { false },
) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    val policy = LocalVisualEffectPolicy.current
    val index = options.indexOf(selected).coerceAtLeast(0)
    val motion = remember { GooeyMotion(index.toFloat()) }
    LaunchedEffect(index) { motion.moveTo(index.toFloat(), SELECTOR_MS, policy.reduceMotion) }
    // Tepi kiri dan kanan tiap opsi (px) dari layout; hanya dibaca saat menggambar.
    val slots = remember(options.size) { mutableStateListOf(*Array(options.size) { 0f to 0f }) }
    Row(
        modifier
            .then(if (scrollable) Modifier.horizontalScroll(rememberScrollState()) else Modifier.fillMaxWidth())
            .drawBehind {
                fun rect(position: Float): Rect {
                    val from = slots[floor(position).toInt().coerceIn(slots.indices)]
                    val to = slots[ceil(position).toInt().coerceIn(slots.indices)]
                    val t = position - floor(position)
                    return Rect(lerp(from.first, to.first, t), 0f, lerp(from.second, to.second, t), size.height)
                }
                if (slots.isEmpty()) return@drawBehind
                val morphing = policy.gooey && motion.t.isRunning
                drawGooey(rect(motion.head), rect(motion.tail), size.height / 2, c.primary, morphing, abs(rect(motion.to).left - rect(motion.headFrom).left), stretchAt = 0.6f)
            }
            .selectableGroup(),
        horizontalArrangement = Arrangement.spacedBy(gap),
    ) {
        options.forEachIndexed { i, option ->
            val span = { p: Float -> p..(p + 1f) }
            val covered = {
                val tail = if (policy.gooey && motion.t.isRunning) motion.tail else motion.head
                coverage(span(i.toFloat()), span(motion.head), span(tail))
            }
            val textColor = ColorProducer { lerpSrgb(c.textSecondary, c.onPrimary, covered()) }
            Box(
                Modifier
                    .then(if (scrollable) Modifier else Modifier.weight(1f))
                    .onPlaced { slots[i] = it.positionInParent().x.let { x -> x to x + it.size.width } }
                    .heightIn(min = itemHeight)
                    .selectable(i == index, remember { MutableInteractionSource() }, indication = null, role = Role.Tab) {
                        if (i != index) {
                            haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                            onSelect(option)
                        }
                    }
                    .padding(itemPadding),
                contentAlignment = Alignment.Center,
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    // Di baris bergulir lebarnya tidak terbatas, dan `weight` di sana memberi label lebar 0: pilnya tampil kosong.
                    val labelModifier = if (scrollable) Modifier else Modifier.weight(1f, fill = false)
                    BasicText(label(option), labelModifier, style = textStyle.copy(textAlign = TextAlign.Center), color = textColor, maxLines = if (scrollable) 1 else 2, overflow = TextOverflow.Ellipsis)
                    if (dot(option)) {
                        Box(
                            Modifier
                                .padding(start = 6.dp)
                                .size(7.dp)
                                .drawBehind { drawCircle(if (covered() > 0.5f) c.onPrimary else c.primary) }
                                .semantics { contentDescription = "Ada pesan belum dibaca" },
                        )
                    }
                }
            }
        }
    }
}

/**
 * Port `GooeySwitch`: trek 48×28 dp, knob 22 dp yang tertarik seperti gumpalan (400 ms), trek memudar 250 ms.
 * [onCheckedChange] null = hanya tampilan (barisnya yang bisa diketuk).
 */
@Composable
fun HiqeoSwitch(checked: Boolean, onCheckedChange: ((Boolean) -> Unit)?, modifier: Modifier = Modifier, enabled: Boolean = true) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    val policy = LocalVisualEffectPolicy.current
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val target = if (checked) TRACK_WIDTH - KNOB_EDGE - KNOB / 2 else KNOB_EDGE + KNOB / 2
    val motion = remember { GooeyMotion(target) }
    LaunchedEffect(target) { motion.moveTo(target, SWITCH_MS, policy.reduceMotion) }
    val track by animateColorAsState(if (checked) c.primary else c.secondary, tween(250), label = "switchTrack")
    val knob = if (checked) c.onPrimary else if (c.isDark) c.primary else c.background
    Box(
        modifier
            .then(
                if (onCheckedChange != null) {
                    Modifier
                        .minimumInteractiveComponentSize()
                        .toggleable(checked, interaction, indication = null, enabled = enabled, role = Role.Switch) {
                            haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                            onCheckedChange(it)
                        }
                } else Modifier,
            )
            .alpha(if (enabled) 1f else DISABLED_ALPHA)
            .size(TRACK_WIDTH.dp, 28.dp)
            .drawBehind {
                drawRoundRect(track, cornerRadius = CornerRadius(size.height / 2))
                val knobSize = Size((KNOB + if (pressed) 4f else 0f).dp.toPx(), KNOB.dp.toPx())
                fun rect(x: Float) = Rect(androidx.compose.ui.geometry.Offset(x.dp.toPx() - knobSize.width / 2, (size.height - knobSize.height) / 2), knobSize)
                val travel = abs(motion.to - motion.headFrom).dp.toPx()
                drawGooey(rect(motion.head), rect(motion.tail), knobSize.height / 2, knob, policy.gooey && motion.t.isRunning, travel, stretchAt = 0.5f)
            },
    )
}

private const val SELECTOR_MS = 480
private const val SWITCH_MS = 400
private const val TRACK_WIDTH = 48f
private const val KNOB = 22f
private const val KNOB_EDGE = 3f
