package id.nama.hiqeo.feature.safety.domain

import java.net.URLDecoder
import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Vektor uji dari phone_validator_test.dart, hiqeo21_wave1_hybrid_sos_and_migration_test.dart, wave_c_tracking_sos_reset_test.dart. */
class SosMessagesTest {
    @Test
    fun menormalkanFormat08_628_Plus628SpasiDanTandaHubung() {
        assertEquals("+6281234567890", IndonesianPhoneValidator.toE164("0812-3456-7890"))
        assertEquals("+6281234567890", IndonesianPhoneValidator.toE164("62812 3456 7890"))
        assertEquals("+6281234567890", IndonesianPhoneValidator.toE164("+62 812 (3456) 7890"))
        assertEquals("+628123456789", IndonesianPhoneValidator.toE164("+6208123456789"))
        assertEquals("+62217654321", IndonesianPhoneValidator.toE164("021 7654321"))
    }

    @Test
    fun menolakNomorKosongNonIndonesiaAtauTerlaluPendekPanjang() {
        listOf("", "   ", "+1 555 123 4567", "08123", "081234567890123456", "bukan nomor").forEach {
            assertNull(it, IndonesianPhoneValidator.toE164(it))
        }
    }

    @Test
    fun validateErrorMengembalikanPesanSaatTidakValid() {
        assertTrue(IndonesianPhoneValidator.validateError("") != null)
        assertTrue(IndonesianPhoneValidator.validateError("12345") != null)
        assertNull(IndonesianPhoneValidator.validateError("081234567890"))
    }

    @Test
    fun menyamarkanBagianTengahNomor() {
        assertEquals("+62 812-••••-7890", IndonesianPhoneValidator.mask("+6281234567890"))
        assertEquals("+62 857-••••-4567", IndonesianPhoneValidator.mask("+628571234567"))
    }

    @Test
    fun uriTelSmsDanFormatPesanDarurat() {
        assertEquals("tel:112", buildEmergencyCallUri("112"))
        assertEquals("tel:115", buildEmergencyCallUri("115"))

        val sms = buildEmergencySmsUri(listOf("+6281234567890", "invalid-phone"), "DARURAT SOS HIQEO")
        assertEquals("sms:+6281234567890?body=DARURAT%20SOS%20HIQEO", sms)

        val fix = SosFix(-7.454, 110.44, accuracyM = 4.0, altitudeM = 2840.0)
        val msg = formatSosEmergencyMessage("Raka", fix, "Gunung Merbabu", 45, SosCategory.Injury)
        listOf("DARURAT SOS HIQEO", "Pendaki: Raka", "Gunung: Gunung Merbabu", "-7.45400, 110.44000", "2840 mdpl", "45%", "Cedera").forEach {
            assertTrue(it, msg.contains(it))
        }
        assertTrue(msg.contains("https://maps.google.com/?q=-7.45400,110.44000"))

        val copy = formatSosCoordinatesForCopy(fix, "Gunung Merbabu")
        assertEquals("-7.45400, 110.44000 | 2840 mdpl | Gunung Merbabu | https://maps.google.com/?q=-7.45400,110.44000", copy)
        assertEquals("Koordinat GPS belum tersedia", formatSosCoordinatesForCopy(null))
        assertTrue(formatSosEmergencyMessage("Raka", null, null, null, SosCategory.Other).contains("Koordinat: Koordinat GPS belum tersedia"))
    }

    @Test
    fun smsDanWhatsappEncodePersenBukanPlus() {
        val sms = buildEmergencySmsUri(listOf("+6281234567890"), "Butuh bantuan segera di jalur")
        assertTrue(sms.contains("%20"))
        assertFalse(sms.contains("+Butuh"))
        assertEquals("Butuh bantuan segera di jalur", URLDecoder.decode(sms.substringAfter("body="), Charsets.UTF_8))

        assertEquals("whatsapp://send?phone=6281234567890&text=SOS%20Darurat", buildWhatsappUri("+6281234567890", "SOS Darurat"))
        assertEquals("https://wa.me/6281234567890?text=SOS%20Darurat", buildWhatsappUri("+6281234567890", "SOS Darurat", webFallback = true))
        assertNull(buildWhatsappUri("+12", "x"))
        // Baris baru dan & di pesan tidak boleh memecah query.
        assertTrue(buildWhatsappUri("+6281234567890", "a&b\nc")!!.endsWith("text=a%26b%0Ac"))
    }

    @Test
    fun formatJarakSosSekitar() {
        assertEquals("450 m", formatNearbySosDistance(450.0))
        assertEquals("2,3 km", formatNearbySosDistance(2340.0))
        assertEquals("Di sekitar Anda", formatNearbySosDistance(-1.0))
    }

    @Test
    fun backoffAntreanSosMaksimal300Detik() {
        val min = Random(1).let { r -> (0..5).map { n -> (0 until 50).minOf { sosRetryDelaySeconds(n, r) } } }
        val max = Random(2).let { r -> (0..5).map { n -> (0 until 50).maxOf { sosRetryDelaySeconds(n, r) } } }
        assertEquals(listOf(5L, 10L, 20L, 40L, 80L, 160L), min)
        assertEquals(listOf(8L, 13L, 23L, 43L, 83L, 163L), max)
        // Eksponen dibatasi 5, jadi tidak pernah melewati 300 detik walau gagal berkali-kali.
        assertTrue((0 until 200).all { sosRetryDelaySeconds(it) in 5L..300L })
    }

    @Test
    fun polaMorseSosItu() {
        assertEquals(18, SOS_MORSE_PATTERN.size)
        assertEquals(listOf(200L, 200L, 200L, 600L, 600L, 600L, 200L, 200L, 200L), SOS_MORSE_PATTERN.filter { it.on }.map { it.durationMs })
        assertEquals(1200L, SOS_MORSE_PATTERN.last().durationMs)
        assertFalse(SOS_MORSE_PATTERN.last().on)
    }

    @Test
    fun bannerStatusHanyaUntukKondisiYangTercapai() {
        val online = buildSosStatusBanners(SosOutcome(signedIn = true).withServerResult(nearbyCount = 3, emergencyContactsNotified = 1))
        assertEquals(listOf("sos-status-saved", "sos-status-server", "sos-status-nearby", "sos-status-contacts"), online.map { it.keyId })
        assertTrue(online[2].text.contains("3 pendaki"))

        // Server menerima tetapi tidak ada pendaki sekitar/kontak akun: jangan klaim terkirim ke mereka.
        val alone = buildSosStatusBanners(SosOutcome(signedIn = true).withServerResult(0, 0))
        assertEquals(listOf("sos-status-saved", "sos-status-server"), alone.map { it.keyId })

        val offline = buildSosStatusBanners(SosOutcome(signedIn = true, queued = true))
        assertEquals(listOf("sos-status-saved", "sos-status-offline-queue"), offline.map { it.keyId })
        assertTrue(offline.last().isWarning)

        val guest = buildSosStatusBanners(SosOutcome(signedIn = false, messagingOpened = true))
        assertEquals(listOf("sos-status-saved", "sos-status-messaging", "sos-status-guest"), guest.map { it.keyId })
        assertEquals(emptyList<SosStatusBanner>(), buildSosStatusBanners(null))
    }
}
