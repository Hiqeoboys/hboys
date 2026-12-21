package id.nama.hiqeo.feature.social.ui

import android.content.Context
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.R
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
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.HiqeoIconButton
import id.nama.hiqeo.ui.components.HiqeoSheet
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.HiqeoTabColumn
import id.nama.hiqeo.ui.components.MenuRow
import id.nama.hiqeo.ui.components.SegmentedSelector
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.TelemetrySurface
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
    leaderboard: LeaderboardViewModel = hiltViewModel(),
) {
    val signedIn by viewModel.signedIn.collectAsStateWithLifecycle()
    val list by viewModel.list.collectAsStateWithLifecycle()
    val mutes by viewModel.muteEntries.collectAsStateWithLifecycle()
    val unread by viewModel.unreadNotifications.collectAsStateWithLifecycle()
    val state by viewModel.state.collectAsStateWithLifecycle()
    val lbState by leaderboard.state.collectAsStateWithLifecycle()
    val colors = LocalHiqeoColors.current
    var tab by rememberSaveable { mutableIntStateOf(0) }
    var creating by rememberSaveable { mutableStateOf(false) }
    LifecycleResumeEffect(signedIn, tab) {
        if (tab == 1) leaderboard.load(force = false) else viewModel.refresh()
        onPauseOrDispose {}
    }
    SnackbarEffect(state.message)
    HiqeoTabColumn(
        "Sosial",
        trailing = {
            if (signedIn) {
                Row(horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
                    HiqeoIconButton(R.drawable.ic_lucide_users, "Teman", onOpenFriends)
                    Box {
                        HiqeoIconButton(R.drawable.ic_lucide_bell, if (unread > 0) "Notifikasi, $unread belum dibaca" else "Notifikasi", onOpenNotifications)
                        if (unread > 0) Box(Modifier.align(Alignment.TopEnd).padding(10.dp).size(9.dp).background(colors.notificationBadge, CircleShape))
                    }
                }
            }
        },
        refreshing = if (tab == 1) false else state.loading && list != null,
        onRefresh = { if (tab == 1) leaderboard.load(force = true) else viewModel.refresh() },
    ) {
        item(key = "selector") { SegmentedSelector(listOf(0, 1), tab, { tab = it }, { if (it == 0) "Komunitas" else "Peringkat" }) }
        when {
            tab == 1 -> leaderboardItems(lbState, leaderboard, onSignIn, onOpenPaywall, onOpenProfile)
            !signedIn -> item(key = "guest") {
                HiqeoStateView(R.drawable.ic_lucide_users, "Gabung komunitas pendaki", "Masuk akun untuk bergabung dengan komunitas pendaki.", actionLabel = "Masuk", onAction = onSignIn)
            }
            else -> {
                item(key = "create") {
                    HiqeoButton(
                        "Buat komunitas",
                        { creating = true },
                        variant = HiqeoButtonVariant.Secondary,
                        enabled = !state.creating,
                        leading = { Icon(painterResource(R.drawable.ic_lucide_plus), contentDescription = null, Modifier.size(18.dp)) },
                    )
                }
                val current = list
                if (current == null) {
                    if (state.loading) item(key = "loading") { HiqeoSkeleton(rows = 4, rowHeight = 60.dp) }
                } else {
                    communitySection("Komunitasku", current.mine, mutes, viewModel, onOpenCommunity)
                    communitySection("Jelajahi", current.others, mutes, viewModel, onOpenCommunity)
                    if (current.items.isEmpty()) item(key = "empty") {
                        HiqeoStateView(R.drawable.ic_lucide_message_square, "Belum ada komunitas", "Buat komunitas pertama untuk teman sependakianmu.")
                    }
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
    item(key = "title-$title") { Text(title, style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(top = HiqeoSpacing.sm).semantics { heading() }) }
    items(rows, key = { "$title-${it.community.id}" }) { row ->
        CommunityRow(row, viewModel.isRoomMuted(mutes, row.community.id), onClick = { onOpen(row.community.id) })
    }
}

@Composable
private fun CommunityRow(row: CommunitySummary, muted: Boolean, onClick: () -> Unit) {
    val colors = LocalHiqeoColors.current
    val c = row.community
    TelemetrySurface(Modifier.fillMaxWidth(), onClick = onClick, onClickLabel = "Buka ruang ${c.name}", padding = PaddingValues(horizontal = 4.dp, vertical = 10.dp), radius = 18.dp) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md)) {
            Avatar(c.avatarUrl, c.name, 48.dp)
            Column(Modifier.weight(1f)) {
                Text(c.name, style = MaterialTheme.typography.titleSmall.copy(fontWeight = if (row.hasUnread) FontWeight.ExtraBold else FontWeight.Bold), maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(
                    row.snippet ?: c.description?.takeIf { it.isNotBlank() } ?: "${c.memberCount} anggota",
                    style = MaterialTheme.typography.bodySmall,
                    color = if (row.hasUnread) colors.textPrimary else colors.textSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            if (muted) Icon(painterResource(R.drawable.ic_lucide_bell), contentDescription = "Dibisukan", Modifier.size(16.dp), tint = colors.textSecondary)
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
    HiqeoSheet("Buat komunitas", onDismiss, subtitle = if (!canCreate) "Membuat komunitas butuh Hiqeo Plus (paket Pelajar, Tahunan, atau Lifetime)." else null) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(start = 20.dp, end = 20.dp, top = HiqeoSpacing.md, bottom = HiqeoSpacing.lg),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm),
        ) {
            OutlinedTextField(
                name,
                { name = it.take(80) },
                label = { Text("Nama") },
                singleLine = true,
                shape = RoundedCornerShape(16.dp),
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Words, imeAction = ImeAction.Next),
                modifier = Modifier.fillMaxWidth(),
            )
            OutlinedTextField(
                description,
                { description = it.take(400) },
                label = { Text("Deskripsi (opsional)") },
                supportingText = { Text("${description.length}/400") },
                shape = RoundedCornerShape(16.dp),
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
                modifier = Modifier.fillMaxWidth(),
            )
            TelemetrySurface(Modifier.fillMaxWidth(), framed = true, padding = PaddingValues(6.dp), radius = 22.dp) {
                MenuRow(
                    R.drawable.ic_lucide_image_plus,
                    if (avatar == null) "Pilih foto komunitas" else "Foto dipilih",
                    { picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) },
                )
            }
            Spacer(Modifier.height(HiqeoSpacing.sm))
            HiqeoButton(if (busy) "Membuat…" else "Buat", { onCreate(name, description, avatar) }, enabled = canCreate && name.isNotBlank(), loading = busy)
        }
    }
}
