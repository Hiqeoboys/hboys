package id.nama.hiqeo.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import id.nama.hiqeo.ui.theme.LocalHiqeoColors

// Warna sapuan cincin Plus Flutter (AnnualEnergySweepPainter), dibuat statis (K14).
private val PLUS_RIM = Brush.sweepGradient(listOf(Color(0xFFF97316), Color(0xFFFB923C), Color(0xFFEF4444), Color(0xFFF97316)))

/**
 * Foto profil bulat dengan inisial sebagai cadangan. Hanya URL https yang dimuat (lewat klien Coil tanpa token).
 * [plusRim] dari `has_plus_rim` server (atau Plus sosial penuh untuk diri sendiri): cincin 2 dp di dalam [size].
 */
@Composable
fun Avatar(url: String?, label: String, size: Dp, modifier: Modifier = Modifier, plusRim: Boolean = false, onClick: (() -> Unit)? = null) {
    val colors = LocalHiqeoColors.current
    val initial = label.trim().removePrefix("@").firstOrNull()?.uppercase() ?: "?"
    val ring = if (plusRim) Modifier.border(2.dp, PLUS_RIM, CircleShape).padding(3.dp) else Modifier
    Box(
        modifier
            .size(size)
            .then(ring)
            .clip(CircleShape)
            .then(if (onClick != null) Modifier.clickable(onClickLabel = "Lihat profil $label", role = Role.Button, onClick = onClick) else Modifier)
            .background(colors.surface)
            // Tepi `surface` memisahkan foto dari latar kartu atau mesh (seperti avatar Flutter).
            .border(1.5.dp, colors.surface, CircleShape),
        contentAlignment = Alignment.Center,
    ) {
        Text(initial, style = MaterialTheme.typography.titleMedium, color = colors.textSecondary)
        url?.takeIf { it.startsWith("https://") }?.let {
            AsyncImage(model = it, contentDescription = "Foto profil $label", contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
        }
    }
}
