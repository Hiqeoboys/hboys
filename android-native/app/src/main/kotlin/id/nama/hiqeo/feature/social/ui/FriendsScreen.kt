package id.nama.hiqeo.feature.social.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.R
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.dto.FriendshipDto
import id.nama.hiqeo.core.network.dto.UserSummaryDto
import id.nama.hiqeo.core.plus.hasFullPlusSocial
import id.nama.hiqeo.core.realtime.RealtimeClient
import id.nama.hiqeo.core.realtime.RealtimeEvent
import id.nama.hiqeo.feature.plus.ui.PlusNotice
import id.nama.hiqeo.feature.profile.data.UserDirectory
import id.nama.hiqeo.feature.social.data.SocialRepository
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.Avatar
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.HiqeoDialog
import id.nama.hiqeo.ui.components.HiqeoLoading
import id.nama.hiqeo.ui.components.HiqeoPillButton
import id.nama.hiqeo.ui.components.HiqeoPullToRefresh
import id.nama.hiqeo.ui.components.HiqeoSearchField
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.OfficialBadge
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
import javax.inject.Inject
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.FlowPreview
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.debounce
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.mapLatest
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

data class FriendsState(
    val accepted: List<FriendshipDto> = emptyList(),
    val incoming: List<FriendshipDto> = emptyList(),
    val outgoing: List<FriendshipDto> = emptyList(),
    val loading: Boolean = true,
    val message: String? = null,
    /** Pemuatan terakhir gagal, jadi daftar kosong belum tentu berarti tidak punya teman. */
    val loadFailed: Boolean = false,
) {
    val isEmpty: Boolean get() = accepted.isEmpty() && incoming.isEmpty() && outgoing.isEmpty()
}

/** Hasil untuk [query]; [users] null bila pencarian gagal. */
data class FriendSearch(val query: String, val users: List<UserSummaryDto>?)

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

    /** Debounce 500 ms seperti Flutter. */
    val results: StateFlow<FriendSearch> = query
        .debounce(500)
        .distinctUntilChanged()
        .mapLatest { q ->
            FriendSearch(
                q,
                try {
                    directory.search(q)
                } catch (_: ApiException) {
                    null
                },
            )
        }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), FriendSearch("", emptyList()))

    val userId: StateFlow<String?> = tokenStore.session.map { it?.user?.id }.stateIn(viewModelScope, SharingStarted.Eagerly, tokenStore.current()?.user?.id)

    /** Mengirim permintaan butuh Plus sosial penuh; menerima/menolak/menghapus tetap gratis. */
    val canRequest: Boolean get() = tokenStore.current()?.user?.let { hasFullPlusSocial(it.isPlus, it.plusPlanId, it.plusExpiresAt) } == true

    init {
        // Juga berjalan saat tamu kembali dari halaman masuk.
        viewModelScope.launch { userId.filterNotNull().collect { refresh() } }
        // Event WS `friendship`: permintaan/penerimaan dari HP lain langsung terlihat.
        viewModelScope.launch { realtime.events.filter { it is RealtimeEvent.Friendship }.collect { refresh() } }
    }

    fun refresh() = run { null }

    fun messageShown() {
        mutable.value = mutable.value.copy(message = null)
    }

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
                mutable.value.copy(loading = false, loadFailed = true, message = message ?: if (e.statusCode == 0) "Tidak ada koneksi internet." else e.message)
            }
        }
    }
}

/** Port `FriendsPage`: cari, permintaan masuk dalam kartu, lalu daftar teman Open Canvas. */
@Composable
fun FriendsScreen(
    onBack: () -> Unit,
    onOpenProfile: (String) -> Unit,
    onSignIn: () -> Unit,
    onOpenPlans: () -> Unit,
    viewModel: FriendsViewModel = hiltViewModel(),
) {
    val userId by viewModel.userId.collectAsStateWithLifecycle()
    val state by viewModel.state.collectAsStateWithLifecycle()
    val query by viewModel.query.collectAsStateWithLifecycle()
    val results by viewModel.results.collectAsStateWithLifecycle()
    val colors = LocalHiqeoColors.current
    var removing by rememberSaveable { mutableStateOf<String?>(null) }
    SnackbarEffect(state.message, viewModel::messageShown)
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar("Daftar Teman", onBack)
        if (userId == null) {
            HiqeoStateView(R.drawable.ic_lucide_users, "Masuk untuk berteman", "Cari pendaki lewat username dan lihat aktivitas teman setelah masuk akun.", Modifier.padding(16.dp), actionLabel = "Masuk", onAction = onSignIn)
            return@Column
        }
        HiqeoPullToRefresh(state.loading && !state.isEmpty, viewModel::refresh, Modifier.weight(1f)) {
            LazyColumn(
                Modifier.fillMaxSize().hiqeoContentWidth(),
                contentPadding = PaddingValues(start = 16.dp, top = 4.dp, end = 16.dp, bottom = HiqeoSpacing.xl),
            ) {
                item(key = "search") { HiqeoSearchField(query, { viewModel.query.value = it.take(33) }, "Cari @username pendaki…") }
                if (query.isNotBlank()) searchResults(query, results, state, viewModel, onOpenProfile, onOpenPlans)
                if (state.incoming.isNotEmpty()) {
                    sectionTitle("Permintaan pertemanan (${state.incoming.size})")
                    items(state.incoming, key = { "in-${it.id}" }) { f -> RequestCard(f, !state.loading, { f.otherId?.let(onOpenProfile) }) { viewModel.respond(f, it) } }
                }
                if (state.outgoing.isNotEmpty()) {
                    sectionTitle("Menunggu jawaban")
                    items(state.outgoing, key = { "out-${it.id}" }) { f ->
                        PersonRow(f, { f.otherId?.let(onOpenProfile) }) { HiqeoPillButton("Batalkan", { viewModel.remove(f) }, enabled = !state.loading) }
                    }
                }
                if (state.accepted.isNotEmpty()) {
                    sectionTitle("Teman (${state.accepted.size})")
                    items(state.accepted, key = { "friend-${it.id}" }) { f ->
                        PersonRow(f, { f.otherId?.let(onOpenProfile) }) {
                            // Ikon 18 dp di tengah area sentuh 48 dp, digeser supaya tepinya sejajar tepi kolom.
                            Box(
                                Modifier.offset(x = 15.dp).size(48.dp).clip(CircleShape).clickable(enabled = !state.loading, role = Role.Button) { removing = f.id },
                                contentAlignment = Alignment.Center,
                            ) { Icon(painterResource(R.drawable.ic_lucide_trash_2), "Hapus ${f.label}", Modifier.size(18.dp), tint = colors.warningText) }
                        }
                    }
                }
                if (state.isEmpty && query.isBlank()) {
                    item(key = "empty") {
                        when {
                            state.loading -> HiqeoLoading("Memuat daftar teman…")
                            state.loadFailed -> HiqeoStateView(R.drawable.ic_lucide_wifi_off, "Daftar teman belum bisa dimuat", "Periksa koneksi internetmu, lalu coba lagi.", actionLabel = "Coba lagi", onAction = viewModel::refresh, isError = true)
                            else -> HiqeoStateView(R.drawable.ic_lucide_user_plus, "Belum ada teman", "Cari username pendaki di atas untuk mulai berteman.")
                        }
                    }
                }
            }
        }
    }
    removing?.let { id ->
        val friendship = state.accepted.firstOrNull { it.id == id }
        HiqeoDialog(
            "Hapus teman?",
            "${friendship?.label ?: "Teman ini"} akan dihapus dari daftar temanmu.",
            confirmLabel = "Hapus",
            onConfirm = {
                removing = null
                friendship?.let(viewModel::remove)
            },
            onDismiss = { removing = null },
            icon = R.drawable.ic_lucide_trash_2,
            destructive = true,
        )
    }
}

private fun LazyListScope.searchResults(query: String, results: FriendSearch, state: FriendsState, viewModel: FriendsViewModel, onOpenProfile: (String) -> Unit, onOpenPlans: () -> Unit) {
    val users = results.users
    if (!viewModel.canRequest) {
        item(key = "plus") {
            PlusNotice("Mengirim permintaan pertemanan butuh Hiqeo Plus.", R.drawable.ic_lucide_lock, Modifier.padding(top = 12.dp), actionLabel = "Lihat Paket", onAction = onOpenPlans)
        }
    }
    if (results.query != query) {
        item(key = "searching") { SearchNote("Mencari…") }
    } else if (users == null) {
        item(key = "search-error") { SearchNote("Pencarian belum berhasil. Periksa koneksi internetmu.") }
    } else if (users.isEmpty()) {
        item(key = "search-empty") { SearchNote("Tidak ada akun dengan awalan \"@${query.trim().removePrefix("@")}\".") }
    } else {
        items(users, key = { "search-${it.id}" }) { user ->
            fun of(list: List<FriendshipDto>) = list.firstOrNull { it.otherId == user.id }
            PersonRow(user.avatarUrl, user.label, user.username, user.isOfficial, user.hasPlusRim, user.plusPlanId, { onOpenProfile(user.id) }) {
                val incoming = of(state.incoming)
                when {
                    of(state.accepted) != null -> RelationNote("Teman")
                    of(state.outgoing) != null -> RelationNote("Menunggu")
                    incoming != null -> HiqeoPillButton("Terima", { viewModel.respond(incoming, true) }, variant = HiqeoButtonVariant.Primary, enabled = !state.loading)
                    viewModel.canRequest -> HiqeoPillButton("Tambah", { viewModel.request(user) }, variant = HiqeoButtonVariant.Primary, enabled = !state.loading)
                }
            }
        }
    }
}

@Composable
private fun SearchNote(text: String) = Text(
    text,
    Modifier.padding(vertical = 16.dp).semantics { liveRegion = LiveRegionMode.Polite },
    style = MaterialTheme.typography.bodyMedium,
    color = LocalHiqeoColors.current.textSecondary,
)

@Composable
private fun RelationNote(text: String) = Text(text, style = hiqeoText(12.5, FontWeight.Bold), color = LocalHiqeoColors.current.textSecondary)

private fun LazyListScope.sectionTitle(title: String) = item(key = title.substringBefore(" (")) {
    Text(title, Modifier.padding(top = 24.dp, bottom = 8.dp).semantics { heading() }, style = hiqeoText(13.0, FontWeight.Bold).tabular(), color = LocalHiqeoColors.current.textSecondary)
}

/** Permintaan masuk dibingkai karena menunggu keputusan; tombolnya di bawah nama supaya nama panjang tidak terpotong. */
@Composable
private fun RequestCard(f: FriendshipDto, enabled: Boolean, onOpen: () -> Unit, onRespond: (Boolean) -> Unit) {
    TelemetrySurface(Modifier.fillMaxWidth().padding(bottom = 10.dp), framed = true, radius = 18.dp, padding = PaddingValues(horizontal = 14.dp, vertical = 8.dp)) {
        PersonRow(f, onOpen) {}
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp, Alignment.End)) {
            HiqeoPillButton("Tolak", { onRespond(false) }, enabled = enabled)
            HiqeoPillButton("Terima", { onRespond(true) }, variant = HiqeoButtonVariant.Primary, enabled = enabled)
        }
    }
}

@Composable
private fun PersonRow(f: FriendshipDto, onOpen: () -> Unit, actions: @Composable RowScope.() -> Unit) =
    PersonRow(f.avatarUrl, f.label, f.username, f.isOfficial, f.hasPlusRim, f.plusPlanId, onOpen, actions)

/** Avatar dan nama membuka profil, aksi di kanan. Nama pengguna dilewati bila sudah menjadi labelnya. */
@Composable
private fun PersonRow(avatarUrl: String?, label: String, username: String?, official: Boolean, plusRim: Boolean, planId: String?, onOpen: () -> Unit, actions: @Composable RowScope.() -> Unit) {
    val c = LocalHiqeoColors.current
    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        Row(
            // Tanpa clip: bingkai avatar Plus melebar melewati tepi baris.
            Modifier.weight(1f).clickable(role = Role.Button, onClickLabel = "Buka profil", onClick = onOpen).padding(vertical = 10.dp),
            Arrangement.spacedBy(12.dp),
            Alignment.CenterVertically,
        ) {
            Avatar(avatarUrl, label, 42.dp, plusRim = plusRim, planId = planId)
            Column(Modifier.weight(1f)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(label, Modifier.weight(1f, fill = false), style = hiqeoText(14.5, FontWeight.Bold), color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    if (official) OfficialBadge(Modifier.padding(start = 5.dp), 15.dp)
                }
                username?.takeIf { "@$it" != label }?.let { Text("@$it", style = hiqeoText(12.5), color = c.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis) }
            }
        }
        actions()
    }
}
