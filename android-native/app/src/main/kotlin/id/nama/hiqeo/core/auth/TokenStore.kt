package id.nama.hiqeo.core.auth

import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import com.google.crypto.tink.Aead
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.dto.ProfileDto
import java.io.IOException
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

    /** Profil akun lain diabaikan: respons lama bisa tiba setelah pengguna berganti akun. */
    suspend fun updateUser(user: ProfileDto) = withContext(Dispatchers.IO) {
        ensureLoaded()
        replaceBlocking({ it.user == null || it.user.id == user.id }) { it.copy(user = user) }
    }

    suspend fun clear() = withContext(Dispatchers.IO) { clearBlocking() }

    /**
     * Sesi langsung berlaku di memori. Bila Keystore atau disk HP menolak menyimpannya, dilempar [ApiException]
     * [SESSION_NOT_SAVED]: pengguna tetap masuk selama aplikasi terbuka dan tahu harus masuk lagi nanti.
     */
    @Synchronized
    fun saveBlocking(session: StoredSession) {
        loaded = true
        state.value = session
        try {
            val sealed = aead.encrypt(json.encodeToString(session).encodeToByteArray(), ASSOCIATED_DATA)
            runBlocking { dataStore.edit { it[KEY] = Base64.getEncoder().encodeToString(sealed) } }
        } catch (_: GeneralSecurityException) {
            throw notSaved()
        } catch (_: IOException) {
            throw notSaved()
        }
    }

    @Synchronized
    fun clearBlocking() {
        loaded = true
        state.value = null
        runBlocking { dataStore.edit { it.remove(KEY) } }
    }

    /**
     * Baca-ubah-simpan dalam satu kunci. [matches] memastikan sesi yang diubah masih sesi yang sama, jadi refresh atau
     * profil akun lama tidak menimpa akun yang baru masuk. [change] null = hapus sesi. False bila sesinya sudah berganti.
     */
    @Synchronized
    fun replaceBlocking(matches: (StoredSession) -> Boolean, change: (StoredSession) -> StoredSession?): Boolean {
        val now = state.value?.takeIf(matches) ?: return false
        change(now)?.let(::saveBlocking) ?: clearBlocking()
        return true
    }

    private fun notSaved() = ApiException(0, SESSION_NOT_SAVED, "Kamu sudah masuk, tetapi HP ini menolak menyimpan sesinya. Kamu perlu masuk lagi setelah aplikasi ditutup.")

    // `loaded` dicek dulu tanpa kunci: main thread tidak ikut menunggu penyimpanan yang sedang berjalan.
    private fun ensureLoaded() {
        if (!loaded) loadBlocking()
    }

    @Synchronized
    private fun loadBlocking() {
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

    companion object {
        const val SESSION_NOT_SAVED = "SESSION_NOT_SAVED"
        private val KEY = stringPreferencesKey("session_v1")
        private val ASSOCIATED_DATA = "hiqeo_session_v1".encodeToByteArray()
    }
}
