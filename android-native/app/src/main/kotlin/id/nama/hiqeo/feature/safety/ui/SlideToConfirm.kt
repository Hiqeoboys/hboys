package id.nama.hiqeo.feature.safety.ui

import androidx.annotation.DrawableRes
import androidx.compose.animation.core.animate
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.systemGestureExclusion
import androidx.compose.material3.Button
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.R
import id.nama.hiqeo.ui.components.HiqeoDialog
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import kotlin.math.roundToInt

/** Ambang geser sama dengan SlideToCall Flutter. */
const val SLIDE_CONFIRM_THRESHOLD = 0.85f

/**
 * Geser kenop sampai [SLIDE_CONFIRM_THRESHOLD] untuk konfirmasi; kenop kembali ke awal setelahnya (K17).
 * - Jalur geser dikecualikan dari gestur Back sistem (API 29+) agar geser dari tepi kiri tidak menutup layar.
 * - Ketuk jalur atau aksi klik pembaca layar membuka dialog konfirmasi berisi [confirmText], jadi aksi kritis
 *   tidak bergantung pada geser saja.
 * - Haptik saat melewati ambang, tinggi minimal 64 dp, label maksimal 2 baris, warna nonaktif dari token.
 */
@Composable
fun SlideToConfirm(
    label: String,
    confirmText: String,
    onConfirm: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    color: Color = LocalHiqeoColors.current.warning,
    @DrawableRes icon: Int = R.drawable.ic_lucide_chevron_right,
) {
    val colors = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    var showDialog by rememberSaveable { mutableStateOf(false) }
    var dragX by remember { mutableFloatStateOf(0f) }
    var armed by remember { mutableStateOf(false) }
    val density = LocalDensity.current
    val knob = 56.dp
    val accent = if (enabled) color else colors.textSecondary
    BoxWithConstraints(
        modifier
            .fillMaxWidth()
            .heightIn(min = knob + 8.dp)
            .systemGestureExclusion()
            .clip(CircleShape)
            .background(if (enabled) color.copy(alpha = 0.16f) else colors.hairline)
            .clickable(enabled = enabled, onClickLabel = label, role = Role.Button) { showDialog = true }
            .semantics(mergeDescendants = true) { if (!enabled) stateDescription = "Tidak aktif" },
    ) {
        val maxTravel = with(density) { (maxWidth - knob - 8.dp).toPx() }.coerceAtLeast(1f)
        Text(
            label,
            style = MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.ExtraBold),
            color = if (enabled) colors.textPrimary else colors.textSecondary,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            textAlign = TextAlign.Center,
            modifier = Modifier.align(Alignment.Center).padding(start = knob + 12.dp, end = 16.dp, top = 8.dp, bottom = 8.dp),
        )
        Box(
            Modifier
                .align(Alignment.CenterStart)
                .padding(4.dp)
                .offset { IntOffset(dragX.roundToInt(), 0) }
                .size(knob)
                .background(accent, CircleShape)
                .draggable(
                    enabled = enabled,
                    orientation = Orientation.Horizontal,
                    state = rememberDraggableState { delta ->
                        dragX = (dragX + delta).coerceIn(0f, maxTravel)
                        val past = dragX >= SLIDE_CONFIRM_THRESHOLD * maxTravel
                        if (past && !armed) haptic.performHapticFeedback(HapticFeedbackType.Confirm)
                        armed = past
                    },
                    onDragStopped = {
                        if (armed) onConfirm()
                        armed = false
                        animate(dragX, 0f) { value, _ -> dragX = value }
                    },
                ),
            contentAlignment = Alignment.Center,
        ) {
            Icon(painterResource(icon), contentDescription = null, Modifier.size(24.dp), tint = colors.surface)
        }
    }
    if (showDialog) {
        HiqeoDialog(
            title = label,
            message = confirmText,
            confirmLabel = stringResource(R.string.ok),
            onConfirm = {
                showDialog = false
                onConfirm()
            },
            onDismiss = { showDialog = false },
            dismissLabel = stringResource(R.string.cancel),
        )
    }
}
