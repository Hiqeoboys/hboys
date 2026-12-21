package id.nama.hiqeo.core.plus

import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import com.google.crypto.tink.Aead
import java.security.GeneralSecurityException
import java.time.Instant
import java.time.format.DateTimeParseException
import java.util.Base64
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.first

/**
 * Token entitlement dan waktu periksa tertinggi, terenkripsi AEAD di DataStore aman (pola TokenStore). `lastSeen`
 * ikut dienkripsi supaya tidak bisa diturunkan untuk memperpanjang token lewat jam perangkat.
 */
@Singleton
class EntitlementStore @Inject constructor(
    private val dataStore: DataStore<Preferences>,
    private val aead: Aead,
) {
    suspend fun token(): String? = read(TOKEN)

    suspend fun saveToken(token: String) = write(TOKEN, token)

    suspend fun clearToken() {
        dataStore.edit { it.remove(TOKEN) }
    }

    suspend fun lastSeen(): Instant? = read(LAST_SEEN)?.let {
        try {
            Instant.parse(it)
        } catch (_: DateTimeParseException) {
            null
        }
    }

    suspend fun saveLastSeen(value: Instant) = write(LAST_SEEN, value.toString())

    private suspend fun read(key: Preferences.Key<String>): String? {
        val raw = dataStore.data.first()[key] ?: return null
        return try {
            aead.decrypt(Base64.getDecoder().decode(raw), key.name.encodeToByteArray()).decodeToString()
        } catch (_: GeneralSecurityException) {
            null // Kunci Keystore berganti: perlakukan seperti belum ada.
        } catch (_: IllegalArgumentException) {
            null
        }
    }

    private suspend fun write(key: Preferences.Key<String>, value: String) {
        val sealed = aead.encrypt(value.encodeToByteArray(), key.name.encodeToByteArray())
        dataStore.edit { it[key] = Base64.getEncoder().encodeToString(sealed) }
    }

    private companion object {
        val TOKEN = stringPreferencesKey("plus_entitlement_token_v1")
        val LAST_SEEN = stringPreferencesKey("plus_entitlement_last_seen_v1")
    }
}
