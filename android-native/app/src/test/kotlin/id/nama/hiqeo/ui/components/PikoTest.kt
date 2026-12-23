package id.nama.hiqeo.ui.components

import androidx.compose.ui.geometry.Offset
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class PikoTest {
    @Test
    fun semuaLedJatuhDiDalamMatriks() {
        val gazes = listOf(-1f, 0f, 1f).flatMap { x -> listOf(-1f, 0f, 1f).map { y -> Offset(x, y) } }
        for (expression in PikoExpression.entries) for (ms in 0L..8_000L step 40) for (gaze in gazes) {
            pikoFace(expression, pikoMotion(expression, ms, ms), gaze) { row, col, _ ->
                assertTrue("$expression baris $row kolom $col", row in 0 until LED_ROWS && col in 0 until LED_COLS)
            }
        }
    }

    @Test
    fun gelenganBerhentiSendiri() {
        assertTrue(pikoMotion(PikoExpression.Cross, 0, 40).offset.x != 0f)
        assertEquals(0f, pikoMotion(PikoExpression.Cross, 0, 420).offset.x, 0.001f)
        assertEquals(0f, pikoMotion(PikoExpression.Cross, 0, 60_000).offset.x, 0.001f)
    }

    @Test
    fun diamSaatJamTidakBerjalan() {
        for (expression in PikoExpression.entries) assertEquals(expression.name, Offset.Zero, pikoMotion(expression, 0, 0).offset)
    }
}
