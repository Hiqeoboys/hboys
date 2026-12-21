package id.nama.hiqeo.feature.profile.ui

import android.content.ActivityNotFoundException
import android.content.Context
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.FileProvider
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.navigation.toRoute
import dagger.hilt.android.lifecycle.HiltViewModel
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.R
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.media.R2Uploader
import id.nama.hiqeo.core.media.compressAvatarWebp
import id.nama.hiqeo.core.network.AchievementApi
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.apiCall
import id.nama.hiqeo.core.network.dto.FriendshipDto
import id.nama.hiqeo.core.network.dto.ProfileDto
import id.nama.hiqeo.core.network.dto.ProfilePatch
import id.nama.hiqeo.core.network.dto.PublicProfileDto
import id.nama.hiqeo.core.plus.hasFullPlusSocial
import id.nama.hiqeo.feature.achievements.data.AchievementSyncer
import id.nama.hiqeo.feature.achievements.domain.HIQEO_BADGE_BY_ID
import id.nama.hiqeo.feature.auth.AuthRepository
import id.nama.hiqeo.feature.profile.data.UserDirectory
import id.nama.hiqeo.feature.profile.domain.ProfileSummary
import id.nama.hiqeo.feature.profile.domain.formatProfileDistance
import id.nama.hiqeo.feature.profile.domain.isMeaningfulCompletedSession
import id.nama.hiqeo.feature.social.data.ReportTarget
import id.nama.hiqeo.feature.social.data.SocialRepository
import id.nama.hiqeo.feature.social.ui.ReportDialog
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.Avatar
import id.nama.hiqeo.ui.components.DotMatrixText
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoIconButton
import id.nama.hiqeo.ui.components.HiqeoSheet
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.HiqeoTabColumn
import id.nama.hiqeo.ui.components.MenuRow
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.glass.GlassSurface
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import java.io.File
import java.io.IOException
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

@Serializable
data class ProfilPublik(val userId: String)

@HiltViewModel
class ProfileViewModel @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val auth: AuthRepository,
    tokenStore: TokenStore,
    private val repository: TrackingRepository,
    private val achievements: AchievementSyncer,
    private val uploader: R2Uploader,
) : ViewModel() {
    val user: StateFlow<ProfileDto?> = tokenStore.session.map { it?.user }.stateIn(viewModelScope, SharingStarted.Eagerly, tokenStore.current()?.user)
    val summary: StateFlow<ProfileSummary> = repository.watchSessions().map(ProfileSummary::fromSessions)
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), ProfileSummary.EMPTY)
    val pinnedBadges: StateFlow<List<String>> = achievements.snapshot.map { snap -> snap?.pinnedBadges.orEmpty().map { it.definition.name } }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), emptyList())

    /** Berkas tetap supaya hasil kamera tetap ditemukan walau proses dibuat ulang saat aplikasi kamera terbuka. */
    private val captureFile get() = File(context.cacheDir, "camera/avatar_capture.jpg")

    fun newCaptureUri(): Uri {
        captureFile.parentFile?.mkdirs()
        return FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", captureFile)
    }

    fun onCaptured(success: Boolean) {
        if (success) changeAvatar(newCaptureUri(), deleteAfter = true) else captureFile.delete()
    }

    fun cameraUnavailable() {
        mutableMessage.value = "Aplikasi kamera tidak ditemukan. Pilih foto dari galeri."
    }

    /** Buka Kartu sesi selesai terbaru bila ada, atau arahkan ke Riwayat bila belum ada sesi. */
    fun openKartu(onSession: (String) -> Unit, onEmpty: () -> Unit) {
        viewModelScope.launch {
            val latest = repository.watchSessions().first()
                .filter(::isMeaningfulCompletedSession)
                .maxByOrNull { it.startedAtUtc }
            if (latest != null) onSession(latest.id) else onEmpty()
        }
    }

    private val mutableBusy = MutableStateFlow(false)
    val busy: StateFlow<Boolean> = mutableBusy.asStateFlow()
    private val mutableMessage = MutableStateFlow<String?>(null)
    val message: StateFlow<String?> = mutableMessage.asStateFlow()

    init {
        viewModelScope.launch { achievements.recompute() }
    }

    fun changeAvatar(uri: Uri, deleteAfter: Boolean = false) {
        if (mutableBusy.value) return
        viewModelScope.launch {
            mutableBusy.value = true
            mutableMessage.value = try {
                val publicUrl = uploader.upload("avatar", compressAvatarWebp(context, uri), "image/webp")
                // Nama berkas avatar selalu sama, jadi ?v= memaksa cache gambar memuat versi baru.
                auth.patchProfile(ProfilePatch().avatarUrl("$publicUrl?v=${System.currentTimeMillis()}"))
                "Foto profil diperbarui."
            } catch (e: ApiException) {
                if (e.statusCode == 0) "Butuh koneksi internet untuk mengganti foto profil." else e.message
            } catch (e: IOException) {
                e.message ?: "Foto tidak bisa diproses."
            } finally {
                // Foto kamera mentah bisa memuat GPS di EXIF: jangan dibiarkan di cache.
                if (deleteAfter) captureFile.delete()
                mutableBusy.value = false
            }
        }
    }
}

/** Tujuan menu Profil; dipetakan ke rute oleh `HiqeoNavHost`. */
enum class ProfileLink { Akun, Riwayat, Teman, Pencapaian, Kontak, Plus, Pengaturan }

private data class ProfileMenuItem(val link: ProfileLink?, val title: String, @param:DrawableRes val icon: Int, val subtitle: String? = null)

private val PROFILE_MENU = listOf(
    ProfileMenuItem(null, "Kartu Pendakian", R.drawable.ic_lucide_image, "Bagikan ringkasan pendakian terakhir"),
    ProfileMenuItem(ProfileLink.Riwayat, "Riwayat", R.drawable.ic_lucide_history),
    ProfileMenuItem(ProfileLink.Teman, "Teman", R.drawable.ic_lucide_users),
    ProfileMenuItem(ProfileLink.Pencapaian, "Pencapaian", R.drawable.ic_lucide_award),
    ProfileMenuItem(ProfileLink.Kontak, "Kontak Darurat", R.drawable.ic_lucide_phone),
    ProfileMenuItem(ProfileLink.Plus, "Hiqeo Plus", R.drawable.ic_lucide_crown),
    ProfileMenuItem(ProfileLink.Akun, "Akun", R.drawable.ic_lucide_user),
)

@Composable
fun ProfileScreen(
    onOpen: (ProfileLink) -> Unit,
    onOpenKartu: (String) -> Unit,
    viewModel: ProfileViewModel = hiltViewModel(),
) {
    val user by viewModel.user.collectAsStateWithLifecycle()
    val summary by viewModel.summary.collectAsStateWithLifecycle()
    val pinned by viewModel.pinnedBadges.collectAsStateWithLifecycle()
    val busy by viewModel.busy.collectAsStateWithLifecycle()
    val message by viewModel.message.collectAsStateWithLifecycle()
    val colors = LocalHiqeoColors.current
    var photoSheet by rememberSaveable { mutableStateOf(false) }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri -> uri?.let { viewModel.changeAvatar(it) } }
    val camera = rememberLauncherForActivityResult(ActivityResultContracts.TakePicture(), viewModel::onCaptured)
    SnackbarEffect(message)
    HiqeoTabColumn(
        "Profil",
        trailing = { HiqeoIconButton(R.drawable.ic_lucide_settings, "Pengaturan", onClick = { onOpen(ProfileLink.Pengaturan) }) },
    ) {
        item(key = "identity") {
            val label = user?.fullName?.takeIf { it.isNotBlank() } ?: user?.username?.let { "@$it" } ?: "Tamu"
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md)) {
                Avatar(user?.avatarUrl, label, 72.dp, plusRim = user?.let { hasFullPlusSocial(it.isPlus, it.plusPlanId, it.plusExpiresAt) } == true)
                Column(Modifier.weight(1f)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(label, Modifier.weight(1f, fill = false), style = MaterialTheme.typography.titleLarge, maxLines = 2, overflow = TextOverflow.Ellipsis)
                        if (user?.isOfficial == true) {
                            Spacer(Modifier.width(4.dp))
                            Icon(painterResource(R.drawable.ic_lucide_badge_check), "Akun resmi", Modifier.size(18.dp), tint = colors.primary)
                        }
                    }
                    user?.username?.let { Text("@$it", style = MaterialTheme.typography.bodyMedium, color = colors.textSecondary) }
                }
                if (busy) {
                    CircularProgressIndicator(Modifier.size(24.dp), strokeWidth = 2.dp)
                } else if (user != null) {
                    HiqeoIconButton(R.drawable.ic_lucide_image_plus, "Ganti foto profil", onClick = { photoSheet = true })
                }
            }
        }
        if (user == null) {
            item(key = "guest") {
                HiqeoStateView(
                    R.drawable.ic_lucide_user,
                    "Masuk ke Hiqeo",
                    "Masuk untuk menyimpan riwayat ke akun, memasang foto profil, dan berteman.",
                    actionLabel = "Masuk",
                    onAction = { onOpen(ProfileLink.Akun) },
                )
            }
        }
        item(key = "stats") { ProfileStats(summary) }
        if (pinned.isNotEmpty()) {
            item(key = "pinned") {
                Column(verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
                    Text("Lencana tersemat", Modifier.semantics { heading() }, style = MaterialTheme.typography.titleMedium)
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
                        pinned.forEach { BadgePill(it) }
                    }
                }
            }
        }
        item(key = "menu") {
            TelemetrySurface(Modifier.fillMaxWidth(), framed = true, padding = PaddingValues(6.dp), radius = 22.dp) {
                PROFILE_MENU.forEachIndexed { i, item ->
                    if (i > 0) HorizontalDivider(Modifier.padding(start = 64.dp, end = 12.dp), thickness = 0.75.dp, color = colors.hairline)
                    MenuRow(item.icon, item.title, subtitle = item.subtitle, onClick = {
                        if (item.link != null) onOpen(item.link) else viewModel.openKartu(onSession = onOpenKartu, onEmpty = { onOpen(ProfileLink.Riwayat) })
                    })
                }
            }
        }
    }
    if (photoSheet) {
        HiqeoSheet("Foto profil", onDismiss = { photoSheet = false }) {
            Column(Modifier.padding(horizontal = 12.dp, vertical = 8.dp).navigationBarsPadding()) {
                MenuRow(R.drawable.ic_lucide_image, "Pilih dari galeri", onClick = {
                    photoSheet = false
                    picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
                })
                MenuRow(R.drawable.ic_lucide_image_plus, "Ambil foto", onClick = {
                    photoSheet = false
                    try {
                        camera.launch(viewModel.newCaptureUri())
                    } catch (_: ActivityNotFoundException) {
                        viewModel.cameraUnavailable()
                    }
                })
            }
        }
    }
}

/** Tiga kartu mesh statistik (irisSilk, peachSunrise, auroraOrchid). Teks besar: ditumpuk agar angka tidak terpotong. */
@Composable
private fun ProfileStats(summary: ProfileSummary) {
    val stats = listOf(
        Triple(MeshPalette.IrisSilk, "Pendakian", summary.hikeCountLabel to "SESI"),
        Triple(MeshPalette.PeachSunrise, "Jarak", summary.distanceKmDigits to "KM"),
        Triple(MeshPalette.AuroraOrchid, "Tanjakan", summary.elevationGainLabel.removeSuffix(" m") to "METER"),
    )
    val stacked = LocalDensity.current.fontScale > 1.3f
    val card = @Composable { palette: MeshPalette, label: String, value: Pair<String, String>, modifier: Modifier ->
        GradientCard(palette, modifier.clearAndSetSemantics { contentDescription = "$label ${value.first} ${value.second.lowercase()}" }, radius = 20.dp, padding = PaddingValues(horizontal = 10.dp, vertical = 14.dp)) {
            Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
                Text(label, style = MaterialTheme.typography.labelMedium.copy(fontWeight = FontWeight.Bold), color = MeshInk.primary, maxLines = 1)
                Spacer(Modifier.height(8.dp))
                DotMatrixText(value.first, dot = 2.dp, gap = 0.7.dp, letterSpacing = 1.8.dp, color = MeshInk.primary)
                Spacer(Modifier.height(8.dp))
                Text(value.second, style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.Bold, letterSpacing = 1.2.sp), color = MeshInk.secondary)
            }
        }
    }
    if (stacked) {
        Column(verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) { stats.forEach { (p, l, v) -> card(p, l, v, Modifier.fillMaxWidth()) } }
    } else {
        Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
            stats.forEach { (p, l, v) -> card(p, l, v, Modifier.weight(1f).fillMaxHeight()) }
        }
    }
}

@Composable
internal fun BadgePill(name: String) {
    val colors = LocalHiqeoColors.current
    Row(
        Modifier.background(colors.secondary, CircleShape).padding(horizontal = 12.dp, vertical = 7.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(painterResource(R.drawable.ic_lucide_award), null, Modifier.size(15.dp), tint = colors.primary)
        Spacer(Modifier.width(6.dp))
        Text(name, style = MaterialTheme.typography.labelMedium.copy(fontWeight = FontWeight.Bold))
    }
}

@Composable
private fun Stat(label: String, value: String, modifier: Modifier = Modifier) {
    Column(modifier) {
        Text(value, style = MaterialTheme.typography.titleMedium)
        Text(label, style = MaterialTheme.typography.bodySmall, color = LocalHiqeoColors.current.textSecondary)
    }
}

data class PublicProfileState(
    val profile: PublicProfileDto? = null,
    val pinnedBadges: List<String> = emptyList(),
    val error: String? = null,
    val notice: String? = null,
    /** Teks status pertemanan dari `GET /v1/friends` (cache privat); null bila belum berteman atau tidak diketahui. */
    val friendStatus: String? = null,
)

/** Daftar teman hanya memuat `accepted` dan `pending`. */
internal fun friendStatusLabel(friendships: List<FriendshipDto>, me: String, other: String): String? {
    val f = friendships.firstOrNull { it.otherId == other || setOf(it.requesterId, it.addresseeId) == setOf(me, other) } ?: return null
    return when {
        f.status == "accepted" -> "Sudah berteman"
        f.status == "pending" && f.requesterId == me -> "Permintaan pertemanan terkirim"
        f.status == "pending" -> "Menunggu jawabanmu di Teman"
        else -> null
    }
}

@HiltViewModel
class PublicProfileViewModel @Inject constructor(
    savedStateHandle: SavedStateHandle,
    private val directory: UserDirectory,
    private val achievementApi: AchievementApi,
    private val social: SocialRepository,
    private val tokenStore: TokenStore,
    private val json: Json,
) : ViewModel() {
    val userId = savedStateHandle.toRoute<ProfilPublik>().userId
    private val mutable = MutableStateFlow(PublicProfileState())
    val state: StateFlow<PublicProfileState> = mutable.asStateFlow()

    private val me get() = tokenStore.current()?.user
    val isSelf: Boolean get() = me?.id == userId
    val signedIn: Boolean get() = me != null
    val canAddFriend: Boolean get() = me?.let { hasFullPlusSocial(it.isPlus, it.plusPlanId, it.plusExpiresAt) } == true

    init {
        viewModelScope.launch {
            mutable.value = try {
                val profile = directory.publicProfile(userId)
                val pinned = try {
                    apiCall(json) { achievementApi.userAchievements(userId) }
                        .takeIf { it.canView }?.pinnedBadges.orEmpty().mapNotNull { HIQEO_BADGE_BY_ID[it.badgeId]?.name }
                } catch (_: ApiException) {
                    emptyList()
                }
                PublicProfileState(profile, pinned, friendStatus = friendStatus())
            } catch (e: ApiException) {
                PublicProfileState(error = if (e.statusCode == 404) "Profil tidak ditemukan." else e.message)
            }
        }
    }

    private suspend fun friendStatus(): String? {
        val myId = me?.id?.takeIf { it != userId } ?: return null
        return try {
            friendStatusLabel(social.friendships(), myId, userId)
        } catch (_: ApiException) {
            null
        }
    }

    fun addFriend() = launchNotice {
        val notice = if (social.requestFriend(userId)) "Permintaan pertemanan sudah pernah dikirim." else "Permintaan pertemanan dikirim."
        mutable.value = mutable.value.copy(friendStatus = "Permintaan pertemanan terkirim")
        notice
    }

    fun report(reason: String, details: String?) = launchNotice {
        social.report(ReportTarget.UserAccount, userId, reason, details, reportedUserId = userId)
        "Laporan terkirim. Terima kasih."
    }

    private fun launchNotice(block: suspend () -> String) {
        viewModelScope.launch {
            val notice = try {
                block()
            } catch (e: ApiException) {
                e.message
            }
            mutable.value = mutable.value.copy(notice = notice)
        }
    }
}

@Composable
fun PublicProfileScreen(onBack: () -> Unit, viewModel: PublicProfileViewModel = hiltViewModel()) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val colors = LocalHiqeoColors.current
    var reporting by rememberSaveable { mutableStateOf(false) }
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar("Profil pendaki", onBack)
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(HiqeoSpacing.lg),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
        ) {
            state.error?.let { Text(it) }
            val p = state.profile ?: run {
                if (state.error == null) CircularProgressIndicator()
                return@Column
            }
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md)) {
                Avatar(p.avatarUrl, p.label, 72.dp, plusRim = p.hasPlusRim)
                Column {
                    Text(p.label + if (p.isOfficial) " · Resmi" else "", style = MaterialTheme.typography.titleLarge)
                    p.username?.let { Text("@$it", color = colors.textSecondary) }
                }
            }
            if (p.canViewStats) {
                GlassSurface(Modifier.fillMaxWidth()) {
                    Row(Modifier.padding(HiqeoSpacing.lg)) {
                        Stat("Gunung", "${p.mountainsClimbed}", Modifier.weight(1f))
                        Stat("Jarak", formatProfileDistance(p.totalDistanceM), Modifier.weight(1f))
                        Stat("Waktu gerak", "${p.totalMovingSeconds / 3600} jam", Modifier.weight(1f))
                    }
                }
                p.recentHikes.forEach { hike ->
                    Text("${hike.mountainName ?: hike.trailName ?: "Sesi"} · ${formatProfileDistance(hike.distanceM)}", style = MaterialTheme.typography.bodyMedium)
                }
            } else {
                Text("Statistik disembunyikan pemiliknya.", color = colors.textSecondary)
            }
            if (state.pinnedBadges.isNotEmpty()) {
                Text("Lencana tersemat", style = MaterialTheme.typography.titleMedium)
                state.pinnedBadges.forEach { Text("• $it") }
            }
            state.notice?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = colors.textSecondary) }
            if (viewModel.signedIn && !viewModel.isSelf) {
                val friendStatus = state.friendStatus
                if (friendStatus != null) {
                    Text(friendStatus, style = MaterialTheme.typography.labelLarge, color = colors.successText)
                } else if (viewModel.canAddFriend) {
                    Button(onClick = viewModel::addFriend, modifier = Modifier.fillMaxWidth()) { Text("Tambah teman") }
                } else {
                    Text("Menambah teman butuh Hiqeo Plus.", color = colors.textSecondary)
                }
                TextButton(onClick = { reporting = true }) { Text("Laporkan akun") }
            }
        }
    }
    if (reporting) {
        ReportDialog("Laporkan akun", onDismiss = { reporting = false }) { reason, details ->
            reporting = false
            viewModel.report(reason, details)
        }
    }
}
