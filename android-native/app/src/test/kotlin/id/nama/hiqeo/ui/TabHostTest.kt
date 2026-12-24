package id.nama.hiqeo.ui

import android.os.Looper
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.BroadcastFrameClock
import androidx.compose.runtime.Recomposer
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.layout
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.compose.LocalLifecycleOwner
import id.nama.hiqeo.ui.components.LocalTabActive
import java.time.Duration
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf

@RunWith(RobolectricTestRunner::class)
class TabHostTest {
    private var selected by mutableStateOf<Int?>(0)
    private val fades = TabFades()
    private val created = mutableListOf<Int>()
    private val owners = mutableMapOf<Int, LifecycleOwner>()
    private val active = mutableMapOf<Int, Boolean>()
    private val placed = mutableSetOf<Int>()

    // Recomposer bawaan memakai looper milik tes Compose pertama di JVM ini, lalu berhenti menyusun ulang di tes berikutnya.
    private val clock = BroadcastFrameClock()
    private val scope = CoroutineScope(Dispatchers.Unconfined + clock)
    private val recomposer = Recomposer(scope.coroutineContext)

    @After
    fun tearDown() = scope.cancel()

    private fun launch() {
        scope.launch { recomposer.runRecomposeAndApplyChanges() }
        Robolectric.buildActivity(ComponentActivity::class.java).setup().get().setContent(recomposer) {
            TabHost(selected, fades) { tab ->
                remember { created.add(tab) }
                owners[tab] = LocalLifecycleOwner.current
                active[tab] = LocalTabActive.current
                Box(
                    Modifier.fillMaxSize().layout { measurable, constraints ->
                        val child = measurable.measure(constraints)
                        layout(child.width, child.height) {
                            placed += tab
                            child.place(0, 0)
                        }
                    },
                )
            }
        }
        idle()
    }

    private fun idle() = repeat(3) {
        Snapshot.sendApplyNotifications()
        clock.sendFrame(System.nanoTime())
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(100))
    }

    private fun select(tab: Int?) {
        selected = tab
        idle()
    }

    private fun state(tab: Int) = owners.getValue(tab).lifecycle.currentState

    @Test
    fun tabDisusunSekaliDanTetapTerpasangSaatBerpindah() {
        launch()
        assertEquals("Tab lain tidak disusun sebelum dibuka", listOf(0), created)
        select(3)
        val home = owners.getValue(0)
        select(0)
        select(3)
        assertEquals(listOf(0, 3), created)
        assertSame(home, owners.getValue(0))
        assertEquals("Isi tab benar-benar digambar", setOf(0, 3), placed)
    }

    @Test
    fun tabTersembunyiBerhentiBekerja() {
        launch()
        assertEquals(Lifecycle.State.RESUMED, state(0))
        select(1)
        assertEquals("Flow dan LifecycleStartEffect berhenti", Lifecycle.State.CREATED, state(0))
        assertFalse(active.getValue(0))
        assertEquals(Lifecycle.State.RESUMED, state(1))
        select(null) // Layar penuh terbuka di atas tab.
        assertEquals(Lifecycle.State.CREATED, state(1))
        select(1)
        assertEquals(Lifecycle.State.RESUMED, state(1))
        assertTrue(active.getValue(1))
    }

    @Test
    fun hanyaTabTerpilihAtauYangMemudarYangDigambar() {
        fades.alphas[0] = mutableFloatStateOf(0.5f)
        assertTrue("Tetap terlihat selama layar penuh membuka", fades.shows(0, selected = null))
        assertFalse(fades.shows(1, selected = null))
        fades.betweenTabs = true
        assertFalse("Pindah tab tidak menumpuk dua tab", fades.shows(0, selected = 1))
        assertTrue(fades.shows(1, selected = 1))
        fades.betweenTabs = false
        fades.alphas.remove(0)
        assertFalse(fades.shows(0, selected = null))
    }
}
