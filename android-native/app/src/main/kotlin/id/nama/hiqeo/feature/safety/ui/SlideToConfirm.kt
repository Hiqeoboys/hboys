package id.nama.hiqeo.feature.safety.ui

import androidx.compose.animation.core.animate
import androidx.compose.foundation.background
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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.res.stringResource
import id.nama.hiqeo.R
import kotlin.math.roundToInt

/** Ambang geser sama dengan SlideToCall Flutter. */
const val SLIDE_CONFIRM_THRESHOLD = 0.85f

/**
 * Geser knob sampai [SLIDE_CONFIRM_THRESHOLD] untuk konfirmasi; knob kembali ke awal setelahnya.
 * Pembaca layar tidak bisa menggeser, jadi aksi klik semantik membuka dialog konfirmasi berisi [confirmText].
 */
@Composable
fun SlideToConfirm(
    label: String,
    confirmText: String,
    onConfirm: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    color: Color = MaterialTheme.colorScheme.error,
) {
    var showDialog by rememberSaveable { mutableStateOf(false) }
    var dragX by remember { mutableFloatStateOf(0f) }
    val density = LocalDensity.current
    val knob = 56.dp
    BoxWithConstraints(
        modifier
            .fillMaxWidth()
            .height(knob + 8.dp)
            .background(if (enabled) color.copy(alpha = 0.18f) else Color.Gray.copy(alpha = 0.18f), RoundedCornerShape(50))
            .semantics(mergeDescendants = true) {
                role = Role.Button
                stateDescription = if (enabled) "" else "Tidak aktif"
                if (enabled) onClick(label) { showDialog = true; true }
            },
    ) {
        val maxTravel = with(density) { (maxWidth - knob - 8.dp).toPx() }.coerceAtLeast(1f)
        Text(
            label,
            style = MaterialTheme.typography.titleMedium,
            color = if (enabled) color else Color.Gray,
            modifier = Modifier.align(Alignment.Center).padding(start = knob),
        )
        Box(
            Modifier
                .padding(4.dp)
                .offset { IntOffset(dragX.roundToInt(), 0) }
                .size(knob)
                .background(if (enabled) color else Color.Gray, CircleShape)
                .draggable(
                    enabled = enabled,
                    orientation = Orientation.Horizontal,
                    state = rememberDraggableState { delta -> dragX = (dragX + delta).coerceIn(0f, maxTravel) },
                    onDragStopped = {
                        if (dragX >= SLIDE_CONFIRM_THRESHOLD * maxTravel) onConfirm()
                        animate(dragX, 0f) { value, _ -> dragX = value }
                    },
                ),
        )
    }
    if (showDialog) {
        AlertDialog(
            onDismissRequest = { showDialog = false },
            title = { Text(label) },
            text = { Text(confirmText) },
            confirmButton = {
                TextButton(onClick = {
                    showDialog = false
                    onConfirm()
                }) { Text(stringResource(R.string.ok)) }
            },
            dismissButton = { TextButton(onClick = { showDialog = false }) { Text(stringResource(R.string.cancel)) } },
        )
    }
}
