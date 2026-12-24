package id.nama.hiqeo.feature.kartu.ui

import android.graphics.Color
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class KartuColorTest {
    @Test
    fun warnaKustomBolakBalikTanpaBergeser() {
        for (color in listOf(0xFFF97316, 0xFF0C1B33, 0xFFFFFFFF, 0xFF000000, 0xFF2DD4BF).map { it.toInt() }) {
            val back = CardHsv.of(color).toArgb()
            for (shift in listOf(0, 8, 16)) assertEquals(((color shr shift) and 0xFF).toFloat(), ((back shr shift) and 0xFF).toFloat(), 1f)
            assertEquals("warna selalu pekat", 255, Color.alpha(back))
        }
    }

    @Test
    fun menggeserRonaDariPutihAtauHitamLangsungMemberiWarna() {
        for (gray in listOf(Color.WHITE, Color.BLACK, Color.GRAY)) {
            val picked = CardHsv.of(gray).withHue(210f)
            assertTrue("$picked", picked.saturation >= 0.5f && picked.value >= 0.5f)
            assertNotEquals(picked.toArgb(), CardHsv.of(gray).withHue(30f).toArgb())
        }
        val orange = CardHsv.of(0xFFF97316.toInt())
        assertEquals("warna yang sudah pekat hanya berganti rona", orange.copy(hue = 200f), orange.withHue(200f))
    }
}
