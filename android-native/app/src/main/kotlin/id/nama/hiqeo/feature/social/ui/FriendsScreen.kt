package id.nama.hiqeo.feature.social.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.dto.FriendshipDto
import id.nama.hiqeo.core.network.dto.UserSummaryDto
import id.nama.hiqeo.core.plus.hasFullPlusSocial
import id.nama.hiqeo.core.realtime.RealtimeClient
import id.nama.hiqeo.core.realtime.RealtimeEvent
import id.nama.hiqeo.feature.profile.data.UserDirectory
import id.nama.hiqeo.feature.social.data.SocialRepository
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.Avatar
import id.nama.hiqeo.ui.glass.GlassSurface
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import javax.inject.Inject
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.FlowPreview
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.debounce
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.mapLatest
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

data class FriendsState(
    val accepted: List<FriendshipDto> = emptyList(),
    val incoming: List<FriendshipDto> = emptyList(),
    val outgoing: List<FriendshipDto> = emptyList(),
    val loading: Boolean = true,
    val message: String? = null,
)

@OptIn(ExperimentalCoroutinesApi::class, FlowPreview::class)
@HiltViewModel
class FriendsViewModel @Inject constructor(
    private val social: SocialRepository,
    private val directory: UserDirectory,
    private val tokenStore: TokenStore,
    realtime: RealtimeClient,
) : ViewModel() {
    private val mutable = MutableStateFlow(FriendsState())
    val state: StateFlow<FriendsState> = mutable.asStateFlow()

    val query = MutableStateFlow("")

    /** Debounce 500 ms seperti Flutter; galat jaringan berarti daftar kosong. */
    val results: StateFlow<List<UserSummaryDto>> = query
        .debounce(500)
        .distinctUntilChanged()
        .mapLatest { q -> runCatching { directory.search(q) }.getOrDefault(emptyList()) }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), emptyList())

    val signedIn: Boolean get() = tokenStore.current()?.user != null

    /** Mengirim permintaan butuh Plus sosial penuh; menerima/menolak/menghapus tetap gratis. */
    val canRequest: Boolean get() = tokenStore.current()?.user?.let { hasFullPlusSocial(it.isPlus, it.plusPlanId, it.plusExpiresAt) } == true

    init {
        refresh()
        // Event WS `friendship`: permintaan/penerimaan dari HP lain langsung terlihat.
        viewModelScope.launch { realtime.events.filter { it is RealtimeEvent.Friendship }.collect { refresh() } }
    }

    fun refresh() = run { null }

    fun request(user: UserSummaryDto) = run {
        val duplicate = social.requestFriend(user.id)
        query.value = ""
        if (duplicate) "Permintaan ke ${user.label} sudah pernah dikirim." else "Permintaan pertemanan dikirim ke ${user.label}."
    }

    fun respond(friendship: FriendshipDto, accept: Boolean) = run {
        social.respond(friendship.id, accept)
        if (accept) "${friendship.label} sekarang temanmu." else "Permintaan ditolak."
    }

    fun remove(friendship: FriendshipDto) = run {
        social.removeFriendship(friendship.id)
        "${friendship.label} dihapus."
    }

    /** Menjalankan aksi lalu memuat ulang daftar; pesan aksi menimpa pesan offline. */
    private fun run(action: suspend () -> String?) {
        viewModelScope.launch {
            mutable.value = mutable.value.copy(loading = true)
            val message = try {
                action()
            } catch (e: ApiException) {
                e.message
            }
            val me = tokenStore.current()?.user?.id
            mutable.value = try {
                val all = social.friendships()
                FriendsState(
                    accepted = all.filter { it.status == "accepted" },
                    incoming = all.filter { it.status == "pending" && it.addresseeId == me },
                    outgoing = all.filter { it.status == "pending" && it.requesterId == me },
                    loading = false,
                    message = message,
                )
            } catch (e: ApiException) {
                mutable.value.copy(loading = false, message = message ?: if (e.statusCode == 0) "Tidak ada koneksi internet." else e.message)
            }
        }
    }
}

@Composable
fun FriendsScreen(onBack: () -> Unit, onOpenProfile: (String) -> Unit, viewModel: FriendsViewModel = hiltViewModel()) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val query by viewModel.query.collectAsStateWithLifecycle()
    val results by viewModel.results.collectAsStateWithLifecycle()
    val colors = LocalHiqeoColors.current
    var removing by rememberSaveable { mutableStateOf<String?>(null) }
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar("Teman", onBack)
        if (!viewModel.signedIn) {
            Text("Masuk akun untuk berteman dengan pendaki lain.", Modifier.padding(HiqeoSpacing.lg))
            return@Column
        }
        LazyColumn(contentPadding = PaddingValues(HiqeoSpacing.lg), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
            item {
                OutlinedTextField(
                    query,
                    { viewModel.query.value = it.take(33) },
                    label = { Text("Cari username") },
                    placeholder = { Text("@username") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
            }
            if (query.isNotBlank()) {
                if (!viewModel.canRequest) {
                    item { Text("Mengirim permintaan pertemanan butuh Hiqeo Plus.", style = MaterialTheme.typography.bodySmall, color = colors.textSecondary) }
                }
                items(results, key = { "search-${it.id}" }) { user ->
                    PersonRow(user.avatarUrl, user.label, "@${user.username.orEmpty()}", user.hasPlusRim, onOpen = { onOpenProfile(user.id) }) {
                        if (viewModel.canRequest) TextButton(onClick = { viewModel.request(user) }, enabled = !state.loading) { Text("Tambah") }
                    }
                }
            }
            state.message?.let { item { Text(it, style = MaterialTheme.typography.bodySmall, color = colors.textSecondary) } }
            section("Permintaan masuk", state.incoming) { f ->
                PersonRow(f.avatarUrl, f.label, null, f.hasPlusRim, onOpen = { f.otherId?.let(onOpenProfile) }) {
                    TextButton(onClick = { viewModel.respond(f, true) }, enabled = !state.loading) { Text("Terima") }
                    TextButton(onClick = { viewModel.respond(f, false) }, enabled = !state.loading) { Text("Tolak") }
                }
            }
            section("Menunggu jawaban", state.outgoing) { f ->
                PersonRow(f.avatarUrl, f.label, null, f.hasPlusRim, onOpen = { f.otherId?.let(onOpenProfile) }) {
                    TextButton(onClick = { viewModel.remove(f) }, enabled = !state.loading) { Text("Batalkan") }
                }
            }
            section("Teman", state.accepted) { f ->
                PersonRow(f.avatarUrl, f.label, f.username?.let { "@$it" }, f.hasPlusRim, onOpen = { f.otherId?.let(onOpenProfile) }) {
                    TextButton(onClick = { removing = f.id }, enabled = !state.loading) { Text("Hapus") }
                }
            }
            if (!state.loading && state.accepted.isEmpty() && state.incoming.isEmpty() && state.outgoing.isEmpty()) {
                item { Text("Belum ada teman. Cari username untuk mulai.", color = colors.textSecondary) }
            }
        }
    }
    removing?.let { id ->
        val friendship = state.accepted.firstOrNull { it.id == id }
        AlertDialog(
            onDismissRequest = { removing = null },
            title = { Text("Hapus teman?") },
            text = { Text("${friendship?.label ?: "Teman ini"} akan dihapus dari daftar temanmu.") },
            confirmButton = {
                TextButton(onClick = {
                    removing = null
                    friendship?.let(viewModel::remove)
                }) { Text("Hapus") }
            },
            dismissButton = { TextButton(onClick = { removing = null }) { Text("Batal") } },
        )
    }
}

private fun androidx.compose.foundation.lazy.LazyListScope.section(title: String, rows: List<FriendshipDto>, row: @Composable (FriendshipDto) -> Unit) {
    if (rows.isEmpty()) return
    item(key = "title-$title") { Text(title, style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(top = HiqeoSpacing.sm)) }
    items(rows, key = { "$title-${it.id}" }) { row(it) }
}

@Composable
private fun PersonRow(
    avatarUrl: String?,
    label: String,
    subtitle: String?,
    plusRim: Boolean,
    onOpen: () -> Unit,
    actions: @Composable () -> Unit,
) {
    GlassSurface(Modifier.fillMaxWidth()) {
        Row(
            Modifier.padding(HiqeoSpacing.md),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm),
        ) {
            Row(
                Modifier.weight(1f).clickable(role = Role.Button, onClickLabel = "Buka profil", onClick = onOpen),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm),
            ) {
                Avatar(avatarUrl, label, 40.dp, plusRim = plusRim)
                Column {
                    Text(label, style = MaterialTheme.typography.bodyLarge)
                    subtitle?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = LocalHiqeoColors.current.textSecondary) }
                }
            }
            actions()
        }
    }
}
