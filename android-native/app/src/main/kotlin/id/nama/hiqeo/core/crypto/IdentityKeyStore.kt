package id.nama.hiqeo.core.crypto

import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import com.google.crypto.tink.Aead
import com.google.crypto.tink.subtle.X25519
import java.security.GeneralSecurityException
import java.util.Base64
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/** Kunci identitas X25519 perangkat untuk `POST /v1/profiles/register`. Private key disimpan terenkripsi AEAD. */
@Singleton
class IdentityKeyStore @Inject constructor(
    private val dataStore: DataStore<Preferences>,
    private val aead: Aead,
) {
    private val mutex = Mutex()

    /** Kunci publik mentah 32 byte, base64 standar: cocok dengan regex backend `^[A-Za-z0-9+/]{43}=$`. */
    suspend fun publicKeyBase64(): String = mutex.withLock {
        val privateKey = loadPrivateKey() ?: X25519.generatePrivateKey().also { savePrivateKey(it) }
        Base64.getEncoder().encodeToString(X25519.publicFromPrivate(privateKey))
    }

    private suspend fun loadPrivateKey(): ByteArray? {
        val raw = dataStore.data.first()[KEY] ?: return null
        return try {
            aead.decrypt(Base64.getDecoder().decode(raw), ASSOCIATED_DATA)
        } catch (_: GeneralSecurityException) {
            null // Kunci baru dibuat; register mengganti public_key di server.
        }
    }

    private suspend fun savePrivateKey(privateKey: ByteArray) {
        val sealed = aead.encrypt(privateKey, ASSOCIATED_DATA)
        dataStore.edit { it[KEY] = Base64.getEncoder().encodeToString(sealed) }
    }

    private companion object {
        val KEY = stringPreferencesKey("x25519_private_v1")
        val ASSOCIATED_DATA = "hiqeo_x25519_v1".encodeToByteArray()
    }
}
