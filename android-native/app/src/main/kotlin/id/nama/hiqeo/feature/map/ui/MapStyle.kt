package id.nama.hiqeo.feature.map.ui

import android.graphics.Color as AndroidColor
import androidx.activity.compose.LocalActivity
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.dp
import androidx.core.view.WindowCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.mapbox.maps.MapLoadingErrorType
import com.mapbox.maps.MapView
import com.mapbox.maps.Style
import com.mapbox.maps.plugin.attribution.attribution
import com.mapbox.maps.plugin.logo.logo
import id.nama.hiqeo.core.network.internetAvailability
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import kotlinx.coroutines.delay

// Peta dasar layar penuh yang dipakai bersama oleh Peta Jalur dan Peta Riwayat.

/** Gaya peta yang sedang tampil dan masalahnya. Dibuat lewat [rememberMapStyle]. */
@Stable
internal class MapStyleState(private val mapView: MapView) {
    /** Null selama gaya dimuat; lapisan milik layar sudah terpasang begitu terisi. */
    var style by mutableStateOf<Style?>(null)
        private set
    var attempt by mutableIntStateOf(0)
        private set
    var online by mutableStateOf(true)
    var saved by mutableStateOf(false)
    var onReady: (Style) -> Unit = {}
    private var styleFailed by mutableStateOf(false)
    private var tilesFailed by mutableStateOf(false)
    private var dismissed by mutableStateOf(false)

    val issue: MapIssue? get() = mapIssue(styleFailed, tilesFailed, online, saved).takeUnless { dismissed }

    suspend fun load(satellite: Boolean) {
        style = null
        styleFailed = false
        tilesFailed = false
        dismissed = false
        mapView.loadTrailStyle(satellite, ::show)
        // Sinyal lemah bisa menggantung lama tanpa galat: jalur tetap harus tampil.
        delay(STYLE_TIMEOUT_MS)
        useBlankStyle()
    }

    fun onLoadError(type: MapLoadingErrorType) {
        when (type) {
            MapLoadingErrorType.STYLE -> useBlankStyle()
            MapLoadingErrorType.TILE, MapLoadingErrorType.SOURCE -> tilesFailed = true
            else -> Unit
        }
    }

    fun retry() {
        attempt++
    }

    /** Internet kembali: peta dasar yang tadi gagal dimuat ulang tanpa menunggu pengguna. */
    fun onOnline() {
        if (styleFailed || tilesFailed) retry()
    }

    fun dismissIssue() {
        dismissed = true
    }

    private fun show(loaded: Style) {
        onReady(loaded)
        style = loaded
    }

    private fun useBlankStyle() {
        if (style != null || styleFailed) return
        styleFailed = true
        mapView.loadBlankStyle(::show)
    }
}

private const val STYLE_TIMEOUT_MS = 15_000L
private const val MAPBOX_ATTRIBUTION_BLUE = 0xFF1E8CAB.toInt()

/** Memuat gaya peta dan lapisan layar lewat [onReady]; bidang polos bila gagal, lalu dicoba lagi saat internet kembali. */
@Composable
internal fun rememberMapStyle(mapView: MapView, satellite: Boolean, saved: Boolean, onReady: (Style) -> Unit): MapStyleState {
    val context = LocalContext.current
    val dark = LocalHiqeoColors.current.isDark
    val online by remember(context) { context.internetAvailability() }.collectAsStateWithLifecycle(true)
    val state = remember(mapView) { MapStyleState(mapView) }
    SideEffect {
        state.online = online
        state.saved = saved
        state.onReady = onReady
    }
    DisposableEffect(mapView) {
        val errors = mapView.mapboxMap.subscribeMapLoadingError { state.onLoadError(it.type) }
        onDispose { errors.cancel() }
    }
    LaunchedEffect(satellite, dark, state.attempt) { state.load(satellite) }
    LaunchedEffect(online) { if (online) state.onOnline() }
    return state
}

/** Atribusi Mapbox wajib terlihat, jadi selalu ditaruh tepat di atas panel setinggi [bottomHeight] piksel. [light]: peta di bawahnya gelap. */
@Composable
internal fun MapOrnaments(mapView: MapView, bottomHeight: Int, light: Boolean) {
    val density = LocalDensity.current
    val layoutDirection = LocalLayoutDirection.current
    val safe = WindowInsets.safeDrawing
    LaunchedEffect(bottomHeight, light) {
        with(density) {
            val bottom = safe.getBottom(this) + bottomHeight + 14.dp.toPx()
            val left = safe.getLeft(this, layoutDirection) + 16.dp.toPx()
            mapView.logo.updateSettings {
                marginBottom = bottom
                marginLeft = left
            }
            mapView.attribution.updateSettings {
                marginBottom = bottom
                marginLeft = left + 92.dp.toPx()
                iconColor = if (light) AndroidColor.WHITE else MAPBOX_ATTRIBUTION_BLUE
            }
        }
    }
    MapStatusBarIcons(darkIcons = !light)
}

/** Peta yang diredupkan masih abu-abu sedang dan satelit bisa bersalju: tanpa tirai ini ikon putih hanya ±3:1. */
@Composable
internal fun MapStatusBarScrim() =
    Box(Modifier.fillMaxWidth().background(Brush.verticalGradient(listOf(Color.Black.copy(alpha = 0.55f), Color.Transparent))).statusBarsPadding().height(20.dp))

/** Ikon status bar mengikuti terang-gelapnya peta, bukan tema aplikasi; dikembalikan saat layar ditutup. */
@Composable
private fun MapStatusBarIcons(darkIcons: Boolean) {
    val window = LocalActivity.current?.window ?: return
    DisposableEffect(window, darkIcons) {
        val controller = WindowCompat.getInsetsController(window, window.decorView)
        val previous = controller.isAppearanceLightStatusBars
        controller.isAppearanceLightStatusBars = darkIcons
        onDispose { controller.isAppearanceLightStatusBars = previous }
    }
}
