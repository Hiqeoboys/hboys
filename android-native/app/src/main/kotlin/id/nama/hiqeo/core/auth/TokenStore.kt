package id.nama.hiqeo.core.auth

import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import com.google.crypto.tink.Aead
import id.nama.hiqeo.core.network.dto.ProfileDto
import java.security.GeneralSecurityException
import java.util.Base64
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

@Serializable
data class StoredSession(
    val accessToken: String,
    val refreshToken: String,
    val user: ProfileDto? = null,
)

/**
 * Sesi JWT terenkripsi AEAD di DataStore. Versi sinkron (`current`, `saveBlocking`, `clearBlocking`)
 * dipakai interceptor dan authenticator OkHttp yang berjalan di thread jaringan; jangan dipanggil dari main thread.
 */
@Singleton
class TokenStore @Inject constructor(
    private val dataStore: DataStore<Preferences>,
    private val aead: Aead,
    private val json: Json,
) {
    private val state = MutableStateFlow<StoredSession?>(null)
    val session: StateFlow<StoredSession?> = state.asStateFlow()

    @Volatile
    private var loaded = false

    fun current(): StoredSession? {
        ensureLoaded()
        return state.value
    }

    suspend fun load() = withContext(Dispatchers.IO) { ensureLoaded() }

    suspend fun save(session: StoredSession) = withContext(Dispatchers.IO) { saveBlocking(session) }

    suspend fun updateUser(user: ProfileDto) = withContext(Dispatchers.IO) {
        current()?.let { saveBlocking(it.copy(user = user)) }
    }

    suspend fun clear() = withContext(Dispatchers.IO) { clearBlocking() }

    @Synchronized
    fun saveBlocking(session: StoredSession) {
        loaded = true
        state.value = session
        val sealed = aead.encrypt(json.encodeToString(session).encodeToByteArray(), ASSOCIATED_DATA)
        runBlocking { dataStore.edit { it[KEY] = Base64.getEncoder().encodeToString(sealed) } }
    }

    @Synchronized
    fun clearBlocking() {
        loaded = true
        state.value = null
        runBlocking { dataStore.edit { it.remove(KEY) } }
    }

    @Synchronized
    private fun ensureLoaded() {
        if (loaded) return
        val raw = runBlocking { dataStore.data.first()[KEY] }
        state.value = raw?.let(::decode)
        loaded = true
    }

    private fun decode(raw: String): StoredSession? = try {
        val plain = aead.decrypt(Base64.getDecoder().decode(raw), ASSOCIATED_DATA)
        json.decodeFromString<StoredSession>(plain.decodeToString())
    } catch (_: GeneralSecurityException) {
        null // Kunci Keystore berganti (mis. reinstall): mulai lagi sebagai tamu.
    } catch (_: IllegalArgumentException) {
        null
    }

    private companion object {
        val KEY = stringPreferencesKey("session_v1")
        val ASSOCIATED_DATA = "hiqeo_session_v1".encodeToByteArray()
    }
}
