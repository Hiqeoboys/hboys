package id.nama.hiqeo.ui.components

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.luminance
import id.nama.hiqeo.ui.theme.HiqeoColors
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Port app/test/unit/hiqeo_animated_4hue_gradient_test.dart (bagian palet) untuk palet yang di-port (K3). */
class MeshPaletteContrastTest {
    private fun channel(v: Float): Double {
        val c = (v * 255f).roundToInt() / 255.0
        return if (c <= 0.03928) c / 12.92 else ((c + 0.055) / 1.055).pow(2.4)
    }

    private fun lum(c: Color) = 0.2126 * channel(c.red) + 0.7152 * channel(c.green) + 0.0722 * channel(c.blue)

    private fun contrast(a: Color, b: Color): Double {
        val l1 = lum(a)
        val l2 = lum(b)
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    /** `_effectiveCardSurfaceTone(isDarkMode: true)`: kalibrasi kontras shader/fallback. */
    private fun lifted(raw: Color): Color {
        val l = lum(raw)
        if (l >= 0.46) return raw
        val t = ((0.46 - l) / (0.46 - 0.12)).coerceIn(0.0, 1.0) * 0.40
        return lerpSrgb(raw, Color(0xFFF5FAFF), t.toFloat())
    }

    @Test
    fun paletUnikEmpatHueDanTintaLolosAA() {
        val seen = mutableSetOf<List<Color>>()
        MeshPalette.entries.forEach { p ->
            assertEquals(p.name, 4, p.colors.toSet().size)
            assertTrue("${p.name} duplikat", seen.add(p.colors))
            p.colors.forEach { hue ->
                assertTrue("${p.name} tinta utama gagal AA pada $hue", contrast(lifted(hue), MeshInk.primary) >= 4.5)
                assertTrue("${p.name} tinta sekunder gagal AA pada $hue", contrast(lifted(hue), MeshInk.secondary) >= 4.5)
            }
        }
    }

    @Test
    fun tombolDestruktifLolosAADiKeduaTema() {
        for (c in listOf(HiqeoColors.Light, HiqeoColors.Dark)) for (v in listOf(HiqeoButtonVariant.Destructive, HiqeoButtonVariant.DestructiveQuiet)) {
            assertTrue("$v gelap=${c.isDark}", contrast(v.fill(c).compositeOver(c.surface), v.foreground(c)) >= 4.5)
        }
    }

    @Test
    fun stopGelapDiangkatSampaiBatasLuminansi() {
        val bright = Color(0xFFFFE45E)
        assertEquals(bright, ensureBrightStop(bright))
        val deep = Color(0xFF7C3AED)
        assertFalse(deep.luminance() >= 0.30f)
        assertTrue(ensureBrightStop(deep, 0.30f).luminance() >= 0.30f)
        assertEquals(Color(0xFFF5F8FF), ensureBrightStop(Color.Black, 0.99f))
    }

    @Test
    fun urutanPeranHueSamaDenganFlutter() {
        // Terang, kedua, tergelap, ketiga.
        val ordered = orderFourHues(MeshPalette.SunburstSummit.colors)
        assertEquals(listOf(Color(0xFFF3E8CE), Color(0xFFFFE45E), Color(0xFF7EB8DC), Color(0xFFFFB703)), ordered)
    }
}
