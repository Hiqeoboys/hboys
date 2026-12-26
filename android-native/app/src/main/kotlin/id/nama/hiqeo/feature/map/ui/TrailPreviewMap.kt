package id.nama.hiqeo.feature.map.ui

import android.annotation.SuppressLint
import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.mapbox.maps.EdgeInsets
import com.mapbox.maps.MapLoadingErrorType
import com.mapbox.maps.MapView
import com.mapbox.maps.Style
import com.mapbox.maps.extension.style.layers.addLayer
import com.mapbox.maps.extension.style.layers.generated.circleLayer
import id.nama.hiqeo.R
import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.core.network.internetAvailability
import id.nama.hiqeo.ui.components.HiqeoLoading
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText

/**
 * Pratinjau jalur 204 dp (`hiqeo_route_3d_map_view.dart`). Peta tidak bisa digeser agar tidak merebut gulir halaman:
 * ketukan membuka peta penuh. Pil gaya berada di kanan bawah, di luar ruang yang dipakai kamera untuk rute.
 */
@SuppressLint("Lifecycle") // Dibuang manual: pratinjau bisa hilang sebelum lifecycle layarnya berakhir.
@Composable
internal fun TrailPreviewMap(points: List<LatLng>, trailName: String, saved: Boolean, onOpen: () -> Unit, modifier: Modifier = Modifier) {
    var satellite by rememberSaveable { mutableStateOf(false) }
    var attempt by remember { mutableIntStateOf(0) }
    /** Permintaan peta yang bermasalah beserta jenis galatnya; gagal gaya menang atas gagal ubin. */
    var failure by remember { mutableStateOf<Pair<PreviewKey, MapLoadingErrorType>?>(null) }
    val context = LocalContext.current
    val online by remember(context) { context.internetAvailability() }.collectAsStateWithLifecycle(true)
    val key = PreviewKey(points, satellite, attempt)
    val issue = failure?.takeIf { it.first == key }?.second?.let { mapIssue(it == MapLoadingErrorType.STYLE, it != MapLoadingErrorType.STYLE, online, saved) }
    LaunchedEffect(online) { if (online && failure?.first == key) attempt++ }
    /** Sampai gaya pertama siap, tempatnya hanya berisi keterangan memuat, bukan kotak kosong. */
    var ready by remember { mutableStateOf(false) }
    val shape = RoundedCornerShape(20.dp)
    Box(modifier.fillMaxWidth().height(204.dp).clip(shape)) {
        AndroidView(
            // TextureView: SurfaceView tidak ikut terpotong sudut bulat maupun terbawa gulir halaman.
            factory = {
                trailMapView(it, textureView = true).apply {
                    mapboxMap.subscribeMapLoadingError { error ->
                        val shown = getTag(R.id.map_style_tag) as? PreviewKey
                        val known = failure?.takeIf { it.first == shown }?.second
                        if (shown == null || known == MapLoadingErrorType.STYLE) return@subscribeMapLoadingError
                        when (error.type) {
                            MapLoadingErrorType.STYLE -> {
                                failure = shown to error.type
                                loadBlankStyle { style ->
                                    style.drawPreviewRoute(shown.points)
                                    ready = true
                                }
                                fitPreview(shown.points, top = 58) // Rute tidak tertutup pil penjelasan.
                            }
                            MapLoadingErrorType.TILE, MapLoadingErrorType.SOURCE -> failure = shown to error.type
                            else -> Unit
                        }
                    }
                }
            },
            modifier = Modifier.fillMaxSize().alpha(if (ready) 1f else 0f),
            update = { it.showPreview(key) { ready = true } },
            onRelease = { it.onDestroy() },
        )
        if (!ready) HiqeoLoading("Memuat peta jalur…", Modifier.fillMaxSize())
        Box(Modifier.fillMaxSize().clickable(onClickLabel = "Buka peta $trailName", role = Role.Button, onClick = onOpen).border(0.75.dp, if (ready) LocalHiqeoColors.current.hairline else Color.Transparent, shape))
        if (issue != null) {
            PreviewPill(issue.title, R.drawable.ic_lucide_wifi_off, Modifier.align(Alignment.TopStart).padding(10.dp).semantics { liveRegion = LiveRegionMode.Polite })
        }
        if (ready) MapPillButton(if (satellite) "Satelit" else "Default", if (satellite) "Ganti ke peta default" else "Ganti ke peta satelit", Modifier.align(Alignment.BottomEnd).padding(6.dp)) {
            satellite = !satellite
        }
    }
}

/** `_MapPillButtonButton`: pil gelap 38 dp di kedua tema, area sentuh 48 dp. */
@Composable
internal fun MapPillButton(label: String, clickLabel: String, modifier: Modifier = Modifier, @DrawableRes icon: Int = R.drawable.ic_lucide_layers, onClick: () -> Unit) =
    PreviewPill(label, icon, modifier.minimumInteractiveComponentSize().clip(CircleShape).clickable(onClickLabel = clickLabel, role = Role.Button, onClick = onClick))

@Composable
private fun PreviewPill(label: String, @DrawableRes icon: Int, modifier: Modifier = Modifier) {
    Row(
        modifier
            .background(Color(0xCC0F172A), CircleShape)
            .border(1.dp, Color.White.copy(alpha = 0.2f), CircleShape)
            .heightIn(min = 38.dp)
            .padding(horizontal = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(painterResource(icon), contentDescription = null, Modifier.size(14.dp), tint = Color.White)
        Spacer(Modifier.width(6.dp))
        Text(label, style = hiqeoText(12.0, FontWeight.Bold, height = 1.3), color = Color.White)
    }
}

private data class PreviewKey(val points: List<LatLng>, val satellite: Boolean, val attempt: Int)

private fun MapView.showPreview(key: PreviewKey, onReady: () -> Unit) {
    if (getTag(R.id.map_style_tag) == key) return
    setTag(R.id.map_style_tag, key)
    loadTrailStyle(key.satellite) {
        it.drawPreviewRoute(key.points)
        onReady()
    }
    fitPreview(key.points, top = 30)
}

private fun MapView.fitPreview(points: List<LatLng>, top: Int) {
    val dp = resources.displayMetrics.density.toDouble()
    fitTo(points, EdgeInsets(top * dp, 30 * dp, 58 * dp, 30 * dp), maxZoom = 15.8)
}

private fun Style.drawPreviewRoute(points: List<LatLng>) {
    putSource("route", lineFeatures(listOf(points)))
    putLine("route-casing", "route", TrailColors.casing.copy(alpha = 0.85f), 7.0)
    putLine("route-line", "route", TrailColors.preview, 3.8)
    putEnds(points)
}

/** Titik hijau di awal dan merah di akhir rute. */
internal fun Style.putEnds(points: List<LatLng>) {
    listOf(Triple("start", points.firstOrNull(), TrailColors.start), Triple("end", points.lastOrNull(), TrailColors.summit)).forEach { (id, point, color) ->
        putSource(id, pointFeature(point))
        addLayer(
            circleLayer("$id-dot", id) {
                circleRadius(6.0)
                circleColor(color.toArgb())
                circleStrokeColor(Color.White.toArgb())
                circleStrokeWidth(2.0)
            },
        )
    }
}
