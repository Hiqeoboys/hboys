package id.nama.hiqeo.core.plus

import java.time.Duration
import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Hanya varian debug (`src/testDebug`): penerbit token uji dan kunci dev memang tidak ada di release. */
class PlusDevToolsTest {
    @Test
    fun kunciDevSamaDenganFlutterDanTokenUjiTerverifikasi() {
        assertTrue(PlusDevTools.canIssueTestToken)
        assertEquals(DEV_PUBLIC_KEY, PlusDevTools.PUBLIC_KEY_BASE64_URL)
        val issued = Instant.parse("2026-10-31T09:00:00Z")
        val token = PlusDevTools.issueTestToken("local-device", "annual", issued, Duration.ofDays(365))
        assertNotNull(token)
        val payload = EntitlementVerifier(DEV_PUBLIC_KEY).verify(token!!)
        assertEquals("annual", payload?.planId)
        assertEquals(Instant.parse("2027-10-31T09:00:00Z"), payload?.expiresAt)
        assertNull(EntitlementVerifier(DEV_PUBLIC_KEY).verify(PlusDevTools.issueTestToken("x", "founding", issued, null)!!)?.expiresAt)
    }
}
