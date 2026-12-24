package id.nama.hiqeo.feature.profile.ui

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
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
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.LifecycleStartEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.navigation.toRoute
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.R
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.format.formatDurationShort
import id.nama.hiqeo.core.format.formatKm
import id.nama.hiqeo.core.network.AchievementApi
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.apiCall
import id.nama.hiqeo.core.network.dto.FriendshipDto
import id.nama.hiqeo.core.network.dto.ProfileDto
import id.nama.hiqeo.core.network.dto.PublicProfileDto
import id.nama.hiqeo.core.network.dto.RecentHikeDto
import id.nama.hiqeo.core.network.dto.UserAchievementsDto
import id.nama.hiqeo.core.plus.PlusAccess
import id.nama.hiqeo.core.plus.PlusAccessState
import id.nama.hiqeo.core.plus.PlusRepository
import id.nama.hiqeo.core.plus.hasFullPlusSocial
import id.nama.hiqeo.core.plus.isLifetimePlan
import id.nama.hiqeo.feature.achievements.data.AchievementSyncer
import id.nama.hiqeo.feature.achievements.domain.AchievementSnapshot
import id.nama.hiqeo.feature.achievements.domain.EvaluatedBadge
import id.nama.hiqeo.feature.achievements.domain.HIQEO_BADGE_BY_ID
import id.nama.hiqeo.feature.achievements.domain.MAX_PINNED_BADGES
import id.nama.hiqeo.feature.achievements.ui.HexagonBadge
import id.nama.hiqeo.feature.auth.showsOfficialBadge
import id.nama.hiqeo.feature.history.ui.ActivityOverline
import id.nama.hiqeo.feature.plus.ui.PlanKind
import id.nama.hiqeo.feature.plus.ui.formatPlusDate
import id.nama.hiqeo.feature.plus.ui.planKind
import id.nama.hiqeo.feature.profile.data.UserDirectory
import id.nama.hiqeo.feature.profile.domain.ProfileSummary
import id.nama.hiqeo.feature.profile.domain.isMeaningfulCompletedSession
import id.nama.hiqeo.feature.social.data.ReportTarget
import id.nama.hiqeo.feature.social.data.SocialRepository
import id.nama.hiqeo.feature.social.ui.ReportDialog
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.formatDistanceValue
import id.nama.hiqeo.feature.tracking.domain.formatElevationValue
import id.nama.hiqeo.feature.tracking.domain.formatPaceValue
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.Avatar
import id.nama.hiqeo.ui.components.AvatarViewer
import id.nama.hiqeo.ui.components.CenteredName
import id.nama.hiqeo.ui.components.DotMatrixText
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.HiqeoDialog
import id.nama.hiqeo.ui.components.HiqeoIconButton
import id.nama.hiqeo.ui.components.HiqeoPillButton
import id.nama.hiqeo.ui.components.HiqeoPullToRefresh
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.HiqeoTabColumn
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.PlusTierBadge
import id.nama.hiqeo.ui.components.ScaleDownText
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.components.UltimaBadge
import id.nama.hiqeo.ui.components.avatarFrameOverflow
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.components.insetBorder
import id.nama.hiqeo.ui.components.scaleDownToWidth
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
import java.time.OffsetDateTime
import javax.inject.Inject
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

@Serializable
data class ProfilPublik(val userId: String)

@OptIn(ExperimentalCoroutinesApi::class)
@HiltViewModel
class ProfileViewModel @Inject constructor(
    tokenStore: TokenStore,
    private val repository: TrackingRepository,
    achievements: AchievementSyncer,
    plus: PlusRepository,
) : ViewModel() {
    val user: StateFlow<ProfileDto?> = tokenStore.session.map { it?.user }.stateIn(viewModelScope, SharingStarted.Eagerly, tokenStore.current()?.user)
    private val userId = user.map { it?.id }.distinctUntilChanged()

    // Sesi disaring menurut akun aktif, jadi dibaca ulang saat akun berganti atau keluar.
    val summary: StateFlow<ProfileSummary> = userId.flatMapLatest { repository.watchSessions() }.map(ProfileSummary::fromSessions).flowOn(Dispatchers.Default)
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), ProfileSummary.EMPTY)
    val achievements: StateFlow<AchievementSnapshot?> = achievements.snapshot
    val access: StateFlow<PlusAccess> = plus.access

    /** Buka Kartu sesi selesai terbaru, atau [onEmpty] bila belum ada sesi. */
    fun openKartu(onSession: (String) -> Unit, onEmpty: () -> Unit) {
        viewModelScope.launch {
            val latest = repository.watchSessions().first()
                .filter(::isMeaningfulCompletedSession)
                .maxByOrNull { it.startedAtUtc }
            if (latest != null) onSession(latest.id) else onEmpty()
        }
    }

    init {
        viewModelScope.launch { userId.collect { achievements.recomputeIfStale() } }
    }
}

/** Tujuan menu Profil; dipetakan ke rute oleh `HiqeoNavHost`. */
enum class ProfileLink { Akun, Lacak, Riwayat, Teman, Pencapaian, Kontak, Plus, Langganan, Pengaturan }

/** Port `ProfilPage`: identitas di tengah, tiga kartu mesh, ritme dan lencana, lalu menu Open Canvas. [signIn] = tombol masuk untuk tamu. */
@Composable
fun ProfileScreen(
    onOpen: (ProfileLink) -> Unit,
    onOpenKartu: (String) -> Unit,
    signIn: @Composable () -> Unit,
    viewModel: ProfileViewModel = hiltViewModel(),
) {
    val user = viewModel.user.collectAsStateWithLifecycle().value
    val summary by viewModel.summary.collectAsStateWithLifecycle()
    val achievements by viewModel.achievements.collectAsStateWithLifecycle()
    val access by viewModel.access.collectAsStateWithLifecycle()
    var viewing by rememberSaveable { mutableStateOf(false) }
    var noKartu by rememberSaveable { mutableStateOf(false) }
    val name = user?.fullName?.takeIf { it.isNotBlank() } ?: user?.username?.let { "@$it" } ?: "Pendaki"
    HiqeoTabColumn(
        "Profil",
        trailing = { HiqeoIconButton(R.drawable.ic_lucide_settings, "Pengaturan", onClick = { onOpen(ProfileLink.Pengaturan) }) },
        itemSpacing = 0.dp,
    ) {
        item(key = "identity") {
            if (user == null) {
                GuestIdentity()
            } else {
                Identity(
                    url = user.avatarUrl,
                    name = name,
                    handle = user.username?.let { "@$it" } ?: "Username belum dibuat",
                    official = user.showsOfficialBadge,
                    plusRim = access.hasFullSocialAccess,
                    planId = access.planId,
                    size = 84.dp,
                    onView = { viewing = true },
                ) { if (access.hasPlus) PlanBadge(access.planId) }
            }
        }
        if (user == null) item(key = "guest") { GuestInvite(signIn) }
        item(key = "stats") {
            MeshStats(
                Modifier.padding(top = 20.dp),
                MeshStat(MeshPalette.IrisSilk, summary.hikeCountLabel, "Pendakian"),
                MeshStat(MeshPalette.PeachSunrise, summary.distanceKmDigits, "Km Jarak"),
                MeshStat(MeshPalette.AuroraOrchid, summary.maxElevationDigits, "Maks mdpl"),
            )
        }
        item(key = "achievements") {
            // Garis Flutter jatuh di dalam pendar kartu; di sini diberi jarak supaya bersih.
            OpenCanvasDivider(Modifier.padding(top = 10.dp), verticalSpacing = 28.dp)
            Showcase(achievements) { onOpen(ProfileLink.Pencapaian) }
        }
        item(key = "menu") {
            Column(Modifier.padding(top = 14.dp)) {
                ProfileMenuRow(R.drawable.ic_lucide_crown, "Hiqeo Plus", plusMenuSubtitle(access)) {
                    onOpen(if (access.state != PlusAccessState.Free || user?.plusStartedAt != null) ProfileLink.Langganan else ProfileLink.Plus)
                }
                if (user != null) ProfileMenuRow(R.drawable.ic_lucide_user, "Akun", "Foto, nama, username, dan keluar") { onOpen(ProfileLink.Akun) }
                ProfileMenuRow(R.drawable.ic_lucide_history, "Riwayat", "Catatan & detail") { onOpen(ProfileLink.Riwayat) }
                if (user != null) ProfileMenuRow(R.drawable.ic_lucide_users, "Daftar Teman", "Teman dan permintaan pertemanan") { onOpen(ProfileLink.Teman) }
                ProfileMenuRow(R.drawable.ic_lucide_image, "Kartu Pendakian", "Bagikan ringkasan pendakian terakhir") {
                    viewModel.openKartu(onSession = onOpenKartu, onEmpty = { noKartu = true })
                }
                ProfileMenuRow(R.drawable.ic_lucide_phone, "Kontak Darurat", "Orang yang dihubungi saat SOS") { onOpen(ProfileLink.Kontak) }
                OpenCanvasDivider(verticalSpacing = 0.dp)
            }
        }
    }
    if (noKartu) {
        HiqeoDialog(
            "Belum ada Kartu Pendakian",
            "Kartu dibuat dari pendakian atau jogging yang sudah selesai. Rekam satu aktivitas dulu, lalu kartunya bisa dibuka dan dibagikan dari sini.",
            confirmLabel = "Mulai aktivitas",
            onConfirm = {
                noKartu = false
                onOpen(ProfileLink.Lacak)
            },
            onDismiss = { noKartu = false },
            dismissLabel = "Nanti saja",
        )
    }
    if (viewing) user?.avatarUrl?.let { AvatarViewer(it, name, user.showsOfficialBadge) { viewing = false } }
}

/** Avatar, nama dengan centang, `@handle`, dan lencana paket, semuanya di tengah. */
@Composable
private fun Identity(
    url: String?,
    name: String,
    handle: String?,
    official: Boolean,
    plusRim: Boolean,
    planId: String?,
    size: Dp,
    onView: () -> Unit,
    badge: @Composable () -> Unit,
) {
    val c = LocalHiqeoColors.current
    val type = MaterialTheme.typography
    // Bingkai Tahunan 1,58x lebih lebar dari jarak 14 dp Flutter dan menimpa nama, jadi jaraknya mengikuti bingkai.
    val frame = avatarFrameOverflow(size, plusRim, planId)
    Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
        Avatar(
            url,
            name,
            size,
            Modifier.padding(top = maxOf(6.dp, frame - 6.dp), bottom = maxOf(14.dp, frame + 2.dp)),
            plusRim = plusRim,
            planId = planId,
            fill = c.primary,
            ink = c.onPrimary,
            onClick = onView.takeIf { url?.startsWith("https://") == true },
            onClickLabel = "Perbesar foto profil",
        )
        CenteredName(name, official, type.headlineSmall)
        if (handle != null) Text(handle, Modifier.padding(top = 4.dp), style = type.bodyMedium, color = c.textSecondary)
        Box(Modifier.padding(top = 8.dp)) { badge() }
    }
}

/** Pil paket: emas untuk Ultima, `primary` untuk paket lain. [planId] null = server hanya mengirim status Plus tanpa nama paket. */
@Composable
private fun PlanBadge(planId: String?) {
    if (isLifetimePlan(planId)) return UltimaBadge()
    val kind = planKind(planId)
    PlusTierBadge(
        if (kind == PlanKind.Student) R.drawable.ic_lucide_graduation_cap else R.drawable.ic_lucide_crown,
        if (kind == null) "Hiqeo Plus" else "Hiqeo Plus · ${kind.label}",
    )
}

@Composable
private fun GuestIdentity() {
    val c = LocalHiqeoColors.current
    val type = MaterialTheme.typography
    Column(Modifier.fillMaxWidth().padding(top = 6.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Box(Modifier.size(84.dp).background(c.surface, CircleShape).insetBorder(1.5.dp, c.glassBorder, CircleShape), contentAlignment = Alignment.Center) {
            Icon(painterResource(R.drawable.ic_lucide_user), contentDescription = null, Modifier.size(36.dp), tint = c.textSecondary)
        }
        Spacer(Modifier.height(16.dp))
        Text("Pendaki tamu", Modifier.semantics { heading() }, style = type.headlineSmall, color = c.textPrimary)
        Spacer(Modifier.height(4.dp))
        Text("Data pendakian tersimpan di HP ini", style = type.bodyMedium, color = c.textSecondary)
    }
}

/** Ajakan masuk untuk tamu, tepat di bawah identitas. Flutter menaruhnya di bawah semua menu, jadi baru terlihat setelah digulir. */
@Composable
private fun GuestInvite(signIn: @Composable () -> Unit) {
    val c = LocalHiqeoColors.current
    val type = MaterialTheme.typography
    TelemetrySurface(Modifier.fillMaxWidth().padding(top = 20.dp), framed = true, radius = 24.dp, padding = PaddingValues(18.dp)) {
        Text("Masuk untuk membuka", Modifier.semantics { heading() }, style = type.titleMedium, color = c.textPrimary)
        Spacer(Modifier.height(12.dp))
        listOf("Komunitas pendaki & leaderboard", "Pencadangan riwayat pendakian", "Undang teman lewat username").forEach { benefit ->
            Row(Modifier.padding(bottom = 10.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Icon(painterResource(R.drawable.ic_lucide_check), contentDescription = null, Modifier.size(18.dp), tint = c.primary)
                Text(benefit, style = type.bodyMedium, color = c.textPrimary)
            }
        }
        Spacer(Modifier.height(6.dp))
        signIn()
    }
}

/** Subjudul baris Hiqeo Plus. */
internal fun plusMenuSubtitle(access: PlusAccess): String {
    val plan = if (isLifetimePlan(access.planId)) "Ultima" else planKind(access.planId)?.let { "Paket ${it.label}" } ?: "Plus"
    return when (access.state) {
        PlusAccessState.Active -> if (access.lifetime) "$plan · berlaku selamanya" else "$plan · aktif"
        PlusAccessState.Grace -> "$plan · masa tenggang"
        PlusAccessState.Expired -> "$plan · berakhir"
        PlusAccessState.Free -> "Cuaca rute, estimasi, analitik, dan rekap"
    }
}

/** Baris menu Open Canvas: garis tipis di atas, ikon 20 dp tanpa ubin, tinggi minimal 64 dp. */
@Composable
private fun ProfileMenuRow(@DrawableRes icon: Int, title: String, subtitle: String, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    OpenCanvasDivider(verticalSpacing = 0.dp)
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).clickable(role = Role.Button, onClick = onClick).heightIn(min = 64.dp).padding(horizontal = 4.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.width(28.dp), contentAlignment = Alignment.Center) { Icon(painterResource(icon), contentDescription = null, Modifier.size(20.dp), tint = c.textPrimary) }
        Spacer(Modifier.width(14.dp))
        Column(Modifier.weight(1f)) {
            Text(title, style = hiqeoText(15.5, FontWeight.Bold, height = 1.4), color = c.textPrimary)
            Text(subtitle, Modifier.padding(top = 2.dp), style = hiqeoText(12.5, height = 1.4), color = c.textSecondary)
        }
        Spacer(Modifier.width(8.dp))
        Icon(painterResource(R.drawable.ic_lucide_chevron_right), contentDescription = null, Modifier.size(18.dp), tint = c.textSecondary)
    }
}

/** Satu kartu statistik: angka DotMatrix dan satu label ringkas. [spoken] = kalimat lengkapnya untuk TalkBack. */
private class MeshStat(val palette: MeshPalette, val digits: String, val label: String, val spoken: String = "$label $digits")

/** Tiga kartu mesh sama tinggi, jarak 8 dp. Teks besar (`fontScale` > 1,3): ditumpuk agar label tidak mengecil. */
@Composable
private fun MeshStats(modifier: Modifier, vararg stats: MeshStat) {
    val card = @Composable { stat: MeshStat, cardModifier: Modifier ->
        GradientCard(
            stat.palette,
            cardModifier.clearAndSetSemantics { contentDescription = stat.spoken },
            radius = 22.dp,
            padding = PaddingValues(horizontal = 8.dp, vertical = 16.dp),
            glowIntensity = 0.72f,
        ) {
            Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
                DotMatrixText(stat.digits.replace('.', ','), Modifier.scaleDownToWidth(), dot = 2.35.dp, gap = 0.85.dp, letterSpacing = 2.dp, color = MeshInk.primary)
                Spacer(Modifier.height(8.dp))
                ScaleDownText(stat.label, hiqeoText(11.5, FontWeight.Bold, height = 1.3), MeshInk.secondary)
            }
        }
    }
    if (LocalDensity.current.fontScale > 1.3f) {
        Column(modifier, verticalArrangement = Arrangement.spacedBy(8.dp)) { stats.forEach { card(it, Modifier.fillMaxWidth()) } }
    } else {
        Row(modifier.fillMaxWidth().height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            stats.forEach { card(it, Modifier.weight(1f).fillMaxHeight()) }
        }
    }
}

private const val SHOWCASE_TITLE = "Ritme & Lencana Pilihan"

/** Port `_AchievementsShowcase`: seluruh blok membuka Pencapaian. */
@Composable
private fun Showcase(snapshot: AchievementSnapshot?, onOpen: () -> Unit) {
    val c = LocalHiqeoColors.current
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).clickable(onClickLabel = "Buka Pencapaian", role = Role.Button, onClick = onOpen).padding(vertical = 6.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(SHOWCASE_TITLE, Modifier.weight(1f), style = hiqeoText(15.5, FontWeight.ExtraBold), color = c.textPrimary)
            Text("Lihat semua", style = hiqeoText(12.5, FontWeight.Bold), color = c.textSecondary)
            Spacer(Modifier.width(2.dp))
            Icon(painterResource(R.drawable.ic_lucide_chevron_right), contentDescription = null, Modifier.size(15.dp), tint = c.textSecondary)
        }
        Spacer(Modifier.height(12.dp))
        val streak = hiqeoText(13.5, FontWeight.Bold).tabular()
        FlowRow(horizontalArrangement = Arrangement.spacedBy(20.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text("${snapshot?.streak?.weeklyCurrent ?: 0} Minggu Beruntun", style = streak, color = c.textPrimary)
            Text("${snapshot?.streak?.monthlyCurrent ?: 0} Bulan Puncak", style = streak, color = c.textSecondary)
        }
        PinnedBadges(snapshot?.pinnedBadges.orEmpty(), 48.dp)
    }
}

/** Sampai tiga lencana heksagon sama lebar, atau keterangan bila belum ada. */
@Composable
private fun PinnedBadges(badges: List<EvaluatedBadge>, size: Dp) {
    val c = LocalHiqeoColors.current
    if (badges.isEmpty()) {
        Text("Belum ada lencana yang disematkan.", Modifier.padding(top = 10.dp), style = hiqeoText(12.5), color = c.textSecondary)
        return
    }
    Row(Modifier.fillMaxWidth().padding(top = 16.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        badges.take(MAX_PINNED_BADGES).forEach { badge ->
            Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}, horizontalAlignment = Alignment.CenterHorizontally) {
                HexagonBadge(badge, size)
                Spacer(Modifier.height(6.dp))
                Text(badge.definition.name, style = hiqeoText(11.5, FontWeight.Bold, height = 1.25), color = c.textPrimary, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
            }
        }
    }
}

/** [NotFound]: akunnya tidak ada, jadi mencoba lagi tidak berguna. */
enum class PublicProfileError { NotFound, Unreachable }

data class PublicProfileState(
    val profile: PublicProfileDto? = null,
    /** Null bila pemiliknya menyembunyikan pencapaian atau datanya belum bisa dimuat. */
    val achievements: UserAchievementsDto? = null,
    val error: PublicProfileError? = null,
    val notice: String? = null,
    val refreshing: Boolean = false,
    /** Teks status pertemanan dari `GET /v1/friends` (cache privat); null bila belum berteman atau tidak diketahui. */
    val friendStatus: String? = null,
)

/** Status yang bisa diketuk: permintaannya dijawab di layar Teman. */
internal const val FRIEND_AWAITS_ME = "Menunggu jawabanmu di Teman"
private const val FRIEND_ACCEPTED = "Sudah berteman"
private const val FRIEND_REQUESTED = "Permintaan pertemanan terkirim"

/** Daftar teman hanya memuat `accepted` dan `pending`. */
internal fun friendStatusLabel(friendships: List<FriendshipDto>, me: String, other: String): String? {
    val f = friendships.firstOrNull { it.otherId == other || setOf(it.requesterId, it.addresseeId) == setOf(me, other) } ?: return null
    return when {
        f.status == "accepted" -> FRIEND_ACCEPTED
        f.status == "pending" && f.requesterId == me -> FRIEND_REQUESTED
        f.status == "pending" -> FRIEND_AWAITS_ME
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
        load()
    }

    private var loading: Job? = null

    /** Muat ulang mempertahankan profil yang sudah tampil; kerangka hanya untuk muat pertama. */
    fun load() {
        if (loading?.isActive == true) return
        val shown = mutable.value.takeIf { it.profile != null }
        mutable.value = shown?.copy(refreshing = true) ?: PublicProfileState()
        loading = viewModelScope.launch {
            mutable.value = try {
                val profile = directory.publicProfile(userId)
                val achievements = try {
                    apiCall(json) { achievementApi.userAchievements(userId) }.takeIf { it.canView }
                } catch (_: ApiException) {
                    shown?.achievements
                }
                PublicProfileState(profile, achievements, friendStatus = friendStatus())
            } catch (e: ApiException) {
                when {
                    e.statusCode == 404 -> PublicProfileState(error = PublicProfileError.NotFound)
                    shown != null -> mutable.value.copy(refreshing = false, notice = "Profil belum bisa disegarkan. Periksa sinyal lalu coba lagi.")
                    else -> PublicProfileState(error = PublicProfileError.Unreachable)
                }
            }
        }
    }

    /** Permintaan pertemanan bisa sudah dijawab di layar Teman sebelum kembali ke sini. */
    fun refreshFriendStatus() {
        if (mutable.value.profile == null) return
        viewModelScope.launch {
            val status = friendStatus()
            mutable.value = mutable.value.copy(friendStatus = status)
        }
    }

    private suspend fun friendStatus(): String? {
        val myId = me?.id?.takeIf { it != userId } ?: return null
        return try {
            friendStatusLabel(social.friendships(), myId, userId)
        } catch (_: ApiException) {
            mutable.value.friendStatus
        }
    }

    fun noticeShown() {
        mutable.value = mutable.value.copy(notice = null)
    }

    fun addFriend() = launchNotice {
        val notice = if (social.requestFriend(userId)) "Permintaan pertemanan sudah pernah dikirim." else "Permintaan pertemanan dikirim."
        mutable.value = mutable.value.copy(friendStatus = FRIEND_REQUESTED)
        notice
    }

    /** true bila terkirim; false membiarkan dialog laporan tetap terbuka dengan galatnya. */
    suspend fun report(reason: String, details: String?): Boolean {
        try {
            social.report(ReportTarget.UserAccount, userId, reason, details, reportedUserId = userId)
        } catch (_: ApiException) {
            return false
        }
        mutable.value = mutable.value.copy(notice = "Laporan akun berhasil dikirim.")
        return true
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

/** Port `OtherUserProfilePage`. */
@Composable
fun PublicProfileScreen(
    onBack: () -> Unit,
    onSignIn: () -> Unit,
    onOpenPlans: () -> Unit,
    onOpenFriends: () -> Unit,
    onOpenRoute: (userId: String, hikeId: String) -> Unit,
    viewModel: PublicProfileViewModel = hiltViewModel(),
) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    SnackbarEffect(state.notice, viewModel::noticeShown)
    LifecycleStartEffect(Unit) {
        viewModel.refreshFriendStatus()
        onStopOrDispose {}
    }
    PublicProfileContent(
        state,
        relation = when {
            !viewModel.signedIn -> Relation.Guest
            viewModel.isSelf -> Relation.None
            viewModel.canAddFriend -> Relation.CanAdd
            else -> Relation.NeedsPlus
        },
        onBack = onBack,
        onRetry = viewModel::load,
        onAddFriend = viewModel::addFriend,
        onReport = viewModel::report,
        onSignIn = onSignIn,
        onOpenPlans = onOpenPlans,
        onOpenFriends = onOpenFriends,
        onOpenRoute = onOpenRoute,
    )
}

/** Hubungan pembuka profil dengan pemiliknya: diri sendiri tidak melihat aksi teman, tamu tidak bisa melapor. */
internal enum class Relation { None, Guest, CanAdd, NeedsPlus }

@Composable
internal fun PublicProfileContent(
    state: PublicProfileState,
    relation: Relation,
    onBack: () -> Unit,
    onRetry: () -> Unit,
    onAddFriend: () -> Unit,
    onReport: suspend (String, String?) -> Boolean,
    onSignIn: () -> Unit,
    onOpenPlans: () -> Unit,
    onOpenFriends: () -> Unit,
    onOpenRoute: (userId: String, hikeId: String) -> Unit,
) {
    val c = LocalHiqeoColors.current
    var viewing by rememberSaveable { mutableStateOf(false) }
    var reporting by rememberSaveable { mutableStateOf(false) }
    val p = state.profile
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar("Profil pendaki", onBack, trailing = friendIcon(state.friendStatus)?.let { icon ->
            {
                val tint = if (state.friendStatus == FRIEND_ACCEPTED) c.successText else c.textSecondary
                HiqeoIconButton(icon, "${state.friendStatus}. Buka daftar teman", onOpenFriends, tint = tint)
            }
        })
        if (p == null) {
            val area = Modifier.hiqeoContentWidth().padding(horizontal = 16.dp, vertical = 12.dp)
            when (state.error) {
                null -> HiqeoSkeleton(area, rows = 4, rowHeight = 96.dp)
                PublicProfileError.NotFound -> HiqeoStateView(R.drawable.ic_lucide_user, "Profil tidak ditemukan", "Akun ini mungkin sudah dihapus pemiliknya.", area, actionLabel = "Kembali", onAction = onBack)
                PublicProfileError.Unreachable -> HiqeoStateView(R.drawable.ic_lucide_wifi_off, "Profil belum bisa dimuat", "Periksa sinyal lalu coba lagi.", area, actionLabel = "Coba lagi", onAction = onRetry, isError = true)
            }
            return@Column
        }
        HiqeoPullToRefresh(state.refreshing, onRetry, Modifier.weight(1f)) {
            Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).hiqeoContentWidth().padding(start = 16.dp, top = 12.dp, end = 16.dp, bottom = 28.dp)) {
                Identity(p.avatarUrl, p.label, p.username?.let { "@$it" }, p.isOfficial, p.hasPlusRim, null, 92.dp, { viewing = true }) {
                    if (p.hasPlusRim) PlanBadge(null)
                }
                if (relation != Relation.None) FriendAction(state.friendStatus, relation, onAddFriend, onSignIn, onOpenPlans, onOpenFriends)
                if (p.canViewStats) {
                    val (time, timeUnit) = profileTime(p.totalMovingSeconds)
                    val distance = formatDistanceValue(p.totalDistanceM)
                    MeshStats(
                        Modifier.padding(top = 24.dp),
                        MeshStat(MeshPalette.GlacierSapphire, "${p.mountainsClimbed}", "Puncak", "Gunung didaki ${p.mountainsClimbed} puncak"),
                        MeshStat(MeshPalette.CoralBlossom, distance, "Km", "Total jarak $distance km"),
                        MeshStat(MeshPalette.EmeraldBreeze, time, timeUnit.replaceFirstChar(Char::uppercase), "Total waktu $time $timeUnit"),
                    )
                } else {
                    PrivateNotice(friendsOnly = p.statsVisibility == "friends")
                }
                state.achievements?.let {
                    OpenCanvasDivider(Modifier.padding(top = 10.dp), verticalSpacing = 32.dp)
                    PublicAchievements(it)
                }
                if (p.canViewStats) {
                    OpenCanvasDivider(verticalSpacing = 32.dp)
                    SectionTitle("Riwayat Aktivitas")
                    if (p.recentHikes.isEmpty()) {
                        Row(Modifier.padding(vertical = 14.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                            Icon(painterResource(R.drawable.ic_lucide_footprints), contentDescription = null, Modifier.size(18.dp), tint = c.textSecondary)
                            Text("Belum ada riwayat aktivitas", style = hiqeoText(13.5), color = c.textSecondary)
                        }
                    }
                    p.recentHikes.forEachIndexed { i, hike ->
                        if (i > 0) OpenCanvasDivider(verticalSpacing = 0.dp)
                        RecentHikeRow(hike, onOpenRoute = if (hike.hasRoute) ({ onOpenRoute(p.id, hike.id) }) else null)
                    }
                }
                if (relation != Relation.None && relation != Relation.Guest) {
                    Spacer(Modifier.height(24.dp))
                    HiqeoButton("Laporkan akun", { reporting = true }, variant = HiqeoButtonVariant.Secondary, leading = {
                        Icon(painterResource(R.drawable.ic_lucide_triangle_alert), contentDescription = null, Modifier.size(18.dp), tint = c.warningText)
                    })
                }
            }
        }
    }
    if (viewing) p?.avatarUrl?.let { AvatarViewer(it, p.label, p.isOfficial) { viewing = false } }
    if (reporting) {
        ReportDialog(
            "Laporkan akun",
            "Pilih alasan pelaporan akun ini untuk ditinjau tim moderasi.",
            onDismiss = { reporting = false },
            onSubmit = onReport,
        )
    }
}

@Composable
private fun SectionTitle(text: String) =
    Text(text, Modifier.semantics { heading() }, style = hiqeoText(16.0, FontWeight.ExtraBold, spacing = -0.2), color = LocalHiqeoColors.current.textPrimary)

/** Status yang tidak menunggu tindakan pembuka profil tampil sebagai ikon di bilah atas; sisanya ditangani [FriendAction]. */
@DrawableRes
private fun friendIcon(status: String?): Int? = when (status) {
    FRIEND_ACCEPTED -> R.drawable.ic_lucide_users
    FRIEND_REQUESTED -> R.drawable.ic_lucide_clock
    else -> null
}

/** Permintaan yang menunggu jawaban, tombol tambah, atau syaratnya (masuk akun, Plus) dengan jalan keluarnya; tepat di bawah identitas supaya aksi utamanya langsung terlihat. */
@Composable
private fun ColumnScope.FriendAction(status: String?, relation: Relation, onAdd: () -> Unit, onSignIn: () -> Unit, onOpenPlans: () -> Unit, onOpenFriends: () -> Unit) {
    val c = LocalHiqeoColors.current
    val modifier = Modifier.align(Alignment.CenterHorizontally).padding(top = 12.dp)
    when {
        status == FRIEND_AWAITS_ME -> HiqeoPillButton(status, onOpenFriends, modifier, leading = {
            Icon(painterResource(R.drawable.ic_lucide_users), contentDescription = null, Modifier.size(16.dp))
        })
        status != null -> Unit
        relation == Relation.CanAdd -> HiqeoPillButton("Tambah teman", onAdd, modifier, HiqeoButtonVariant.Primary, leading = {
            Icon(painterResource(R.drawable.ic_lucide_user_plus), contentDescription = null, Modifier.size(16.dp))
        })
        else -> Column(modifier, horizontalAlignment = Alignment.CenterHorizontally) {
            val guest = relation == Relation.Guest
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(painterResource(R.drawable.ic_lucide_lock), contentDescription = null, Modifier.size(15.dp), tint = c.textSecondary)
                Text(if (guest) "Masuk akun untuk menambah teman." else "Menambah teman butuh Hiqeo Plus.", style = MaterialTheme.typography.bodySmall, color = c.textSecondary)
            }
            HiqeoPillButton(if (guest) "Masuk" else "Lihat Paket", if (guest) onSignIn else onOpenPlans, Modifier.padding(top = 4.dp))
        }
    }
}

@Composable
private fun PrivateNotice(friendsOnly: Boolean) {
    val c = LocalHiqeoColors.current
    TelemetrySurface(Modifier.fillMaxWidth().padding(top = 24.dp), framed = true, radius = 22.dp, padding = PaddingValues(horizontal = 18.dp, vertical = 20.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(40.dp).background(c.secondary.copy(alpha = 0.5f), CircleShape), contentAlignment = Alignment.Center) {
                Icon(painterResource(R.drawable.ic_lucide_lock), contentDescription = null, Modifier.size(18.dp), tint = c.textPrimary)
            }
            Spacer(Modifier.width(14.dp))
            Column(Modifier.weight(1f)) {
                Text(if (friendsOnly) "Statistik & riwayat hanya untuk teman" else "Statistik & riwayat disembunyikan oleh pengguna ini", style = hiqeoText(14.5, FontWeight.Bold, height = 1.35), color = c.textPrimary)
                if (friendsOnly) Text("Tambahkan sebagai teman untuk melihat aktivitasnya", Modifier.padding(top = 4.dp), style = hiqeoText(12.5, height = 1.35), color = c.textSecondary)
            }
        }
    }
}

@Composable
private fun PublicAchievements(achievements: UserAchievementsDto) {
    val c = LocalHiqeoColors.current
    SectionTitle(SHOWCASE_TITLE)
    Spacer(Modifier.height(14.dp))
    Row(Modifier.fillMaxWidth()) {
        listOf((achievements.streak?.weeklyCurrent ?: 0) to "Minggu Beruntun", (achievements.streak?.monthlyCurrent ?: 0) to "Bulan Puncak").forEach { (count, label) ->
            Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}) {
                Text("$count", style = hiqeoText(22.0, FontWeight.ExtraBold, height = 1.2).tabular(), color = c.textPrimary)
                Text(label, Modifier.padding(top = 2.dp), style = hiqeoText(12.0, FontWeight.Bold), color = c.textSecondary)
            }
        }
    }
    val badges = achievements.pinnedBadges.mapNotNull { remote ->
        HIQEO_BADGE_BY_ID[remote.badgeId]?.let { EvaluatedBadge(it, isUnlocked = true, progressCurrent = 1.0, progressTarget = 1.0, progressLabel = "") }
    }
    PinnedBadges(badges, 52.dp)
}

/** Total waktu gerak untuk kartu: menit di bawah satu jam, "h:mm" sampai 100 jam, lalu jam bulat. */
internal fun profileTime(seconds: Long): Pair<String, String> = when {
    seconds <= 0 -> "0" to "mnt"
    seconds < 3600 -> "${((seconds + 30) / 60).coerceIn(1, 59)}" to "mnt"
    seconds >= 360_000 -> "${seconds / 3600}" to "jam"
    else -> "${seconds / 3600}:${(seconds % 3600 / 60).toString().padStart(2, '0')}" to "jam"
}

/** Hanya angka yang ada nilainya; Flutter menampilkan "0,0 km" dan waktu minimal 1 menit untuk sesi kosong. */
internal fun recentHikeMetrics(hike: RecentHikeDto): List<Pair<String, String>> = buildList {
    if (hike.distanceM >= 50) add("Jarak" to formatKm(hike.distanceM))
    if (hike.movingSeconds > 0) add("Durasi" to if (hike.movingSeconds < 60) "< 1 mnt" else formatDurationShort(hike.movingSeconds.toLong()))
    if (hike.isJogging) {
        val pace = if (hike.distanceM >= 50) formatPaceValue(hike.movingSeconds / (hike.distanceM / 1000)) else NO_PACE
        if (pace != NO_PACE) add("Pace" to "$pace /km")
    }
    if (hike.elevationGainM >= 1) add("Tanjakan" to "+${formatElevationValue(hike.elevationGainM)} m")
    if (!hike.isJogging) hike.maxElevationM?.takeIf { it >= 1 }?.let { add("Elevasi maks" to "${formatElevationValue(it)} mdpl") }
}

private val NO_PACE = formatPaceValue(null)
private val RecentHikeDto.isJogging get() = activityType == TrackingSession.ACTIVITY_JOGGING

@Composable
private fun RecentHikeRow(hike: RecentHikeDto, onOpenRoute: (() -> Unit)?) {
    val c = LocalHiqeoColors.current
    val title = if (hike.isJogging) "Catatan Jogging" else hike.mountainName ?: hike.trailName ?: "Pendakian"
    val date = hike.startedAt?.let { raw -> runCatching { OffsetDateTime.parse(raw).toInstant() }.getOrNull() }
    Column(
        Modifier
            .fillMaxWidth()
            .then(if (onOpenRoute != null) Modifier.clickable(onClickLabel = "Lihat peta rute", role = Role.Button, onClick = onOpenRoute) else Modifier)
            .padding(vertical = 18.dp)
            .semantics(mergeDescendants = true) {},
    ) {
        ActivityOverline(hike.isJogging, isStrava = false, date?.let(::formatPlusDate).orEmpty())
        Text(title, Modifier.padding(top = 6.dp), style = hiqeoText(16.5, FontWeight.ExtraBold, height = 1.2, spacing = -0.25), color = c.textPrimary, maxLines = 2, overflow = TextOverflow.Ellipsis)
        hike.trailName?.takeIf { it.isNotBlank() && it != title }?.let { Text(it, Modifier.padding(top = 2.dp), style = hiqeoText(13.0), color = c.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis) }
        val metrics = recentHikeMetrics(hike)
        if (metrics.isNotEmpty()) {
            FlowRow(Modifier.padding(top = 12.dp), Arrangement.spacedBy(18.dp), Arrangement.spacedBy(10.dp)) {
                metrics.forEach { (label, value) ->
                    Column {
                        Text(label, style = hiqeoText(11.0, FontWeight.Medium), color = c.textSecondary)
                        Text(value, style = hiqeoText(13.5, FontWeight.Bold).tabular(), color = c.textPrimary)
                    }
                }
            }
        }
        if (onOpenRoute != null) {
            Row(Modifier.padding(top = 12.dp), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
                Icon(painterResource(R.drawable.ic_lucide_map), contentDescription = null, Modifier.size(15.dp), tint = c.primary)
                Text("Lihat peta rute", style = hiqeoText(13.0, FontWeight.Bold), color = c.primary)
            }
        }
    }
}
