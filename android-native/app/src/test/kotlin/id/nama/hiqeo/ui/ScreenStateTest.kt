package id.nama.hiqeo.ui

import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.Looper
import android.view.View
import android.view.ViewGroup
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.runtime.BroadcastFrameClock
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Recomposer
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.platform.ViewRootForTest
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getAllSemanticsNodes
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.feature.history.ui.HistoryTab
import id.nama.hiqeo.feature.home.domain.HomeWeatherPage
import id.nama.hiqeo.feature.home.domain.HomeWeatherReading
import id.nama.hiqeo.feature.home.domain.WEATHER_HOLD_MS
import id.nama.hiqeo.feature.home.ui.BerandaContent
import id.nama.hiqeo.feature.home.ui.BerandaState
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.weather.domain.WeatherCondition
import id.nama.hiqeo.ui.components.CenteredName
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.glass.VisualEffectPolicy
import id.nama.hiqeo.ui.theme.HiqeoTheme
import id.nama.hiqeo.ui.theme.hiqeoText
import java.time.Duration
import kotlin.math.abs
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestCoroutineScheduler
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Menyusun layar sungguhan di lebar 360 dp dengan jam buatan, lalu membaca semantik dan pikselnya. */
@OptIn(ExperimentalCoroutinesApi::class)
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w360dp-h1600dp-mdpi")
class ScreenStateTest {
    private val scheduler = TestCoroutineScheduler()
    private val clock = BroadcastFrameClock()
    private val scope = CoroutineScope(UnconfinedTestDispatcher(scheduler) + clock)
    private val recomposer = Recomposer(scope.coroutineContext)
    private lateinit var activity: ComponentActivity

    @After
    fun tearDown() = scope.cancel()

    private fun show(policy: VisualEffectPolicy = VisualEffectPolicy.Full, content: @Composable () -> Unit) {
        scope.launch { recomposer.runRecomposeAndApplyChanges() }
        activity = Robolectric.buildActivity(ComponentActivity::class.java).setup().get()
        activity.setContent(recomposer) { HiqeoTheme(dark = true) { CompositionLocalProvider(LocalVisualEffectPolicy provides policy, content = content) } }
        frame()
    }

    private fun frame() {
        Snapshot.sendApplyNotifications()
        scheduler.advanceTimeBy(FRAME_MS)
        scheduler.runCurrent()
        clock.sendFrame(scheduler.currentTime * 1_000_000)
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(FRAME_MS))
    }

    private fun advance(ms: Long) = repeat((ms / FRAME_MS).toInt()) { frame() }

    private fun root(view: View = activity.window.decorView): ViewRootForTest? =
        view as? ViewRootForTest ?: (view as? ViewGroup)?.let { group -> (0 until group.childCount).firstNotNullOfOrNull { root(group.getChildAt(it)) } }

    private fun nodes(): List<SemanticsNode> = root()!!.semanticsOwner.getAllSemanticsNodes(mergingEnabled = true)

    private val SemanticsNode.label: String
        get() = (config.getOrNull(SemanticsProperties.ContentDescription).orEmpty() + config.getOrNull(SemanticsProperties.Text).orEmpty().map { it.text }).joinToString(" ")

    private fun find(text: String): SemanticsNode? = nodes().firstOrNull { text in it.label }

    private fun pixels(area: Rect): IntArray {
        val view = activity.window.decorView
        val bitmap = Bitmap.createBitmap(view.width, view.height, Bitmap.Config.ARGB_8888)
        view.draw(Canvas(bitmap))
        val (w, h) = area.width.toInt() to area.height.toInt()
        return IntArray(w * h).also { bitmap.getPixels(it, 0, w, area.left.toInt(), area.top.toInt(), w, h) }
    }

    private fun page(name: String, temperature: Int) = HomeWeatherPage(name, name, name, HomeWeatherReading(temperature, 10, WeatherCondition.Clear))

    private var pages by mutableStateOf(listOf(page("Agung", 8), page("Rinjani", 14), page("Semeru", 5)))

    private fun showHome(policy: VisualEffectPolicy = VisualEffectPolicy.Full) =
        show(policy) { BerandaContent(BerandaState(), pages, onOpen = {}, onOpenKartu = {}, onContacts = {}, onWeather = {}, onShowWeather = { _, _ -> }) }

    private fun shownMountain() = find("Cuaca rute")!!.label.removePrefix("Cuaca rute ").substringBefore(",")

    /** Waktu (ms) sampai gunung di kartu berganti. */
    private fun untilTurn(): Long {
        val start = scheduler.currentTime
        val before = shownMountain()
        while (shownMountain() == before) {
            frame()
            check(scheduler.currentTime - start < 10_000) { "Kartu cuaca tidak pernah berganti" }
        }
        return scheduler.currentTime - start
    }

    @Test
    fun jedaTigaDetikDimulaiSetelahGulunganBerhenti() {
        showHome()
        assertEquals("Agung", shownMountain())
        val first = untilTurn()
        assertTrue("Belum ada gulungan di halaman pertama: $first", first in WEATHER_HOLD_MS - FRAME_MS..WEATHER_HOLD_MS + 5 * FRAME_MS)
        assertEquals("Rinjani", shownMountain())
        val second = untilTurn()
        assertTrue("Gulungan 600 ms lebih ikut ditunggu: $second", second in WEATHER_HOLD_MS + 600..WEATHER_HOLD_MS + 1_100)
        assertEquals("Semeru", shownMountain())
        untilTurn()
        assertEquals("Kembali ke gunung pertama", "Agung", shownMountain())
    }

    @Test
    fun gerakDikurangiBergantiTanpaGulungan() {
        showHome(VisualEffectPolicy.Full.copy(reduceMotion = true))
        untilTurn()
        advance(3 * FRAME_MS)
        val settled = pixels(find("Cuaca rute")!!.boundsInWindow)
        advance(300)
        assertTrue("Isi kartu langsung berada di tempatnya", settled.contentEquals(pixels(find("Cuaca rute")!!.boundsInWindow)))
    }

    @Test
    fun hanyaTeksDanAngkaYangBergerakDiKartuCuaca() {
        showHome()
        advance(1_000)
        val card = find("Cuaca rute")!!.boundsInWindow
        // Tepi kartu di luar isi: jarak dalamnya 20 dp mendatar dan 18 dp tegak.
        val edges = listOf(Rect(card.left, card.top, card.right, card.top + 16), Rect(card.left, card.top, card.left + 18, card.bottom), Rect(card.right - 18, card.top, card.right, card.bottom))
        val still = edges.map(::pixels)
        val text = pixels(card)
        untilTurn()
        var moved = 0
        repeat(40) {
            frame()
            assertEquals("Kartu tidak berpindah", card, find("Cuaca rute")!!.boundsInWindow)
            edges.forEachIndexed { i, edge -> assertTrue("Gradien tepi $i diam selama gulungan", still[i].contentEquals(pixels(edge))) }
            if (!text.contentEquals(pixels(card))) moved++
        }
        assertTrue("Teks dan angka bergulir", moved > 30)
    }

    @Test
    fun headerBerandaTanpaTombolSos() {
        showHome()
        assertEquals(null, find("SOS"))
        assertTrue(find("otifikasi") != null)
    }

    @Test
    fun filterRiwayatTerbagiRataSelebarLayar() {
        show { HistoryTab(emptyList(), rememberLazyListState(), PaddingValues(horizontal = 16.dp), onOpen = {}, onStartActivity = {}, onImportStrava = null) }
        val chips = listOf("Semua", "Pendakian", "Jogging").map { find(it)!! }
        val bounds = chips.map { it.boundsInWindow }
        assertEquals("Mulai di tepi kiri isi", 16f, bounds.first().left, 1f)
        assertEquals("Berakhir di tepi kanan isi", 360f - 16f, bounds.last().right, 1f)
        assertTrue("Sama lebar: ${bounds.map { it.width }}", bounds.all { abs(it.width - bounds[0].width) <= 1f })
        assertTrue("Area sentuh 48 dp", chips.all { it.touchBoundsInRoot.height >= 48f })
    }

    @Test
    fun memuatSingkatTidakMenampilkanApaPun() {
        var sessions by mutableStateOf<List<TrackingSession>?>(null)
        show { HistoryTab(sessions, rememberLazyListState(), PaddingValues(horizontal = 16.dp), onOpen = {}, onStartActivity = {}, onImportStrava = null) }
        advance(200)
        assertEquals("Pembacaan cepat tidak berkedip", null, find("Memuat riwayat"))
        advance(200)
        assertTrue("Pemuatan lama menjelaskan dirinya", find("Memuat riwayat") != null)
        sessions = emptyList()
        advance(100)
        assertEquals(null, find("Memuat riwayat"))
        assertTrue(find("Belum ada riwayat aktivitas") != null)
    }

    @Test
    fun centangResmiSelaluMuatDiSebelahNama() {
        show {
            Column(Modifier.fillMaxWidth()) {
                CenteredName("Kallopsia", official = true, hiqeoText(24.0))
                CenteredName("Nama Pendaki Yang Sangat Panjang Sekali Sampai Dua Baris Penuh", official = true, hiqeoText(24.0))
                CenteredName("Rani", official = false, hiqeoText(24.0))
            }
        }
        val badges = nodes().filter { "terverifikasi" in it.label }
        assertEquals("Hanya dua akun resmi", 2, badges.size)
        badges.forEach { assertTrue("Centang utuh di dalam layar: ${it.boundsInWindow}", it.boundsInWindow.width >= 19f && it.boundsInWindow.right <= 360f) }
        assertFalse(badges[0].boundsInWindow.overlaps(find("Kallopsia")!!.boundsInWindow))
    }

    private companion object {
        const val FRAME_MS = 16L
    }
}
