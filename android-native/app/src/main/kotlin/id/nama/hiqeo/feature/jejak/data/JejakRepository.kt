package id.nama.hiqeo.feature.jejak.data

import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.media.R2Uploader
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.JejakApi
import id.nama.hiqeo.core.network.OfflineGetCache
import id.nama.hiqeo.core.network.apiCall
import id.nama.hiqeo.core.network.dto.CreateJejakBody
import id.nama.hiqeo.core.network.dto.JejakCommentBody
import id.nama.hiqeo.core.network.dto.JejakCommentDto
import id.nama.hiqeo.core.network.dto.JejakCommentHiddenBody
import id.nama.hiqeo.core.network.dto.JejakMediaBody
import id.nama.hiqeo.core.network.dto.JejakPageDto
import id.nama.hiqeo.core.network.dto.JejakPostDto
import id.nama.hiqeo.core.network.dto.JejakReportBody
import id.nama.hiqeo.feature.social.domain.parseServerInstant
import java.time.Duration
import java.time.Instant
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.encodeToJsonElement

data class JejakPage(val posts: List<JejakPostDto>, val nextCursor: String?, val canView: Boolean = true, val fromCache: Boolean = false)

/** Perubahan yang harus terlihat di semua daftar Jejak yang sedang terbuka (Sosial, Profil, profil pendaki). */
sealed interface JejakChange {
    data object Created : JejakChange
    data class Removed(val postId: String) : JejakChange
    data class Liked(val postId: String, val liked: Boolean) : JejakChange

    /** [delta]: jumlah komentar yang tampil bertambah atau berkurang. */
    data class Commented(val postId: String, val delta: Int) : JejakChange
}

/** Aman diterapkan dua kali: suka yang sudah sama tidak mengubah jumlahnya. */
fun List<JejakPostDto>.applying(change: JejakChange): List<JejakPostDto> = when (change) {
    JejakChange.Created -> this
    is JejakChange.Removed -> filterNot { it.id == change.postId }
    is JejakChange.Liked -> map { post ->
        if (post.id != change.postId || post.viewerLiked == change.liked) post
        else post.copy(viewerLiked = change.liked, likesCount = (post.likesCount + if (change.liked) 1 else -1).coerceAtLeast(0))
    }
    is JejakChange.Commented -> map { if (it.id == change.postId) it.copy(commentsCount = (it.commentsCount + change.delta).coerceAtLeast(0)) else it }
}

/** Endpoint `/v1/jejak`. Halaman pertama linimasa dan Jejak sendiri di-cache per akun; Jejak pengguna lain tidak. */
@Singleton
class JejakRepository @Inject constructor(
    private val api: JejakApi,
    private val uploader: R2Uploader,
    private val cache: OfflineGetCache,
    private val tokenStore: TokenStore,
    private val json: Json,
) {
    private val mutableChanges = MutableSharedFlow<JejakChange>(extraBufferCapacity = 64)
    val changes: SharedFlow<JejakChange> = mutableChanges.asSharedFlow()

    private fun me() = tokenStore.current()?.user?.id ?: throw ApiException(401, "SESSION_EXPIRED", "Masuk akun diperlukan.")

    suspend fun feed(cursor: String? = null): JejakPage = page("jejak_feed", cursor) { api.feed(cursor) }

    suspend fun mine(cursor: String? = null): JejakPage {
        val uid = me()
        return page("jejak_mine", cursor) { api.byUser(uid, cursor) }
    }

    suspend fun ofUser(userId: String, cursor: String? = null): JejakPage = apiCall(json) { api.byUser(userId, cursor) }.toPage(fromCache = false)

    /** Halaman dari cache tidak bisa dilanjutkan: kursornya milik server. */
    private suspend fun page(key: String, cursor: String?, fetch: suspend () -> JejakPageDto): JejakPage {
        val uid = me()
        if (cursor != null) return apiCall(json) { fetch() }.toPage(fromCache = false)
        val entry = cache.get(key, uid) { json.encodeToJsonElement(apiCall(json) { fetch() }) }
        return json.decodeFromJsonElement<JejakPageDto>(entry.payload).toPage(entry.fromCache)
    }

    private fun JejakPageDto.toPage(fromCache: Boolean) = JejakPage(items, nextCursor.takeUnless { fromCache }, canView, fromCache)

    /** Tampil seketika, dan dikembalikan bila server menolak. */
    suspend fun setLiked(postId: String, liked: Boolean) {
        mutableChanges.emit(JejakChange.Liked(postId, liked))
        try {
            apiCall(json) { if (liked) api.like(postId) else api.unlike(postId) }
        } catch (e: ApiException) {
            mutableChanges.emit(if (e.code == POST_NOT_FOUND) JejakChange.Removed(postId) else JejakChange.Liked(postId, !liked))
            throw e
        }
    }

    suspend fun delete(postId: String) {
        apiCall(json) { api.delete(postId) }
        mutableChanges.emit(JejakChange.Removed(postId))
    }

    /** Server tidak lagi mengirim Jejak yang dilaporkan ke pelapornya, jadi langsung dibuang dari daftar. */
    suspend fun report(postId: String, reason: String, details: String?) {
        apiCall(json) { api.report(postId, JejakReportBody(reason.trim().take(200), details?.trim()?.take(1000)?.takeIf { it.isNotEmpty() })) }
        mutableChanges.emit(JejakChange.Removed(postId))
    }

    suspend fun uploadPhoto(webp: ByteArray, width: Int, height: Int): JejakMediaBody {
        val media = uploader.uploadMedia("jejak-media", webp, "image/webp")
        return JejakMediaBody(media.objectKey, media.publicUrl, "image", "image/webp", webp.size, width, height)
    }

    suspend fun create(body: CreateJejakBody) {
        apiCall(json) { api.create(body) }
        mutableChanges.emit(JejakChange.Created)
    }

    /**
     * Dipakai setelah pengiriman yang jawabannya hilang: server mungkin sudah menyimpannya. Melempar bila server belum
     * bisa ditanya, supaya pemanggil tidak mengirim ulang dalam keadaan tidak tahu.
     */
    suspend fun wasPosted(caption: String, now: Instant = Instant.now()): Boolean {
        val uid = me()
        val found = apiCall(json) { api.byUser(uid) }.items.any { post ->
            post.caption == caption && parseServerInstant(post.createdAt)?.let { Duration.between(it, now).abs() < RECENT } == true
        }
        if (found) mutableChanges.emit(JejakChange.Created)
        return found
    }

    suspend fun comments(postId: String, before: String? = null): List<JejakCommentDto> = apiCall(json) { api.comments(postId, before) }.comments

    suspend fun comment(postId: String, content: String): JejakCommentDto {
        val comment = apiCall(json) { api.comment(postId, JejakCommentBody(content)) }.comment
        mutableChanges.emit(JejakChange.Commented(postId, 1))
        return comment
    }

    /** Komentar yang tersembunyi sudah tidak dihitung, jadi menghapusnya tidak mengurangi jumlah lagi. */
    suspend fun deleteComment(comment: JejakCommentDto) {
        apiCall(json) { api.deleteComment(comment.postId, comment.id) }
        if (!comment.isHidden) mutableChanges.emit(JejakChange.Commented(comment.postId, -1))
    }

    suspend fun setCommentHidden(comment: JejakCommentDto, hidden: Boolean) {
        apiCall(json) { api.setCommentHidden(comment.postId, comment.id, JejakCommentHiddenBody(hidden)) }
        if (comment.isHidden != hidden) mutableChanges.emit(JejakChange.Commented(comment.postId, if (hidden) -1 else 1))
    }

    companion object {
        const val POST_NOT_FOUND = "POST_NOT_FOUND"
        private val RECENT = Duration.ofHours(1)
    }
}
