package id.nama.hiqeo.ui.components

import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.WindowInsets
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
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.R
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
