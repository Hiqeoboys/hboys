package id.nama.hiqeo.ui.components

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
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Snackbar
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.R
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.filterNotNull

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
 * K8: tampilkan [message] lewat snackbar global (pengganti pesan `Text` inline yang membuat isi layar melompat). [onShown]
 * wajib mengosongkan pesan di pemiliknya dan dipanggil tepat saat snackbar tampil, lihat [showEach].
 */
@Composable
fun SnackbarEffect(message: String?, onShown: () -> Unit) {
    val host = LocalHiqeoSnackbar.current
    val latest by rememberUpdatedState(message)
    val shown by rememberUpdatedState(onShown)
    LaunchedEffect(host) { showEach(snapshotFlow { latest }, { shown() }) { host.showSnackbar(it, withDismissAction = it.length > 60) } }
}

/**
 * Pesan dikosongkan sebelum ditampilkan, bukan sesudahnya: teks yang sama bisa muncul lagi pada kejadian berikutnya, dan
 * rotasi di tengah tampilan tidak mengulangnya. Pengosongan itu tidak menutup snackbar; pesan baru menggantikannya.
 */
internal suspend fun showEach(messages: Flow<String?>, onShown: () -> Unit, show: suspend (String) -> Unit) =
    messages.filterNotNull().collectLatest {
        onShown()
        show(it)
    }

/** Port `HiqeoLogo`: logo terang di tema gelap dan sebaliknya (aset 512 px, setara batas `cacheWidth` Flutter). */
@Composable
fun HiqeoLogo(modifier: Modifier = Modifier, size: Dp = 24.dp, contentDescription: String? = null) {
    val res = if (LocalHiqeoColors.current.isDark) R.drawable.hiqeo_logo_light else R.drawable.hiqeo_logo_dark
    Image(painterResource(res), contentDescription, modifier.size(size), contentScale = ContentScale.Fit)
}

/** Placeholder daftar: [rows] blok kartu setinggi [rowHeight]. */
@Composable
fun HiqeoSkeleton(modifier: Modifier = Modifier, rows: Int = 4, rowHeight: Dp = 64.dp) = HiqeoSkeleton(modifier) {
    repeat(rows) { i -> SkeletonBlock(Modifier.fillMaxWidth(if (i == rows - 1) 0.6f else 1f).height(rowHeight)) }
}

/**
 * Placeholder saat memuat lebih dari ±300 ms. [content] disusun dari [SkeletonBlock] dan [SkeletonRow] mengikuti bentuk isi
 * aslinya, lalu berdenyut bersama (diam saat reduce motion). Spinner tetap dipakai untuk aksi tombol.
 */
@Composable
fun HiqeoSkeleton(modifier: Modifier = Modifier, spacing: Dp = 12.dp, content: @Composable ColumnScope.() -> Unit) {
    val reduce = LocalVisualEffectPolicy.current.reduceMotion
    val pulse = rememberInfiniteTransition(label = "skeleton").animateFloat(0.45f, 0.85f, infiniteRepeatable(tween(900), RepeatMode.Reverse), label = "skeletonAlpha")
    Column(
        modifier.fillMaxWidth().semantics { contentDescription = "Memuat" }.graphicsLayer { alpha = if (reduce) 0.65f else pulse.value },
        verticalArrangement = Arrangement.spacedBy(spacing),
        content = content,
    )
}

@Composable
fun SkeletonBlock(modifier: Modifier, radius: Dp = 18.dp, color: Color = LocalHiqeoColors.current.secondary) {
    Box(modifier.background(color, RoundedCornerShape(radius)))
}

/** Baris daftar: lingkaran [leading] (avatar, ikon, atau lencana) lalu judul dan keterangan. */
@Composable
fun SkeletonRow(leading: Dp, modifier: Modifier = Modifier) {
    Row(modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        SkeletonBlock(Modifier.size(leading), leading / 2)
        SkeletonLines(Modifier.weight(1f))
    }
}

/** Judul dan satu baris keterangan. */
@Composable
fun SkeletonLines(modifier: Modifier = Modifier) {
    Column(modifier, Arrangement.spacedBy(8.dp)) {
        SkeletonBlock(Modifier.fillMaxWidth(0.5f).height(14.dp), 7.dp)
        SkeletonBlock(Modifier.fillMaxWidth(0.85f).height(12.dp), 6.dp)
    }
}
