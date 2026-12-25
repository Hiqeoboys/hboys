package id.nama.hiqeo.ui

import androidx.compose.animation.AnimatedContentScope
import androidx.compose.animation.EnterExitState
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.LocalFocusManager
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.rememberLifecycleOwner
import id.nama.hiqeo.ui.components.LocalTabActive
import id.nama.hiqeo.ui.theme.HiqeoMotion

/**
 * Opasitas tab saat berpindah dari atau ke layar penuh. Nilainya mengikuti transisi `NavHost`, jadi isyarat Kembali
 * prediktif ikut memudarkan tabnya. Pindah antar-tab tidak memakainya: tab tujuan langsung tampil.
 */
internal class TabFades {
    val alphas = mutableStateMapOf<Int, State<Float>>()

    /** Perpindahan terakhir berasal dari tab lain. */
    var betweenTabs by mutableStateOf(false)

    /** Tab terpilih sudah berganti satu frame sebelum `NavHost` memasang [TabFade]-nya; sampai saat itu tab belum terlihat. */
    fun alpha(tab: Int) = if (betweenTabs) 1f else alphas[tab]?.value ?: 0f

    /** Tab yang diukur dan digambar: yang terpilih, dan yang sedang memudar karena layar penuh terbuka di atasnya. */
    fun shows(tab: Int, selected: Int?) = tab == selected || (tab in alphas && !betweenTabs)
}

/**
 * Tab utama hidup di sini, bukan di dalam `NavHost`. `NavHost` membuang komposisi tujuan lama dan menyusun ulang yang baru
 * dari nol, dan itulah jeda saat mengetuk navbar. Tab yang pernah dibuka tetap terpasang: saat tersembunyi ia tidak diukur
 * dan tidak digambar, dan siklus hidupnya turun ke CREATED sehingga flow, tombol Kembali, dan animasinya berhenti.
 */
@Composable
internal fun TabHost(selected: Int?, fades: TabFades, modifier: Modifier = Modifier, content: @Composable (Int) -> Unit) {
    val opened = remember { mutableStateListOf<Int>() }
    if (selected != null && selected !in opened) opened += selected
    Layout(
        content = { opened.forEach { tab -> key(tab) { TabSlot(active = tab == selected) { content(tab) } } } },
        modifier = modifier,
    ) { slots, constraints ->
        val shown = slots.zip(opened).filter { (_, tab) -> fades.shows(tab, selected) }
        val placeables = shown.map { (slot, tab) -> slot.measure(constraints) to tab }
        layout(constraints.maxWidth, constraints.maxHeight) {
            placeables.forEach { (slot, tab) -> slot.placeWithLayer(0, 0) { alpha = fades.alpha(tab) } }
        }
    }
}

@Composable
private fun TabSlot(active: Boolean, content: @Composable () -> Unit) {
    val focus = LocalFocusManager.current
    var focused by remember { mutableStateOf(false) }
    // Kolom pencarian yang tersembunyi masih memegang fokus, jadi keyboard harus ditutup di sini.
    LaunchedEffect(active) { if (!active && focused) focus.clearFocus() }
    val owner = rememberLifecycleOwner(if (active) Lifecycle.State.RESUMED else Lifecycle.State.CREATED)
    CompositionLocalProvider(LocalLifecycleOwner provides owner, LocalTabActive provides active) {
        Box(Modifier.onFocusChanged { focused = it.hasFocus }, propagateMinConstraints = true) { content() }
    }
}

/** Isi rute tab di `NavHost`: kosong, hanya meneruskan transisinya ke [TabHost]. */
@Composable
internal fun AnimatedContentScope.TabFade(tab: Int, fades: TabFades) {
    val alpha = transition.animateFloat({ tween(if (targetState == EnterExitState.Visible) HiqeoMotion.SCREEN_FADE_MS else HiqeoMotion.TAB_FADE_MS) }, label = "tabFade") {
        if (it == EnterExitState.Visible) 1f else 0f
    }
    DisposableEffect(tab, alpha) {
        fades.alphas[tab] = alpha
        onDispose { fades.alphas.remove(tab, alpha) }
    }
    Spacer(Modifier.fillMaxSize()) // ukuran NavHost tetap satu layar, supaya layar berikutnya tidak tumbuh dari nol
}
