package id.nama.hiqeo.ui.components

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PrismMathTest {
    @Test
    fun gooeyKepalaMelewatiTujuanLaluBerhentiTepatDanEkorMenyusul() {
        assertEquals(1f, gooeyHead(1f), 0.001f)
        assertEquals(1f, gooeyTail(1f), 0.001f)
        assertEquals(0f, gooeyTail(0.1f), 0.001f)
        assertTrue((1..9).any { gooeyHead(it / 10f) > 1f })
        assertTrue(gooeyHead(0.4f) > gooeyTail(0.4f))
    }

    @Test
    fun cakupanLabelMengikutiGumpalan() {
        assertEquals(1f, coverage(0f..10f, 0f..10f, 0f..10f), 0.001f)
        assertEquals(0f, coverage(20f..30f, 0f..10f, 0f..10f), 0.001f)
        assertEquals(1f, coverage(20f..30f, 40f..50f, 0f..10f), 0.001f)
        assertEquals(0.5f, coverage(0f..10f, 5f..15f, 5f..15f), 0.001f)
        assertEquals(0f, coverage(5f..5f, 0f..10f, 0f..10f), 0.001f)
    }

    @Test
    fun bingkaiAvatarSesuaiPaket() {
        assertNull(avatarBorderFor(false, "annual"))
        assertEquals(AvatarBorder.Annual, avatarBorderFor(true))
        assertEquals(AvatarBorder.Annual, avatarBorderFor(true, " Annual "))
        assertEquals(AvatarBorder.Ultima, avatarBorderFor(true, "founding"))
        assertEquals(AvatarBorder.Student, avatarBorderFor(true, "student_annual"))
        assertNull(avatarBorderFor(true, "starter"))
    }

    @Test
    fun pikselMeshSelaluBuramDanDalamRentang() {
        MeshPalette.entries.forEach { p ->
            val roles = orderFourHues(p.colors)
            for (x in 0..4) for (y in 0..4) {
                val c = meshPixel(roles, x / 4f, y / 4f, 1.6f)
                assertEquals(p.name, 1f, c.alpha, 0.001f)
                assertTrue(p.name, listOf(c.red, c.green, c.blue).all { it in 0f..1f })
            }
        }
    }
}
