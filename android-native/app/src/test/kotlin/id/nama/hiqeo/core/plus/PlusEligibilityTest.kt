package id.nama.hiqeo.core.plus

import java.time.Instant
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

// Grup "Leaderboard Plus Eligibility" dari notification_dedup_mute_self_anon_sos_test.dart, disesuaikan dengan
// daftar server (utils/plus.ts) karena server yang menegakkan gerbang Plus.
class PlusEligibilityTest {
    private val now = Instant.parse("2026-12-01T00:00:00Z")

    @Test
    fun `student annual dan lifetime masuk sosial penuh`() {
        listOf(
            "student", "student_annual", "student_yearly", "student_alam", "pelajar", "pelajar_tahunan", "mahasiswa", "mahasiswa_tahunan",
            "plus_student", "annual", "yearly", "tahunan", "plus_annual", "plus_yearly", "lifetime", "ultima", "plus_ultima", " Founder ",
        ).forEach { assertTrue("Plan $it wajib masuk", hasFullPlusSocial(true, it, null, now)) }
    }

    @Test
    fun `free starter monthly dan kosong tidak masuk sosial penuh`() {
        listOf("free", "starter", "monthly", "student_monthly", "alam_monthly", "", null, "paket_asing")
            .forEach { assertFalse("Plan $it tidak boleh masuk", hasFullPlusSocial(true, it, null, now)) }
        assertTrue(isActivePlus(true, "monthly", null, now))
    }

    @Test
    fun `kedaluwarsa kecuali lifetime`() {
        assertFalse(hasFullPlusSocial(true, "annual", "2026-11-30T23:59:59Z", now))
        assertTrue(hasFullPlusSocial(true, "annual", "2027-01-01T00:00:00Z", now))
        assertTrue(hasFullPlusSocial(true, "ultima", "2020-01-01T00:00:00Z", now))
        assertFalse(hasFullPlusSocial(false, "ultima", null, now))
        assertFalse(hasFullPlusSocial(true, "annual", "bukan-tanggal", now))
    }
}
