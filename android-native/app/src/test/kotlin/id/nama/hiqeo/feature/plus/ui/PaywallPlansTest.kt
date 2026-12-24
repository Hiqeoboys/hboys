package id.nama.hiqeo.feature.plus.ui

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PaywallPlansTest {
    @Test
    fun hargaDipecahUntukDotMatrix() {
        assertEquals(Triple("Rp", "149.000", ""), splitPrice("Rp149.000"))
        assertEquals(Triple("IDR", "7.900", "/ bulan"), splitPrice(" IDR 7.900 / bulan "))
        assertNull(splitPrice("Harga dimuat saat online"))
    }

    @Test
    fun paketDikenaliDariSemuaAliasnya() {
        assertEquals(PlanKind.Starter, planKind(" Trip_Pass_3D "))
        assertEquals(PlanKind.Student, planKind("student_alam"))
        assertEquals(PlanKind.Founding, planKind("ultima"))
        assertEquals(PlanKind.Monthly, planKind("alam_monthly"))
        assertNull(planKind("paket_baru"))
    }

    @Test
    fun keuntunganSosialHanyaUntukPaketYangDiterimaServer() {
        fun social(id: String) = planBenefits(id).count { "Komunitas" in it.first || "Leaderboard" in it.first }
        assertEquals(2, social("annual"))
        assertEquals(2, social("founding"))
        assertEquals(0, social("alam_monthly"))
        assertEquals(0, social("starter"))
        assertEquals("Durasi Hiqeo Plus Seumur Hidup", planBenefits("founding").first().first)
        assertEquals("Durasi Hiqeo Plus 30 Hari", planBenefits("alam_monthly").first().first)
    }

    @Test
    fun paketPelajarDitahanSampaiTerverifikasi() {
        assertTrue(needsStudentProof("student_alam", verified = false))
        assertTrue(needsStudentProof("mahasiswa", verified = false))
        assertFalse(needsStudentProof("student_alam", verified = true))
        assertFalse(needsStudentProof("annual", verified = false))
        assertFalse(needsStudentProof(null, verified = false))
    }
}
