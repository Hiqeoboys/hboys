package id.nama.hiqeo.feature.map.offline

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Port aturan `OfflineMapAccessGuard` Flutter (evaluateOpen/evaluateDownload). */
class PlusOfflineMapGuardTest {
    @Test
    fun plusSelaluBolehTanpaMenyentuhSlot() {
        val open = evaluateOfflineOpen(hasPlus = true, slot = "a", downloaded = setOf("a", "b"), target = "c")
        assertTrue(open.gate.allowed)
        assertEquals("a", open.slot)
        assertTrue(evaluateOfflineDownload(hasPlus = true, slot = "a", occupied = setOf("a", "b"), target = "c").gate.allowed)
    }

    @Test
    fun bukaPertamaMengklaimSlot() {
        val d = evaluateOfflineOpen(false, slot = null, downloaded = emptySet(), target = "rinjani")
        assertTrue(d.gate.allowed)
        assertEquals("rinjani", d.slot)
    }

    @Test
    fun bukaSlotSendiriBoleh() {
        val d = evaluateOfflineOpen(false, slot = "rinjani", downloaded = setOf("rinjani"), target = "rinjani")
        assertTrue(d.gate.allowed)
        assertEquals("rinjani", d.slot)
    }

    @Test
    fun bukaPetaLainDiblokirSelamaPemegangSlotMasihTerunduh() {
        val d = evaluateOfflineOpen(false, slot = "rinjani", downloaded = setOf("rinjani"), target = "semeru")
        assertFalse(d.gate.allowed)
        assertEquals("rinjani", d.gate.blockerKey)
        assertEquals("rinjani", d.slot)
    }

    @Test
    fun hapusPetaPemegangSlotMembebaskanSlot() {
        // Setelah peta rinjani dihapus, slot tidak lagi terunduh: dilepas lalu diklaim gunung baru.
        val d = evaluateOfflineOpen(false, slot = "rinjani", downloaded = emptySet(), target = "semeru")
        assertTrue(d.gate.allowed)
        assertEquals("semeru", d.slot)
    }

    @Test
    fun unduhPertamaBolehDanTidakMengklaimSlot() {
        val d = evaluateOfflineDownload(false, slot = null, occupied = setOf("semeru"), target = "semeru")
        assertTrue(d.gate.allowed)
        assertNull(d.slot)
    }

    @Test
    fun unduhDiblokirSlotLain() {
        val d = evaluateOfflineDownload(false, slot = "rinjani", occupied = setOf("rinjani"), target = "semeru")
        assertFalse(d.gate.allowed)
        assertEquals("rinjani", d.gate.blockerKey)
    }

    @Test
    fun unduhDiblokirPetaLainYangTerunduhAtauSedangDiunduh() {
        val d = evaluateOfflineDownload(false, slot = null, occupied = setOf("merbabu", "semeru"), target = "semeru")
        assertFalse(d.gate.allowed)
        assertEquals("merbabu", d.gate.blockerKey)
    }

    @Test
    fun slotYangTidakAdaLagiDilepasSaatUnduh() {
        val d = evaluateOfflineDownload(false, slot = "rinjani", occupied = setOf("semeru"), target = "semeru")
        assertTrue(d.gate.allowed)
        assertNull(d.slot)
    }

    @Test
    fun unduhUlangSlotSendiriBoleh() {
        val d = evaluateOfflineDownload(false, slot = "semeru", occupied = setOf("semeru"), target = "semeru")
        assertTrue(d.gate.allowed)
        assertEquals("semeru", d.slot)
    }
}
