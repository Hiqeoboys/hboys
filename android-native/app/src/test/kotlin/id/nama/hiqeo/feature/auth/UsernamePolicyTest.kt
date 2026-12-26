package id.nama.hiqeo.feature.auth

import id.nama.hiqeo.core.network.dto.ProfileDto
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Kasus diambil dari app/test/unit/username_policy_test.dart. */
class UsernamePolicyTest {
    @Test
    fun normalizeForModerationMapsLeetspeak() {
        assertEquals("admin", UsernamePolicy.normalizeForModeration("4DM1N"))
        assertEquals("hiqeo", UsernamePolicy.normalizeForModeration("h1q30"))
        assertEquals("astro", UsernamePolicy.normalizeForModeration("@57r0"))
        assertEquals("suport", UsernamePolicy.normalizeForModeration("\$upp0r7"))
    }

    @Test
    fun normalizeForModerationStripsSeparatorsAndCollapsesRepeats() {
        assertEquals("admin", UsernamePolicy.normalizeForModeration("a.d_m i-n"))
        assertEquals("abc", UsernamePolicy.normalizeForModeration("aaaa.bbbb_cccc"))
        assertEquals("hiqeo", UsernamePolicy.normalizeForModeration("h111q333000"))
        assertEquals("", UsernamePolicy.normalizeForModeration("___..."))
    }

    @Test
    fun acceptsValidUsernames() {
        for (ok in listOf(
            "budi", "reyamadeus", "budi ", " reyamadeus ", "raka", "raka_pratama",
            "raka.99", "abc", "a1234567890123456789", "@pendaki_merapi",
        )) {
            val result = UsernamePolicy.validate(ok)
            assertTrue("Harus valid: $ok", result.isValid)
            assertNull(result.errorMessage)
        }
        assertEquals("budi", UsernamePolicy.validate("budi ").normalized)
        assertEquals("reyamadeus", UsernamePolicy.validate(" reyamadeus ").normalized)
    }

    @Test
    fun specificIndonesianErrorPerCase() {
        val cases = mapOf(
            "" to "Username wajib diisi.",
            "   " to "Username wajib diisi.",
            "raka spasi" to "Username tidak boleh mengandung spasi.",
            "Budi" to "Gunakan huruf kecil saja (a-z).",
            "raka-jaya" to "Hanya boleh huruf kecil, angka, titik (.), atau garis bawah (_).",
            ".raka" to "Tidak boleh diawali/diakhiri titik atau memakai titik beruntun.",
            "raka." to "Tidak boleh diawali/diakhiri titik atau memakai titik beruntun.",
            "ra..ka" to "Tidak boleh diawali/diakhiri titik atau memakai titik beruntun.",
            "ab" to "Username minimal 3 karakter.",
            "a".repeat(21) to "Username maksimal 20 karakter.",
            "admin" to "Username ini tidak diperbolehkan. Pilih yang lain.",
        )
        for ((input, message) in cases) assertEquals("input '$input'", message, UsernamePolicy.validate(input).errorMessage)
    }

    @Test
    fun flagsLengthCharsEdgesAndDoubleDot() {
        assertFalse(UsernamePolicy.validate("ab").lengthOk)
        assertFalse(UsernamePolicy.validate("a".repeat(21)).lengthOk)
        assertFalse(UsernamePolicy.validate("raka-jaya").charsOk)
        assertFalse(UsernamePolicy.validate("raka jaya").charsOk)
        for (edge in listOf(".raka", "raka.", "_raka", "raka_")) assertFalse(edge, UsernamePolicy.validate(edge).edgesOk)
        assertFalse(UsernamePolicy.validate("ra..ka").noDoubleDot)
    }

    @Test
    fun rejectsReservedWordsIncludingVariants() {
        for (reserved in listOf("admin", "hiqeo", "basarnas", "4dm1n", "h.i.q.e.o", "m0d3r470r")) {
            val result = UsernamePolicy.validate(reserved)
            assertFalse("Harus ditolak: $reserved", result.isValid)
            assertTrue(result.isReserved)
        }
    }

    @Test
    fun officialAccountMayUseHiqeo() {
        assertTrue(UsernamePolicy.validate("hiqeo", userEmail = "HiqeoOfficial@gmail.com").isValid)
        assertNull(UsernamePolicy.validateDisplayName("Hiqeo Official", userEmail = "hiqeoofficial@gmail.com"))
        assertEquals(
            "Nama tampilan \"Hiqeo Official\" khusus untuk akun resmi Hiqeo.",
            UsernamePolicy.validateDisplayName("Hiqeo Official"),
        )
    }

    @Test
    fun displayNameRules() {
        assertEquals("Nama akun tidak boleh kosong.", UsernamePolicy.validateDisplayName("  "))
        assertEquals("Nama akun maksimal 40 karakter.", UsernamePolicy.validateDisplayName("a".repeat(41)))
        assertNull(UsernamePolicy.validateDisplayName("Rani Pendaki"))
    }

    @Test
    fun cooldownCountsRemainingDays() {
        val now = java.time.Instant.parse("2026-05-10T12:00:00Z")
        fun left(changed: String?, name: String = "raka_pratama") = UsernamePolicy.cooldownDaysLeft(name, changed, now)
        assertEquals(0, left(null))
        assertEquals(0, left("bukan tanggal"))
        assertEquals(7, left("2026-05-10T11:00:00Z"))
        assertEquals(1, left("2026-05-04T00:00:00Z"))
        assertEquals(0, left("2026-05-03T12:00:00Z"))
        // Username lama yang melanggar aturan boleh langsung diperbaiki.
        assertEquals(0, left("2026-05-10T11:00:00Z", name = "a"))
    }

    @Test
    fun adminAndOfficialAccountsShowTheBadge() {
        fun badge(role: String = "user", official: Boolean = false, username: String = "kallopsia") = ProfileDto(id = "u", username = username, role = role, isOfficial = official).showsOfficialBadge
        assertTrue(badge(role = "admin"))
        assertTrue(badge(role = " Admin "))
        assertTrue(badge(official = true))
        assertTrue(badge(username = "@Hiqeo"))
        assertFalse(badge())
        assertFalse(badge(role = "moderator"))
    }
}
