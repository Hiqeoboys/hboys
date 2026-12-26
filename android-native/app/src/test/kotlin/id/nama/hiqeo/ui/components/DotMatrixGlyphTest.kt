package id.nama.hiqeo.ui.components

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Port kasus DotMatrixText dari app/test/unit/hiqeo_animated_4hue_gradient_test.dart. */
class DotMatrixGlyphTest {
    private fun activeBits(text: String) = text.sumOf { ch ->
        (DOT_GLYPHS[ch] ?: DOT_GLYPHS.getValue(' ')).sumOf { Integer.bitCount(it) }
    }

    @Test
    fun hanyaTitikAktifYangDigambar() {
        assertEquals(19, activeBits("0"))
        assertEquals(19, dotMatrixCells("0").size)
        assertEquals(activeBits("12:34"), dotMatrixCells("12:34").size)
    }

    @Test
    fun karakterTakDikenalMenjadiSpasi() {
        assertEquals(0, dotMatrixCells("x ").size)
        assertEquals(dotMatrixCells("1"), dotMatrixCells("1x").filter { it.first == 0 })
    }

    @Test
    fun setiapGlyphTujuhBarisLimaBit() {
        assertEquals(15, DOT_GLYPHS.size)
        DOT_GLYPHS.forEach { (ch, rows) ->
            assertEquals("$ch", 7, rows.size)
            assertTrue("$ch", rows.all { it in 0..0x1F })
        }
    }

    @Test
    fun posisiKolomDanGlyph() {
        // '-' = baris 3 penuh; glyph kedua dimulai pada indeks 1.
        assertEquals((0 until 5).map { Triple(1, it, 3) }, dotMatrixCells(" -"))
    }

    @Test
    fun rodaOdometerMajuSaatNaikDanMundurSaatTurun() {
        assertEquals(1, wheelPosition("8", 0) - wheelPosition("7", 0))
        assertEquals(-3, wheelPosition("12", 0) - wheelPosition("15", 0))
        assertEquals("Puluhan yang sama tidak berputar", wheelPosition("12", 1), wheelPosition("15", 1))
        val blank = wheelPosition("", 0)
        assertEquals("Tempat kosong menunjuk spasi", blank, wheelPosition("9", 1))
        assertEquals("Karakter asing menunjuk spasi", blank, wheelPosition("x", 0))
        assertEquals(blank - 1, wheelPosition("-3", 1))
    }
}
