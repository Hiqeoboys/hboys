package id.nama.hiqeo.feature.map.ui

import android.content.Context
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import com.mapbox.bindgen.Value
import com.mapbox.geojson.Feature
import com.mapbox.geojson.FeatureCollection
import com.mapbox.geojson.LineString
import com.mapbox.geojson.Point
import com.mapbox.maps.CameraOptions
import com.mapbox.maps.EdgeInsets
import com.mapbox.maps.GlyphsRasterizationMode
import com.mapbox.maps.GlyphsRasterizationOptions
import com.mapbox.maps.MapInitOptions
import com.mapbox.maps.MapOptions
import com.mapbox.maps.MapView
import com.mapbox.maps.Style
import com.mapbox.maps.extension.style.expressions.generated.Expression.Companion.get
import com.mapbox.maps.extension.style.expressions.generated.Expression.Companion.toColor
import com.mapbox.maps.extension.style.layers.addLayer
import com.mapbox.maps.extension.style.layers.generated.backgroundLayer
import com.mapbox.maps.extension.style.layers.generated.circleLayer
import com.mapbox.maps.extension.style.layers.generated.lineLayer
import com.mapbox.maps.extension.style.layers.generated.symbolLayer
import com.mapbox.maps.extension.style.layers.properties.generated.LineCap
import com.mapbox.maps.extension.style.layers.properties.generated.LineJoin
import com.mapbox.maps.extension.style.layers.properties.generated.TextJustify
import com.mapbox.maps.extension.style.sources.addSource
import com.mapbox.maps.extension.style.sources.generated.GeoJsonSource
import com.mapbox.maps.extension.style.sources.generated.geoJsonSource
import com.mapbox.maps.extension.style.sources.generated.rasterDemSource
import com.mapbox.maps.extension.style.sources.getSourceAs
import com.mapbox.maps.extension.style.terrain.generated.removeTerrain
import com.mapbox.maps.extension.style.terrain.generated.setTerrain
import com.mapbox.maps.extension.style.terrain.generated.terrain
import com.mapbox.maps.plugin.animation.MapAnimationOptions
import com.mapbox.maps.plugin.animation.flyTo
import com.mapbox.maps.plugin.compass.compass
import com.mapbox.maps.plugin.scalebar.scalebar
import id.nama.hiqeo.core.geo.LatLng

// Potongan Mapbox yang dipakai bersama oleh pratinjau di Detail Gunung dan Peta Jalur.

/** Warna penanda rute `map_page.dart`; sama di kedua tema karena digambar di atas ubin peta. */
internal object TrailColors {
    val start = Color(0xFF22C55E)
    val post = Color(0xFFF59E0B)
    val summit = Color(0xFFEF4444)
    val guidance = Color(0xFF0EA5E9)
    val preview = Color(0xFF38BDF8)
    val casing = Color(0xFF080B12)
}

/**
 * Kompas dan bilah skala bawaan dimatikan: layar memakai tombol kaca Hiqeo. Gaya dimuat lewat [loadTrailStyle].
 *
 * Huruf label digambar HP, bukan diunduh: satu ubin menunggu semua hurufnya, jadi tanpa sinyal titik pos ikut hilang.
 */
internal fun trailMapView(context: Context, textureView: Boolean = false): MapView =
    MapView(context, MapInitOptions(context, localLabels(context), textureView = textureView, styleUri = null)).apply {
        compass.updateSettings { enabled = false }
        scalebar.updateSettings { enabled = false }
    }

private fun localLabels(context: Context): MapOptions =
    MapInitOptions.getDefaultMapOptions(context).toBuilder()
        .glyphsRasterizationOptions(localGlyphs())
        .build()

internal fun localGlyphs(): GlyphsRasterizationOptions =
    GlyphsRasterizationOptions.Builder().rasterizationMode(GlyphsRasterizationMode.ALL_GLYPHS_RASTERIZED_LOCALLY).fontFamily("sans-serif-condensed-medium").build()

internal fun MapView.loadTrailStyle(satellite: Boolean, onLoaded: (Style) -> Unit) {
    mapboxMap.loadStyle(if (satellite) Style.SATELLITE_STREETS else Style.OUTDOORS) { style ->
        style.hideBaseLabels()
        onLoaded(style)
    }
}

/**
 * Bidang polos saat gaya Mapbox tidak bisa dimuat (tanpa sinyal dan tanpa paket offline), supaya garis jalur, pos, dan
 * posisi pengguna tetap bisa digambar. Alamat `glyphs` hanya syarat lapisan label; hurufnya digambar HP.
 */
internal fun MapView.loadBlankStyle(onLoaded: (Style) -> Unit) = mapboxMap.loadStyle(BLANK_STYLE, onLoaded)

private const val BLANK_STYLE = """{"version":8,"glyphs":"mapbox://fonts/mapbox/{fontstack}/{range}.pbf","sources":{},"layers":[{"id":"land","type":"background","paint":{"background-color":"#DDE3EA"}}]}"""

/** Masalah peta dasar yang perlu dijelaskan ke pengguna. */
internal enum class MapIssue(val title: String, val message: String) {
    NotSaved("Peta dasar belum tersimpan", "Garis jalur dan posisimu tetap tampil. Unduh petanya saat ada internet."),
    LoadFailed("Peta dasar gagal dimuat", "Garis jalur dan posisimu tetap tampil. Periksa internet, lalu coba lagi."),
}

/**
 * [styleFailed]: seluruh peta dasar tidak ada. [tilesFailed]: sebagian ubin tidak ada; saat online Mapbox mengulang
 * sendiri, dan dengan paket offline itu berarti wilayah di luar paket, jadi keduanya tidak perlu pesan.
 */
internal fun mapIssue(styleFailed: Boolean, tilesFailed: Boolean, online: Boolean, saved: Boolean): MapIssue? = when {
    !online && !saved && (styleFailed || tilesFailed) -> MapIssue.NotSaved
    styleFailed -> MapIssue.LoadFailed
    else -> null
}

/** Port `hideMapboxDefaultPoiAndLabelLayers`: label dasar disembunyikan agar nama pos tidak bersaing. */
private fun Style.hideBaseLabels() {
    styleLayers
        .filter { layer -> layer.type == "symbol" || BASE_LABEL_IDS.any { it in layer.id } }
        .forEach { setStyleLayerProperty(it.id, "visibility", Value.valueOf("none")) }
}

private val BASE_LABEL_IDS = listOf("poi", "label", "settlement", "place-", "natural-point", "landmark", "road-number", "highway-shield", "transit", "airport")

internal fun LatLng.toPoint(): Point = Point.fromLngLat(lon, lat)

internal val EMPTY_FEATURES: FeatureCollection = FeatureCollection.fromFeatures(emptyList())

internal fun lineFeatures(segments: List<List<LatLng>>): FeatureCollection =
    FeatureCollection.fromFeatures(segments.filter { it.size >= 2 }.map { segment -> Feature.fromGeometry(LineString.fromLngLats(segment.map(LatLng::toPoint))) })

internal fun pointFeature(point: LatLng?): FeatureCollection = if (point == null) EMPTY_FEATURES else FeatureCollection.fromFeature(Feature.fromGeometry(point.toPoint()))

internal fun Style.putSource(id: String, data: FeatureCollection = EMPTY_FEATURES) = addSource(geoJsonSource(id) { featureCollection(data) })

internal fun Style.setData(id: String, data: FeatureCollection) {
    getSourceAs<GeoJsonSource>(id)?.featureCollection(data)
}

internal fun Style.putLine(id: String, source: String, color: Color, width: Double, dash: List<Double>? = null) = addLayer(
    lineLayer(id, source) {
        lineColor(color.toArgb())
        lineWidth(width)
        lineCap(LineCap.ROUND)
        lineJoin(LineJoin.ROUND)
        if (dash != null) lineDasharray(dash)
    },
)

/** Sumber GeoJSON sekaligus id lapisan utamanya di Peta Jalur. */
internal object TrailSource {
    const val ROUTE = "route"
    const val TRACK = "track"
    const val GUIDE = "guide"
    const val DIRECT = "direct"
    const val RING = "ring"
    const val POINTS = "points"
    const val USER = "user"
}

private const val DIM_LAYER = "dim"
private const val DEM_SOURCE = "hiqeo-dem"

/** Lapisan `map_page.dart` dari bawah ke atas. Peredup hanya mengenai ubin dasar, jadi rute dan penanda tetap terang. */
internal fun Style.addTrailLayers(route: Color, casing: Color, warning: Color) {
    addDimLayer()
    listOf(TrailSource.ROUTE, TrailSource.TRACK, TrailSource.GUIDE, TrailSource.DIRECT, TrailSource.RING, TrailSource.POINTS, TrailSource.USER).forEach { putSource(it) }
    putLine("route-casing", TrailSource.ROUTE, casing, 9.0)
    putLine("route-line", TrailSource.ROUTE, route, 4.5)
    putLine("track-casing", TrailSource.TRACK, casing, 5.5)
    putLine("track-line", TrailSource.TRACK, TrailColors.post, 3.2)
    putLine("guide-line", TrailSource.GUIDE, TrailColors.guidance, 5.5)
    putLine("guide-dash", TrailSource.GUIDE, Color.White, 2.0, dash = listOf(4.0, 8.0))
    putLine("direct-line", TrailSource.DIRECT, warning, 3.5, dash = listOf(2.0, 1.5))
    addLayer(
        circleLayer("points-dot", TrailSource.POINTS) {
            circleColor(toColor(get("color")))
            circleRadius(get("radius"))
            circleStrokeColor(Color.White.toArgb())
            circleStrokeWidth(2.5)
            // Basecamp dan puncak digambar di atas pos yang berdekatan.
            circleSortKey(get("order"))
        },
    )
    addLayer(
        circleLayer("ring-line", TrailSource.RING) {
            circleRadius(12.0)
            circleOpacity(0.0)
            circleStrokeColor(Color.White.toArgb())
            circleStrokeWidth(2.5)
        },
    )
    addLayer(
        symbolLayer("points-label", TrailSource.POINTS) {
            textField(get("name"))
            // Pasangan font bawaan gaya Outdoors, jadi ikut tersimpan dalam paket gaya offline.
            textFont(listOf("DIN Pro Medium", "Arial Unicode MS Regular"))
            textSize(12.0)
            textMaxWidth(9.0)
            textPadding(4.0)
            // Hanya di bawah atau di atas titik; label di samping terbaca seperti milik pos sebelahnya.
            textVariableAnchor(listOf("top", "bottom"))
            textRadialOffset(1.0)
            textJustify(TextJustify.AUTO)
            textColor(Color.White.toArgb())
            textHaloColor(TrailColors.casing.toArgb())
            textHaloWidth(1.8)
            textHaloBlur(0.4)
            symbolSortKey(get("priority"))
        },
    )
    addLayer(
        circleLayer("user-halo", TrailSource.USER) {
            circleRadius(18.0)
            circleColor(TrailColors.guidance.toArgb())
            circleOpacity(0.22)
        },
    )
    addLayer(
        circleLayer("user-dot", TrailSource.USER) {
            circleRadius(7.0)
            circleColor(TrailColors.guidance.toArgb())
            circleStrokeColor(Color.White.toArgb())
            circleStrokeWidth(3.0)
        },
    )
}

internal fun waypointFeatures(items: List<WaypointItem>): FeatureCollection = FeatureCollection.fromFeatures(
    items.map { item ->
        val post = item.kind == WaypointKind.Post
        Feature.fromGeometry(item.position.toPoint()).apply {
            addStringProperty("name", item.name)
            addStringProperty("color", "#%06X".format(item.kind.color.toArgb() and 0xFFFFFF))
            addNumberProperty("radius", if (post) 6 else 7)
            addNumberProperty("order", if (post) 0 else 1)
            addNumberProperty("priority", if (post) 1 else 0)
        }
    },
)

internal fun Style.addDimLayer() = addLayer(
    backgroundLayer(DIM_LAYER) {
        backgroundColor(TrailColors.casing.toArgb())
        backgroundOpacity(0.0)
    },
)

internal fun Style.setDim(on: Boolean) {
    setStyleLayerProperty(DIM_LAYER, "background-opacity", Value.valueOf(if (on) 0.35 else 0.0))
}

/** Terrain Mapbox yang DEM-nya sudah termasuk paket offline, jadi 3D juga jalan tanpa internet. */
internal fun Style.setTerrain3D(on: Boolean) {
    if (!on) {
        if (styleSourceExists(DEM_SOURCE)) removeTerrain()
        return
    }
    if (!styleSourceExists(DEM_SOURCE)) {
        addSource(
            rasterDemSource(DEM_SOURCE) {
                url("mapbox://mapbox.mapbox-terrain-dem-v1")
                tileSize(512)
                maxzoom(14)
            },
        )
    }
    setTerrain(terrain(DEM_SOURCE) { exaggeration(1.5) })
}

/**
 * Bingkai kamera ke [points]; [insets] dalam piksel. Versi async menunggu ukuran MapView siap. Bila [insets] tidak muat
 * (mode lanskap dengan panel tinggi), rute dibingkai tanpa inset supaya kamera tidak tertinggal di tampilan dunia.
 */
internal fun MapView.fitTo(points: List<LatLng>, insets: EdgeInsets, pitch: Double = 0.0, maxZoom: Double? = null, animateMs: Long = 0) {
    if (points.isEmpty()) return
    val fits = height == 0 || insets.top + insets.bottom < height * 0.85
    val camera = CameraOptions.Builder().bearing(0.0).pitch(pitch).build()
    mapboxMap.cameraForCoordinates(points.map(LatLng::toPoint), camera, if (fits) insets else EdgeInsets(0.0, 0.0, 0.0, 0.0), maxZoom, null) { target ->
        if (target.center == null) return@cameraForCoordinates
        if (animateMs == 0L) mapboxMap.setCamera(target) else mapboxMap.flyTo(target, MapAnimationOptions.mapAnimationOptions { duration(animateMs) })
    }
}
