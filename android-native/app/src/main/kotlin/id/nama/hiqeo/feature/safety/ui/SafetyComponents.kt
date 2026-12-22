package id.nama.hiqeo.feature.safety.ui

import android.content.ClipData
import android.content.ClipboardManager
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.feature.safety.domain.fixed5
import id.nama.hiqeo.ui.components.DotMatrixText
import id.nama.hiqeo.ui.components.scaleDownToWidth
import id.nama.hiqeo.ui.theme.hiqeoText
import kotlinx.coroutines.delay

/** Merah darurat di kedua tema: teks putih di atasnya 6,17:1. */
internal val SOS_RED = Color(0xFFB82934)

/** Alas gelap cincin dan lencana SOS di atas mesh `CrimsonBeacon` (Flutter `0xFF3E121B`). */
internal val SOS_MAROON = Color(0xFF3E121B)

/**
 * Koordinat matriks titik, satu baris per sumbu selebar kotak, dengan 5 desimal seperti teks yang disalin. Flutter hanya
 * menampilkan 3 desimal (meleset sampai sekitar 100 m), jadi angka yang dibacakan lewat radio berbeda dari yang disalin.
 */
@Composable
internal fun CoordinateBox(lat: Double?, lon: Double?, fill: Color, ink: Color, modifier: Modifier = Modifier) {
    Column(modifier.fillMaxWidth().background(fill, RoundedCornerShape(18.dp)).padding(horizontal = 14.dp, vertical = 12.dp), Arrangement.spacedBy(10.dp)) {
        CoordinateLine("LINTANG", lat, ink)
        CoordinateLine("BUJUR", lon, ink)
    }
}

@Composable
private fun CoordinateLine(label: String, degrees: Double?, ink: Color) {
    val value = degrees?.let(::fixed5)
    Row(
        Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = "$label ${value ?: "belum tersedia"}" },
        Arrangement.spacedBy(12.dp),
        Alignment.CenterVertically,
    ) {
        Text(label, style = hiqeoText(11.0, FontWeight.Bold, spacing = 1.0), color = ink.copy(alpha = 0.8f), maxLines = 1)
        // Rata kanan supaya titik desimal kedua sumbu sejajar.
        Box(Modifier.weight(1f), Alignment.CenterEnd) {
            DotMatrixText(value ?: "---", Modifier.scaleDownToWidth(), dot = 2.5.dp, gap = 0.9.dp, letterSpacing = 2.dp, color = ink)
        }
    }
}

/** Menyalin teks ke papan klip; [copied] true selama 2 detik sesudahnya untuk tanda "Tersalin". */
internal class CoordinateCopier(val copied: Boolean, val copy: (String) -> Unit)

@Composable
internal fun rememberCoordinateCopier(): CoordinateCopier {
    val context = LocalContext.current
    var copies by remember { mutableIntStateOf(0) }
    LaunchedEffect(copies) {
        if (copies > 0) {
            delay(COPIED_MS)
            copies = 0
        }
    }
    return CoordinateCopier(copies > 0) { text ->
        context.getSystemService(ClipboardManager::class.java)?.setPrimaryClip(ClipData.newPlainText("Koordinat SOS", text))
        copies++
    }
}

private const val COPIED_MS = 2_000L
