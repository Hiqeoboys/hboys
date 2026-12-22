package id.nama.hiqeo.feature.map.ui

import android.annotation.SuppressLint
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
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import com.mapbox.maps.EdgeInsets
import com.mapbox.maps.MapView
import com.mapbox.maps.extension.style.layers.addLayer
import com.mapbox.maps.extension.style.layers.generated.circleLayer
import id.nama.hiqeo.R
import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText

/**
 * Pratinjau jalur 204 dp (`hiqeo_route_3d_map_view.dart`). Peta tidak bisa digeser agar tidak merebut gulir halaman:
 * ketukan membuka peta penuh. Pil gaya berada di kanan bawah, di luar ruang yang dipakai kamera untuk rute.
 */
@SuppressLint("Lifecycle") // Dibuang manual: pratinjau bisa hilang sebelum lifecycle layarnya berakhir.
@Composable
internal fun TrailPreviewMap(points: List<LatLng>, trailName: String, onOpen: () -> Unit, modifier: Modifier = Modifier) {
    var satellite by rememberSaveable { mutableStateOf(false) }
    val shape = RoundedCornerShape(20.dp)
    Box(modifier.fillMaxWidth().height(204.dp).clip(shape).background(LocalHiqeoColors.current.secondary)) {
        AndroidView(
            // TextureView: SurfaceView tidak ikut terpotong sudut bulat maupun terbawa gulir halaman.
            factory = { context -> trailMapView(context, textureView = true) },
            modifier = Modifier.fillMaxSize(),
            update = { it.showPreview(points, satellite) },
            onRelease = { it.onDestroy() },
        )
        Box(Modifier.fillMaxSize().clickable(onClickLabel = "Buka peta $trailName", role = Role.Button, onClick = onOpen).border(0.75.dp, LocalHiqeoColors.current.hairline, shape))
        MapPillToggle(if (satellite) "Satelit" else "Default", if (satellite) "Ganti ke peta default" else "Ganti ke peta satelit", Modifier.align(Alignment.BottomEnd).padding(6.dp)) {
            satellite = !satellite
        }
    }
}

/** `_MapPillToggleButton`: pil gelap 38 dp di kedua tema, area sentuh 48 dp. */
@Composable
private fun MapPillToggle(label: String, clickLabel: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    Row(
        modifier
            .minimumInteractiveComponentSize()
            .clip(CircleShape)
            .background(Color(0xCC0F172A))
            .border(1.dp, Color.White.copy(alpha = 0.2f), CircleShape)
            .clickable(onClickLabel = clickLabel, role = Role.Button, onClick = onClick)
            .heightIn(min = 38.dp)
            .padding(horizontal = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(painterResource(R.drawable.ic_lucide_layers), contentDescription = null, Modifier.size(14.dp), tint = Color.White)
        Spacer(Modifier.width(6.dp))
        Text(label, style = hiqeoText(12.0, FontWeight.Bold, height = 1.3), color = Color.White)
    }
}

private data class PreviewKey(val points: List<LatLng>, val satellite: Boolean)

private fun MapView.showPreview(points: List<LatLng>, satellite: Boolean) {
    val key = PreviewKey(points, satellite)
    if (getTag(R.id.map_style_tag) == key) return
    setTag(R.id.map_style_tag, key)
    loadTrailStyle(satellite) { style ->
        style.putSource("route", lineFeatures(listOf(points)))
        style.putLine("route-casing", "route", TrailColors.casing.copy(alpha = 0.85f), 7.0)
        style.putLine("route-line", "route", TrailColors.preview, 3.8)
        listOf(Triple("start", points.firstOrNull(), TrailColors.start), Triple("end", points.lastOrNull(), TrailColors.summit)).forEach { (id, point, color) ->
            style.putSource(id, pointFeature(point))
            style.addLayer(
                circleLayer("$id-dot", id) {
                    circleRadius(6.0)
                    circleColor(color.toArgb())
                    circleStrokeColor(Color.White.toArgb())
                    circleStrokeWidth(2.0)
                },
            )
        }
    }
    val dp = resources.displayMetrics.density.toDouble()
    fitTo(points, EdgeInsets(30 * dp, 30 * dp, 58 * dp, 30 * dp), maxZoom = 15.8)
}
