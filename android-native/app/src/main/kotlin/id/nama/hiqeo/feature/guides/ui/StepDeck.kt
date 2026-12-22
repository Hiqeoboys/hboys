package id.nama.hiqeo.feature.guides.ui

import androidx.annotation.DrawableRes
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.Crossfade
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.FiniteAnimationSpec
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.rememberTransformableState
import androidx.compose.foundation.gestures.transformable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.guides.domain.FieldSketchOverlay
import id.nama.hiqeo.feature.guides.domain.GuideStep
import id.nama.hiqeo.ui.components.insetBorder
import id.nama.hiqeo.ui.components.AssetImage
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.HiqeoMotion
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
import kotlinx.coroutines.launch

// Port app/lib/features/guides/presentation/widgets/field_sketch_stepper.dart, dipakai Panduan Pemula dan Panduan
// Keselamatan. Palet sketsa (`FieldSketchPalette`) selalu gelap, apa pun tema aplikasinya.
private val SketchCanvas = Color(0xFF242B40)
private val SketchInk = Color(0xFFF2EFE9)
private val SketchInkSoft = Color(0xB8F2EFE9)
private val SketchSage = Color(0xFF6FCF97)

/** Satu langkah bergambar; [asset] = path di `assets/`. */
class DeckStep(
    val title: String,
    val instruction: String,
    val asset: String,
    val tip: String? = null,
    val warning: String? = null,
    val overlay: FieldSketchOverlay? = null,
)

internal fun GuideStep.toDeckStep() = DeckStep(title, instruction, sketchId.assetPath, tip, warning, overlay)

@Composable
private fun <T> guideSpec(millis: Int): FiniteAnimationSpec<T> =
    if (LocalVisualEffectPolicy.current.reduceMotion) snap() else tween(millis, easing = HiqeoMotion.easeInOutCubic)

/** Baris topik Open Canvas yang membuka isinya di tempat (240 ms). [overline] = kategori P3K, [note] = jumlah langkah. */
@Composable
fun GuideTopicSection(
    title: String,
    summary: String,
    expanded: Boolean,
    onToggle: () -> Unit,
    overline: String? = null,
    note: String? = null,
    content: @Composable () -> Unit,
) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    val turn by animateFloatAsState(if (expanded) 180f else 0f, guideSpec(TOPIC_MS), label = "chevron")
    Column {
        Row(
            Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(12.dp))
                .clickable(role = Role.Button, onClickLabel = if (expanded) "Tutup topik" else "Buka topik") {
                    haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                    onToggle()
                }
                .semantics { stateDescription = if (expanded) "Terbuka" else "Tertutup" }
                .padding(vertical = 15.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(Modifier.weight(1f)) {
                if (overline != null) {
                    Text(overline.uppercase(), style = hiqeoText(10.5, FontWeight.ExtraBold, spacing = 0.7), color = c.textSecondary)
                    Spacer(Modifier.height(3.dp))
                }
                Text(title, style = hiqeoText(15.5, FontWeight.ExtraBold, spacing = -0.15), color = c.textPrimary)
                Spacer(Modifier.height(3.dp))
                Text(summary, style = hiqeoText(12.8, height = 1.4), color = c.textSecondary, maxLines = if (expanded) 4 else 2, overflow = TextOverflow.Ellipsis)
            }
            Spacer(Modifier.width(10.dp))
            if (!expanded && note != null) Text(note, Modifier.padding(end = 6.dp), style = hiqeoText(11.5, FontWeight.SemiBold).tabular(), color = c.textSecondary)
            Icon(painterResource(R.drawable.ic_lucide_chevron_down), null, Modifier.size(20.dp).rotate(turn), tint = c.textSecondary)
        }
        AnimatedVisibility(expanded, enter = expandVertically(guideSpec(TOPIC_MS), Alignment.Top), exit = shrinkVertically(guideSpec(TOPIC_MS), Alignment.Top)) {
            Column(Modifier.fillMaxWidth().padding(bottom = 20.dp)) { content() }
        }
    }
}

/** Judul bagian kecil berikon di dalam topik; [trailing] dipakai deck untuk "Langkah 1/4". */
@Composable
fun GuideSectionTitle(title: String, @DrawableRes icon: Int, color: Color, trailing: String? = null) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Icon(painterResource(icon), null, Modifier.size(15.dp), tint = color)
        Spacer(Modifier.width(7.dp))
        Text(title, Modifier.weight(1f).semantics { heading() }, style = hiqeoText(12.5, FontWeight.ExtraBold, spacing = 0.2), color = color)
        if (trailing != null) {
            Text(trailing, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, style = hiqeoText(12.0, FontWeight.Bold).tabular(), color = LocalHiqeoColors.current.textSecondary)
        }
    }
}

/** Port `IllustratedStepDeck`: satu sketsa dan satu instruksi per langkah, geser atau pilih nomor; ketuk untuk memperbesar. */
@Composable
fun IllustratedStepDeck(steps: List<DeckStep>, sectionTitle: String, @DrawableRes sectionIcon: Int, accent: Color) {
    if (steps.isEmpty()) return
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    val scope = rememberCoroutineScope()
    val reduceMotion = LocalVisualEffectPolicy.current.reduceMotion
    val pager = rememberPagerState { steps.size }
    var zoom by rememberSaveable { mutableStateOf(false) }
    val current = pager.currentPage.coerceIn(steps.indices)
    fun go(page: Int) {
        haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
        scope.launch { if (reduceMotion) pager.scrollToPage(page) else pager.animateScrollToPage(page, animationSpec = tween(HiqeoMotion.FAST_MS, easing = HiqeoMotion.standard)) }
    }
    Column {
        GuideSectionTitle(sectionTitle, sectionIcon, accent, trailing = "Langkah ${current + 1}/${steps.size}")
        Spacer(Modifier.height(10.dp))
        HorizontalPager(pager, Modifier.fillMaxWidth().height(210.dp)) { page ->
            val step = steps[page]
            val shape = RoundedCornerShape(16.dp)
            Box(
                Modifier
                    .padding(1.dp)
                    .fillMaxSize()
                    .clip(shape)
                    .background(SketchCanvas)
                    .clickable(role = Role.Button) {
                        haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                        zoom = true
                    }
                    .semantics { contentDescription = "Perbesar diagram langkah: ${step.title}" },
            ) {
                AssetImage(step.asset, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
                Box(Modifier.fillMaxSize().border(1.dp, SketchInk.copy(alpha = 0.16f), shape))
                step.overlay?.let { OverlayPills(it, Modifier.padding(10.dp)) }
            }
        }
        Spacer(Modifier.height(6.dp))
        Row(verticalAlignment = Alignment.CenterVertically) {
            Row(Modifier.weight(1f).horizontalScroll(rememberScrollState()), verticalAlignment = Alignment.CenterVertically) {
                steps.indices.forEach { i ->
                    if (i > 0) Text("·", Modifier.padding(horizontal = 2.dp), style = hiqeoText(15.0, FontWeight.ExtraBold), color = c.textSecondary.copy(alpha = 0.45f))
                    StepNumber(i + 1, i == current) { go(i) }
                }
            }
            Spacer(Modifier.width(6.dp))
            StepArrow(R.drawable.ic_lucide_chevron_left, "Langkah sebelumnya", current > 0) { go(current - 1) }
            Spacer(Modifier.width(6.dp))
            StepArrow(R.drawable.ic_lucide_chevron_right, "Langkah berikutnya", current < steps.lastIndex) { go(current + 1) }
        }
        HorizontalDivider(Modifier.padding(vertical = 7.6.dp), thickness = 0.75.dp, color = c.hairline)
        Crossfade(current, animationSpec = if (reduceMotion) snap() else tween(180), label = "step") { StepText(steps[it.coerceIn(steps.indices)], it + 1) }
    }
    if (zoom) SketchZoomDialog(steps, current, onPage = { scope.launch { pager.scrollToPage(it) } }) { zoom = false }
}

@Composable
private fun StepNumber(number: Int, selected: Boolean, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    val reduceMotion = LocalVisualEffectPolicy.current.reduceMotion
    val spec: FiniteAnimationSpec<Color> = if (reduceMotion) snap() else tween(HiqeoMotion.FAST_MS)
    val fill by animateColorAsState(if (selected) c.primary else c.primary.copy(alpha = 0f), spec, label = "fill")
    val border by animateColorAsState(if (selected) c.primary else c.hairline, spec, label = "border")
    Box(
        Modifier.size(44.dp).clip(CircleShape).selectable(selected, role = Role.Tab, onClick = onClick).semantics { contentDescription = "Pilih langkah $number" },
        contentAlignment = Alignment.Center,
    ) {
        Box(Modifier.size(30.dp).background(fill, CircleShape).border(0.9.dp, border, CircleShape), contentAlignment = Alignment.Center) {
            Text(
                "$number",
                style = hiqeoText(12.5, if (selected) FontWeight.ExtraBold else FontWeight.SemiBold).tabular(),
                color = if (selected) c.onPrimary else c.textSecondary,
            )
        }
    }
}

@Composable
private fun StepArrow(@DrawableRes icon: Int, label: String, enabled: Boolean, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    Box(Modifier.size(44.dp).clip(CircleShape).clickable(enabled, role = Role.Button, onClick = onClick), contentAlignment = Alignment.Center) {
        Box(Modifier.size(34.dp).border(0.9.dp, if (enabled) c.hairline else c.hairline.copy(alpha = c.hairline.alpha * 0.45f), CircleShape), contentAlignment = Alignment.Center) {
            Icon(painterResource(icon), label, Modifier.size(17.dp), tint = if (enabled) c.textPrimary else c.textSecondary.copy(alpha = 0.38f))
        }
    }
}

@Composable
private fun StepText(step: DeckStep, number: Int) {
    val c = LocalHiqeoColors.current
    Column(Modifier.fillMaxWidth()) {
        Text(if (step.title == "Langkah $number") step.title else "$number. ${step.title}", style = hiqeoText(15.0, FontWeight.ExtraBold, height = 1.32), color = c.textPrimary)
        Spacer(Modifier.height(6.dp))
        Text(step.instruction, style = hiqeoText(14.0, height = 1.54), color = c.textPrimary)
        if (step.tip != null || step.warning != null) {
            Spacer(Modifier.height(12.dp))
            HorizontalDivider(thickness = 0.75.dp, color = c.hairline)
            Spacer(Modifier.height(10.dp))
        }
        if (step.tip != null) StepNote(step.tip, R.drawable.ic_lucide_circle_check, c.textPrimary)
        if (step.tip != null && step.warning != null) Spacer(Modifier.height(8.dp))
        if (step.warning != null) StepNote(step.warning, R.drawable.ic_lucide_circle_x, c.warningText)
    }
}

@Composable
private fun StepNote(text: String, @DrawableRes icon: Int, color: Color) {
    Row {
        Icon(painterResource(icon), null, Modifier.padding(top = 2.dp).size(16.dp), tint = color)
        Spacer(Modifier.width(8.dp))
        Text(text, Modifier.weight(1f), style = hiqeoText(13.0, FontWeight.SemiBold, height = 1.44), color = color)
    }
}

/** Pil anotasi tenda (ukuran, kru, pasak, ridge pole) di atas sketsa yang sama untuk semua ukuran. */
@Composable
private fun OverlayPills(overlay: FieldSketchOverlay, modifier: Modifier) {
    @Composable
    fun Pill(text: String, accent: Boolean = false) {
        val tint = if (accent) SketchSage else SketchInk
        val shape = RoundedCornerShape(10.dp)
        Text(
            text,
            Modifier.background(SketchCanvas.copy(alpha = 0.84f), shape).insetBorder(1.dp, tint.copy(alpha = 0.42f), shape).padding(horizontal = 8.dp, vertical = 3.dp),
            style = hiqeoText(10.5, FontWeight.Bold),
            color = tint,
        )
    }
    FlowRow(modifier, horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Pill(overlay.sizeTag, accent = true)
        Pill(overlay.personBadge)
        Pill(overlay.stakesBadge)
        if (overlay.showVestibuleRidgePole) Pill("+ Ridge Pole", accent = true)
    }
}

/** Port `FieldSketchZoomDialog`: layar penuh, geser antar-langkah, cubit 1–4×, ketuk dua kali untuk 2,4×. */
@Composable
private fun SketchZoomDialog(steps: List<DeckStep>, initial: Int, onPage: (Int) -> Unit, onDismiss: () -> Unit) {
    Dialog(onDismiss, DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        val pager = rememberPagerState(initial) { steps.size }
        var scale by remember { mutableFloatStateOf(1f) }
        var offset by remember { mutableStateOf(Offset.Zero) }
        val zoomed = scale > 1.02f
        LaunchedEffect(pager.currentPage) {
            scale = 1f
            offset = Offset.Zero
            onPage(pager.currentPage)
        }
        val step = steps[pager.currentPage.coerceIn(steps.indices)]
        Column(Modifier.fillMaxSize().background(SketchCanvas).safeDrawingPadding()) {
            Row(Modifier.padding(start = 16.dp, top = 10.dp, end = 16.dp, bottom = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text("Langkah ${pager.currentPage + 1} dari ${steps.size}", style = hiqeoText(11.5, FontWeight.Bold), color = SketchSage)
                    Text(step.title, style = hiqeoText(16.0, FontWeight.ExtraBold), color = SketchInk, maxLines = 2, overflow = TextOverflow.Ellipsis)
                }
                Spacer(Modifier.width(8.dp))
                ZoomButton(R.drawable.ic_lucide_minimize_2, "Reset zoom", Color.Transparent) {
                    scale = 1f
                    offset = Offset.Zero
                }
                Spacer(Modifier.width(4.dp))
                ZoomButton(R.drawable.ic_lucide_x, "Tutup tampilan zoom", SketchInk, onDismiss)
            }
            HorizontalPager(pager, Modifier.weight(1f), userScrollEnabled = !zoomed) { page ->
                val active = page == pager.currentPage
                var area by remember { mutableStateOf(IntSize.Zero) }
                fun clamp(value: Offset, s: Float): Offset {
                    if (s <= 1.02f) return Offset.Zero
                    val x = (s - 1) * area.width / 2 + PAN_MARGIN_PX
                    val y = (s - 1) * area.height / 2 + PAN_MARGIN_PX
                    return Offset(value.x.coerceIn(-x, x), value.y.coerceIn(-y, y))
                }
                val transform = rememberTransformableState { zoomChange, panChange, _ ->
                    scale = (scale * zoomChange).coerceIn(1f, 4f)
                    offset = clamp(offset + panChange, scale)
                }
                Box(
                    Modifier
                        .fillMaxSize()
                        .onSizeChanged { area = it }
                        .pointerInput(active) {
                            if (active) {
                                detectTapGestures(onDoubleTap = { tap ->
                                    val center = Offset(size.width / 2f, size.height / 2f)
                                    val target = if (scale > 1.05f) 1f else 2.4f
                                    scale = target
                                    offset = clamp((center - tap) * (target - 1), target)
                                })
                            }
                        }
                        // Satu jari menggeser gambar hanya saat diperbesar, supaya pager tetap menerima geseran.
                        .transformable(transform, canPan = { scale > 1.02f }, enabled = active)
                        .graphicsLayer {
                            if (active) {
                                scaleX = scale
                                scaleY = scale
                                translationX = offset.x
                                translationY = offset.y
                            }
                        },
                    contentAlignment = Alignment.Center,
                ) {
                    Box(Modifier.fillMaxWidth().aspectRatio(400f / 240f)) {
                        AssetImage(steps[page].asset, Modifier.fillMaxSize(), contentScale = ContentScale.Fit, maxWidth = 2048)
                        steps[page].overlay?.let { OverlayPills(it, Modifier.padding(10.dp)) }
                    }
                }
            }
            val shape = RoundedCornerShape(16.dp)
            Column(
                Modifier
                    .padding(start = 16.dp, top = 8.dp, end = 16.dp, bottom = 16.dp)
                    .fillMaxWidth()
                    .background(Color.White.copy(alpha = 0.08f), shape)
                    .border(1.dp, SketchInk.copy(alpha = 0.16f), shape)
                    .padding(14.dp),
            ) {
                Text(step.instruction, style = hiqeoText(13.5, height = 1.45), color = SketchInk)
                Spacer(Modifier.height(6.dp))
                Text("Geser untuk pindah langkah, cubit untuk memperbesar detail.", style = hiqeoText(11.5), color = SketchInkSoft)
            }
        }
    }
}

@Composable
private fun ZoomButton(@DrawableRes icon: Int, label: String, ring: Color, onClick: () -> Unit) {
    Box(
        Modifier
            .size(BUTTON)
            .clip(CircleShape)
            .background(ring.copy(alpha = ring.alpha * 0.08f))
            .border(1.dp, ring.copy(alpha = ring.alpha * 0.16f), CircleShape)
            .clickable(role = Role.Button, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) { Icon(painterResource(icon), label, Modifier.size(20.dp), tint = SketchInk) }
}

private val BUTTON: Dp = 44.dp
private const val TOPIC_MS = 240
private const val PAN_MARGIN_PX = 64f
