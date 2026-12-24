package id.nama.hiqeo.feature.plus.domain

import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.dto.ProfileDto
import id.nama.hiqeo.core.network.dto.StudentVerificationsDto
import id.nama.hiqeo.core.network.hiqeoJson
import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class StudentVerificationTest {
    private val user = ProfileDto(id = "u")

    private fun latest(fields: String) = hiqeoJson.decodeFromString<StudentVerificationsDto>(
        """{"latest":{"id":"v","full_name":"Raka","student_id_number":"123","created_at":"2026-12-20T03:00:00.000Z",$fields},"items":[]}""",
    ).latest

    @Test
    fun keadaanLayarDariPengajuanTerakhir() {
        assertEquals(StudentStatus.NotSubmitted, studentStatus(user, hiqeoJson.decodeFromString<StudentVerificationsDto>("""{"latest":null,"items":[]}""").latest))
        assertEquals(
            StudentStatus.Pending("ITB", Instant.parse("2026-12-20T03:00:00Z")),
            studentStatus(user, latest(""""status":"pending","verification_method":"manual_ktm","institution_name":"ITB"""")),
        )
        assertEquals(StudentStatus.Rejected("Foto buram"), studentStatus(user, latest(""""status":"rejected","rejection_reason":" Foto buram """")))
        assertEquals(StudentStatus.Rejected("Foto atau data belum sesuai ketentuan."), studentStatus(user, latest(""""status":"rejected","rejection_reason":null""")))
        assertEquals(StudentStatus.Approved(viaEmail = false, "ITB"), studentStatus(user, latest(""""status":"approved","verification_method":"manual_ktm","institution_name":"ITB"""")))
        assertEquals(
            StudentStatus.Approved(viaEmail = true, "itb.ac.id"),
            studentStatus(user, latest(""""status":"approved","verification_method":"academic_email_otp","institution_name":"itb.ac.id","academic_email_domain":"itb.ac.id"""")),
        )
    }

    @Test
    fun profilTerverifikasiMenangAtasPengajuanDanTanpaJaringan() {
        val verified = user.copy(studentVerifiedAt = "2026-12-01T00:00:00Z", studentVerificationMethod = "academic_email_otp", studentInstitutionDomain = "ui.ac.id")
        assertEquals(StudentStatus.Approved(viaEmail = true, "ui.ac.id"), studentStatus(verified, null))
        assertEquals(StudentStatus.Approved(viaEmail = true, "ui.ac.id"), studentStatus(verified, latest(""""status":"rejected"""")))
    }

    @Test
    fun formWajibNamaInstitusiDanKartu() {
        val empty = studentFormErrors(" R ", "", hasDocument = false)
        assertNotNull(empty.name)
        assertNotNull(empty.institution)
        assertNotNull(empty.document)
        assertFalse(studentFormErrors("Raka", "ITB", hasDocument = true).any)
    }

    @Test
    fun galatTanpaPesanServerTetapPunyaKalimat() {
        for (code in listOf("INVALID_OBJECT_KEY", "OTP_MISMATCH", "FILE_TOO_LARGE", "R2_NOT_CONFIGURED", "NETWORK_UNREACHABLE")) {
            assertTrue(code, studentErrorMessage(ApiException(400, code, "Permintaan gagal (400).")).endsWith("."))
        }
        assertEquals("Kode salah. Periksa lagi 6 angka di email terbaru.", studentErrorMessage(ApiException(400, "OTP_MISMATCH", "Kode OTP salah.")))
        assertNull(studentFormErrors("Raka", "ITB", true).document)
    }
}
