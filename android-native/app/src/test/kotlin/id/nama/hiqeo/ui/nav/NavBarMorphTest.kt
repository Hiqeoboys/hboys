package id.nama.hiqeo.ui.nav

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class NavBarMorphTest {
    private fun layout(active: Int) = computeNavBarLayout(328f, active, 5, 52f)

    @Test
    fun slotMengisiPilTanpaCelahDanTabLainMinimal44Dp() {
        repeat(5) { active ->
            val slots = layout(active)
            assertEquals(323f, slots.last().left + slots.last().width, 0.01f)
            slots.zipWithNext { a, b -> assertEquals(a.left + a.width, b.left, 0.01f) }
            slots.filterIndexed { i, _ -> i != active }.forEach { assertTrue(it.width >= 44f) }
        }
    }

    @Test
    fun lensaMulaiDiTabLamaMenyusutLaluTibaDiTabTujuan() {
        val from = layout(0)
        val to = layout(3)
        val morph = NavBarMorph(from, to, from[0].center, from[0].width, 0, 3)
        assertEquals(from[0].center, morph.lensCenter(0f), 0.01f)
        assertEquals(from[0].width, morph.lensWidth(0f), 0.01f)
        assertEquals(LENS_HEIGHT, morph.lensWidth(0.45f), 0.01f)
        assertEquals(to[3].center, morph.lensCenter(1f), 0.01f)
        assertEquals(to[3].width, morph.lensWidth(1f), 0.01f)
        assertEquals(from, morph.slots(0f))
        assertEquals(to, morph.slots(1f))
    }
}
