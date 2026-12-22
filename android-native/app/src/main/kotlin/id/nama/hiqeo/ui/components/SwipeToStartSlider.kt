package id.nama.hiqeo.ui.components

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.systemGestureExclusion
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.disabled
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import id.nama.hiqeo.R
import id.nama.hiqeo.ui.theme.HiqeoMotion
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import kotlin.math.roundToInt
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * Port `SwipeToStartSlider`: trek 58 dp, kenop 48 dp (inset 5). Melewati 84% langsung menjalankan [onCompleted] tanpa
 * menunggu jari lepas, lalu kenop kembali setelah 360 ms. Jalur geser dikecualikan dari gestur Back sistem.
 */
@Composable
fun SwipeToStartSlider(label: String, onCompleted: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    val scope = rememberCoroutineScope()
    val progress = remember { Animatable(0f) }
    var completed by remember { mutableStateOf(false) }

    suspend fun springBack() = progress.animateTo(0f, tween(SPRING_BACK_MS, easing = HiqeoMotion.standard))
    fun complete() {
        if (completed || !enabled) return
        completed = true
        haptic.performHapticFeedback(HapticFeedbackType.Confirm)
        onCompleted()
        scope.launch {
            progress.snapTo(1f)
            delay(RESET_DELAY_MS)
            completed = false
            springBack()
        }
    }

    BoxWithConstraints(
        modifier
            .fillMaxWidth()
            .height(TRACK_HEIGHT)
            .systemGestureExclusion()
            .dropShadow(CircleShape, Shadow(radius = 14.dp, color = if (c.isDark) Color(0x33000000) else Color(0x140F172A), offset = DpOffset(0.dp, 4.dp)))
            .background(c.glassFillSafe, CircleShape)
            .border(1.dp, c.hairline, CircleShape)
            .clearAndSetSemantics {
                contentDescription = label
                role = Role.Button
                if (enabled) {
                    onClick("Geser ke kanan untuk mengaktifkan") { complete(); true }
                } else {
                    stateDescription = "Terkunci"
                    disabled()
                }
            },
    ) {
        val travel = with(LocalDensity.current) { (maxWidth - INSET * 2 - THUMB).toPx() }.coerceAtLeast(1f)
        Box(
            Modifier
                .matchParentSize()
                .draggable(
                    enabled = enabled && !completed,
                    orientation = Orientation.Horizontal,
                    state = rememberDraggableState { delta ->
                        val next = (progress.value + delta / travel).coerceIn(0f, 1f)
                        if (next >= TRIGGER) complete() else if (!completed) scope.launch { progress.snapTo(next) }
                    },
                    onDragStopped = { if (!completed) springBack() },
                ),
        )
        Text(
            label,
            Modifier
                .align(Alignment.Center)
                .padding(start = INSET + THUMB + 8.dp, end = 12.dp)
                .graphicsLayer { alpha = (1f - progress.value * 1.45f).coerceIn(0f, 1f) },
            style = MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.Bold, letterSpacing = 0.1.sp),
            color = c.textPrimary.copy(alpha = if (enabled) 0.92f else 0.52f),
            maxLines = 1,
            softWrap = false,
            autoSize = TextAutoSize.StepBased(minFontSize = 9.sp, maxFontSize = MaterialTheme.typography.titleSmall.fontSize),
        )
        Box(
            Modifier
                .align(Alignment.CenterStart)
                .offset { IntOffset((INSET.toPx() + progress.value * travel).roundToInt(), 0) }
                .size(THUMB)
                .background(if (enabled) c.primary else c.primary.copy(alpha = 0.36f), CircleShape),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                painterResource(if (enabled) R.drawable.ic_lucide_arrow_right else R.drawable.ic_lucide_lock),
                contentDescription = null,
                Modifier.size(if (enabled) 20.dp else 18.dp),
                tint = if (enabled) c.onPrimary else c.onPrimary.copy(alpha = 0.78f),
            )
        }
    }
}

private val TRACK_HEIGHT = 58.dp
private val INSET = 5.dp
private val THUMB = 48.dp
private const val TRIGGER = 0.84f
private const val SPRING_BACK_MS = 240
private const val RESET_DELAY_MS = 360L
