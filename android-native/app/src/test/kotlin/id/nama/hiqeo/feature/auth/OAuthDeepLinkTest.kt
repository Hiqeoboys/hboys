package id.nama.hiqeo.feature.auth

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class OAuthDeepLinkTest {
    @Test
    fun extractsCodeFromNativeCallback() {
        assertEquals("abcDEF123_-xyz", oauthCodeFrom("hiqeo://login-callback?code=abcDEF123_-xyz"))
        assertEquals("abcDEF123_-xyz", oauthCodeFrom("hiqeo://login-callback?state=s&code=abcDEF123_-xyz"))
    }

    @Test
    fun rejectsOtherLinks() {
        assertNull(oauthCodeFrom(null))
        assertNull(oauthCodeFrom("id.nama.namaapp://login-callback?code=abcDEF123_-xyz"))
        assertNull(oauthCodeFrom("hiqeo://other?code=abcDEF123_-xyz"))
        assertNull(oauthCodeFrom("hiqeo://login-callback"))
        assertNull(oauthCodeFrom("hiqeo://login-callback?code=short"))
        assertNull(oauthCodeFrom("::bukan uri::"))
    }
}
