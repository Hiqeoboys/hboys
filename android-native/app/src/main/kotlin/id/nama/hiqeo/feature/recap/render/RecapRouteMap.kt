package id.nama.hiqeo.feature.recap.render

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.PointF
import android.graphics.RectF
import android.graphics.Typeface
import com.mapbox.geojson.Point
import com.mapbox.maps.CameraOptions
import com.mapbox.maps.MapSnapshotOptions
import com.mapbox.maps.Size
import com.mapbox.maps.SnapshotOverlayOptions
import com.mapbox.maps.Snapshotter
import com.mapbox.maps.Style
import id.nama.hiqeo.BuildConfig
import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.feature.map.ui.localGlyphs
import kotlin.coroutines.resume
import kotlin.math.PI
import kotlin.math.atan
import kotlin.math.ln
import kotlin.math.log2
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sinh
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Kamera utara di atas untuk gambar berukuran [width] × [height] piksel. Pusatnya dalam satuan Mercator 0..1, dan [scale]
 * adalah lebar seluruh dunia dalam piksel gambar, jadi titik rute jatuh tepat di jalannya pada gambar Mapbox.
 */
internal class RouteCamera private constructor(private val centerX: Double, private val centerY: Double, private val scale: Double, val width: Int, val height: Int) {
    val center: LatLng get() = LatLng(atan(sinh(PI * (1 - 2 * centerY))) * 180 / PI, centerX * 360 - 180)
    val zoom: Double get() = log2(scale / (TILE * MAP_PIXEL_RATIO))

    fun project(p: LatLng) = PointF(((mercatorX(p.lon) - centerX) * scale + width / 2.0).toFloat(), ((mercatorY(p.lat) - centerY) * scale + height / 2.0).toFloat())

    companion object {
        /** Seluruh [path] masuk ke bidang yang tersisa setelah dikurangi tepi [side], [top], dan [bottom]. */
        fun fit(path: List<LatLng>, width: Int, height: Int, side: Float, top: Float, bottom: Float): RouteCamera {
            val xs = path.map { mercatorX(it.lon) }
            val ys = path.map { mercatorY(it.lat) }
            val spanX = (xs.max() - xs.min()).coerceAtLeast(1e-9)
            val spanY = (ys.max() - ys.min()).coerceAtLeast(1e-9)
            val scale = min(min((width - 2 * side) / spanX, (height - top - bottom) / spanY), TILE * MAP_PIXEL_RATIO * 2.0.pow(MAX_ZOOM))
            // Tepi atas dan bawah tidak sama tebal, jadi pusat gambar digeser dari pusat rute.
            return RouteCamera((xs.max() + xs.min()) / 2, (ys.max() + ys.min()) / 2 - (top - bottom) / 2 / scale, scale, width, height)
        }
    }
}

private const val TILE = 512.0

/** Ubin digambar dua kali lebih besar supaya garis dan label peta terbaca saat video 1080 px dilihat di layar HP. */
private const val MAP_PIXEL_RATIO = 2f
private const val MAX_ZOOM = 15.5
private const val MAP_TIMEOUT_MS = 20_000L

private fun mercatorX(lon: Double) = (lon + 180) / 360

private fun mercatorY(lat: Double): Double {
    val s = sin(lat * PI / 180).coerceIn(-0.9999, 0.9999)
    return 0.5 - ln((1 + s) / (1 - s)) / (4 * PI)
}

/**
 * Gambar peta Mapbox untuk [camera]; null bila gagal atau terlalu lama. Paket offline ikut terbaca. Logo digambar Mapbox di
 * atas peredup, tetapi teks atribusinya digambar sendiri: di gambar sesempit ini kotak bawaan Mapbox menutupi logonya.
 */
internal suspend fun captureRouteMap(context: Context, camera: RouteCamera, satellite: Boolean): Bitmap? = withContext(Dispatchers.Main) {
    if (BuildConfig.MAPBOX_ACCESS_TOKEN.isBlank()) return@withContext null
    val options = MapSnapshotOptions.Builder()
        // Dalam piksel gambar, bukan titik logis: pixelRatio hanya mengubah tebal garis, ukuran label, dan arti zoom.
        .size(Size(camera.width.toFloat(), camera.height.toFloat()))
        .pixelRatio(MAP_PIXEL_RATIO)
        .glyphsRasterizationOptions(localGlyphs())
        .build()
    val snapshotter = Snapshotter(context, options, SnapshotOverlayOptions(showLogo = true, showAttributes = false))
    try {
        withTimeoutOrNull(MAP_TIMEOUT_MS) {
            suspendCancellableCoroutine { result ->
                snapshotter.setCamera(CameraOptions.Builder().center(camera.center.let { Point.fromLngLat(it.lon, it.lat) }).zoom(camera.zoom).build())
                snapshotter.setStyleUri(if (satellite) Style.SATELLITE_STREETS else Style.OUTDOORS)
                snapshotter.start({ overlay ->
                    overlay.canvas.drawColor(if (satellite) 0x4206101C else 0x5209101E)
                    drawAttribution(overlay.canvas, if (satellite) "© Mapbox © OpenStreetMap © Maxar" else "© Mapbox © OpenStreetMap")
                }) { bitmap, _ -> if (result.isActive) result.resume(bitmap) }
            }
        }
    } finally {
        snapshotter.cancel()
        snapshotter.destroy()
    }
}

/** Teks wajib Mapbox di sudut kanan bawah; logonya di sudut kiri. */
internal fun drawAttribution(canvas: Canvas, text: String) {
    val paint = paint(Typeface.DEFAULT, 24f, Color.WHITE)
    val box = RectF(canvas.width - paint.measureText(text) - 56f, canvas.height - 68f, canvas.width - 24f, canvas.height - 24f)
    canvas.drawRoundRect(box, 22f, 22f, fill(0xB306101C.toInt()))
    canvas.drawText(text, box.left + 16f, box.bottom - 14f, paint)
}
