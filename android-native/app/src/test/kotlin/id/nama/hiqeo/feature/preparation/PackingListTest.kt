package id.nama.hiqeo.feature.preparation

import id.nama.hiqeo.feature.preparation.domain.CAMP_PRESET
import id.nama.hiqeo.feature.preparation.domain.DEFAULT_PACKING_CATALOG
import id.nama.hiqeo.feature.preparation.domain.PackingList
import id.nama.hiqeo.feature.preparation.domain.routeRecommendedPreset
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Kasus dari hiqeo_overhaul_test.dart ditambah aturan preset dan pembersihan. */
class PackingListTest {
    @Test
    fun twoStageFlow() {
        val ids = DEFAULT_PACKING_CATALOG.map { it.id }.toSet()
        assertEquals(32, ids.size)
        assertTrue(ids.containsAll(listOf("crampon", "ice_axe", "down_jacket", "bivvy", "snow_goggles")))

        var list = PackingList().toggleSelected("headlamp").toggleSelected("crampon").addCustom("custom_1", " Kopi Sachet ")
        assertEquals(3, list.selected.size)
        assertFalse(list.stage1Done)
        list = list.finishStage1()
        assertTrue(list.stage1Done)
        assertEquals(3, list.missingItems.size)
        list = list.togglePacked("headlamp")
        assertEquals(2, list.missingItems.size)
        assertFalse(list.allPacked)
        list.missingItems.forEach { list = list.togglePacked(it.id) }
        assertTrue(list.allPacked)
    }

    @Test
    fun deselectingUnpacksAndEmptySelectionLeavesStage2() {
        val packed = PackingList().toggleSelected("water").finishStage1().togglePacked("water")
        val empty = packed.toggleSelected("water")
        assertTrue(empty.packed.isEmpty())
        assertFalse(empty.stage1Done)
        assertEquals(PackingList(), PackingList().finishStage1())
        assertEquals(PackingList(), PackingList().togglePacked("water"))
    }

    @Test
    fun presetsKeepOnlyKnownItems() {
        val list = PackingList().toggleSelected("ice_axe").finishStage1().togglePacked("ice_axe").applyPreset(CAMP_PRESET + "tidak_ada")
        assertEquals(CAMP_PRESET.toSet(), list.selected)
        assertTrue(list.packed.isEmpty())
        assertFalse(list.stage1Done)
        val known = DEFAULT_PACKING_CATALOG.map { it.id }.toSet()
        assertTrue(known.containsAll(routeRecommendedPreset(3700.0, 9000.0)))
        assertTrue("snow_goggles" in routeRecommendedPreset(3700.0, 5000.0))
        assertFalse("tenda" in routeRecommendedPreset(1800.0, 5000.0))
        assertTrue("tenda" in routeRecommendedPreset(1800.0, 7000.0))
    }

    @Test
    fun clearKeepsCustomItems() {
        val cleared = PackingList().addCustom("custom_1", "Kopi").finishStage1().cleared()
        assertEquals(1, cleared.customItems.size)
        assertFalse(cleared.hasPackingList)
    }
}
