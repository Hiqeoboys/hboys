package id.nama.hiqeo.feature.recap.render

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import androidx.test.core.app.ApplicationProvider
import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.feature.history.domain.RouteReplay
import id.nama.hiqeo.feature.recap.domain.AnnualRecap
import id.nama.hiqeo.feature.recap.domain.HardestSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import java.time.Instant
import java.time.LocalDate
import kotlin.math.pow
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class RecapVideoFrameTest {
    private val context = ApplicationProvider.getApplicationContext<Context>()
    private val start = Instant.parse("2026-05-16T00:00:00Z")

    private fun replay(altitude: Boolean = true): RouteReplay {
        val points = List(60) { TrackPoint(-7.45 - it * 0.0004, 110.43 + (it % 12) * 0.0005, start.plusSeconds(it * 30L), 5.0, if (altitude) 1_800.0 + it * 20 else null) }
        return RouteReplay(TrackingSession("s1", start, distanceM = 18_200.0, movingSeconds = 31_000), points)
    }

    private fun recap(place: String?) = AnnualRecap(
        year = 2026,
        through = LocalDate.of(2026, 12, 24),
        sessionCount = 38,
        distanceM = 312_400.0,
        elevationGainM = 14_230.0,
        days = emptyList(),
        landmark = AnnualRecap.landmarkStat(14_230.0, emptyList()),
        tagline = "",
        evidences = emptyList(),
        hardest = HardestSession("s1", LocalDate.of(2026, 5, 16), 18_200.0, 1_640.0, 31_000, place, emptyList()),
    )

    private fun scene(place: String? = "Gunung Merbabu", hide: Boolean = false, map: Bitmap? = null, replay: RouteReplay = replay()): RecapVideoScene {
        val recap = recap(place)
        return RecapVideoScene(context, recap, recap.hardest!!, replay, recapRouteCamera(replay), map, satellite = false, hideLocation = hide)
    }

    private fun RecapVideoScene.frame(t: Float): Bitmap = Bitmap.createBitmap(POSTER_WIDTH, POSTER_HEIGHT, Bitmap.Config.ARGB_8888).also { draw(Canvas(it), t) }

    @Test
    fun ruteDiamDiAwalBergerakLaluMenahanHasilAkhir() {
        assertEquals(0f, replayProgress(0f))
        assertEquals(0f, replayProgress(0.08f))
        assertEquals(0.517f, replayProgress(0.43f), 0.001f)
        assertEquals(1f, replayProgress(0.79f))
        assertEquals(1f, replayProgress(1f))
        val steps = List(180) { replayProgress(it / 179f) }
        assertEquals("rute tidak pernah mundur", steps.sorted(), steps)
    }

    @Test
    fun kameraMemuatSeluruhRuteDanCocokDenganZoomMapbox() {
        val path = replay().path
        val camera = RouteCamera.fit(path, 912, 800, side = 84f, top = 164f, bottom = 92f)
        val spots = path.map(camera::project)
        assertTrue(spots.all { it.x in 83.9f..828.1f && it.y in 163.9f..708.1f })
        assertEquals("utara di atas", spots.minBy { it.y }, camera.project(path.maxBy { it.lat }))

        val middle = camera.project(camera.center)
        assertEquals(456f, middle.x, 0.05f)
        assertEquals(400f, middle.y, 0.05f)
        // Di zoom z, Mapbox menggambar dunia selebar 512 · 2^z titik; satu titik = 2 piksel gambar.
        val degree = camera.project(LatLng(camera.center.lat, camera.center.lon + 0.01)).x - middle.x
        assertEquals(512 * 2.0.pow(camera.zoom) * 2 * 0.01 / 360, degree.toDouble(), 0.05)

        val short = RouteCamera.fit(listOf(LatLng(-7.45, 110.43), LatLng(-7.45, 110.430001)), 912, 800, 84f, 164f, 92f)
        assertEquals("rute sangat pendek tidak membesar tanpa batas", 15.5, short.zoom, 1e-6)
    }

    @Test
    fun frameBerjalanDanSelaluPekat() {
        val scene = scene()
        val first = scene.frame(0f)
        val middle = scene.frame(0.5f)
        assertFalse(first.sameAs(middle))
        assertFalse(middle.sameAs(scene.frame(1f)))
        // Media3 mengalikan alfa dua kali, jadi piksel tembus pandang akan menggelap di video.
        val pixels = IntArray(POSTER_WIDTH * POSTER_HEIGHT).also { middle.getPixels(it, 0, POSTER_WIDTH, 0, 0, POSTER_WIDTH, POSTER_HEIGHT) }
        assertTrue(pixels.all { Color.alpha(it) == 255 })
        assertEquals(listOf("18,2 km", "1.640 m naik", "2.980 mdpl"), scene.pillTexts(1f))
        assertEquals(listOf("0,0 km", "0 m naik", "1.800 mdpl"), scene.pillTexts(0f))
    }

    @Test
    fun videoTersembunyiTidakMemuatNamaTempatAtauKetinggian() {
        val hidden = scene(hide = true)
        assertTrue(hidden.frame(0.5f).sameAs(scene(place = null, hide = true).frame(0.5f)))
        assertEquals(listOf("18,2 km", "1.640 m naik"), hidden.pillTexts(1f))
        assertEquals("tanpa rekaman ketinggian tidak ada angka karangan", listOf("18,2 km"), scene(replay = replay(altitude = false)).pillTexts(1f))
    }

    @Test
    fun tepiBawahPetaTetapTerbukaUntukAtribusiMapbox() {
        val map = Bitmap.createBitmap(912, 800, Bitmap.Config.ARGB_8888).apply { eraseColor(Color.GREEN) }
        val frame = scene(map = map).frame(1f)
        for (x in 150..930 step 10) for (y in 1200..1270 step 10) assertEquals("$x,$y", Color.GREEN, frame.getPixel(x, y))
    }
}
