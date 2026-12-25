package id.nama.hiqeo.feature.social.ui

import android.content.Context
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import coil3.compose.AsyncImage
import dagger.hilt.android.lifecycle.HiltViewModel
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.R
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.media.compressAvatarWebp
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.dto.JejakPostDto
import id.nama.hiqeo.core.plus.hasFullPlusSocial
import id.nama.hiqeo.core.plus.requiresPlusSocial
import id.nama.hiqeo.feature.jejak.ui.JejakFeedViewModel
import id.nama.hiqeo.feature.jejak.ui.JejakLinks
import id.nama.hiqeo.feature.jejak.ui.JejakPromptHost
import id.nama.hiqeo.feature.jejak.ui.JejakPrompts
import id.nama.hiqeo.feature.jejak.ui.jejakFeedItems
import id.nama.hiqeo.feature.plus.ui.FULL_PLAN_LABEL
import id.nama.hiqeo.feature.plus.ui.GATEWAY_PIKO_OFFSET
import id.nama.hiqeo.feature.plus.ui.PlusGatewaySheet
import id.nama.hiqeo.feature.social.data.ChatMuteRepository
import id.nama.hiqeo.feature.social.data.CommunityList
import id.nama.hiqeo.feature.social.data.CommunityRepository
import id.nama.hiqeo.feature.social.data.CommunitySummary
import id.nama.hiqeo.feature.social.domain.COMMUNITY_ACTIVITY_ORDER
import id.nama.hiqeo.feature.social.domain.parseServerInstant
import id.nama.hiqeo.feature.social.domain.socialTimeShort
import id.nama.hiqeo.ui.components.GlassSheetHost
import id.nama.hiqeo.ui.components.GooeySelector
import id.nama.hiqeo.ui.components.HiqeoDialog
import id.nama.hiqeo.ui.components.HiqeoOutlinedField
import id.nama.hiqeo.ui.components.HiqeoPullToRefresh
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.HiqeoTabHeader
import id.nama.hiqeo.ui.components.SkeletonRow
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.components.pressFeedback
import id.nama.hiqeo.ui.nav.NavBarReservedHeight
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import java.io.IOException
import java.time.Instant
import java.time.ZoneId
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

data class SocialUiState(val loading: Boolean = false, val message: String? = null, val creating: Boolean = false, val createError: String? = null)

/** Fitur Sosial yang butuh paket penuh dan kalimatnya di sheet Piko. */
private enum class SocialGate(val feature: String, val summary: String) {
    Create("Buat Komunitas & Obrolan", "Buat komunitas baru dan kirim pesan di ruang komunitas dengan Hiqeo Plus Mahasiswa atau Tahunan."),
    Leaderboard("Peringkat", "Masuk ke papan peringkat pendaki bersama pelanggan Hiqeo Plus Mahasiswa atau Tahunan."),
}

private enum class SocialTab(val label: String) { Jejak("Jejak"), Komunitas("Komunitas"), Peringkat("Peringkat") }

@HiltViewModel
class SocialViewModel @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val communities: CommunityRepository,
    private val mutes: ChatMuteRepository,
    private val tokenStore: TokenStore,
) : ViewModel() {
    val list: StateFlow<CommunityList?> = communities.list
    val signedIn: StateFlow<Boolean> = tokenStore.session.map { it?.user != null }.stateIn(viewModelScope, SharingStarted.Eagerly, tokenStore.current()?.user != null)

    private val mutable = MutableStateFlow(SocialUiState())
    val state: StateFlow<SocialUiState> = mutable.asStateFlow()

    /** Hanya untuk memilih tombol atau ajakan Plus; server tetap memutuskan (403 `HIQEO_PLUS_SOCIAL_REQUIRED`). */
    val canCreate: Boolean get() = tokenStore.current()?.user?.let { hasFullPlusSocial(it.isPlus, it.plusPlanId, it.plusExpiresAt) } == true

    fun messageShown() {
        mutable.value = mutable.value.copy(message = null)
    }

    /** [manual] false = dimuat ulang karena tab dibuka; kegagalannya hanya diberitahukan selama belum ada daftar. */
    fun refresh(manual: Boolean = true) {
        if (tokenStore.current()?.user == null || mutable.value.loading) return
        val silent = !manual && list.value != null
        viewModelScope.launch {
            mutable.value = mutable.value.copy(loading = true)
            val message = try {
                if (communities.refresh().fromCache) "Offline: menampilkan daftar tersimpan." else null
            } catch (e: ApiException) {
                if (e.statusCode == 0) "Tidak ada koneksi internet." else e.message
            }
            mutable.value = mutable.value.copy(loading = false, message = message.takeUnless { silent })
            mutes.refresh()
        }
    }

    fun create(name: String, description: String, avatar: Uri?, onNeedsPlus: () -> Unit, onCreated: (String) -> Unit) {
        if (mutable.value.creating) return
        viewModelScope.launch {
            mutable.value = mutable.value.copy(creating = true, createError = null)
            val message = try {
                val bytes = avatar?.let { compressAvatarWebp(context, it) }
                val created = communities.create(name, description, bytes)
                onCreated(created.id)
                null
            } catch (e: ApiException) {
                when {
                    e.requiresPlusSocial -> {
                        onNeedsPlus()
                        null
                    }
                    e.statusCode == 0 -> "Komunitas belum bisa dibuat. Periksa koneksi lalu coba lagi."
                    else -> e.message
                }
            } catch (e: IOException) {
                e.message ?: "Foto tidak bisa diproses."
            }
            mutable.value = mutable.value.copy(creating = false, createError = message)
        }
    }

    fun clearCreateError() {
        mutable.value = mutable.value.copy(createError = null)
    }
}

@Composable
fun SocialScreen(
    onOpenCommunity: (String) -> Unit,
    onSignIn: () -> Unit,
    onOpenPaywall: () -> Unit,
    onOpenProfile: (String) -> Unit,
    onOpenSettings: () -> Unit,
    onShareJejak: (String?) -> Unit,
    onOpenComments: (JejakPostDto) -> Unit,
    onOpenMountain: (String) -> Unit,
    viewModel: SocialViewModel = hiltViewModel(),
    leaderboard: LeaderboardViewModel = hiltViewModel(),
    feed: JejakFeedViewModel = hiltViewModel(),
) {
    val signedIn by viewModel.signedIn.collectAsStateWithLifecycle()
    val list by viewModel.list.collectAsStateWithLifecycle()
    val state by viewModel.state.collectAsStateWithLifecycle()
    val lbState by leaderboard.state.collectAsStateWithLifecycle()
    val access by leaderboard.access.collectAsStateWithLifecycle()
    val jejak by feed.jejak.state.collectAsStateWithLifecycle()
    val myId by feed.userId.collectAsStateWithLifecycle()
    val latest by feed.latest.collectAsStateWithLifecycle()
    val prompts = remember { JejakPrompts() }
    val c = LocalHiqeoColors.current
    var tab by rememberSaveable { mutableStateOf(SocialTab.Jejak) }
    var creating by rememberSaveable { mutableStateOf(false) }
    var gate by rememberSaveable { mutableStateOf<SocialGate?>(null) }
    LifecycleResumeEffect(signedIn, tab) {
        when (tab) {
            SocialTab.Jejak -> if (signedIn) feed.jejak.open()
            SocialTab.Komunitas -> viewModel.refresh(manual = false)
            SocialTab.Peringkat -> leaderboard.load(force = false)
        }
        onPauseOrDispose {}
    }
    // Tanpa daftar, pesannya tampil sebagai layar galat di tempat.
    SnackbarEffect(state.message.takeIf { list != null }, viewModel::messageShown)
    SnackbarEffect(jejak.message, feed.jejak::messageShown)
    JejakPromptHost(prompts, feed.jejak)
    val insets = WindowInsets.safeDrawing.asPaddingValues()
    GlassSheetHost(
        sheet = gate?.let { open ->
            {
                PlusGatewaySheet(
                    feature = open.feature,
                    signedIn = signedIn,
                    onSignIn = { gate = null; onSignIn() },
                    onOpenPlans = { gate = null; onOpenPaywall() },
                    onDismiss = { gate = null },
                    bottomInset = NavBarReservedHeight - 16.dp,
                    summary = open.summary,
                    subtitle = FULL_PLAN_LABEL,
                )
            }
        },
        title = gate?.let { "${it.feature} di Hiqeo Plus" }.orEmpty(),
        onDismiss = { gate = null },
        panelPadding = GATEWAY_PIKO_OFFSET,
    ) {
        // Judul dan pemilih tab tetap di tempat; hanya daftar di bawahnya yang bergulir.
        Column(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Top + WindowInsetsSides.Horizontal)).hiqeoContentWidth()) {
            HiqeoTabHeader("Sosial")
            // Tiga label dan titik unread hanya muat berbagi rata sampai skala teks ini; di atasnya barisnya bergulir.
            val large = LocalDensity.current.fontScale > 1.15f
            GooeySelector(
                options = SocialTab.entries,
                selected = tab,
                onSelect = { tab = it },
                label = SocialTab::label,
                modifier = Modifier
                    .padding(start = 16.dp, end = 16.dp, bottom = 12.dp)
                    .background(c.surface.copy(alpha = 0.72f), CircleShape)
                    .border(1.dp, c.hairline.copy(alpha = 0.65f), CircleShape)
                    .padding(4.dp),
                gap = 4.dp,
                textStyle = hiqeoText(13.5, FontWeight.Bold),
                itemPadding = PaddingValues(horizontal = if (large) 14.dp else 4.dp, vertical = 10.dp),
                scrollable = large,
                dot = { it == SocialTab.Komunitas && list?.hasAnyUnread == true },
            )
            HiqeoPullToRefresh(
                // Muat pertama memakai kerangka; mencoba lagi dari layar galat memakai indikator ini.
                refreshing = when (tab) {
                    SocialTab.Jejak -> jejak.refreshing
                    SocialTab.Komunitas -> state.loading && (list != null || state.message != null)
                    SocialTab.Peringkat -> lbState.refreshing
                },
                onRefresh = {
                    when (tab) {
                        SocialTab.Jejak -> feed.jejak.refresh()
                        SocialTab.Komunitas -> viewModel.refresh()
                        SocialTab.Peringkat -> leaderboard.load(force = true)
                    }
                },
                enabled = signedIn || tab != SocialTab.Jejak,
                modifier = Modifier.weight(1f).fillMaxWidth(),
            ) {
                LazyColumn(
                    Modifier.fillMaxSize(),
                    state = rememberSaveable(tab, saver = LazyListState.Saver) { LazyListState() },
                    contentPadding = PaddingValues(start = 16.dp, top = 10.dp, end = 16.dp, bottom = insets.calculateBottomPadding() + NavBarReservedHeight + 24.dp),
                ) {
                    when (tab) {
                        SocialTab.Jejak -> jejakFeedItems(jejak, feed.jejak, latest, myId, prompts, JejakLinks(onOpenProfile, onOpenMountain, onOpenComments), onSignIn, onShareJejak)
                        SocialTab.Komunitas -> communityItems(list, state, signedIn, viewModel.canCreate, onSignIn, viewModel::refresh, onCreate = { creating = true }, onUpgrade = { gate = SocialGate.Create }, onOpenCommunity)
                        SocialTab.Peringkat -> leaderboardItems(lbState, leaderboard, access, onSignIn, onOpenPaywall, onUpgrade = { gate = SocialGate.Leaderboard }, onOpenProfile, onOpenSettings)
                    }
                }
            }
        }
    }
    if (creating) {
        CreateCommunityDialog(
            busy = state.creating,
            error = state.createError,
            onDismiss = {
                creating = false
                viewModel.clearCreateError()
            },
            onCreate = { name, description, avatar ->
                viewModel.create(name, description, avatar, onNeedsPlus = {
                    creating = false
                    gate = SocialGate.Create
                }) {
                    creating = false
                    onOpenCommunity(it)
                }
            },
        )
    }
}

private fun LazyListScope.communityItems(
    list: CommunityList?,
    state: SocialUiState,
    signedIn: Boolean,
    canCreate: Boolean,
    onSignIn: () -> Unit,
    onRetry: () -> Unit,
    onCreate: () -> Unit,
    onUpgrade: () -> Unit,
    onOpen: (String) -> Unit,
) {
    if (!signedIn) {
        item(key = "guest") {
            HiqeoStateView(R.drawable.ic_lucide_users, "Gabung komunitas pendaki", "Masuk akun untuk bergabung dengan komunitas pendaki.", actionLabel = "Masuk", onAction = onSignIn)
        }
        return
    }
    item(key = "create") { if (canCreate) CreateButton(onCreate) else UpgradeNote(CREATE_LOCKED, onUpgrade) }
    when {
        list == null && state.message != null -> item(key = "error") {
            HiqeoStateView(R.drawable.ic_lucide_wifi_off, "Komunitas belum bisa dimuat", state.message, actionLabel = "Coba lagi", onAction = onRetry, isError = true)
        }
        list == null -> item(key = "loading") {
            HiqeoSkeleton(Modifier.padding(horizontal = 14.dp, vertical = 12.dp), spacing = 34.dp) { repeat(5) { SkeletonRow(48.dp) } }
        }
        list.items.isEmpty() -> item(key = "empty") {
            HiqeoStateView(
                R.drawable.ic_lucide_users,
                "Belum ada komunitas",
                "Belum ada komunitas pendaki. Jadilah yang pertama membuatnya.",
                actionLabel = "Buat komunitas".takeIf { canCreate },
                onAction = onCreate,
            )
        }
        else -> items(list.items.sortedWith(compareBy(COMMUNITY_ACTIVITY_ORDER) { it.community }), key = { it.community.id }) { row -> CommunityRow(row) { onOpen(row.community.id) } }
    }
}

/** Ajakan paket penuh: teks kecil tanpa bingkai yang membuka sheet Piko. */
@Composable
internal fun UpgradeNote(text: String, onClick: () -> Unit, modifier: Modifier = Modifier, radius: Dp = 18.dp, vertical: Dp = 12.dp) {
    TelemetrySurface(modifier.fillMaxWidth(), onClick = onClick, onClickLabel = "Buka Hiqeo Plus", padding = PaddingValues(horizontal = 14.dp, vertical = vertical), radius = radius) {
        Text(text, style = hiqeoText(12.5), color = LocalHiqeoColors.current.textSecondary)
    }
}

@Composable
private fun CreateButton(onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    val interaction = remember { MutableInteractionSource() }
    Row(
        Modifier
            .padding(bottom = 12.dp)
            .fillMaxWidth()
            .heightIn(min = 48.dp)
            .pressFeedback(interaction)
            .clip(RoundedCornerShape(22.dp))
            .background(c.primary)
            .clickable(interaction, indication = null, role = Role.Button, onClick = onClick)
            .padding(horizontal = 16.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(painterResource(R.drawable.ic_lucide_plus), contentDescription = null, Modifier.size(18.dp), tint = c.onPrimary)
        Text("Buat komunitas", style = MaterialTheme.typography.labelLarge, color = c.onPrimary)
    }
}

@Composable
private fun CommunityRow(row: CommunitySummary, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    val community = row.community
    val at = parseServerInstant(community.lastMessageAt)
    val preview = row.snippet?.takeIf { row.isMine && at != null }?.let { "$it · ${socialTimeShort(at!!, Instant.now(), ZoneId.systemDefault())}" }
    val members = "${community.memberCount} anggota"
    TelemetrySurface(
        Modifier.padding(bottom = 10.dp).fillMaxWidth(),
        onClick = onClick,
        onClickLabel = "Buka ruang ${community.name}",
        padding = PaddingValues(horizontal = 14.dp, vertical = 12.dp),
        radius = 22.dp,
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            CommunityAvatar(community.avatarUrl, 48.dp, R.drawable.ic_lucide_users, iconSize = 22.dp)
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(community.name, Modifier.weight(1f), style = hiqeoText(15.0, FontWeight.Bold), color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    if (row.hasUnread) {
                        Box(Modifier.padding(start = 6.dp).size(10.dp).background(c.primary, CircleShape).semantics { contentDescription = "Ada pesan belum dibaca" })
                    }
                }
                Spacer(Modifier.height(3.dp))
                Text(
                    preview ?: community.description?.trim()?.takeIf { it.isNotEmpty() }?.let { "$it\n$members" } ?: members,
                    style = hiqeoText(12.5, if (row.hasUnread) FontWeight.SemiBold else FontWeight.Normal),
                    color = if (row.hasUnread) c.textPrimary else c.textSecondary,
                    maxLines = if (preview != null) 1 else 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            Spacer(Modifier.width(10.dp))
            Text(
                if (row.isMine) "Buka" else "Lihat",
                Modifier.background(if (row.isMine) c.hairline else c.primary, RoundedCornerShape(16.dp)).padding(horizontal = 12.dp, vertical = 6.dp),
                style = hiqeoText(12.5, FontWeight.Bold),
                color = if (row.isMine) c.textPrimary else c.onPrimary,
            )
        }
    }
}

/** Avatar komunitas (`PersistentAvatarImage`): foto https di atas [fill], ikon [icon] bila belum ada foto. */
@Composable
internal fun CommunityAvatar(
    url: Any?,
    size: Dp,
    @DrawableRes icon: Int,
    modifier: Modifier = Modifier,
    iconSize: Dp = 24.dp,
    fill: Color = LocalHiqeoColors.current.hairline,
    ink: Color = LocalHiqeoColors.current.textPrimary,
) {
    Box(modifier.size(size).clip(CircleShape).background(fill), contentAlignment = Alignment.Center) {
        Icon(painterResource(icon), contentDescription = null, Modifier.size(iconSize), tint = ink)
        // Foto pilihan pengguna (`Uri`) hanya dipakai pratinjau dialog; URL server wajib https.
        url?.takeIf { it is Uri || it.toString().startsWith("https://") }?.let {
            AsyncImage(it, contentDescription = null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
        }
    }
}

/** Foto profil komunitas yang bisa diganti di dialog buat dan edit. */
@Composable
internal fun CommunityPhotoPicker(photo: Any?, size: Dp, @DrawableRes icon: Int, iconSize: Dp, ink: Color, caption: String, enabled: Boolean, onPicked: (Uri) -> Unit) {
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri -> uri?.let(onPicked) }
    Column(
        Modifier.fillMaxWidth().clickable(remember { MutableInteractionSource() }, indication = null, enabled = enabled, role = Role.Button) {
            picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
        },
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        CommunityAvatar(photo, size, icon, iconSize = iconSize, ink = ink)
        Spacer(Modifier.height(6.dp))
        Text(caption, style = hiqeoText(12.5, FontWeight.SemiBold), color = LocalHiqeoColors.current.primary)
    }
}

@Composable
private fun CreateCommunityDialog(busy: Boolean, error: String?, onDismiss: () -> Unit, onCreate: (String, String, Uri?) -> Unit) {
    val c = LocalHiqeoColors.current
    var name by rememberSaveable { mutableStateOf("") }
    var description by rememberSaveable { mutableStateOf("") }
    var photo by rememberSaveable { mutableStateOf<Uri?>(null) }
    HiqeoDialog(
        title = "Buat komunitas baru",
        message = null,
        confirmLabel = if (busy) "Membuat…" else "Buat",
        onConfirm = { if (name.isNotBlank()) onCreate(name, description, photo) },
        onDismiss = onDismiss,
        busy = busy,
    ) {
        CommunityPhotoPicker(photo, 72.dp, R.drawable.ic_material_add_a_photo, 24.dp, c.textPrimary, "Pilih foto profil komunitas", !busy) { photo = it }
        Spacer(Modifier.height(14.dp))
        HiqeoOutlinedField(name, { name = it }, "Nama komunitas", 80, enabled = !busy, capitalization = KeyboardCapitalization.Words, imeAction = ImeAction.Next)
        Spacer(Modifier.height(12.dp))
        HiqeoOutlinedField(description, { description = it }, "Deskripsi singkat", 300, lines = 3, enabled = !busy)
        if (error != null) DialogError(error)
    }
}

/** Galat di dalam dialog: snackbar berada di belakang tirai dialog dan tidak terbaca. */
@Composable
internal fun DialogError(text: String) {
    Text(text, Modifier.padding(top = 8.dp).semantics { liveRegion = LiveRegionMode.Polite }, style = hiqeoText(12.0), color = LocalHiqeoColors.current.warningText)
}

private const val CREATE_LOCKED =
    "Kamu dapat bergabung dan membaca pesan komunitas. Berlangganan Paket Mahasiswa atau Paket Tahunan untuk membuat komunitas dan mengirim pesan."
