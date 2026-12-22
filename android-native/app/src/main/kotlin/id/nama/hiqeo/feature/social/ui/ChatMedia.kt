package id.nama.hiqeo.feature.social.ui

import android.net.Uri
import android.os.Build
import android.view.TextureView
import androidx.activity.compose.BackHandler
import androidx.activity.compose.LocalActivity
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.view.WindowCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.media3.common.AudioAttributes
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.exoplayer.ExoPlayer
import coil3.compose.AsyncImage
import coil3.request.CachePolicy
import coil3.request.ImageRequest
import id.nama.hiqeo.R
import id.nama.hiqeo.core.network.dto.CommunityMessageDto
import id.nama.hiqeo.feature.social.domain.videoDuration
import id.nama.hiqeo.feature.social.domain.videoRemainingSeconds
import id.nama.hiqeo.ui.components.MediaError
import id.nama.hiqeo.ui.components.MediaViewerFrame
import id.nama.hiqeo.ui.components.ZoomState
import id.nama.hiqeo.ui.components.zoomed
import id.nama.hiqeo.ui.glass.LiquidGlassSurface
import id.nama.hiqeo.ui.theme.HiqeoColors
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import kotlinx.coroutines.delay

/** Media chat hanya dari URL publik https (R2); selain itu tidak dimuat sama sekali. */
fun safeMediaUrl(url: String?): String? = url?.trim()?.takeIf { it.startsWith("https://") }

/**
 * Pemutar video chat. ExoPlayer bawaan memakai `DefaultHttpDataSource` (HttpURLConnection), jadi tidak lewat OkHttp
 * Hiqeo dan token tidak ikut ke R2. Fokus audio membuat pemutar lain berhenti sendiri saat yang ini diputar.
 */
@Stable
internal class ChatPlayer(val exo: ExoPlayer, private val fallbackSec: Int?) : Player.Listener {
    var playing by mutableStateOf(false)
        private set
    var positionMs by mutableLongStateOf(0L)
        private set
    var durationMs by mutableLongStateOf((fallbackSec ?: 0) * 1000L)
        private set
    var ratio by mutableStateOf<Float?>(null)
        private set
    var muted by mutableStateOf(false)
        private set
    var failed by mutableStateOf(false)
        private set
    val remainingSec: Int get() = videoRemainingSeconds(durationMs, positionMs, playing, fallbackSec)

    fun toggle() = if (exo.isPlaying) exo.pause() else {
        // Setelah galat jaringan, putar lagi berarti memuat ulang.
        if (exo.playbackState == Player.STATE_IDLE) exo.prepare()
        failed = false
        exo.play()
    }

    fun seekTo(fraction: Float) {
        exo.seekTo((durationMs * fraction.coerceIn(0f, 1f)).toLong())
        syncPosition()
    }

    fun toggleMute() {
        muted = !muted
        exo.volume = if (muted) 0f else 1f
    }

    fun syncPosition() {
        positionMs = exo.currentPosition
        if (exo.duration > 0) durationMs = exo.duration
    }

    override fun onIsPlayingChanged(isPlaying: Boolean) {
        playing = isPlaying
        syncPosition()
    }

    override fun onPlaybackStateChanged(playbackState: Int) {
        if (playbackState == Player.STATE_ENDED) {
            // Selesai: kembali ke awal dan berhenti, seperti Flutter.
            exo.pause()
            exo.seekTo(0)
        }
        syncPosition()
    }

    override fun onVideoSizeChanged(videoSize: VideoSize) {
        if (videoSize.width > 0 && videoSize.height > 0) ratio = videoSize.width * videoSize.pixelWidthHeightRatio / videoSize.height
    }

    override fun onPlayerError(error: androidx.media3.common.PlaybackException) {
        failed = true
    }
}

/** Dijeda saat ON_PAUSE dan dilepas saat keluar komposisi. */
@Composable
internal fun rememberChatPlayer(uri: String, fallbackSec: Int?, autoplay: Boolean = true, startMs: Long = 0L): ChatPlayer {
    val context = LocalContext.current
    val player = remember(uri) {
        val exo = ExoPlayer.Builder(context).setAudioAttributes(AudioAttributes.DEFAULT, true).setHandleAudioBecomingNoisy(true).build()
        ChatPlayer(exo, fallbackSec).also {
            exo.addListener(it)
            exo.setMediaItem(MediaItem.fromUri(uri), startMs)
            exo.playWhenReady = autoplay
            exo.prepare()
        }
    }
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    DisposableEffect(player, lifecycle) {
        val observer = LifecycleEventObserver { _, event -> if (event == Lifecycle.Event.ON_PAUSE) player.exo.pause() }
        lifecycle.addObserver(observer)
        onDispose {
            lifecycle.removeObserver(observer)
            player.exo.release()
        }
    }
    LaunchedEffect(player, player.playing) {
        while (player.playing) {
            player.syncPosition()
            delay(200)
        }
    }
    return player
}

/** `TextureView` supaya sudut bulat, geseran, dan zoom ikut memotong video. [crop] mengisi kotak, selain itu utuh. */
@Composable
internal fun ChatPlayerSurface(player: ChatPlayer, modifier: Modifier = Modifier, crop: Boolean = false) {
    BoxWithConstraints(modifier.clipToBounds(), contentAlignment = Alignment.Center) {
        // ExoPlayer baru melaporkan rasio setelah punya permukaan, jadi view dipasang 1 dp dulu di atas thumbnail.
        val ratio = player.ratio
        val widthByHeight = maxHeight * (ratio ?: 1f)
        val width = if (ratio == null) 1.dp else if (crop) maxOf(maxWidth, widthByHeight) else minOf(maxWidth, widthByHeight)
        AndroidView(
            factory = { TextureView(it).also(player.exo::setVideoTextureView) },
            update = { it.keepScreenOn = player.playing },
            onRelease = player.exo::clearVideoTextureView,
            modifier = Modifier.requiredSize(width, width / (ratio ?: 1f)),
        )
    }
}

/**
 * Port `CommunityMediaViewerPage`: media di atas latar hitam (selalu palet gelap). Ketuk menyembunyikan tombol, tarik vertikal
 * menutup, cubit atau ketuk ganda memperbesar foto. Digambar di jendela yang sama supaya kaca header punya blur.
 */
@Composable
internal fun ChatMediaViewer(
    message: CommunityMessageDto,
    senderName: String,
    time: String,
    startMs: Long,
    statusBar: Dp,
    navigationBar: Dp,
    notice: ChatNotice?,
    onDismissNotice: () -> Unit,
    onSave: (() -> Unit)?,
    onShare: () -> Unit,
    onReport: (() -> Unit)?,
    onClose: () -> Unit,
) = CompositionLocalProvider(LocalHiqeoColors provides HiqeoColors.Dark) {
    val c = LocalHiqeoColors.current
    val url = safeMediaUrl(message.mediaUrl) ?: return@CompositionLocalProvider
    val isVideo = message.messageType == "video"
    var chrome by remember { mutableStateOf(true) }
    var menu by remember { mutableStateOf(false) }
    val player = if (isVideo) rememberChatPlayer(url, message.mediaDurationSec, startMs = startMs) else null
    LightStatusBarIcons()
    BackHandler(onBack = onClose)
    MediaViewerFrame(
        zoomable = !isVideo,
        onClose = onClose,
        onTap = { chrome = !chrome },
        media = { zoom ->
            if (player != null) {
                // Thumbnail menutup layar hitam sampai bingkai pertama siap.
                if (player.ratio == null) safeMediaUrl(message.mediaThumbnailUrl)?.let { AsyncImage(it, contentDescription = null, Modifier.fillMaxSize(), contentScale = ContentScale.Fit) }
                ChatPlayerSurface(player, Modifier.fillMaxSize().semantics { contentDescription = "Video dari $senderName" })
                if (player.failed) MediaError("Video belum bisa diputar. Periksa sinyal lalu coba lagi.")
            } else {
                var broken by remember { mutableStateOf(false) }
                AsyncImage(url, "Foto dari $senderName", zoom.fillMaxSize(), contentScale = ContentScale.Fit, onError = { broken = true })
                if (broken) MediaError("Foto belum bisa dimuat. Periksa sinyal lalu coba lagi.")
            }
        },
        overlay = {
            AnimatedVisibility(chrome, Modifier.fillMaxSize(), enter = fadeIn(tween(CHROME_MS)), exit = fadeOut(tween(CHROME_MS))) {
                Box(Modifier.fillMaxSize()) {
                    ChatHeaderBar(onClose, "Menu media", { menu = true }, Modifier.padding(top = statusBar)) {
                        LiquidGlassSurface(Modifier.weight(1f), 28.dp) {
                            Column(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 7.dp)) {
                                Text(senderName, style = hiqeoText(14.5, FontWeight.Bold, height = 1.2), color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                Spacer(Modifier.height(2.dp))
                                Text(time, style = hiqeoText(11.5, height = 1.2), color = c.textSecondary, maxLines = 1)
                            }
                        }
                    }
                    if (player != null) VideoBar(player, Modifier.align(Alignment.BottomCenter).padding(start = 14.dp, end = 14.dp, bottom = navigationBar + 14.dp))
                }
            }
            ChatToast(notice, statusBar, onDismissNotice)
            if (menu) {
                ChatDropdown(
                    "Menu media",
                    listOfNotNull(
                        onSave?.let { ChatMenuEntry(R.drawable.ic_material_download, "Simpan ke galeri", onClick = it) },
                        ChatMenuEntry(R.drawable.ic_material_share, "Bagikan", onClick = onShare),
                    ) + if (onReport != null) listOf(null, ChatMenuEntry(R.drawable.ic_material_flag, "Laporkan media", destructive = true, onClick = onReport)) else emptyList(),
                    statusBar,
                ) { menu = false }
            }
        },
    )
}

/** Bilah kontrol video layar penuh: putar/jeda, garis waktu, suara, dan sisa waktu. */
@Composable
private fun VideoBar(player: ChatPlayer, modifier: Modifier) {
    val c = LocalHiqeoColors.current
    LiquidGlassSurface(modifier.fillMaxWidth().pointerInput(Unit) { detectTapGestures {} }, 24.dp) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 10.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            BarButton(if (player.playing) R.drawable.ic_material_pause else R.drawable.ic_material_play_arrow, if (player.playing) "Jeda" else "Putar", 26.dp, player::toggle)
            val fraction = if (player.durationMs > 0) (player.positionMs.toFloat() / player.durationMs).coerceIn(0f, 1f) else 0f
            Box(
                Modifier
                    .weight(1f)
                    .height(44.dp)
                    .padding(horizontal = 10.dp)
                    .semantics {
                        contentDescription = "Posisi video"
                        progressBarRangeInfo = ProgressBarRangeInfo(fraction, 0f..1f)
                        setProgress { player.seekTo(it); true }
                    }
                    .pointerInput(player) {
                        awaitEachGesture {
                            val down = awaitFirstDown()
                            player.seekTo(down.position.x / size.width)
                            down.consume()
                            do {
                                val event = awaitPointerEvent()
                                event.changes.forEach {
                                    if (it.positionChange() != Offset.Zero) player.seekTo(it.position.x / size.width)
                                    it.consume()
                                }
                            } while (event.changes.any { it.pressed })
                        }
                    }
                    .drawBehind {
                        val track = 3.dp.toPx()
                        val y = size.height / 2
                        val x = size.width * fraction
                        drawRoundRect(Color.White.copy(alpha = 0.25f), Offset(0f, y - track / 2), Size(size.width, track), CornerRadius(track / 2))
                        drawRoundRect(c.textPrimary, Offset(0f, y - track / 2), Size(x, track), CornerRadius(track / 2))
                        drawCircle(c.textPrimary, 6.dp.toPx(), Offset(x, y))
                    },
            )
            BarButton(if (player.muted) R.drawable.ic_material_volume_off else R.drawable.ic_material_volume_up, if (player.muted) "Nyalakan suara" else "Bisukan video", 21.dp, player::toggleMute)
            Text(
                videoDuration(player.remainingSec),
                Modifier.background(Color.Black.copy(alpha = 0.45f), CircleShape).padding(horizontal = 8.dp, vertical = 3.dp),
                style = hiqeoText(11.0, FontWeight.SemiBold).copy(fontFeatureSettings = "tnum"),
                color = Color.White,
            )
        }
    }
}

@Composable
private fun BarButton(icon: Int, label: String, iconSize: Dp, onClick: () -> Unit) {
    Box(Modifier.size(44.dp).clickable(role = Role.Button, onClick = onClick), contentAlignment = Alignment.Center) {
        Icon(painterResource(icon), label, Modifier.size(iconSize), tint = LocalHiqeoColors.current.textPrimary)
    }
}

/**
 * Port `ChatMediaPreviewPage`: foto atau video yang akan dikirim beserta keterangannya. [bottomInset] = keyboard atau bilah
 * navigasi, mana yang lebih tinggi.
 */
@Composable
internal fun ChatMediaPreview(uri: Uri, isVideo: Boolean, statusBar: Dp, bottomInset: Dp, onClose: () -> Unit, onSend: (String) -> Unit) {
    var caption by rememberSaveable(stateSaver = TextFieldValue.Saver) { mutableStateOf(TextFieldValue("")) }
    val composerBottom = bottomInset + 12.dp
    LightStatusBarIcons()
    BackHandler(onBack = onClose)
    Box(Modifier.fillMaxSize().background(Color(0xFF0B0F1A)).pointerInput(Unit) { detectTapGestures {} }) {
        val mediaArea = Modifier.fillMaxSize().padding(bottom = composerBottom + 70.dp)
        if (isVideo) {
            val player = rememberChatPlayer(uri.toString(), fallbackSec = null, autoplay = false)
            Box(mediaArea.clickable(remember { MutableInteractionSource() }, indication = null, onClickLabel = if (player.playing) "Jeda video" else "Putar video", onClick = player::toggle), contentAlignment = Alignment.Center) {
                ChatPlayerSurface(player, Modifier.fillMaxSize())
                if (player.failed) MediaError("Video belum bisa diputar.")
                if (!player.playing && !player.failed) {
                    Box(Modifier.size(60.dp).background(Color.Black.copy(alpha = 0.54f), CircleShape).border(1.dp, Color.White.copy(alpha = 0.7f), CircleShape), contentAlignment = Alignment.Center) {
                        Icon(painterResource(R.drawable.ic_material_play_arrow), contentDescription = null, Modifier.size(36.dp), tint = Color.White)
                    }
                }
            }
            if (player.durationMs > 0) {
                Text(
                    if (player.positionMs > 0) "${clock(player.positionMs)} / ${clock(player.durationMs)}" else clock(player.durationMs),
                    Modifier
                        .align(Alignment.TopEnd)
                        .padding(top = statusBar + 18.dp, end = 16.dp)
                        .background(Color.Black.copy(alpha = 0.62f), CircleShape)
                        .border(1.dp, Color.White.copy(alpha = 0.22f), CircleShape)
                        .padding(horizontal = 11.dp, vertical = 6.dp),
                    style = hiqeoText(12.0, FontWeight.Bold).copy(fontFeatureSettings = "tnum"),
                    color = Color.White,
                )
            }
        } else {
            val zoom = remember { ZoomState(max = 3.5f) }
            val context = LocalContext.current
            // Hasil kamera selalu memakai URI yang sama; cache memori akan menampilkan foto sebelumnya.
            val request = remember(uri) { ImageRequest.Builder(context).data(uri).memoryCachePolicy(CachePolicy.DISABLED).build() }
            var broken by remember { mutableStateOf(false) }
            Box(mediaArea.clipToBounds().pointerInput(Unit) { detectTransformGestures { centroid, pan, scale, _ -> zoom.transform(size, centroid, pan, scale) } }, contentAlignment = Alignment.Center) {
                AsyncImage(request, "Foto yang akan dikirim", Modifier.fillMaxSize().zoomed(zoom), contentScale = ContentScale.Fit, onError = { broken = true })
                if (broken) MediaError("Foto tidak bisa dibuka.")
            }
        }
        Box(
            Modifier
                .padding(start = 14.dp, top = statusBar + 10.dp)
                .size(44.dp)
                .dropShadow(CircleShape, Shadow(radius = 10.dp, color = Color(0x40000000), offset = DpOffset(0.dp, 3.dp)))
                .background(Color.Black.copy(alpha = 0.58f), CircleShape)
                .border(1.dp, Color.White.copy(alpha = 0.18f), CircleShape)
                .clickable(remember { MutableInteractionSource() }, indication = null, role = Role.Button, onClick = onClose),
            contentAlignment = Alignment.Center,
        ) { Icon(painterResource(R.drawable.ic_lucide_chevron_left), "Kembali", Modifier.size(20.dp), tint = Color.White) }
        Row(Modifier.align(Alignment.BottomCenter).padding(start = 14.dp, end = 14.dp, bottom = composerBottom), verticalAlignment = Alignment.Bottom) {
            ChatInputPill(
                caption,
                { caption = it },
                hint = "Tambahkan keterangan...",
                maxLength = 500,
                modifier = Modifier.weight(1f),
                // Di atas media gelap pilnya memakai `surface`, bukan warna composer ruang chat.
                fill = if (LocalHiqeoColors.current.isDark) LocalHiqeoColors.current.surface else null,
                endPadding = 16.dp,
            )
            Spacer(Modifier.width(8.dp))
            ChatSendButton("Kirim media", enabled = true, busy = null) { onSend(caption.text) }
        }
    }
}

private fun clock(ms: Long): String {
    val s = ms / 1000
    return "%02d:%02d".format(s / 60, s % 60)
}

/** Ikon status bar terang di atas media gelap; dikembalikan saat layar ditutup. */
@Composable
private fun LightStatusBarIcons() {
    val window = LocalActivity.current?.window ?: return
    DisposableEffect(window) {
        val controller = WindowCompat.getInsetsController(window, window.decorView)
        val previous = controller.isAppearanceLightStatusBars
        controller.isAppearanceLightStatusBars = false
        onDispose { controller.isAppearanceLightStatusBars = previous }
    }
}

/** Simpan ke galeri tanpa izin penyimpanan hanya tersedia mulai API 29. */
internal val canSaveToGallery: Boolean get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q

private const val CHROME_MS = 220
