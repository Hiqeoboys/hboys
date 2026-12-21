package id.nama.hiqeo.feature.profile.ui

import android.content.ActivityNotFoundException
import android.content.Context
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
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
import androidx.core.content.FileProvider
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.navigation.toRoute
import dagger.hilt.android.lifecycle.HiltViewModel
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.media.R2Uploader
import id.nama.hiqeo.core.media.compressAvatarWebp
import id.nama.hiqeo.core.network.AchievementApi
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.apiCall
import id.nama.hiqeo.core.network.dto.ProfileDto
import id.nama.hiqeo.core.network.dto.ProfilePatch
import id.nama.hiqeo.core.network.dto.PublicProfileDto
import id.nama.hiqeo.core.network.dto.FriendshipDto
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
import id.nama.hiqeo.ui.glass.GlassSurface
import id.nama.hiqeo.ui.nav.NavBarReservedHeight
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

@Composable
fun ProfileScreen(
    onAccount: () -> Unit,
    onOpenKartu: (String) -> Unit,
    onOpenHistory: () -> Unit,
    links: List<Pair<String, () -> Unit>>,
    viewModel: ProfileViewModel = hiltViewModel(),
) {
    val user by viewModel.user.collectAsStateWithLifecycle()
    val summary by viewModel.summary.collectAsStateWithLifecycle()
    val pinned by viewModel.pinnedBadges.collectAsStateWithLifecycle()
    val busy by viewModel.busy.collectAsStateWithLifecycle()
    val message by viewModel.message.collectAsStateWithLifecycle()
    val colors = LocalHiqeoColors.current
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri -> uri?.let { viewModel.changeAvatar(it) } }
    val camera = rememberLauncherForActivityResult(ActivityResultContracts.TakePicture(), viewModel::onCaptured)
    Column(
        Modifier.fillMaxSize().safeDrawingPadding().verticalScroll(rememberScrollState())
            .padding(start = HiqeoSpacing.lg, end = HiqeoSpacing.lg, top = HiqeoSpacing.lg, bottom = NavBarReservedHeight),
        verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
    ) {
        Text("Profil", style = MaterialTheme.typography.headlineSmall)
        val label = user?.fullName?.takeIf { it.isNotBlank() } ?: user?.username?.let { "@$it" } ?: "Tamu"
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md)) {
            Avatar(user?.avatarUrl, label, 72.dp, plusRim = user?.let { hasFullPlusSocial(it.isPlus, it.plusPlanId, it.plusExpiresAt) } == true)
            Column(Modifier.weight(1f)) {
                Text(label, style = MaterialTheme.typography.titleLarge)
                user?.username?.let { Text("@$it", color = colors.textSecondary) }
            }
            if (busy) CircularProgressIndicator(Modifier.padding(HiqeoSpacing.sm))
        }
        if (user == null) {
            Text("Masuk untuk menyimpan riwayat ke akun, memasang foto profil, dan berteman.", color = colors.textSecondary)
            Button(onClick = onAccount, modifier = Modifier.fillMaxWidth()) { Text("Masuk") }
        } else {
            Row(horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
                OutlinedButton(
                    onClick = { picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) },
                    enabled = !busy,
                ) { Text("Pilih foto") }
                OutlinedButton(
                    onClick = {
                        try {
                            camera.launch(viewModel.newCaptureUri())
                        } catch (_: ActivityNotFoundException) {
                            viewModel.cameraUnavailable()
                        }
                    },
                    enabled = !busy,
                ) { Text("Ambil foto") }
            }
        }
        message?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = colors.textSecondary) }
        GlassSurface(Modifier.fillMaxWidth()) {
            Row(Modifier.padding(HiqeoSpacing.lg), horizontalArrangement = Arrangement.SpaceBetween) {
                Stat("Pendakian", summary.hikeCountLabel, Modifier.weight(1f))
                Stat("Jarak", summary.distanceLabel, Modifier.weight(1f))
                Stat("Tanjakan", summary.elevationGainLabel, Modifier.weight(1f))
            }
        }
        if (pinned.isNotEmpty()) {
            Text("Lencana tersemat", style = MaterialTheme.typography.titleMedium)
            pinned.forEach { Text("• $it") }
        }
        GlassSurface(
            Modifier.fillMaxWidth().clickable(role = Role.Button) {
                viewModel.openKartu(onSession = onOpenKartu, onEmpty = onOpenHistory)
            },
        ) {
            Text("Kartu Pendakian", Modifier.padding(HiqeoSpacing.lg), style = MaterialTheme.typography.titleMedium)
        }
        links.forEach { (title, onClick) ->
            GlassSurface(Modifier.fillMaxWidth().clickable(role = Role.Button, onClick = onClick)) {
                Text(title, Modifier.padding(HiqeoSpacing.lg), style = MaterialTheme.typography.titleMedium)
            }
        }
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
