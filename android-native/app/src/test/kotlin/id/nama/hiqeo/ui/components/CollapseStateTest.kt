package id.nama.hiqeo.ui.components

import org.junit.Assert.assertEquals
import org.junit.Test

class CollapseStateTest {
    @Test
    fun geseranHanyaTerpakaiSebatasTinggiKepala() {
        val state = CollapseState().apply { height = 100 }
        assertEquals("Terbuka penuh: jari turun diteruskan", 0f, state.drag(40f), 0f)
        assertEquals(-60f, state.drag(-60f), 0f)
        assertEquals("Sisa geseran menggulir daftar", -40f, state.drag(-90f), 0f)
        assertEquals(100f, state.offset, 0f)
        assertEquals(100f, state.drag(150f), 0f)
    }

    @Test
    fun kepalaYangMemendekTidakMeninggalkanCelah() {
        val state = CollapseState().apply { height = 300 }
        state.drag(-300f)
        assertEquals(300f, state.offset, 0f)
        state.height = 120
        assertEquals(120f, state.offset, 0f)
    }

    @Test
    fun lipatanYangDipulihkanDibatasiTinggiKepala() {
        val state = CollapseState(400f)
        state.height = 250
        assertEquals(250f, state.offset, 0f)
    }
}
