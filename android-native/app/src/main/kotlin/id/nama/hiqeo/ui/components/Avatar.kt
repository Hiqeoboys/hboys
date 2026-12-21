package id.nama.hiqeo.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.unit.Dp
import coil3.compose.AsyncImage
import id.nama.hiqeo.ui.theme.LocalHiqeoColors

/** Foto profil bulat dengan inisial sebagai cadangan. Hanya URL https yang dimuat (lewat klien Coil tanpa token). */
@Composable
fun Avatar(url: String?, label: String, size: Dp, modifier: Modifier = Modifier) {
    val colors = LocalHiqeoColors.current
    val initial = label.trim().removePrefix("@").firstOrNull()?.uppercase() ?: "?"
    Box(modifier.size(size).clip(CircleShape).background(colors.surface), contentAlignment = Alignment.Center) {
        Text(initial, style = MaterialTheme.typography.titleMedium, color = colors.textSecondary)
        url?.takeIf { it.startsWith("https://") }?.let {
            AsyncImage(model = it, contentDescription = "Foto profil $label", contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
        }
    }
}
