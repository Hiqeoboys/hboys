package id.nama.hiqeo.feature.map.ui

import android.hardware.SensorManager
import androidx.annotation.DrawableRes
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
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.mapbox.geojson.Feature
import com.mapbox.geojson.FeatureCollection
import com.mapbox.geojson.LineString
import com.mapbox.geojson.MultiLineString
import com.mapbox.geojson.Point
import com.mapbox.maps.CameraOptions
import com.mapbox.maps.EdgeInsets
import com.mapbox.maps.MapView
import com.mapbox.maps.Style
import com.mapbox.maps.extension.style.expressions.generated.Expression.Companion.get
import com.mapbox.maps.extension.style.layers.addLayer
import com.mapbox.maps.extension.style.layers.generated.circleLayer
import com.mapbox.maps.extension.style.layers.generated.lineLayer
import com.mapbox.maps.extension.style.layers.generated.symbolLayer
import com.mapbox.maps.extension.style.layers.properties.generated.LineCap
import com.mapbox.maps.extension.style.layers.properties.generated.LineJoin
import com.mapbox.maps.extension.style.layers.properties.generated.TextAnchor
import com.mapbox.maps.extension.style.sources.addSource
import com.mapbox.maps.extension.style.sources.generated.geoJsonSource
import id.nama.hiqeo.BuildConfig
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.trails.domain.HeadingProvider
import id.nama.hiqeo.feature.trails.domain.TrackRoute
import id.nama.hiqeo.feature.trails.sensor.compassEvents
import id.nama.hiqeo.ui.components.HiqeoChip
import id.nama.hiqeo.ui.components.HiqeoIconButton
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.glass.GlassSurface
import id.nama.hiqeo.ui.glass.GlassTier
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import kotlin.math.roundToInt
import kotlinx.coroutines.flow.map

@Composable
fun TrailMapScreen(onBack: () -> Unit, viewModel: TrailViewModel = hiltViewModel()) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    Box(Modifier.fillMaxSize()) {
        when (val s = state) {
            TrailLoadState.Loading -> CircularProgressIndicator(Modifier.align(Alignment.Center))
            is TrailLoadState.Failed -> MapStateView(R.drawable.ic_lucide_map_pin_off, "Jalur belum bisa dimuat", stringResource(R.string.map_gpx_failed, s.message))
            is TrailLoadState.Loaded -> if (BuildConfig.MAPBOX_ACCESS_TOKEN.isBlank()) {
                MapStateView(R.drawable.ic_lucide_map, "Peta belum siap", stringResource(R.string.map_not_configured))
            } else {
                TrailMapbox(s.route)
            }
        }
        Column(Modifier.safeDrawingPadding()) {
            MapTopBar((state as? TrailLoadState.Loaded)?.route?.name.orEmpty(), onBack)
            HeadingChip()
        }
    }
}

@Composable
private fun TrailMapbox(route: TrackRoute) {
    val colors = LocalHiqeoColors.current
    var satellite by rememberSaveable { mutableStateOf(false) }
    Box(Modifier.fillMaxSize()) {
        AndroidView(
            factory = { context -> MapView(context) },
            modifier = Modifier.fillMaxSize(),
            update = { mapView -> mapView.showTrail(route, if (satellite) Style.SATELLITE_STREETS else Style.OUTDOORS, colors.isDark) },
            // MapView memegang konteks GL dan listener; lepas bersih saat composable dibuang.
            onRelease = { it.onDestroy() },
        )
        // Pil lapisan peta di atas peta: kaca pekat tanpa blur (GlassTier.OverMap).
        GlassSurface(Modifier.align(Alignment.BottomCenter).safeDrawingPadding().padding(HiqeoSpacing.lg), tier = GlassTier.OverMap, shape = CircleShape) {
            Row(Modifier.padding(4.dp).selectableGroup(), horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(painterResource(R.drawable.ic_lucide_layers), contentDescription = null, Modifier.padding(start = 10.dp, end = 4.dp).size(18.dp), tint = colors.textSecondary)
                HiqeoChip(stringResource(R.string.map_style_outdoors), !satellite, { satellite = false })
                HiqeoChip(stringResource(R.string.map_style_satellite), satellite, { satellite = true })
            }
        }
    }
}

private fun MapView.showTrail(route: TrackRoute, styleUri: String, dark: Boolean) {
    if (getTag(R.id.map_style_tag) == styleUri) return
    setTag(R.id.map_style_tag, styleUri)
    val segments = route.simplifiedSegments.ifEmpty { route.segments }.filter { it.size >= 2 }
        .map { seg -> seg.map { Point.fromLngLat(it.lon, it.lat) } }
    val line = if (segments.size == 1) LineString.fromLngLats(segments.first()) else MultiLineString.fromLngLats(segments)
    val markers = buildList {
        route.startPoint?.let { add(Feature.fromGeometry(Point.fromLngLat(it.lon, it.lat)).apply { addStringProperty("name", "Basecamp") }) }
        route.endPoint?.let { add(Feature.fromGeometry(Point.fromLngLat(it.lon, it.lat)).apply { addStringProperty("name", "Puncak") }) }
        route.waypoints.forEach { w -> add(Feature.fromGeometry(Point.fromLngLat(w.lon, w.lat)).apply { addStringProperty("name", w.name) }) }
    }
    val lineColor = if (dark) "#F4F1EA" else "#B82934"
    mapboxMap.loadStyle(styleUri) { style ->
        style.run {
            addSource(geoJsonSource("trail") { featureCollection(FeatureCollection.fromFeature(Feature.fromGeometry(line))) })
            addLayer(
                lineLayer("trail-line", "trail") {
                    lineColor(lineColor)
                    lineWidth(4.0)
                    lineCap(LineCap.ROUND)
                    lineJoin(LineJoin.ROUND)
                },
            )
            addSource(geoJsonSource("trail-points") { featureCollection(FeatureCollection.fromFeatures(markers)) })
            addLayer(
                circleLayer("trail-points-circle", "trail-points") {
                    circleRadius(5.0)
                    circleColor(lineColor)
                    circleStrokeWidth(2.0)
                    circleStrokeColor("#FFFFFF")
                },
            )
            addLayer(
                symbolLayer("trail-points-label", "trail-points") {
                    textField(get("name"))
                    textSize(12.0)
                    textOffset(listOf(0.0, 1.2))
                    textAnchor(TextAnchor.TOP)
                    textHaloColor("#FFFFFF")
                    textHaloWidth(1.0)
                },
            )
        }
    }
    val all = segments.flatten()
    if (all.isNotEmpty()) {
        // Versi async menunggu ukuran MapView; versi sinkron dipanggil sebelum layout dan mengembalikan kamera kosong.
        mapboxMap.cameraForCoordinates(all, CameraOptions.Builder().build(), EdgeInsets(160.0, 48.0, 160.0, 48.0), null, null) {
            mapboxMap.setCamera(it)
        }
    } else {
        mapboxMap.setCamera(CameraOptions.Builder().center(Point.fromLngLat(route.bounds.center.lon, route.bounds.center.lat)).zoom(12.0).build())
    }
}

/** Arah hadap dari kompas; sensor hanya aktif selama layar ini terlihat (collectAsStateWithLifecycle). */
@Composable
private fun HeadingChip() {
    val context = LocalContext.current
    val view = LocalView.current
    val provider = remember { HeadingProvider() }
    val flow = remember(context) {
        val sensors = context.getSystemService(SensorManager::class.java)
        if (sensors == null) null
        else compassEvents(sensors) { view.display?.rotation ?: 0 }.map { e ->
            provider.updateCompassRaw(e.headingDeg, e.accuracyDeg)
            provider.currentReading
        }
    } ?: return
    val reading by flow.collectAsStateWithLifecycle(initialValue = null)
    val r = reading ?: return
    GlassSurface(Modifier.padding(horizontal = HiqeoSpacing.sm), tier = GlassTier.OverMap) {
        Column(Modifier.padding(horizontal = HiqeoSpacing.lg, vertical = HiqeoSpacing.sm)) {
            Text(stringResource(R.string.map_heading, r.headingDeg.roundToInt() % 360), style = MaterialTheme.typography.labelLarge)
            if (r.needsCalibration) Text(stringResource(R.string.map_calibrate), style = MaterialTheme.typography.bodySmall, color = LocalHiqeoColors.current.warningText)
        }
    }
}

/** Bilah atas di atas peta: tombol kembali kaca 44 dp + pil judul (`GlassTier.OverMap`, tanpa blur). */
@Composable
internal fun MapTopBar(title: String, onBack: () -> Unit) {
    Row(Modifier.fillMaxWidth().padding(horizontal = HiqeoSpacing.md, vertical = HiqeoSpacing.sm), verticalAlignment = Alignment.CenterVertically) {
        HiqeoIconButton(R.drawable.ic_lucide_chevron_left, stringResource(R.string.back), onBack, tier = GlassTier.OverMap)
        if (title.isNotBlank()) {
            Spacer(Modifier.width(HiqeoSpacing.sm))
            GlassSurface(Modifier.weight(1f, fill = false), tier = GlassTier.OverMap, shape = CircleShape) {
                Text(
                    title,
                    Modifier.padding(horizontal = 16.dp, vertical = 11.dp).semantics { heading() },
                    style = MaterialTheme.typography.titleSmall,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}

/** Status kosong/galat di tengah layar peta. */
@Composable
internal fun BoxScope.MapStateView(@DrawableRes icon: Int, title: String, message: String, actionLabel: String? = null, onAction: (() -> Unit)? = null) {
    HiqeoStateView(icon, title, message, Modifier.align(Alignment.Center).padding(HiqeoSpacing.xl), actionLabel = actionLabel, onAction = onAction)
}
