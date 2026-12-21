package id.nama.hiqeo.feature.social.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.media3.common.MediaItem
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.ui.PlayerView
import coil3.compose.AsyncImage
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.R
import id.nama.hiqeo.ui.components.HiqeoIconButton
import id.nama.hiqeo.ui.glass.GlassTier

/** Media chat hanya dari URL publik https (R2); selain itu tidak dimuat sama sekali. */
fun safeMediaUrl(url: String?): String? = url?.trim()?.takeIf { it.startsWith("https://") }

/**
 * Pemutar video chat. ExoPlayer bawaan memakai `DefaultHttpDataSource` (HttpURLConnection), jadi tidak lewat OkHttp
 * Hiqeo dan token tidak ikut ke R2. Dijeda saat ON_PAUSE dan dilepas saat keluar komposisi.
 */
@Composable
fun ChatVideoPlayer(url: String, modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val player = remember(url) {
        ExoPlayer.Builder(context).build().apply {
            setMediaItem(MediaItem.fromUri(url))
            prepare()
            playWhenReady = true
        }
    }
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    DisposableEffect(player, lifecycle) {
        val observer = LifecycleEventObserver { _, event -> if (event == Lifecycle.Event.ON_PAUSE) player.pause() }
        lifecycle.addObserver(observer)
        onDispose {
            lifecycle.removeObserver(observer)
            player.release()
        }
    }
    AndroidView(
        factory = { PlayerView(it).apply { this.player = player } },
        onRelease = { it.player = null },
        modifier = modifier,
    )
}

/** Penampil layar penuh untuk foto atau video yang diterima. */
@Composable
fun ChatMediaViewer(url: String, isVideo: Boolean, onDismiss: () -> Unit) {
    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Box(Modifier.fillMaxSize().background(Color.Black).safeDrawingPadding()) {
            if (isVideo) {
                ChatVideoPlayer(url, Modifier.fillMaxSize())
            } else {
                AsyncImage(model = url, contentDescription = "Foto di chat", contentScale = ContentScale.Fit, modifier = Modifier.fillMaxSize())
            }
            HiqeoIconButton(R.drawable.ic_lucide_x, "Tutup", onDismiss, Modifier.align(Alignment.TopEnd).padding(HiqeoSpacing.sm), tier = GlassTier.OverMap)
        }
    }
}

@Composable
fun ChatImageThumb(url: String, modifier: Modifier = Modifier) {
    AsyncImage(model = url, contentDescription = "Foto di chat", contentScale = ContentScale.Crop, modifier = modifier.fillMaxWidth())
}
