package id.nama.hiqeo.ui

import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.Looper
import androidx.activity.BackEventCompat
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.BroadcastFrameClock
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Recomposer
import androidx.compose.runtime.getValue
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.navigation.NavHostController
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import id.nama.hiqeo.ui.theme.HiqeoMotion
import java.time.Duration
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.GraphicsMode

/** Merekam piksel tiap frame saat kembali: layar tujuan hanya boleh makin terlihat, layar lama hanya boleh makin pudar. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class BackTransitionTest {
    private val clock = BroadcastFrameClock()
    private val scope = CoroutineScope(Dispatchers.Unconfined + clock)
    private val recomposer = Recomposer(scope.coroutineContext)
    private val fades = TabFades()
    private lateinit var activity: ComponentActivity
    private lateinit var nav: NavHostController
    private var now = 0L

    @After
    fun tearDown() = scope.cancel()

    /** Isi tiap layar hanya mengisi satu lajur, jadi opasitas masing-masing terbaca dari pikselnya sendiri. */
    @Composable
    private fun Lane(index: Int) = Box(
        Modifier.fillMaxSize().drawBehind { drawRect(Color.White, Offset(size.width / LANES * index, 0f), Size(size.width / LANES, size.height)) },
    )

    /** Susunan yang sama dengan `HiqeoNavHost`: tab di bawah `NavHost`, layar penuh tanpa latar sendiri. */
    private fun launch() {
        scope.launch { recomposer.runRecomposeAndApplyChanges() }
        activity = Robolectric.buildActivity(ComponentActivity::class.java).setup().get()
        activity.setContent(recomposer) {
            nav = rememberNavController()
            val route = nav.currentBackStackEntryAsState().value?.destination?.route
            Box(Modifier.fillMaxSize().background(Color.Black)) {
                TabHost(TAB.takeIf { route == "tab" }, fades) { Lane(TAB) }
                NavHost(nav, "tab", enterTransition = { fadeIn(tween(HiqeoMotion.SCREEN_FADE_MS)) }, exitTransition = { fadeOut(tween(HiqeoMotion.TAB_FADE_MS)) }) {
                    composable("tab") { TabFade(TAB, fades) }
                    composable("a") { Lane(A) }
                    composable("b") { Lane(B) }
                }
            }
        }
        settle()
    }

    private fun frame(): List<Int> {
        Snapshot.sendApplyNotifications()
        now += FRAME_MS * 1_000_000
        clock.sendFrame(now)
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(FRAME_MS))
        val view = activity.window.decorView
        val bitmap = Bitmap.createBitmap(view.width, view.height, Bitmap.Config.ARGB_8888)
        view.draw(Canvas(bitmap))
        return List(LANES) { android.graphics.Color.red(bitmap.getPixel(view.width * (2 * it + 1) / (2 * LANES), view.height / 2)) }
    }

    private fun settle() = repeat(40) { frame() }

    private fun open(route: String) {
        nav.navigate(route)
        settle()
    }

    private fun assertNoFlicker(frames: List<List<Int>>, from: Int, to: Int) {
        val incoming = frames.map { it[to] }
        val outgoing = frames.map { it[from] }
        assertEquals("Layar tujuan tampil penuh di akhir: $incoming", 255, incoming.last())
        assertEquals("Layar lama hilang di akhir: $outgoing", 0, outgoing.last())
        assertTrue("Layar tujuan sempat meredup: $incoming", incoming.zipWithNext().all { (a, b) -> b >= a })
        assertTrue("Layar lama sempat muncul lagi: $outgoing", outgoing.zipWithNext().all { (a, b) -> b <= a })
        assertTrue("Layar tujuan memudar masuk, tidak muncul mendadak: $incoming", incoming.first() < 64)
    }

    @Test
    fun kembaliKeTabTidakBerkedip() {
        launch()
        open("a")
        nav.popBackStack()
        assertNoFlicker(List(40) { frame() }, from = A, to = TAB)
    }

    @Test
    fun kembaliKeLayarPenuhTidakBerkedip() {
        launch()
        open("a")
        open("b")
        nav.popBackStack()
        assertNoFlicker(List(40) { frame() }, from = B, to = A)
    }

    @Test
    fun gerakanKembaliPrediktifTidakBerkedip() {
        launch()
        open("a")
        assertPredictiveBack(from = A, to = TAB)
        open("a")
        open("b")
        assertPredictiveBack(from = B, to = A)
    }

    private fun assertPredictiveBack(from: Int, to: Int) {
        val back = activity.onBackPressedDispatcher
        val frames = mutableListOf<List<Int>>()
        back.dispatchOnBackStarted(BackEventCompat(0f, 0f, 0f, BackEventCompat.EDGE_LEFT))
        frames += frame()
        for (step in 1..8) {
            back.dispatchOnBackProgressed(BackEventCompat(0f, 0f, step / 10f, BackEventCompat.EDGE_LEFT))
            frames += frame()
        }
        back.onBackPressed()
        repeat(40) { frames += frame() }
        assertNoFlicker(frames, from, to)
    }

    private companion object {
        const val TAB = 0
        const val A = 1
        const val B = 2
        const val LANES = 3
        const val FRAME_MS = 16L
    }
}
