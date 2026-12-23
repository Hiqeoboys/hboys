package id.nama.hiqeo.feature.map.ui

import id.nama.hiqeo.feature.map.data.GpxCatalog
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class MountainListUiStateTest {
    private val assets = File("src/main/assets")
    private val packs = GpxCatalog.parse(File(assets, GpxCatalog.ASSET_PATH).readText())
        .buildPacks { path -> File(assets, path).takeIf { it.exists() }?.readText() }

    @Test
    fun pencarianMencocokkanGunungProvinsiDanNamaJalur() {
        val pack = packs.first { it.pack.trails.size > 1 }
        listOf(pack.name, pack.province, pack.pack.trails.last().name).forEach { query ->
            assertTrue(query, pack in MountainListUiState(packs = packs, query = " ${query.uppercase()} ").visible)
        }
        assertEquals(emptyList<Any>(), MountainListUiState(packs = packs, query = "tidak-ada-gunung-ini").visible)
    }

    @Test
    fun hanyaGunungPemegangSlotYangTidakTerkunci() {
        val holder = packs.first()
        val state = MountainListUiState(packs = packs, slotHolder = holder.pack.trails.first().id)
        assertFalse(state.isLocked(holder))
        assertTrue(state.isLocked(packs.last()))
        assertFalse(state.copy(slotHolder = null).isLocked(packs.last()))
    }

    @Test
    fun judulKosongTidakPernahMenyebutNull() {
        for (searching in listOf(true, false)) for (province in listOf(null, "Jawa Barat")) {
            val empty = emptyCatalog(searching, province)
            assertFalse("null" in empty.title + empty.message + empty.action)
        }
        assertEquals("Belum ada gunung di Jawa Barat", emptyCatalog(searching = false, province = "Jawa Barat").title)
        assertEquals("Muat ulang", emptyCatalog(searching = false, province = null).action)
    }
}
