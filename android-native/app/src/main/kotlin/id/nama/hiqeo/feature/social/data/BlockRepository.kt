package id.nama.hiqeo.feature.social.data

import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.FriendApi
import id.nama.hiqeo.core.network.OfflineGetCache
import id.nama.hiqeo.core.network.apiCall
import id.nama.hiqeo.core.network.dto.UserSummaryDto
import id.nama.hiqeo.core.network.dto.UsersEnvelope
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.encodeToJsonElement

/**
 * Pengguna yang diblokir akun aktif. Server sudah menyaring jawabannya; [ids] dipakai untuk yang tidak lewat server lagi:
 * pesan realtime, cache chat, dan daftar yang sudah tampil. SOS dan kontak darurat tidak pernah membacanya.
 */
@Singleton
class BlockRepository @Inject constructor(
    private val api: FriendApi,
    private val cache: OfflineGetCache,
    private val tokenStore: TokenStore,
    private val json: Json,
) {
    private val mutableIds = MutableStateFlow<Set<String>>(emptySet())
    val ids: StateFlow<Set<String>> = mutableIds.asStateFlow()

    private fun userId() = tokenStore.current()?.user?.id

    suspend fun load(): List<UserSummaryDto> {
        val uid = userId() ?: return emptyList()
        val entry = cache.get(CACHE_KEY, uid) { json.encodeToJsonElement(apiCall(json) { api.blocks() }) }
        val users = json.decodeFromJsonElement<UsersEnvelope>(entry.payload).users
        if (userId() == uid) mutableIds.value = users.mapTo(HashSet()) { it.id }
        return users
    }

    suspend fun block(targetUserId: String) {
        call { api.block(targetUserId) }
        mutableIds.update { it + targetUserId }
    }

    suspend fun unblock(targetUserId: String) {
        call { api.unblock(targetUserId) }
        mutableIds.update { it - targetUserId }
    }

    /** Server lama menjawab 404 tanpa kode dengan pesan bahasa Inggris. */
    private suspend fun call(block: suspend () -> Unit) {
        try {
            apiCall(json) { block() }
        } catch (e: ApiException) {
            throw if (e.isRouteMissing) ApiException(404, e.code, "Blokir belum tersedia. Coba lagi nanti.") else e
        }
    }

    fun clearForAccountChange() {
        mutableIds.value = emptySet()
    }

    private companion object {
        const val CACHE_KEY = "blocks"
    }
}

/** 404 bawaan server tanpa `code`: endpointnya belum ada di server yang sedang berjalan. */
val ApiException.isRouteMissing: Boolean get() = code == "HTTP_404"
