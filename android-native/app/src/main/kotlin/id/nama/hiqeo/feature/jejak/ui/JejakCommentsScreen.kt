package id.nama.hiqeo.feature.jejak.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.navigation.toRoute
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.R
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.JejakApi
import id.nama.hiqeo.core.network.dto.JejakCommentDto
import id.nama.hiqeo.feature.jejak.data.JejakRepository
import id.nama.hiqeo.feature.notifications.ui.relativeTime
import id.nama.hiqeo.feature.social.data.BlockRepository
import id.nama.hiqeo.feature.social.data.ReportTarget
import id.nama.hiqeo.feature.social.data.SocialRepository
import id.nama.hiqeo.feature.social.domain.parseServerInstant
import id.nama.hiqeo.feature.social.ui.BlockDialog
import id.nama.hiqeo.feature.social.ui.ChatInputPill
import id.nama.hiqeo.feature.social.ui.ChatSendButton
import id.nama.hiqeo.feature.social.ui.ReportDialog
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.Avatar
import id.nama.hiqeo.ui.components.HiqeoDialog
import id.nama.hiqeo.ui.components.HiqeoLoading
import id.nama.hiqeo.ui.components.HiqeoLoadingRow
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.HiqeoTextButton
import id.nama.hiqeo.ui.components.MenuAction
import id.nama.hiqeo.ui.components.OfficialBadge
import id.nama.hiqeo.ui.components.OverflowMenu
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import java.time.Instant
import java.time.ZoneId
import javax.inject.Inject
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable

/** [ownerId] = pemilik Jejak; hanya ia yang boleh menyembunyikan komentar orang lain. */
@Serializable data class JejakKomentar(val postId: String, val ownerId: String)

data class JejakCommentsState(
    /** Dari yang lama ke yang baru; null selama belum termuat. */
    val comments: List<JejakCommentDto>? = null,
    val hasOlder: Boolean = false,
    val loadingOlder: Boolean = false,
    val olderFailed: Boolean = false,
    val sending: Boolean = false,
    val error: String? = null,
    /** Jejaknya sudah dihapus atau ditutup, jadi mencoba lagi tidak berguna. */
    val gone: Boolean = false,
    val message: String? = null,
)

@HiltViewModel
class JejakCommentsViewModel @Inject constructor(
    savedState: SavedStateHandle,
    private val repository: JejakRepository,
    private val social: SocialRepository,
    private val blocks: BlockRepository,
    tokenStore: TokenStore,
) : ViewModel() {
    private val route = savedState.toRoute<JejakKomentar>()
    val myId: String? = tokenStore.current()?.user?.id
    val ownsPost = myId == route.ownerId

    private val mutable = MutableStateFlow(JejakCommentsState())
    val state: StateFlow<JejakCommentsState> = mutable.asStateFlow()
    private var loading: Job? = null

    init {
        load()
        viewModelScope.launch { blocks.ids.collect { ids -> mutable.update { it.copy(comments = it.comments?.filterNot { c -> c.authorId in ids }) } } }
    }

    fun load() {
        if (loading?.isActive == true) return
        mutable.update { it.copy(error = null) }
        loading = viewModelScope.launch {
            try {
                show(repository.comments(route.postId))
            } catch (e: ApiException) {
                mutable.update { it.copy(error = jejakFailure(e), gone = e.code == JejakRepository.POST_NOT_FOUND) }
            }
        }
    }

    private fun show(newest: List<JejakCommentDto>) = mutable.update {
        it.copy(comments = newest.filterNot { c -> c.authorId in blocks.ids.value }, hasOlder = newest.size >= JejakApi.COMMENT_PAGE_SIZE, olderFailed = false)
    }

    fun loadOlder() {
        val current = mutable.value
        val before = current.comments?.firstOrNull()?.createdAt ?: return
        if (!current.hasOlder || current.loadingOlder) return
        mutable.update { it.copy(loadingOlder = true, olderFailed = false) }
        viewModelScope.launch {
            try {
                val older = repository.comments(route.postId, before)
                mutable.update {
                    it.copy(
                        comments = (older.filterNot { c -> c.authorId in blocks.ids.value } + it.comments.orEmpty()).distinctBy(JejakCommentDto::id),
                        hasOlder = older.size >= JejakApi.COMMENT_PAGE_SIZE,
                        loadingOlder = false,
                    )
                }
            } catch (_: ApiException) {
                mutable.update { it.copy(loadingOlder = false, olderFailed = true) }
            }
        }
    }

    /** [onSent] dipanggil bila komentarnya sudah tersimpan; selain itu teksnya tetap di kolom isian. */
    fun send(text: String, onSent: () -> Unit) {
        val content = text.trim()
        if (content.isEmpty() || mutable.value.sending) return
        mutable.update { it.copy(sending = true) }
        viewModelScope.launch {
            val message = try {
                val comment = repository.comment(route.postId, content)
                mutable.update { it.copy(comments = it.comments.orEmpty() + comment) }
                onSent()
                null
            } catch (e: ApiException) {
                if (e.mayHaveSucceeded && arrived(content)) {
                    onSent()
                    null
                } else if (e.mayHaveSucceeded) {
                    "Komentar belum terkirim. Periksa sinyal lalu coba lagi."
                } else {
                    jejakFailure(e)
                }
            }
            mutable.update { it.copy(sending = false, message = message ?: it.message) }
        }
    }

    /** Jawaban server hilang: komentarnya bisa sudah tersimpan, jadi dilihat dulu supaya tidak terkirim dua kali. */
    private suspend fun arrived(content: String): Boolean {
        val known = mutable.value.comments.orEmpty().mapTo(HashSet()) { it.id }
        return try {
            val newest = repository.comments(route.postId)
            show(newest)
            newest.any { it.id !in known && it.authorId == myId && it.content == content }
        } catch (_: ApiException) {
            false
        }
    }

    fun delete(comment: JejakCommentDto) = act("Komentar dihapus.") {
        repository.deleteComment(comment)
        remove(comment)
    }

    fun setHidden(comment: JejakCommentDto, hidden: Boolean) = act(if (hidden) "Komentar disembunyikan. Penulisnya tetap bisa melihatnya." else "Komentar ditampilkan lagi.") {
        repository.setCommentHidden(comment, hidden)
        mutable.update { it.copy(comments = it.comments?.map { c -> if (c.id == comment.id) c.copy(isHidden = hidden) else c }) }
    }

    fun block(comment: JejakCommentDto) = act("${comment.author.label} diblokir.") { blocks.block(comment.authorId) }

    /** Komentar belum punya tujuan laporan sendiri di server, jadi yang dilaporkan akunnya beserta kutipan komentarnya. */
    suspend fun report(comment: JejakCommentDto, reason: String, details: String?, alsoBlock: Boolean): Boolean {
        try {
            social.report(ReportTarget.UserAccount, comment.authorId, reason, details, reportedUserId = comment.authorId, excerpt = "Komentar Jejak: ${comment.content}")
        } catch (_: ApiException) {
            return false
        }
        val message = blockAfterReport(blocks, comment.authorId.takeIf { alsoBlock }, comment.author.label)
        mutable.update { it.copy(message = message) }
        return true
    }

    fun messageShown() = mutable.update { it.copy(message = null) }

    private fun remove(comment: JejakCommentDto) = mutable.update { it.copy(comments = it.comments?.filterNot { c -> c.id == comment.id }) }

    private fun act(done: String, action: suspend () -> Unit) {
        viewModelScope.launch {
            val message = try {
                action()
                done
            } catch (e: ApiException) {
                jejakFailure(e)
            }
            mutable.update { it.copy(message = message) }
        }
    }
}

/** Permintaannya mungkin sudah diproses walau jawabannya tidak sampai. */
internal val ApiException.mayHaveSucceeded get() = statusCode == 0 || statusCode >= 500

@Composable
fun JejakCommentsScreen(onBack: () -> Unit, onOpenProfile: (String) -> Unit, viewModel: JejakCommentsViewModel = hiltViewModel()) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val list = rememberLazyListState()
    val scope = rememberCoroutineScope()
    var draft by rememberSaveable(stateSaver = TextFieldValue.Saver) { mutableStateOf(TextFieldValue()) }
    var deleting by remember { mutableStateOf<JejakCommentDto?>(null) }
    var reporting by remember { mutableStateOf<JejakCommentDto?>(null) }
    var blocking by remember { mutableStateOf<JejakCommentDto?>(null) }
    SnackbarEffect(state.message, viewModel::messageShown)
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar("Komentar", onBack)
        val comments = state.comments
        Box(Modifier.weight(1f).fillMaxWidth()) {
            val area = Modifier.hiqeoContentWidth().padding(horizontal = 16.dp, vertical = 12.dp)
            when {
                state.gone -> HiqeoStateView(R.drawable.ic_lucide_message_square, "Jejak tidak tersedia", state.error.orEmpty(), area, actionLabel = "Kembali", onAction = onBack)
                comments == null && state.error != null -> HiqeoStateView(R.drawable.ic_lucide_wifi_off, "Komentar belum bisa dimuat", state.error.orEmpty(), area, actionLabel = "Coba lagi", onAction = viewModel::load, isError = true)
                comments == null -> HiqeoLoading("Memuat komentar…", Modifier.fillMaxSize())
                comments.isEmpty() -> HiqeoStateView(R.drawable.ic_lucide_message_square, "Belum ada komentar", "Tulis komentar pertama lewat kolom di bawah.", area)
                else -> LazyColumn(
                    Modifier.fillMaxSize().hiqeoContentWidth(),
                    list,
                    PaddingValues(start = 16.dp, end = 4.dp, bottom = 8.dp),
                    // Komentar terbaru tepat di atas kolom isian; daftar pendek tetap mulai dari atas.
                    reverseLayout = true,
                    verticalArrangement = Arrangement.Top,
                ) {
                    items(comments.asReversed(), key = { it.id }) { comment ->
                        CommentRow(
                            comment,
                            onProfile = { onOpenProfile(comment.authorId) },
                            actions = when {
                                comment.authorId == viewModel.myId -> listOf(MenuAction("Hapus", destructive = true) { deleting = comment })
                                else -> listOfNotNull(
                                    if (viewModel.ownsPost) MenuAction(if (comment.isHidden) "Tampilkan lagi" else "Sembunyikan") { viewModel.setHidden(comment, !comment.isHidden) } else null,
                                    MenuAction("Laporkan") { reporting = comment },
                                    MenuAction("Blokir ${comment.author.label}", destructive = true) { blocking = comment },
                                )
                            },
                        )
                    }
                    if (state.hasOlder) item(key = "older") {
                        if (state.olderFailed) {
                            Column(Modifier.fillMaxWidth().padding(vertical = 12.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                                Text("Komentar sebelumnya belum bisa dimuat.", style = hiqeoText(13.0), color = LocalHiqeoColors.current.textSecondary)
                                HiqeoTextButton("Coba lagi", viewModel::loadOlder)
                            }
                        } else {
                            LaunchedEffect(comments.first().id) { viewModel.loadOlder() }
                            HiqeoLoadingRow("Memuat komentar sebelumnya…", Modifier.padding(vertical = 14.dp))
                        }
                    }
                }
            }
        }
        if (comments != null && !state.gone) {
            Row(Modifier.hiqeoContentWidth().padding(horizontal = 12.dp, vertical = 8.dp), Arrangement.spacedBy(8.dp), Alignment.Bottom) {
                ChatInputPill(draft, { draft = it }, "Tulis komentar", MAX_COMMENT, Modifier.weight(1f))
                ChatSendButton("Kirim komentar", enabled = draft.text.isNotBlank(), busy = "Mengirim komentar".takeIf { state.sending }) {
                    val sent = draft.text
                    viewModel.send(sent) {
                        // Teks yang sudah diganti selama pengiriman adalah komentar berikutnya.
                        if (draft.text == sent) draft = TextFieldValue()
                        scope.launch { list.animateScrollToItem(0) }
                    }
                }
            }
        }
    }
    deleting?.let { comment ->
        HiqeoDialog(
            "Hapus komentar ini?",
            comment.content.take(120),
            confirmLabel = "Hapus komentar",
            onConfirm = {
                deleting = null
                viewModel.delete(comment)
            },
            onDismiss = { deleting = null },
            destructive = true,
        )
    }
    reporting?.let { comment ->
        ReportDialog("Laporkan komentar", "Pilih alasannya. Komentar dan akun penulisnya ditinjau tim moderasi.", onDismiss = { reporting = null }, blockName = comment.author.label) { reason, details, alsoBlock ->
            viewModel.report(comment, reason, details, alsoBlock)
        }
    }
    blocking?.let { comment -> BlockDialog(comment.author.label, onDismiss = { blocking = null }) { viewModel.block(comment) } }
}

private const val MAX_COMMENT = 500

@Composable
private fun CommentRow(comment: JejakCommentDto, onProfile: () -> Unit, actions: List<MenuAction>) {
    val c = LocalHiqeoColors.current
    val author = comment.author
    val time = remember(comment.id) { parseServerInstant(comment.createdAt)?.let { relativeTime(it, Instant.now(), ZoneId.systemDefault()) } }
    Row(Modifier.fillMaxWidth().padding(vertical = 8.dp), Arrangement.spacedBy(12.dp)) {
        Avatar(comment.avatarUrl, author.label, 36.dp, Modifier.padding(top = 4.dp), plusRim = comment.hasPlusRim, planId = comment.plusPlanId, onClick = onProfile, onClickLabel = "Buka profil ${author.label}")
        Column(Modifier.weight(1f)) {
            Row(Modifier.clickable(role = Role.Button, onClickLabel = "Buka profil", onClick = onProfile), Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
                Text(author.label, Modifier.weight(1f, fill = false), style = hiqeoText(13.5, FontWeight.Bold), color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (comment.isOfficial) OfficialBadge(size = 14.dp)
                if (time != null) Text(time, Modifier.padding(start = 4.dp), style = hiqeoText(12.0), color = c.textSecondary, maxLines = 1)
            }
            Text(comment.content, Modifier.padding(top = 2.dp), style = hiqeoText(14.0, height = 1.45), color = if (comment.isHidden) c.textSecondary else c.textPrimary)
            if (comment.isHidden) Text("Disembunyikan pemilik Jejak", Modifier.padding(top = 2.dp), style = hiqeoText(12.0, FontWeight.SemiBold), color = c.textSecondary)
        }
        OverflowMenu("Menu komentar ${author.label}", actions)
    }
}
