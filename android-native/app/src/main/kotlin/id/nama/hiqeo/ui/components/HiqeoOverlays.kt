package id.nama.hiqeo.ui.components

import androidx.annotation.DrawableRes
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Snackbar
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import id.nama.hiqeo.R
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.HiqeoRadius
import id.nama.hiqeo.ui.theme.LocalHiqeoColors

/**
 * Port `HiqeoSheet`: `ModalBottomSheet` beralas pekat (jendelanya tidak punya blur, isian kaca membuat teks di belakang tembus) dengan gagang 36×4 dp dan judul (+ subjudul).
 * Isi sheet di bawah judul diurus pemanggil, termasuk `imePadding` bila berisi form.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HiqeoSheet(
    title: String,
    onDismiss: () -> Unit,
    subtitle: String? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    val c = LocalHiqeoColors.current
    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        shape = RoundedCornerShape(topStart = HiqeoRadius.hero, topEnd = HiqeoRadius.hero),
        containerColor = c.surface,
        contentColor = c.textPrimary,
        dragHandle = { Box(Modifier.padding(top = 10.dp).size(36.dp, 4.dp).background(c.textSecondary.copy(alpha = 0.4f), CircleShape)) },
    ) {
        Column(Modifier.fillMaxWidth().padding(start = 20.dp, end = 20.dp, top = 14.dp, bottom = 6.dp)) {
            Text(title, Modifier.semantics { heading() }, style = MaterialTheme.typography.headlineSmall)
            if (subtitle != null) {
                Spacer(Modifier.height(2.dp))
                Text(subtitle, style = MaterialTheme.typography.bodySmall, color = c.textSecondary)
            }
        }
        content()
    }
}

/**
 * Dialog Hiqeo: panel berbingkai radius 28 dengan judul, pesan, lalu [HiqeoButton] utama dan sekunder bertumpuk
 * (pengganti `AlertDialog` + `TextButton`). [dismissLabel] null menyembunyikan tombol kedua; tombol kedua
 * menjalankan [onSecondary] bila diisi (mis. aksi hapus), selain itu [onDismiss]. Back/ketuk luar selalu [onDismiss];
 * [dismissible] false mematikannya (dialog hasil yang wajib dipilih).
 */
@Composable
fun HiqeoDialog(
    title: String,
    message: String,
    confirmLabel: String,
    onConfirm: () -> Unit,
    onDismiss: () -> Unit,
    dismissLabel: String? = "Batal",
    @DrawableRes icon: Int? = null,
    confirmEnabled: Boolean = true,
    dismissible: Boolean = true,
    onSecondary: (() -> Unit)? = null,
    content: (@Composable () -> Unit)? = null,
) {
    val c = LocalHiqeoColors.current
    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(dismissOnBackPress = dismissible, dismissOnClickOutside = dismissible)) {
        // Jendela dialog tidak punya blur, jadi alasnya harus pekat (`AlertDialog(backgroundColor: colors.surface)` di Flutter).
        TelemetrySurface(Modifier.fillMaxWidth().background(c.surface, RoundedCornerShape(HiqeoRadius.hero)), framed = true, radius = HiqeoRadius.hero, padding = PaddingValues(24.dp)) {
            if (icon != null) {
                Box(Modifier.size(48.dp).background(c.primary.copy(alpha = 0.10f), CircleShape), contentAlignment = Alignment.Center) {
                    Icon(painterResource(icon), contentDescription = null, Modifier.size(24.dp), tint = c.primary)
                }
                Spacer(Modifier.height(14.dp))
            }
            Text(title, Modifier.semantics { heading() }, style = MaterialTheme.typography.headlineSmall)
            Spacer(Modifier.height(8.dp))
            Text(message, style = MaterialTheme.typography.bodyMedium, color = c.textSecondary)
            content?.invoke()
            Spacer(Modifier.height(20.dp))
            HiqeoButton(confirmLabel, onConfirm, enabled = confirmEnabled)
            if (dismissLabel != null) {
                Spacer(Modifier.height(10.dp))
                HiqeoButton(dismissLabel, onSecondary ?: onDismiss, variant = HiqeoButtonVariant.Secondary)
            }
        }
    }
}

/** Satu `SnackbarHostState` untuk seluruh aplikasi (K8). Host-nya dipasang sekali di `HiqeoNavHost`. */
val LocalHiqeoSnackbar = staticCompositionLocalOf { SnackbarHostState() }

/** Snackbar Hiqeo: pil gelap/terang terbalik (`inverseSurface`), selalu di atas navbar dan keyboard. */
@Composable
fun HiqeoSnackbarHost(state: SnackbarHostState, modifier: Modifier = Modifier) {
    val c = LocalHiqeoColors.current
    SnackbarHost(state, modifier.windowInsetsPadding(WindowInsets.ime.union(WindowInsets.navigationBars))) { data ->
        Snackbar(data, Modifier.padding(horizontal = 16.dp), shape = RoundedCornerShape(16.dp), containerColor = c.textPrimary, contentColor = c.surface, actionColor = c.surface)
    }
}

/**
 * K8: tampilkan [message] lewat snackbar global setiap kali nilainya berubah (pengganti pesan `Text` inline yang
 * membuat isi layar melompat). [onShown] dipanggil setelah snackbar hilang, untuk mengosongkan pesan di ViewModel.
 */
@Composable
fun SnackbarEffect(message: String?, onShown: () -> Unit = {}) {
    val host = LocalHiqeoSnackbar.current
    val shown by rememberUpdatedState(onShown)
    LaunchedEffect(message) {
        if (message != null) {
            host.showSnackbar(message, withDismissAction = message.length > 60)
            shown()
        }
    }
}

/** Port `HiqeoLogo`: logo terang di tema gelap dan sebaliknya (aset 512 px, setara batas `cacheWidth` Flutter). */
@Composable
fun HiqeoLogo(modifier: Modifier = Modifier, size: Dp = 24.dp, contentDescription: String? = null) {
    val res = if (LocalHiqeoColors.current.isDark) R.drawable.hiqeo_logo_light else R.drawable.hiqeo_logo_dark
    Image(painterResource(res), contentDescription, modifier.size(size), contentScale = ContentScale.Fit)
}

/**
 * Placeholder daftar saat memuat lebih dari ±300 ms: [rows] blok kartu dengan pulsa alfa (diam saat reduce motion).
 * Spinner tetap dipakai untuk aksi tombol.
 */
@Composable
fun HiqeoSkeleton(modifier: Modifier = Modifier, rows: Int = 4, rowHeight: Dp = 64.dp) {
    val c = LocalHiqeoColors.current
    val reduce = LocalVisualEffectPolicy.current.reduceMotion
    val pulse = rememberInfiniteTransition(label = "skeleton").animateFloat(0.45f, 0.85f, infiniteRepeatable(tween(900), RepeatMode.Reverse), label = "skeletonAlpha")
    Column(modifier.fillMaxWidth().semantics { contentDescription = "Memuat" }, verticalArrangement = Arrangement.spacedBy(12.dp)) {
        repeat(rows) { i ->
            Box(
                Modifier
                    .fillMaxWidth(if (i == rows - 1) 0.6f else 1f)
                    .height(rowHeight)
                    .graphicsLayer { alpha = if (reduce) 0.65f else pulse.value }
                    .background(c.secondary, RoundedCornerShape(18.dp)),
            )
        }
    }
}
