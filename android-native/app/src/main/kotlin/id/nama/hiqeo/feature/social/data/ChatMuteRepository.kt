package id.nama.hiqeo.feature.social.data

import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.MuteApi
import id.nama.hiqeo.core.network.apiCall
import id.nama.hiqeo.core.network.dto.MuteRequest
import id.nama.hiqeo.data.AccountPrefs
import id.nama.hiqeo.feature.social.domain.MuteEntry
import id.nama.hiqeo.feature.social.domain.isMuted
import id.nama.hiqeo.feature.social.domain.mergeServerMutes
import id.nama.hiqeo.feature.social.domain.muteKey
import java.time.Instant
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json

@Serializable
private class StoredMute(val u: String? = null, val p: Boolean = false)

/**
 * Mute notifikasi per ruang (`GET/PUT /v1/mutes`), disimpan per akun di DataStore supaya service FCM bisa memeriksa
 * tanpa jaringan. Aksi offline ditandai pending dan dikirim ulang saat [refresh].
 */
@Singleton
class ChatMuteRepository @Inject constructor(
    private val api: MuteApi,
    private val prefs: AccountPrefs,
    private val tokenStore: TokenStore,
    private val json: Json,
) {
    private val mutex = Mutex()
    private val mutable = MutableStateFlow<Map<String, MuteEntry>>(emptyMap())
    val mutes: StateFlow<Map<String, MuteEntry>> = mutable.asStateFlow()
    private var loadedFor: String? = null

    fun until(roomType: String, roomId: String): Instant? = mutable.value[muteKey(roomType, roomId)]?.until

    /** Dipakai service FCM (thread latar): membaca DataStore bila belum dimuat. */
    suspend fun isMutedNow(roomType: String, roomId: String, now: Instant = Instant.now()): Boolean {
        val uid = tokenStore.current()?.user?.id ?: return false
        mutex.withLock { ensureLoadedLocked(uid) }
        return isMuted(until(roomType, roomId), now)
    }

    suspend fun refresh(now: Instant = Instant.now()) {
        val uid = tokenStore.current()?.user?.id ?: return
        mutex.withLock {
            ensureLoadedLocked(uid)
            val local = mutable.value.toMutableMap()
            for ((key, entry) in mutable.value) if (entry.pending && push(key, entry.until)) {
                if (entry.until == null) local.remove(key) else local[key] = entry.copy(pending = false)
            }
            val server = try {
                apiCall(json) { api.list() }.mutes
            } catch (_: ApiException) {
                saveLocked(uid, local)
                return
            }
            saveLocked(uid, mergeServerMutes(server, local, now))
        }
    }

    /** `until` null = nyalakan notifikasi lagi. Gagal kirim tetap tersimpan lokal sebagai pending. */
    suspend fun setMutedUntil(roomType: String, roomId: String, until: Instant?) {
        val uid = tokenStore.current()?.user?.id ?: return
        mutex.withLock {
            ensureLoadedLocked(uid)
            val key = muteKey(roomType, roomId)
            val next = mutable.value.toMutableMap()
            next[key] = MuteEntry(until, pending = true)
            saveLocked(uid, next)
            if (push(key, until)) {
                if (until == null) next.remove(key) else next[key] = MuteEntry(until)
                saveLocked(uid, next)
            }
        }
    }

    private suspend fun push(key: String, until: Instant?): Boolean {
        val (type, id) = key.split(':', limit = 2).takeIf { it.size == 2 } ?: return false
        return try {
            apiCall(json) { api.put(MuteRequest(type, id, isMuted = until != null, mutedUntil = until?.toString())) }
            true
        } catch (_: ApiException) {
            false
        }
    }

    private suspend fun ensureLoadedLocked(uid: String) {
        if (loadedFor == uid) return
        val raw = prefs.chatMutes(uid)
        val stored = try {
            raw?.let { json.decodeFromString<Map<String, StoredMute>>(it) }.orEmpty()
        } catch (_: SerializationException) {
            emptyMap()
        } catch (_: IllegalArgumentException) {
            emptyMap()
        }
        mutable.value = stored.mapValues { (_, v) -> MuteEntry(v.u?.let { runCatching { Instant.parse(it) }.getOrNull() }, v.p) }
        loadedFor = uid
    }

    private suspend fun saveLocked(uid: String, entries: Map<String, MuteEntry>) {
        mutable.value = entries
        prefs.setChatMutes(uid, json.encodeToString(entries.mapValues { (_, v) -> StoredMute(v.until?.toString(), v.pending) }))
    }
}
