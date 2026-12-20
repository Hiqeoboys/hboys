package id.nama.hiqeo.feature.map.ui

import android.hardware.SensorManager
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilterChip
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
import androidx.compose.ui.res.stringResource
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
import com.mapbox.maps.extension.style.layers.generated.circleLayer
import com.mapbox.maps.extension.style.layers.generated.lineLayer
import com.mapbox.maps.extension.style.layers.generated.symbolLayer
import com.mapbox.maps.extension.style.layers.properties.generated.LineCap
import com.mapbox.maps.extension.style.layers.properties.generated.LineJoin
import com.mapbox.maps.extension.style.layers.properties.generated.TextAnchor
import com.mapbox.maps.extension.style.sources.generated.geoJsonSource
import com.mapbox.maps.extension.style.layers.addLayer
import com.mapbox.maps.extension.style.sources.addSource
import id.nama.hiqeo.BuildConfig
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.trails.domain.HeadingProvider
import id.nama.hiqeo.feature.trails.domain.TrackRoute
import id.nama.hiqeo.feature.trails.sensor.compassEvents
import id.nama.hiqeo.ui.BackTopBar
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
            is TrailLoadState.Failed -> Text(stringResource(R.string.map_gpx_failed, s.message), Modifier.align(Alignment.Center).padding(HiqeoSpacing.xl))
            is TrailLoadState.Loaded -> if (BuildConfig.MAPBOX_ACCESS_TOKEN.isBlank()) {
                Text(stringResource(R.string.map_not_configured), Modifier.align(Alignment.Center).padding(HiqeoSpacing.xl))
            } else {
                TrailMapbox(s.route)
            }
        }
        Column(Modifier.safeDrawingPadding()) {
            // Di atas peta: fill pekat tanpa blur (GlassTier.OverMap).
            GlassSurface(Modifier.padding(HiqeoSpacing.sm), tier = GlassTier.OverMap) {
                BackTopBar((state as? TrailLoadState.Loaded)?.route?.name.orEmpty(), onBack)
            }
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
        Row(Modifier.align(Alignment.BottomCenter).safeDrawingPadding().padding(HiqeoSpacing.lg)) {
            FilterChip(!satellite, { satellite = false }, { Text(stringResource(R.string.map_style_outdoors)) })
            FilterChip(satellite, { satellite = true }, { Text(stringResource(R.string.map_style_satellite)) }, Modifier.padding(start = HiqeoSpacing.sm))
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

