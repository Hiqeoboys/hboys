package id.nama.hiqeo.ui.components

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animate
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateCentroid
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.lerp
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.input.pointer.util.addPointerInputChange
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import androidx.core.view.WindowCompat
import coil3.compose.AsyncImage
import dev.chrisbanes.haze.hazeSource
import dev.chrisbanes.haze.rememberHazeState
import id.nama.hiqeo.R
import id.nama.hiqeo.ui.glass.LiquidGlassSurface
import id.nama.hiqeo.ui.glass.LocalHazeState
import id.nama.hiqeo.ui.theme.HiqeoColors
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import kotlin.math.abs
import kotlinx.coroutines.launch

/** Zoom dan geser foto di sekitar titik tengah layar. */
@Stable
internal class ZoomState(private val max: Float) {
    var scale by mutableFloatStateOf(1f)
        private set
    var offset by mutableStateOf(Offset.Zero)
        private set
    val zoomed get() = scale > 1.02f

    fun transform(box: IntSize, centroid: Offset, pan: Offset, zoom: Float) {
        val next = (scale * zoom).coerceIn(1f, max)
        val center = Offset(box.width / 2f, box.height / 2f)
        set(box, next, offset * (next / scale) + (centroid - center) * (1 - next / scale) + pan)
    }

    private fun set(box: IntSize, nextScale: Float, nextOffset: Offset) {
        val limitX = box.width * (nextScale - 1) / 2
        val limitY = box.height * (nextScale - 1) / 2
        scale = nextScale
        offset = Offset(nextOffset.x.coerceIn(-limitX, limitX), nextOffset.y.coerceIn(-limitY, limitY))
    }

    /** Ketuk ganda: perbesar ke titik yang diketuk, atau kembali utuh. */
    suspend fun toggle(box: IntSize, tap: Offset) {
        val fromScale = scale
        val fromOffset = offset
        val toScale = if (zoomed) 1f else DOUBLE_TAP_ZOOM
        val toOffset = (tap - Offset(box.width / 2f, box.height / 2f)) * (1 - toScale)
        animate(0f, 1f, animationSpec = tween(220)) { t, _ ->
            set(box, fromScale + (toScale - fromScale) * t, lerp(fromOffset, if (toScale == 1f) Offset.Zero else toOffset, t))
        }
    }
}

internal fun Modifier.zoomed(state: ZoomState) = graphicsLayer {
    scaleX = state.scale
    scaleY = state.scale
    translationX = state.offset.x
    translationY = state.offset.y
}

/**
 * Penonton media layar penuh di atas latar hitam: tarik vertikal menutup, cubit atau ketuk ganda memperbesar bila
 * [zoomable], ketuk memanggil [onTap]. [media] menerima modifier zoom; [overlay] tidak ikut tergeser dan kacanya mem-blur media.
 */
@Composable
internal fun MediaViewerFrame(
    zoomable: Boolean,
    onClose: () -> Unit,
    onTap: () -> Unit,
    media: @Composable BoxScope.(Modifier) -> Unit,
    overlay: @Composable BoxScope.() -> Unit,
) {
    val close by rememberUpdatedState(onClose)
    val tapped by rememberUpdatedState(onTap)
    val haze = rememberHazeState()
    val scope = rememberCoroutineScope()
    val zoom = remember { ZoomState(max = 4f) }
    var drag by remember { mutableFloatStateOf(0f) }
    Box(
        Modifier
            .fillMaxSize()
            .pointerInput(zoomable) {
                detectTapGestures(
                    onTap = { tapped() },
                    onDoubleTap = if (zoomable) ({ tap -> scope.launch { zoom.toggle(size, tap) } }) else null,
                )
            }
            .pointerInput(zoomable) {
                val limit = MAX_DRAG.toPx()
                awaitEachGesture {
                    awaitFirstDown(requireUnconsumed = false)
                    val velocity = VelocityTracker()
                    var travel = Offset.Zero
                    var dragging = false
                    var pinched = false
                    do {
                        val event = awaitPointerEvent()
                        val pan = event.calculatePan()
                        if (zoomable && event.changes.count { it.pressed } > 1) pinched = true
                        travel += pan
                        when {
                            pinched || zoom.zoomed -> if (pinched || travel.getDistance() > viewConfiguration.touchSlop) {
                                zoom.transform(size, event.calculateCentroid().takeIf { it != Offset.Unspecified } ?: Offset.Zero, pan, event.calculateZoom())
                                event.changes.forEach { if (it.positionChange() != Offset.Zero) it.consume() }
                            }
                            else -> {
                                if (!dragging && abs(travel.y) > viewConfiguration.touchSlop && abs(travel.y) > abs(travel.x)) dragging = true
                                if (dragging) {
                                    event.changes.firstOrNull()?.let(velocity::addPointerInputChange)
                                    drag = (drag + pan.y).coerceIn(-limit, limit)
                                    event.changes.forEach { it.consume() }
                                }
                            }
                        }
                    } while (event.changes.any { it.pressed })
                    if (dragging) {
                        if (abs(drag) > CLOSE_DRAG.toPx() || abs(velocity.calculateVelocity().y) > CLOSE_VELOCITY.toPx()) {
                            close()
                        } else {
                            val from = drag
                            scope.launch { animate(from, 0f, animationSpec = tween(180)) { value, _ -> drag = value } }
                        }
                    }
                }
            },
    ) {
        val pulled = { density: Float -> (abs(drag) / (220 * density)).coerceIn(0f, 1f) }
        Box(Modifier.fillMaxSize().hazeSource(haze).drawBehind { drawRect(Color.Black, alpha = (1f - pulled(density) * 0.65f).coerceIn(0.25f, 1f)) }) {
            Box(
                Modifier.fillMaxSize().graphicsLayer {
                    translationY = drag
                    scaleX = 1f - pulled(density) * 0.14f
                    scaleY = scaleX
                },
                contentAlignment = Alignment.Center,
            ) { media(Modifier.zoomed(zoom)) }
        }
        CompositionLocalProvider(LocalHazeState provides haze) { overlay() }
    }
}

@Composable
internal fun MediaError(text: String, onRetry: (() -> Unit)? = null) = Column(horizontalAlignment = Alignment.CenterHorizontally) {
    Text(text, Modifier.padding(horizontal = 16.dp).background(Color(0x99000000), CircleShape).padding(horizontal = 16.dp, vertical = 10.dp), style = hiqeoText(12.5, FontWeight.SemiBold), color = Color.White, textAlign = TextAlign.Center)
    if (onRetry != null) HiqeoPillButton("Coba lagi", onRetry, Modifier.padding(top = 8.dp))
}

/** Foto penuh layar; gagal dimuat menampilkan pesan dan tombol muat ulang. */
@Composable
internal fun ViewerPhoto(url: String, description: String, modifier: Modifier) {
    var attempt by remember { mutableIntStateOf(0) }
    var broken by remember(attempt) { mutableStateOf(false) }
    key(attempt) { AsyncImage(url, description, modifier, contentScale = ContentScale.Fit, onError = { broken = true }) }
    if (broken) MediaError("Foto belum bisa dimuat. Periksa sinyal lalu coba lagi.") { attempt++ }
}

/**
 * Port `FullscreenAvatarViewerPage`: foto profil penuh dengan pil nama. Dipasang di jendela dialog supaya juga menutup navbar
 * tab Profil. Hanya untuk foto `https://`; tanpa foto pemanggil tidak memasang ketukan.
 */
@Composable
fun AvatarViewer(url: String, name: String, official: Boolean, onDismiss: () -> Unit) {
    ViewerDialog(onDismiss) {
        var chrome by remember { mutableStateOf(true) }
        MediaViewerFrame(
            zoomable = true,
            onClose = onDismiss,
            onTap = { chrome = !chrome },
            media = { zoom -> ViewerPhoto(url, "Foto profil $name", zoom.fillMaxSize()) },
            overlay = {
                AnimatedVisibility(chrome, enter = fadeIn(tween(220)), exit = fadeOut(tween(220))) {
                    Row(Modifier.fillMaxWidth().safeDrawingPadding().padding(horizontal = 14.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                        HiqeoIconButton(R.drawable.ic_lucide_chevron_left, "Tutup foto", onDismiss)
                        Spacer(Modifier.width(8.dp))
                        LiquidGlassSurface(Modifier, 28.dp) {
                            Row(Modifier.padding(horizontal = 16.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                                Text(name, Modifier.weight(1f, fill = false), style = hiqeoText(15.0, FontWeight.Bold), color = LocalHiqeoColors.current.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                if (official) {
                                    Spacer(Modifier.width(6.dp))
                                    OfficialBadge(size = 17.dp)
                                }
                            }
                        }
                    }
                }
            },
        )
    }
}

/**
 * Foto Jejak penuh layar, digeser ke samping bila lebih dari satu. Saat foto diperbesar, geseran menggerakkan fotonya dulu.
 */
@Composable
internal fun PhotoPagerViewer(urls: List<String>, description: String, onDismiss: () -> Unit) {
    ViewerDialog(onDismiss) {
        val pager = rememberPagerState { urls.size }
        HorizontalPager(pager, Modifier.fillMaxSize()) { page ->
            MediaViewerFrame(
                zoomable = true,
                onClose = onDismiss,
                onTap = {},
                media = { zoom -> ViewerPhoto(urls[page], "$description, foto ${page + 1} dari ${urls.size}", zoom.fillMaxSize()) },
                overlay = {},
            )
        }
        Row(Modifier.fillMaxWidth().safeDrawingPadding().padding(horizontal = 14.dp, vertical = 6.dp), Arrangement.SpaceBetween, Alignment.CenterVertically) {
            HiqeoIconButton(R.drawable.ic_lucide_chevron_left, "Tutup foto", onDismiss)
            if (urls.size > 1) PhotoCounter(pager.currentPage + 1, urls.size)
        }
    }
}

/** "1/3" di atas foto; alas gelap menjaga keterbacaannya di foto terang. */
@Composable
internal fun PhotoCounter(current: Int, total: Int, modifier: Modifier = Modifier) {
    Text("$current/$total", modifier.background(Color(0x99000000), CircleShape).padding(horizontal = 10.dp, vertical = 5.dp), style = hiqeoText(12.0, FontWeight.Bold), color = Color.White)
}

/** Jendela penampil foto: latar gelap dan ikon status bar terang di kedua tema, muncul dengan memudar. */
@Composable
private fun ViewerDialog(onDismiss: () -> Unit, content: @Composable BoxScope.() -> Unit) {
    if (!LocalTabActive.current) return
    Dialog(onDismiss, DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        val view = LocalView.current
        SideEffect {
            val window = (view.parent as? DialogWindowProvider)?.window ?: return@SideEffect
            window.setDimAmount(0f)
            WindowCompat.getInsetsController(window, view).isAppearanceLightStatusBars = false
        }
        val appear = remember { Animatable(0f) }
        LaunchedEffect(Unit) { appear.animateTo(1f, tween(240)) }
        CompositionLocalProvider(LocalHiqeoColors provides HiqeoColors.Dark) {
            Box(Modifier.fillMaxSize().graphicsLayer { alpha = appear.value }, content = content)
        }
    }
}

private const val DOUBLE_TAP_ZOOM = 2.5f
private val MAX_DRAG = 420.dp
private val CLOSE_DRAG = 110.dp
private val CLOSE_VELOCITY = 650.dp
