package id.nama.hiqeo.feature.jejak.ui

import android.os.SystemClock
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.dto.JejakPostDto
import id.nama.hiqeo.feature.jejak.data.JejakChange
import id.nama.hiqeo.feature.jejak.data.JejakPage
import id.nama.hiqeo.feature.jejak.data.JejakRepository
import id.nama.hiqeo.feature.jejak.data.applying
import id.nama.hiqeo.feature.social.data.BlockRepository
import id.nama.hiqeo.feature.social.data.isRouteMissing
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class JejakListState(
    /** Null selama belum pernah dimuat. */
    val posts: List<JejakPostDto>? = null,
    /** False: pemiliknya menutup Jejaknya dari pembuka profil. */
    val canView: Boolean = true,
    val nextCursor: String? = null,
    /** Isinya dari cache karena server tidak terjangkau. */
    val offline: Boolean = false,
    /** Hanya untuk muat ulang yang diminta pengguna. */
    val refreshing: Boolean = false,
    val loadingMore: Boolean = false,
    val moreFailed: Boolean = false,
    /** Alasan daftar belum bisa tampil sama sekali. */
    val error: String? = null,
    val message: String? = null,
)

/** Kalimat untuk pengguna; server lama belum punya endpoint Jejak dan menjawab 404 berbahasa Inggris. */
internal fun jejakFailure(e: ApiException): String = when {
    e.isRouteMissing -> "Jejak belum tersedia. Coba lagi nanti."
    e.statusCode == 0 || e.statusCode == 504 -> "Periksa sinyal lalu coba lagi."
    e.code == JejakRepository.POST_NOT_FOUND -> "Jejak ini sudah tidak tersedia."
    else -> e.message.orEmpty()
}

/**
 * Daftar Jejak berhalaman beserta aksinya, dipakai Sosial, Profil, dan profil pendaki. Perubahan dari layar lain (suka,
 * hapus, blokir, Jejak baru) ikut masuk lewat [JejakRepository.changes] dan [BlockRepository.ids].
 */
class JejakList(
    private val scope: CoroutineScope,
    private val repository: JejakRepository,
    private val blocks: BlockRepository,
    /** Bersama [clock] diganti di tes. */
    private val clock: () -> Long = SystemClock::elapsedRealtime,
    private val fetch: suspend (cursor: String?) -> JejakPage,
) {
    private val mutable = MutableStateFlow(JejakListState())
    val state: StateFlow<JejakListState> = mutable.asStateFlow()

    private var opened = false
    private var loadedAt: Long? = null
    private var head: Job? = null
    private var more: Job? = null
    private val liking = HashSet<String>()

    init {
        scope.launch {
            repository.changes.collect { change ->
                mutable.update { it.copy(posts = it.posts?.applying(change)) }
                if (change == JejakChange.Created && opened) load(manual = false)
            }
        }
        scope.launch { blocks.ids.collect { ids -> mutable.update { it.copy(posts = it.posts?.filterNot { post -> post.authorId in ids }) } } }
    }

    /** Dipanggil saat daftarnya tampil. Isi yang masih baru tidak dimuat ulang. */
    fun open() {
        opened = true
        if (head?.isActive == true) return
        if (mutable.value.posts != null && loadedAt?.let { clock() - it < FRESH_MS } == true) return
        load(manual = false)
    }

    fun refresh() = load(manual = true)

    private fun load(manual: Boolean) {
        head?.cancel()
        more?.cancel()
        mutable.update { it.copy(refreshing = manual, loadingMore = false, moreFailed = false, error = it.error.takeIf { manual }) }
        head = scope.launch {
            try {
                val page = fetch(null)
                // Isi dari cache dianggap basi, jadi dicoba lagi saat layar dibuka berikutnya.
                loadedAt = clock().takeUnless { page.fromCache }
                mutable.update {
                    JejakListState(
                        page.posts.shown(),
                        page.canView,
                        page.nextCursor,
                        offline = page.fromCache,
                        message = if (manual && page.fromCache) "Offline: menampilkan Jejak tersimpan." else it.message,
                    )
                }
            } catch (e: ApiException) {
                mutable.update {
                    if (it.posts == null) it.copy(refreshing = false, error = jejakFailure(e))
                    else it.copy(refreshing = false, message = if (manual) jejakFailure(e) else it.message)
                }
            }
        }
    }

    fun loadMore() {
        val current = mutable.value
        val cursor = current.nextCursor ?: return
        if (head?.isActive == true || more?.isActive == true) return
        mutable.value = current.copy(loadingMore = true, moreFailed = false)
        more = scope.launch {
            try {
                val page = fetch(cursor)
                // Linimasa diurutkan ulang di server, jadi Jejak yang sama bisa muncul lagi di halaman berikutnya.
                mutable.update { it.copy(posts = (it.posts.orEmpty() + page.posts.shown()).distinctBy(JejakPostDto::id), nextCursor = page.nextCursor, loadingMore = false) }
            } catch (_: ApiException) {
                mutable.update { it.copy(loadingMore = false, moreFailed = true) }
            }
        }
    }

    private fun List<JejakPostDto>.shown() = filterNot { it.authorId in blocks.ids.value }

    /** Akun berganti: isi akun lama dibuang, dan daftar yang sedang terbuka dimuat untuk akun baru. */
    fun reset(signedIn: Boolean) {
        head?.cancel()
        more?.cancel()
        loadedAt = null
        mutable.value = JejakListState()
        if (signedIn && opened) load(manual = false)
    }

    fun messageShown() = mutable.update { it.copy(message = null) }

    /** Ketukan berikutnya diabaikan sampai server menjawab, supaya suka dan batal suka tidak saling mendahului. */
    fun toggleLike(post: JejakPostDto) {
        if (!liking.add(post.id)) return
        scope.launch {
            try {
                repository.setLiked(post.id, !post.viewerLiked)
            } catch (e: ApiException) {
                notice(jejakFailure(e))
            } finally {
                liking -= post.id
            }
        }
    }

    fun delete(post: JejakPostDto) = act("Jejak dihapus.") { repository.delete(post.id) }

    fun block(userId: String, name: String) = act("$name diblokir.") { blocks.block(userId) }

    /** True bila laporannya terkirim. Blokir yang gagal sesudahnya diberitahukan sendiri, karena laporannya tidak perlu diulang. */
    suspend fun report(post: JejakPostDto, reason: String, details: String?, alsoBlock: Boolean): Boolean {
        try {
            repository.report(post.id, reason, details)
        } catch (e: ApiException) {
            if (e.code != JejakRepository.POST_NOT_FOUND) return false
        }
        notice(blockAfterReport(blocks, post.authorId.takeIf { alsoBlock }, post.author.label))
        return true
    }

    private fun act(done: String, action: suspend () -> Unit) {
        scope.launch {
            notice(
                try {
                    action()
                    done
                } catch (e: ApiException) {
                    jejakFailure(e)
                },
            )
        }
    }

    private fun notice(text: String) = mutable.update { it.copy(message = text) }

    private companion object {
        const val FRESH_MS = 5 * 60_000L
    }
}

/** Kalimat setelah laporan terkirim; memblokir [userId] bila diisi. Dipakai semua dialog laporan yang menawarkan blokir. */
suspend fun blockAfterReport(blocks: BlockRepository, userId: String?, name: String): String {
    if (userId == null) return "Laporan terkirim. Tim moderasi akan meninjaunya."
    return try {
        blocks.block(userId)
        "Laporan terkirim, dan $name diblokir."
    } catch (_: ApiException) {
        "Laporan terkirim, tetapi $name belum terblokir. Coba blokir lagi dari profilnya."
    }
}
