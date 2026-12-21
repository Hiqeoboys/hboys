package id.nama.hiqeo.ui.background

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Port tabel `kPageBackgroundConfigs` dari app/test/unit/app_background_test.dart. */
class BackgroundPageTest {
    @Test
    fun intensitasDanIzinDriftPerHalaman() {
        listOf(
            BackgroundPage.Beranda, BackgroundPage.PetaDaftar, BackgroundPage.Grup, BackgroundPage.Profil,
            BackgroundPage.Pengaturan, BackgroundPage.HiqeoPlus, BackgroundPage.DetailGunung,
        ).forEach {
            assertEquals(it.name, 1f, it.intensity)
            assertTrue(it.name, it.allowDrift)
            assertTrue(it.name, it.showAura)
        }
        assertEquals(0.5f, BackgroundPage.Track.intensity)
        assertFalse(BackgroundPage.Track.allowDrift)
        assertEquals(0f, BackgroundPage.PetaPenuh.intensity)
        assertFalse(BackgroundPage.PetaPenuh.allowDrift)
        assertFalse(BackgroundPage.PetaPenuh.showAura)
        assertEquals(1f, BackgroundPage.Lainnya.intensity)
        assertFalse(BackgroundPage.Lainnya.allowDrift)
    }
}
