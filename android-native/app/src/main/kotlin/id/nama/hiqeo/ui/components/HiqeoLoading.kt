package id.nama.hiqeo.ui.components

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import kotlinx.coroutines.delay

/** Pemuatan yang selesai lebih cepat dari ini tidak menampilkan apa pun. */
internal const val LOADING_DELAY_MS = 300L

/**
 * Keadaan memuat satu halaman atau satu daftar: latar polos, indikator berputar, dan [text] yang menyebut apa yang dimuat.
 * Tanpa kartu tiruan. Baru muncul setelah [LOADING_DELAY_MS], jadi pembacaan cepat langsung berganti ke isinya.
 * Beri `Modifier.fillMaxSize()` supaya berada di tengah halaman.
 */
@Composable
fun HiqeoLoading(text: String, modifier: Modifier = Modifier) {
    var visible by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        delay(LOADING_DELAY_MS)
        visible = true
    }
    val enter = if (LocalVisualEffectPolicy.current.reduceMotion) EnterTransition.None else fadeIn(tween(220))
    Box(modifier.fillMaxWidth().heightIn(min = 200.dp), Alignment.Center) {
        AnimatedVisibility(visible, enter = enter) {
            Column(Modifier.padding(horizontal = 24.dp), Arrangement.spacedBy(14.dp), Alignment.CenterHorizontally) {
                Spinner(30.dp)
                Text(text, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, style = hiqeoText(14.0, FontWeight.Medium), color = LocalHiqeoColors.current.textSecondary, textAlign = TextAlign.Center)
            }
        }
    }
}

/** Satu baris memuat di bawah isi yang sudah tampil: halaman berikutnya atau pembaruan data tersimpan. */
@Composable
fun HiqeoLoadingRow(text: String, modifier: Modifier = Modifier) {
    Row(modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
        Spinner(16.dp)
        Text(text, style = hiqeoText(12.5), color = LocalHiqeoColors.current.textSecondary)
    }
}

/** Tab yang tersembunyi tetap tersusun, jadi putarannya dilepas supaya tidak meminta frame. */
@Composable
private fun Spinner(size: Dp) = Box(Modifier.size(size).clearAndSetSemantics {}) {
    if (LocalTabActive.current) CircularProgressIndicator(Modifier.size(size), color = LocalHiqeoColors.current.primary, strokeWidth = if (size > 20.dp) 2.5.dp else 2.dp)
}
