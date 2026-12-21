package id.nama.hiqeo.feature.social.ui

import android.content.Context
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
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
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.PrimaryTabRow
import androidx.compose.material3.Tab
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.media.compressAvatarWebp
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.plus.hasFullPlusSocial
import id.nama.hiqeo.core.plus.requiresPlusSocial
import id.nama.hiqeo.feature.notifications.data.NotificationsRepository
import id.nama.hiqeo.feature.social.data.ChatMuteRepository
import id.nama.hiqeo.feature.social.data.CommunityList
import id.nama.hiqeo.feature.social.data.CommunityRepository
import id.nama.hiqeo.feature.social.data.CommunitySummary
import id.nama.hiqeo.feature.social.domain.MuteEntry
import id.nama.hiqeo.feature.social.domain.isMuted
import id.nama.hiqeo.feature.social.domain.muteKey
import id.nama.hiqeo.ui.components.Avatar
import id.nama.hiqeo.ui.glass.GlassSurface
import id.nama.hiqeo.ui.nav.NavBarReservedHeight
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import java.io.IOException
import java.time.Instant
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

data class SocialUiState(val loading: Boolean = false, val message: String? = null, val creating: Boolean = false)

@HiltViewModel
class SocialViewModel @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val communities: CommunityRepository,
    private val notifications: NotificationsRepository,
    private val mutes: ChatMuteRepository,
    private val tokenStore: TokenStore,
) : ViewModel() {
    val list: StateFlow<CommunityList?> = communities.list
    val muteEntries: StateFlow<Map<String, MuteEntry>> = mutes.mutes
    val unreadNotifications: StateFlow<Int> = notifications.items.map { items -> items.count { !it.isRead } }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), 0)
    val signedIn: StateFlow<Boolean> = tokenStore.session.map { it?.user != null }.stateIn(viewModelScope, SharingStarted.Eagerly, tokenStore.current()?.user != null)

    private val mutable = MutableStateFlow(SocialUiState())
    val state: StateFlow<SocialUiState> = mutable.asStateFlow()

    /** Hanya untuk menyembunyikan tombol; server tetap memutuskan (403 `HIQEO_PLUS_SOCIAL_REQUIRED`). */
    val canCreate: Boolean get() = tokenStore.current()?.user?.let { hasFullPlusSocial(it.isPlus, it.plusPlanId, it.plusExpiresAt) } == true

    fun refresh() {
        if (tokenStore.current()?.user == null || mutable.value.loading) return
        viewModelScope.launch {
            mutable.value = mutable.value.copy(loading = true)
            val message = try {
                if (communities.refresh().fromCache) "Offline: menampilkan daftar tersimpan." else null
            } catch (e: ApiException) {
                if (e.statusCode == 0) "Tidak ada koneksi internet." else e.message
            }
            mutable.value = mutable.value.copy(loading = false, message = message)
            try {
                notifications.refresh()
            } catch (_: ApiException) {
            }
            mutes.refresh()
        }
    }

    fun create(name: String, description: String, avatar: Uri?, onCreated: (String) -> Unit) {
        if (mutable.value.creating) return
        viewModelScope.launch {
            mutable.value = mutable.value.copy(creating = true, message = null)
            val message = try {
                val bytes = avatar?.let { compressAvatarWebp(context, it) }
                val created = communities.create(name, description, bytes)
                onCreated(created.id)
                null
            } catch (e: ApiException) {
                if (e.requiresPlusSocial) "Membuat komunitas butuh Hiqeo Plus." else e.message
            } catch (e: IOException) {
                e.message ?: "Foto tidak bisa diproses."
            }
            mutable.value = mutable.value.copy(creating = false, message = message)
        }
    }

    fun isRoomMuted(entries: Map<String, MuteEntry>, communityId: String): Boolean = isMuted(entries[muteKey("community", communityId)]?.until, Instant.now())
}

@Composable
fun SocialScreen(
    onOpenCommunity: (String) -> Unit,
    onOpenNotifications: () -> Unit,
    onOpenFriends: () -> Unit,
    onSignIn: () -> Unit,
    onOpenPaywall: () -> Unit,
    onOpenProfile: (String) -> Unit,
    viewModel: SocialViewModel = hiltViewModel(),
) {
    val signedIn by viewModel.signedIn.collectAsStateWithLifecycle()
    val list by viewModel.list.collectAsStateWithLifecycle()
    val mutes by viewModel.muteEntries.collectAsStateWithLifecycle()
    val unread by viewModel.unreadNotifications.collectAsStateWithLifecycle()
    val state by viewModel.state.collectAsStateWithLifecycle()
    val colors = LocalHiqeoColors.current
    var tab by rememberSaveable { mutableIntStateOf(0) }
    var creating by rememberSaveable { mutableStateOf(false) }
    LifecycleResumeEffect(signedIn) {
        viewModel.refresh()
        onPauseOrDispose {}
    }
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        Row(Modifier.fillMaxWidth().padding(HiqeoSpacing.lg), verticalAlignment = Alignment.CenterVertically) {
            Text("Sosial", style = MaterialTheme.typography.headlineSmall, modifier = Modifier.weight(1f))
            if (signedIn) {
                TextButton(onClick = onOpenFriends) { Text("Teman") }
                TextButton(onClick = onOpenNotifications, modifier = Modifier.semantics { contentDescription = "Notifikasi, $unread belum dibaca" }) {
                    Text(if (unread > 0) "Notifikasi ($unread)" else "Notifikasi")
                }
            }
        }
        PrimaryTabRow(selectedTabIndex = tab) {
            Tab(selected = tab == 0, onClick = { tab = 0 }, text = { Text("Komunitas") })
            Tab(selected = tab == 1, onClick = { tab = 1 }, text = { Text("Leaderboard") })
        }
        when {
            tab == 1 -> LeaderboardTab(onSignIn = onSignIn, onOpenPaywall = onOpenPaywall, onOpenProfile = onOpenProfile)
            !signedIn -> Column(Modifier.padding(HiqeoSpacing.lg), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md)) {
                Text("Masuk akun untuk bergabung dengan komunitas pendaki.", color = colors.textSecondary)
                Button(onClick = onSignIn) { Text("Masuk") }
            }
            else -> LazyColumn(
                contentPadding = PaddingValues(start = HiqeoSpacing.lg, end = HiqeoSpacing.lg, top = HiqeoSpacing.md, bottom = NavBarReservedHeight),
                verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm),
            ) {
                item {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(if (state.loading) "Memuat…" else state.message.orEmpty(), Modifier.weight(1f), style = MaterialTheme.typography.bodySmall, color = colors.textSecondary)
                        OutlinedButton(onClick = { creating = true }, enabled = !state.creating) { Text("Buat komunitas") }
                    }
                }
                val current = list
                if (current != null) {
                    communitySection("Komunitasku", current.mine, mutes, viewModel, onOpenCommunity)
                    communitySection("Jelajahi", current.others, mutes, viewModel, onOpenCommunity)
                    if (current.items.isEmpty()) item { Text("Belum ada komunitas.", color = colors.textSecondary) }
                }
            }
        }
    }
    if (creating) {
        CreateCommunityDialog(
            canCreate = viewModel.canCreate,
            busy = state.creating,
            onDismiss = { creating = false },
            onCreate = { name, description, avatar ->
                viewModel.create(name, description, avatar) {
                    creating = false
                    onOpenCommunity(it)
                }
            },
        )
    }
}

private fun LazyListScope.communitySection(
    title: String,
    rows: List<CommunitySummary>,
    mutes: Map<String, MuteEntry>,
    viewModel: SocialViewModel,
    onOpen: (String) -> Unit,
) {
    if (rows.isEmpty()) return
    item(key = "title-$title") { Text(title, style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(top = HiqeoSpacing.sm)) }
    items(rows, key = { "$title-${it.community.id}" }) { row ->
        CommunityRow(row, viewModel.isRoomMuted(mutes, row.community.id), onClick = { onOpen(row.community.id) })
    }
}

@Composable
private fun CommunityRow(row: CommunitySummary, muted: Boolean, onClick: () -> Unit) {
    val colors = LocalHiqeoColors.current
    val c = row.community
    GlassSurface(Modifier.fillMaxWidth().clickable(role = Role.Button, onClickLabel = "Buka ruang ${c.name}", onClick = onClick)) {
        Row(Modifier.padding(HiqeoSpacing.md), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md)) {
            Avatar(c.avatarUrl, c.name, 44.dp)
            Column(Modifier.weight(1f)) {
                Text(c.name, style = MaterialTheme.typography.titleSmall, maxLines = 1)
                Text(
                    row.snippet ?: c.description?.takeIf { it.isNotBlank() } ?: "${c.memberCount} anggota",
                    style = MaterialTheme.typography.bodySmall,
                    color = colors.textSecondary,
                    maxLines = 1,
                )
            }
            if (muted) Text("Dibisukan", style = MaterialTheme.typography.labelSmall, color = colors.textSecondary)
            if (row.hasUnread) {
                Box(Modifier.size(10.dp).clip(CircleShape).background(colors.notificationBadge).semantics { contentDescription = "Ada pesan belum dibaca" })
            }
        }
    }
}

@Composable
private fun CreateCommunityDialog(canCreate: Boolean, busy: Boolean, onDismiss: () -> Unit, onCreate: (String, String, Uri?) -> Unit) {
    var name by rememberSaveable { mutableStateOf("") }
    var description by rememberSaveable { mutableStateOf("") }
    var avatar by rememberSaveable { mutableStateOf<Uri?>(null) }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri -> uri?.let { avatar = it } }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Buat komunitas") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
                if (!canCreate) Text("Membuat komunitas butuh Hiqeo Plus (paket Pelajar, Tahunan, atau Lifetime).", style = MaterialTheme.typography.bodySmall)
                OutlinedTextField(name, { name = it.take(80) }, label = { Text("Nama") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                OutlinedTextField(description, { description = it.take(400) }, label = { Text("Deskripsi (opsional)") }, modifier = Modifier.fillMaxWidth())
                OutlinedButton(onClick = { picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }) {
                    Text(if (avatar == null) "Pilih foto komunitas" else "Foto dipilih")
                }
            }
        },
        confirmButton = {
            TextButton(onClick = { onCreate(name, description, avatar) }, enabled = canCreate && !busy && name.isNotBlank()) { Text(if (busy) "Membuat…" else "Buat") }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Batal") } },
    )
}
