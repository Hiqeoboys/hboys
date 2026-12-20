package id.nama.hiqeo.core.crypto

import androidx.datastore.preferences.core.stringPreferencesKey
import com.google.crypto.tink.subtle.X25519
import id.nama.hiqeo.testAead
import id.nama.hiqeo.testDataStore
import java.util.Base64
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class IdentityKeyStoreTest {
    @get:Rule
    val tmp = TemporaryFolder()

    @Test
    fun publicKeyIsRaw32ByteStandardBase64() = runBlocking {
        val key = IdentityKeyStore(testDataStore(tmp.newFolder()), testAead()).publicKeyBase64()
        assertTrue(key, Regex("^[A-Za-z0-9+/]{43}=$").matches(key))
        assertEquals(32, Base64.getDecoder().decode(key).size)
    }

    @Test
    fun keyIsPersistedEncryptedAndStable() = runBlocking {
        val dataStore = testDataStore(tmp.newFolder())
        val aead = testAead()
        val first = IdentityKeyStore(dataStore, aead).publicKeyBase64()
        val second = IdentityKeyStore(dataStore, aead).publicKeyBase64()
        assertEquals(first, second)

        val sealed = Base64.getDecoder().decode(dataStore.data.first()[stringPreferencesKey("x25519_private_v1")])
        assertTrue("private key tidak boleh tersimpan mentah", sealed.size > 32)
        val privateKey = aead.decrypt(sealed, "hiqeo_x25519_v1".encodeToByteArray())
        assertArrayEquals(Base64.getDecoder().decode(first), X25519.publicFromPrivate(privateKey))
    }
}
