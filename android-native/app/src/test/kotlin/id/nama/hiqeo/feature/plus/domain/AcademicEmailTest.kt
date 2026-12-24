package id.nama.hiqeo.feature.plus.domain

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Kasus dari app/test/unit/academic_email_validator_test.dart. */
class AcademicEmailTest {
    private fun assertValid(category: AcademicEmailCategory, vararg emails: String) = emails.forEach {
        val check = checkAcademicEmail(it)
        assertTrue("$it: $check", check is AcademicEmailCheck.Valid && check.category == category)
        assertEquals(it.trim().lowercase(), check.email)
    }

    private fun assertRejected(reason: AcademicEmailRejection, suggestDocument: Boolean, vararg emails: String) = emails.forEach {
        val check = checkAcademicEmail(it)
        assertTrue("$it: $check", check is AcademicEmailCheck.Invalid && check.reason == reason && check.suggestDocument == suggestDocument)
    }

    @Test
    fun emailKampusDiterima() = assertValid(
        AcademicEmailCategory.University,
        "nama@students.itb.ac.id", "nama@binus.edu", "nama@kampus.edu.id", "nama@mhs.ui.ac.id", "nama@student.ugm.ac.id",
        "nama@mail.unair.ac.id", "nama@ui.ac.id", "  NAMA@Students.ITB.AC.ID  ",
    )

    @Test
    fun emailSekolahDiterima() = assertValid(
        AcademicEmailCategory.School,
        "nama@sma.belajar.id", "nama@sman1bandung.sch.id", "nama@smk.belajar.id", "nama@kota.smk.belajar.id", "nama@siswa.belajar.id",
        "nama@jabar.sma.belajar.id", "nama@madrasah.kemenag.go.id",
    )

    @Test
    fun subdomainBukanSiswaDitolakDanDiarahkanKeKartu() = assertRejected(
        AcademicEmailRejection.BlockedNonStudent, true,
        "nama@guru.sma.belajar.id", "nama@alumni.ui.ac.id", "nama@admin.smk.belajar.id", "nama@dinas.sma.belajar.id",
        "nama@tendik.siswa.belajar.id", "nama@pegawai.ui.ac.id", "nama@staff.itb.ac.id", "nama@dosen.ugm.ac.id", "nama@sd.belajar.id",
        "nama@smp.belajar.id", "nama@sd.alazhar.sch.id", "nama@smp.alazhar.sch.id",
    )

    @Test
    fun emailPribadiDanSekaliPakaiDitolak() = assertRejected(
        AcademicEmailRejection.FreeOrDisposable, true,
        "nama@gmail.com", "nama@yahoo.com", "nama@outlook.com", "nama@mailinator.com", "nama@yopmail.com", "nama@sub.gmail.com",
    )

    @Test
    fun domainLainDitolak() = assertRejected(
        AcademicEmailRejection.DomainNotAllowed, true,
        "nama@fakeac.id", "nama@ac.id", "nama@sch.id", "nama@edu.id", "nama@belajar.id", "nama@kemenag.go.id", "nama@company.co.id",
    )

    @Test
    fun formatRusakDitolakTanpaSaranKartu() = assertRejected(
        AcademicEmailRejection.InvalidFormat, false,
        "", "tidak-ada-at", "a@b@c.ac.id", "@students.itb.ac.id", ".nama@students.itb.ac.id", "nama..dua@students.itb.ac.id",
        "nama @students.itb.ac.id", "nama@edu", "nama@-itb.ac.id", "${"a".repeat(65)}@itb.ac.id",
    )
}
