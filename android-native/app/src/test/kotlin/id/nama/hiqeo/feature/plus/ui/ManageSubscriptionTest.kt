package id.nama.hiqeo.feature.plus.ui

import id.nama.hiqeo.core.plus.PlusAccess
import id.nama.hiqeo.core.plus.PlusAccessState
import id.nama.hiqeo.ui.components.MeshPalette
import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ManageSubscriptionTest {
    private val now = Instant.parse("2026-12-24T05:00:00Z")
    private val started = Instant.parse("2026-01-10T05:00:00Z")

    private fun hero(access: PlusAccess, profileExpiresAt: Instant? = null) = subscriptionHero(access, started, profileExpiresAt, now)

    @Test
    fun aktifMenampilkanSisaHariDanKeduaTanggal() {
        val hero = hero(PlusAccess(PlusAccessState.Active, "annual", expiresAt = Instant.parse("2027-01-10T05:00:00Z")))
        assertEquals(17, hero.days)
        assertEquals(MeshPalette.SubActiveEmerald, hero.palette)
        assertEquals("Mulai 10 Jan 2026. Berlaku sampai 10 Jan 2027.", hero.detail)
    }

    @Test
    fun seumurHidupTanpaHitunganHari() {
        val hero = hero(PlusAccess(PlusAccessState.Active, "founding", lifetime = true))
        assertNull(hero.days)
        assertTrue(hero.detail.endsWith("Berlaku seumur hidup."))
    }

    @Test
    fun tenggangMenghitungSampaiTerkunci() {
        val expired = Instant.parse("2026-12-23T05:00:00Z")
        val hero = hero(PlusAccess(PlusAccessState.Grace, "annual", expiresAt = expired, graceEndsAt = expired.plusSeconds(3 * 86_400)))
        assertEquals(2, hero.days)
        assertEquals("Masa aktif berakhir 23 Des 2026.", hero.detail)
    }

    @Test
    fun berakhirMemakaiTanggalProfilDanTidakPernahTanggalMasaDepan() {
        val access = PlusAccess(PlusAccessState.Expired, "annual")
        assertEquals("Berakhir 1 Des 2026.", hero(access, Instant.parse("2026-12-01T05:00:00Z")).detail)
        assertFalse(hero(access, Instant.parse("2027-12-01T05:00:00Z")).detail.contains("2027"))
    }

    @Test
    fun hitungMundurKirimUlangDanUkuranBerkas() {
        assertEquals(60, resendSeconds(160_000, 100_000))
        assertEquals(1, resendSeconds(100_001, 100_000))
        assertEquals(0, resendSeconds(100_000, 100_000))
        assertEquals("jam HP dimundurkan", 60, resendSeconds(9_000_000, 100_000))
        assertEquals("1 KB", documentSize(1))
        assertEquals("1,5 MB", documentSize(1_572_864))
    }
}
