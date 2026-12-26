package id.nama.hiqeo.ui.components

import id.nama.hiqeo.core.plus.SOCIAL_PLANS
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
        // Setiap ID yang diberi bingkai server (`FULL_SOCIAL_PLANS` di backend/src/utils/plus.ts).
        val plans = mapOf(
            AvatarBorder.Student to listOf(
                "student", "student_annual", "student_yearly", "student_alam", "mahasiswa", "mahasiswa_tahunan", "pelajar", "pelajar_tahunan",
                "plus_student", "plus_student_annual", "plus_student_yearly", "hiqeo_plus_student",
            ),
            AvatarBorder.Annual to listOf("annual", "tahunan", "yearly", "plus_annual", "plus_yearly", "hiqeo_plus_annual", " Annual "),
            AvatarBorder.Ultima to listOf("ultima", "founding", "lifetime", "plus_ultima", " Founder "),
        )
        plans.forEach { (border, ids) -> ids.forEach { assertEquals(it, border, avatarBorderFor(true, it)) } }
        assertEquals("Tidak ada paket sosial tanpa bingkai", emptyList<String>(), SOCIAL_PLANS.filter { avatarBorderFor(true, it) == null })
        // Starter memakai avatar polos; paket yang tidak diketahui tidak pernah ditebak sebagai Tahunan.
        listOf("starter", "trip_pass_3d", "alam_monthly", "free", "paket_baru", "", null).forEach { assertNull("$it", avatarBorderFor(true, it)) }
        plans.values.flatten().forEach { assertNull(it, avatarBorderFor(false, it)) }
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
