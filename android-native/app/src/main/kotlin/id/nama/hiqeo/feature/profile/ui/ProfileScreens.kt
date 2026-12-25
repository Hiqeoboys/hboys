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
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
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
import id.nama.hiqeo.core.network.dto.JejakPostDto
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
import id.nama.hiqeo.feature.history.ui.HistoryTab
import id.nama.hiqeo.feature.history.ui.HistoryViewModel
import id.nama.hiqeo.feature.jejak.data.JejakRepository
import id.nama.hiqeo.feature.jejak.ui.JejakLinks
import id.nama.hiqeo.feature.jejak.ui.JejakList
import id.nama.hiqeo.feature.jejak.ui.JejakPromptHost
import id.nama.hiqeo.feature.jejak.ui.JejakPrompts
import id.nama.hiqeo.feature.jejak.ui.blockAfterReport
import id.nama.hiqeo.feature.jejak.ui.jejakItems
import id.nama.hiqeo.feature.plus.ui.PlanKind
import id.nama.hiqeo.feature.plus.ui.formatPlusDate
import id.nama.hiqeo.feature.plus.ui.planKind
import id.nama.hiqeo.feature.profile.data.UserDirectory
import id.nama.hiqeo.feature.profile.domain.ProfileSummary
import id.nama.hiqeo.feature.social.data.BlockRepository
import id.nama.hiqeo.feature.social.data.ReportTarget
import id.nama.hiqeo.feature.social.data.SocialRepository
import id.nama.hiqeo.feature.social.ui.BlockDialog
import id.nama.hiqeo.feature.social.ui.ReportDialog
import id.nama.hiqeo.feature.strava.ui.STRAVA_SHEET_TITLE
import id.nama.hiqeo.feature.strava.ui.StravaImportSheet
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.formatDistanceValue
import id.nama.hiqeo.feature.tracking.domain.formatElevationValue
import id.nama.hiqeo.feature.tracking.domain.formatPaceValue
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.Avatar
import id.nama.hiqeo.ui.components.AvatarViewer
import id.nama.hiqeo.ui.components.CenteredName
import id.nama.hiqeo.ui.components.CollapsingPager
import id.nama.hiqeo.ui.components.DotMatrixText
import id.nama.hiqeo.ui.components.GlassSheetHost
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.HiqeoIconButton
import id.nama.hiqeo.ui.components.HiqeoPillButton
import id.nama.hiqeo.ui.components.HiqeoPullToRefresh
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.HiqeoTabHeader
import id.nama.hiqeo.ui.components.HiqeoTextButton
import id.nama.hiqeo.ui.components.MenuAction
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.OverflowMenu
import id.nama.hiqeo.ui.components.PlusTierBadge
import id.nama.hiqeo.ui.components.ScaleDownText
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.components.UltimaBadge
import id.nama.hiqeo.ui.components.avatarFrameOverflow
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.components.insetBorder
import id.nama.hiqeo.ui.components.rememberCollapseState
import id.nama.hiqeo.ui.components.scaleDownToWidth
import id.nama.hiqeo.ui.nav.NavBarReservedHeight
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
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

@Serializable
data class ProfilPublik(val userId: String)

@OptIn(ExperimentalCoroutinesApi::class)
@HiltViewModel
class ProfileViewModel @Inject constructor(
    tokenStore: TokenStore,
    repository: TrackingRepository,
    achievements: AchievementSyncer,
    plus: PlusRepository,
    jejakRepository: JejakRepository,
    blocks: BlockRepository,
) : ViewModel() {
    val user: StateFlow<ProfileDto?> = tokenStore.session.map { it?.user }.stateIn(viewModelScope, SharingStarted.Eagerly, tokenStore.current()?.user)
    private val userId = user.map { it?.id }.distinctUntilChanged()

    // Sesi disaring menurut akun aktif, jadi dibaca ulang saat akun berganti atau keluar.
    val summary: StateFlow<ProfileSummary> = userId.flatMapLatest { repository.watchSessions() }.map(ProfileSummary::fromSessions).flowOn(Dispatchers.Default)
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), ProfileSummary.EMPTY)
    val achievements: StateFlow<AchievementSnapshot?> = achievements.snapshot
    val access: StateFlow<PlusAccess> = plus.access
    val jejak = JejakList(viewModelScope, jejakRepository, blocks) { jejakRepository.mine(it) }

    init {
        viewModelScope.launch { userId.collect { achievements.recomputeIfStale() } }
        viewModelScope.launch { userId.drop(1).collect { jejak.reset(signedIn = it != null) } }
    }
}

/** Tujuan dari Profil; dipetakan ke rute oleh `HiqeoNavHost`. */
enum class ProfileLink { Akun, Lacak, Teman, Pencapaian, Plus, Langganan, Pengaturan, JejakBaru }

private const val TAB_JEJAK = 0
private const val TAB_HISTORY = 1

/**
 * Identitas, tiga kartu mesh, dan satu baris ritme di kepala yang terlipat, lalu tab Jejak dan Riwayat. [showHistory] =
 * permintaan sekali pakai dari tab Lacak untuk membuka Riwayat. [signIn] = tombol masuk untuk tamu.
 */
@Composable
fun ProfileScreen(
    showHistory: Boolean,
    onHistoryShown: () -> Unit,
    onOpen: (ProfileLink) -> Unit,
    onOpenSession: (String) -> Unit,
    onOpenMountain: (String) -> Unit,
    onOpenComments: (JejakPostDto) -> Unit,
    signIn: @Composable () -> Unit,
    viewModel: ProfileViewModel = hiltViewModel(),
    history: HistoryViewModel = hiltViewModel(),
) {
    val user = viewModel.user.collectAsStateWithLifecycle().value
    val summary by viewModel.summary.collectAsStateWithLifecycle()
    val achievements by viewModel.achievements.collectAsStateWithLifecycle()
    val access by viewModel.access.collectAsStateWithLifecycle()
    val jejak by viewModel.jejak.state.collectAsStateWithLifecycle()
    val sessions by history.sessions.collectAsStateWithLifecycle()
    val historyState by history.state.collectAsStateWithLifecycle()
    val pager = rememberPagerState { 2 }
    val collapse = rememberCollapseState()
    val prompts = remember { JejakPrompts() }
    var viewing by rememberSaveable { mutableStateOf(false) }
    var importing by rememberSaveable { mutableStateOf(false) }
    val name = user?.fullName?.takeIf { it.isNotBlank() } ?: user?.username?.let { "@$it" } ?: "Pendaki"
    val onJejak = pager.currentPage == TAB_JEJAK
    LaunchedEffect(showHistory) {
        if (!showHistory) return@LaunchedEffect
        pager.scrollToPage(TAB_HISTORY)
        collapse.collapse()
        onHistoryShown()
    }
    LifecycleStartEffect(user?.id, onJejak) {
        if (user != null && onJejak) viewModel.jejak.open()
        onStopOrDispose {}
    }
    SnackbarEffect(jejak.message, viewModel.jejak::messageShown)
    SnackbarEffect(historyState.message, history::messageShown)
    val bottom = WindowInsets.safeDrawing.asPaddingValues().calculateBottomPadding() + NavBarReservedHeight
    val padding = PaddingValues(start = 16.dp, end = 16.dp, bottom = bottom + 16.dp)
    val closeImport = { importing = false }
    GlassSheetHost(
        // Model impornya per akun: daftar aktivitas Strava akun lama tidak boleh tampil di akun berikutnya.
        sheet = if (importing && user != null) ({ StravaImportSheet(closeImport, onOpenSession, { onOpen(ProfileLink.Plus) }, NavBarReservedHeight - 16.dp, hiltViewModel(key = "strava_${user.id}")) }) else null,
        title = STRAVA_SHEET_TITLE,
        onDismiss = closeImport,
    ) {
        HiqeoPullToRefresh(
            refreshing = if (onJejak) jejak.refreshing else historyState.refreshing,
            onRefresh = { if (onJejak) viewModel.jejak.refresh() else history.refresh() },
            modifier = Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Top + WindowInsetsSides.Horizontal)),
            enabled = user != null,
        ) {
            CollapsingPager(
                listOf("Jejak", "Riwayat"),
                pager,
                collapse,
                Modifier.fillMaxSize(),
                header = {
                    // Judul 20 dp seperti tab lain, isinya sejajar dengan kedua halaman di bawahnya.
                    Column(Modifier.hiqeoContentWidth().padding(horizontal = 16.dp)) {
                        HiqeoTabHeader("Profil", horizontalPadding = 4.dp) { HiqeoIconButton(R.drawable.ic_lucide_settings, "Pengaturan", onClick = { onOpen(ProfileLink.Pengaturan) }) }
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
                            ) { PlanEntry(access, hadPlus = user.plusStartedAt != null, onOpen) }
                        }
                        MeshStats(
                            Modifier.padding(top = 12.dp),
                            MeshStat(MeshPalette.IrisSilk, summary.hikeCountLabel, "Pendakian"),
                            MeshStat(MeshPalette.PeachSunrise, summary.distanceKmDigits, "Km Jarak"),
                            MeshStat(MeshPalette.AuroraOrchid, summary.maxElevationDigits, "Maks mdpl"),
                        )
                        if (user == null) {
                            Text("Masuk untuk membagikan Jejak, ikut komunitas, dan mencadangkan riwayatmu.", Modifier.padding(top = 18.dp, bottom = 12.dp), style = MaterialTheme.typography.bodyMedium, color = LocalHiqeoColors.current.textSecondary)
                            signIn()
                        } else {
                            FlowRow(Modifier.fillMaxWidth().padding(top = 14.dp), Arrangement.spacedBy(8.dp), Arrangement.spacedBy(8.dp), maxItemsInEachRow = if (LocalDensity.current.fontScale > 1.3f) 1 else 2) {
                                HiqeoPillButton("Edit Profil", { onOpen(ProfileLink.Akun) }, Modifier.weight(1f))
                                HiqeoPillButton("Daftar Teman", { onOpen(ProfileLink.Teman) }, Modifier.weight(1f))
                            }
                        }
                        Rhythm(achievements) { onOpen(ProfileLink.Pencapaian) }
                    }
                },
            ) { page, list ->
                if (page == TAB_HISTORY) {
                    HistoryTab(sessions, list, padding, onOpenSession, onStartActivity = { onOpen(ProfileLink.Lacak) }, onImportStrava = if (user != null) ({ importing = true }) else null)
                } else {
                    LazyColumn(Modifier.fillMaxSize().hiqeoContentWidth(), list, padding) {
                        if (user == null) {
                            item(key = "guest") { HiqeoStateView(R.drawable.ic_lucide_footprints, "Jejakmu tampil di sini", "Masuk lewat tombol di atas untuk membagikan cerita dan sesi pendakianmu.", Modifier.padding(top = 12.dp)) }
                            return@LazyColumn
                        }
                        if (!jejak.posts.isNullOrEmpty()) item(key = "share") {
                            HiqeoButton("Bagikan Jejak", { onOpen(ProfileLink.JejakBaru) }, Modifier.padding(top = 14.dp, bottom = 6.dp), HiqeoButtonVariant.Secondary)
                        }
                        jejakItems(jejak, viewModel.jejak, prompts, user.id, JejakLinks(onProfile = null, onOpenMountain, onOpenComments)) {
                            HiqeoStateView(R.drawable.ic_lucide_footprints, "Belum ada Jejak", "Bagikan cerita atau sesi pendakianmu. Semua Jejakmu terkumpul di sini.", Modifier.padding(top = 12.dp), actionLabel = "Bagikan Jejak", onAction = { onOpen(ProfileLink.JejakBaru) })
                        }
                    }
                }
            }
        }
    }
    JejakPromptHost(prompts, viewModel.jejak)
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

/** Pintu Hiqeo Plus di bawah nama: lencana paket membuka Kelola Langganan, akun gratis melihat tautan ke daftar paket. */
@Composable
private fun PlanEntry(access: PlusAccess, hadPlus: Boolean, onOpen: (ProfileLink) -> Unit) {
    if (!access.hasPlus) {
        val managed = managesPlus(access, hadPlus)
        return HiqeoTextButton(if (managed) "Kelola Hiqeo Plus" else "Lihat Hiqeo Plus", { onOpen(if (managed) ProfileLink.Langganan else ProfileLink.Plus) })
    }
    Box(
        Modifier.clip(CircleShape).clickable(role = Role.Button, onClickLabel = "Kelola langganan") { onOpen(ProfileLink.Langganan) }.heightIn(min = 48.dp).padding(horizontal = 8.dp),
        contentAlignment = Alignment.Center,
    ) { PlanBadge(access.planId) }
}

@Composable
private fun GuestIdentity() {
    val c = LocalHiqeoColors.current
    val type = MaterialTheme.typography
    Column(Modifier.fillMaxWidth().padding(top = 6.dp, bottom = 8.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Box(Modifier.size(84.dp).background(c.surface, CircleShape).insetBorder(1.5.dp, c.glassBorder, CircleShape), contentAlignment = Alignment.Center) {
            Icon(painterResource(R.drawable.ic_lucide_user), contentDescription = null, Modifier.size(36.dp), tint = c.textSecondary)
        }
        Spacer(Modifier.height(14.dp))
        Text("Pendaki tamu", Modifier.semantics { heading() }, style = type.headlineSmall, color = c.textPrimary)
        Spacer(Modifier.height(4.dp))
        Text("Data pendakian tersimpan di HP ini", style = type.bodyMedium, color = c.textSecondary)
    }
}

/** Yang pernah berlangganan masuk ke Kelola Langganan, sisanya ke daftar paket. */
internal fun managesPlus(access: PlusAccess, hadPlus: Boolean) = hadPlus || access.state != PlusAccessState.Free

/** Subjudul baris Hiqeo Plus di Pengaturan. */
internal fun plusMenuSubtitle(access: PlusAccess): String {
    val plan = if (isLifetimePlan(access.planId)) "Ultima" else planKind(access.planId)?.let { "Paket ${it.label}" } ?: "Plus"
    return when (access.state) {
        PlusAccessState.Active -> if (access.lifetime) "$plan · berlaku selamanya" else "$plan · aktif"
        PlusAccessState.Grace -> "$plan · masa tenggang"
        PlusAccessState.Expired -> "$plan · berakhir"
        PlusAccessState.Free -> "Cuaca rute, estimasi, analitik, dan rekap"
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

/** Satu baris ke Pencapaian: ritme mingguan di kiri, lencana yang disematkan di kanan. */
@Composable
private fun Rhythm(snapshot: AchievementSnapshot?, onOpen: () -> Unit) {
    val weeks = snapshot?.streak?.weeklyCurrent ?: 0
    RhythmRow(
        if (weeks > 0) "$weeks minggu beruntun" else "Pencapaian",
        if (weeks > 0) "Ritme dan lencana pilihan" else "Mulai ritme mingguan dan kumpulkan lencana",
        snapshot?.pinnedBadges.orEmpty(),
        Modifier.clip(RoundedCornerShape(14.dp)).clickable(onClickLabel = "Buka Pencapaian", role = Role.Button, onClick = onOpen),
    ) { Icon(painterResource(R.drawable.ic_lucide_chevron_right), contentDescription = null, Modifier.size(18.dp), tint = LocalHiqeoColors.current.textSecondary) }
}

@Composable
private fun RhythmRow(title: String, note: String?, badges: List<EvaluatedBadge>, modifier: Modifier = Modifier, trailing: @Composable () -> Unit = {}) {
    val c = LocalHiqeoColors.current
    Row(Modifier.padding(top = 8.dp, bottom = 4.dp).fillMaxWidth().then(modifier).heightIn(min = 56.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(title, style = hiqeoText(15.0, FontWeight.ExtraBold).tabular(), color = c.textPrimary)
            if (note != null) Text(note, style = hiqeoText(12.0), color = c.textSecondary)
        }
        badges.take(MAX_PINNED_BADGES).forEach { badge ->
            Box(Modifier.semantics { contentDescription = "Lencana ${badge.definition.name}" }) { HexagonBadge(badge, 34.dp) }
        }
        trailing()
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
    private val blocks: BlockRepository,
    jejakRepository: JejakRepository,
    private val tokenStore: TokenStore,
    private val json: Json,
) : ViewModel() {
    val userId = savedStateHandle.toRoute<ProfilPublik>().userId
    private val mutable = MutableStateFlow(PublicProfileState())
    val state: StateFlow<PublicProfileState> = mutable.asStateFlow()
    val jejak = JejakList(viewModelScope, jejakRepository, blocks) { jejakRepository.ofUser(userId, it) }

    private val me get() = tokenStore.current()?.user
    val myId: String? get() = me?.id
    val isSelf: Boolean get() = me?.id == userId
    val signedIn: Boolean get() = me != null
    val canAddFriend: Boolean get() = me?.let { hasFullPlusSocial(it.isPlus, it.plusPlanId, it.plusExpiresAt) } == true

    init {
        load()
        // Blokir bisa datang dari menu di atas, dialog laporan, atau menu salah satu Jejaknya.
        viewModelScope.launch { blocks.ids.collect { ids -> if (userId in ids) mutable.update { it.copy(profile = it.profile?.copy(blockedByMe = true)) } } }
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
    suspend fun report(reason: String, details: String?, alsoBlock: Boolean): Boolean {
        try {
            social.report(ReportTarget.UserAccount, userId, reason, details, reportedUserId = userId)
        } catch (_: ApiException) {
            return false
        }
        val notice = blockAfterReport(blocks, userId.takeIf { alsoBlock }, name)
        mutable.value = mutable.value.copy(notice = notice)
        return true
    }

    private val name get() = mutable.value.profile?.label.orEmpty()

    fun block() = launchNotice {
        blocks.block(userId)
        "$name diblokir."
    }

    fun unblock() = launchNotice {
        blocks.unblock(userId)
        loading?.cancel()
        load()
        jejak.reset(signedIn = true)
        "Blokir $name dibuka."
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

/** Hubungan pembuka profil dengan pemiliknya: diri sendiri tidak melihat aksi teman, tamu tidak bisa melapor. */
private enum class Relation { None, Guest, CanAdd, NeedsPlus }

/** Kepala yang sama dengan Profil sendiri, lalu tab Jejak dan Riwayat. */
@Composable
fun PublicProfileScreen(
    onBack: () -> Unit,
    onSignIn: () -> Unit,
    onOpenPlans: () -> Unit,
    onOpenFriends: () -> Unit,
    onOpenRoute: (userId: String, hikeId: String) -> Unit,
    onOpenMountain: (String) -> Unit,
    onOpenComments: (JejakPostDto) -> Unit,
    viewModel: PublicProfileViewModel = hiltViewModel(),
) {
    val c = LocalHiqeoColors.current
    val state by viewModel.state.collectAsStateWithLifecycle()
    val jejak by viewModel.jejak.state.collectAsStateWithLifecycle()
    val relation = when {
        !viewModel.signedIn -> Relation.Guest
        viewModel.isSelf -> Relation.None
        viewModel.canAddFriend -> Relation.CanAdd
        else -> Relation.NeedsPlus
    }
    val canModerate = relation != Relation.None && relation != Relation.Guest
    var viewing by rememberSaveable { mutableStateOf(false) }
    var reporting by rememberSaveable { mutableStateOf(false) }
    var blocking by rememberSaveable { mutableStateOf(false) }
    val pager = rememberPagerState { 2 }
    val collapse = rememberCollapseState()
    val prompts = remember { JejakPrompts() }
    val p = state.profile
    val visible = p != null && !p.blockedByMe
    SnackbarEffect(state.notice, viewModel::noticeShown)
    SnackbarEffect(jejak.message, viewModel.jejak::messageShown)
    LifecycleStartEffect(visible) {
        viewModel.refreshFriendStatus()
        if (visible) viewModel.jejak.open()
        onStopOrDispose {}
    }
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar("Profil pendaki", onBack, trailing = {
            if (visible) friendIcon(state.friendStatus)?.let { icon ->
                val tint = if (state.friendStatus == FRIEND_ACCEPTED) c.successText else c.textSecondary
                HiqeoIconButton(icon, "${state.friendStatus}. Buka daftar teman", onOpenFriends, tint = tint)
            }
            if (visible && canModerate) {
                OverflowMenu("Menu profil ${p.label}", listOf(MenuAction("Laporkan akun") { reporting = true }, MenuAction("Blokir ${p.label}", destructive = true) { blocking = true }))
            }
        })
        val area = Modifier.hiqeoContentWidth().padding(horizontal = 16.dp, vertical = 12.dp)
        when {
            p == null -> when (state.error) {
                null -> HiqeoSkeleton(area, rows = 4, rowHeight = 96.dp)
                PublicProfileError.NotFound -> HiqeoStateView(R.drawable.ic_lucide_user, "Profil tidak ditemukan", "Akun ini mungkin sudah dihapus pemiliknya.", area, actionLabel = "Kembali", onAction = onBack)
                PublicProfileError.Unreachable -> HiqeoStateView(R.drawable.ic_lucide_wifi_off, "Profil belum bisa dimuat", "Periksa sinyal lalu coba lagi.", area, actionLabel = "Coba lagi", onAction = viewModel::load, isError = true)
            }
            p.blockedByMe -> HiqeoStateView(R.drawable.ic_lucide_lock, "Kamu memblokir ${p.label}", "Kalian tidak bisa saling melihat profil dan Jejak selama blokir ini aktif.", area, actionLabel = "Buka blokir", onAction = viewModel::unblock)
            else -> HiqeoPullToRefresh(
                state.refreshing || jejak.refreshing,
                {
                    viewModel.load()
                    viewModel.jejak.refresh()
                },
                Modifier.weight(1f),
            ) {
                CollapsingPager(
                    listOf("Jejak", "Riwayat"),
                    pager,
                    collapse,
                    Modifier.fillMaxSize(),
                    header = {
                        Column(Modifier.hiqeoContentWidth().padding(start = 16.dp, top = 12.dp, end = 16.dp, bottom = 8.dp)) {
                            Identity(p.avatarUrl, p.label, p.username?.let { "@$it" }, p.isOfficial, p.hasPlusRim, null, 84.dp, { viewing = true }) {
                                if (p.hasPlusRim) PlanBadge(null)
                            }
                            if (relation != Relation.None) FriendAction(state.friendStatus, relation, viewModel::addFriend, onSignIn, onOpenPlans, onOpenFriends)
                            if (p.canViewStats) {
                                val (time, timeUnit) = profileTime(p.totalMovingSeconds)
                                val distance = formatDistanceValue(p.totalDistanceM)
                                MeshStats(
                                    Modifier.padding(top = 18.dp),
                                    MeshStat(MeshPalette.GlacierSapphire, "${p.mountainsClimbed}", "Puncak", "Gunung didaki ${p.mountainsClimbed} puncak"),
                                    MeshStat(MeshPalette.CoralBlossom, distance, "Km", "Total jarak $distance km"),
                                    MeshStat(MeshPalette.EmeraldBreeze, time, timeUnit.replaceFirstChar(Char::uppercase), "Total waktu $time $timeUnit"),
                                )
                            }
                            state.achievements?.let { PublicRhythm(it) }
                        }
                    },
                ) { page, list ->
                    LazyColumn(Modifier.fillMaxSize().hiqeoContentWidth(), list, PaddingValues(start = 16.dp, end = 16.dp, bottom = 28.dp)) {
                        when {
                            page == TAB_HISTORY -> publicHistory(p, onOpenRoute)
                            !jejak.canView -> item(key = "closed") {
                                if (p.jejakVisibility == "friends") PrivateNotice("Jejak pengguna ini hanya untuk teman", "Tambahkan sebagai teman untuk melihatnya") else PrivateNotice("Jejak pengguna ini disembunyikan")
                            }
                            else -> jejakItems(jejak, viewModel.jejak, prompts, viewModel.myId, JejakLinks(onProfile = null, onOpenMountain, onOpenComments)) {
                                HiqeoStateView(R.drawable.ic_lucide_footprints, "Belum ada Jejak", "Cerita dan sesi yang dibagikan ${p.label} tampil di sini.", Modifier.padding(top = 12.dp))
                            }
                        }
                    }
                }
            }
        }
    }
    JejakPromptHost(prompts, viewModel.jejak)
    if (viewing) p?.avatarUrl?.let { AvatarViewer(it, p.label, p.isOfficial) { viewing = false } }
    if (reporting && p != null) {
        ReportDialog("Laporkan akun", "Pilih alasan pelaporan akun ini untuk ditinjau tim moderasi.", onDismiss = { reporting = false }, blockName = p.label, onSubmit = viewModel::report)
    }
    if (blocking && p != null) BlockDialog(p.label, onDismiss = { blocking = false }, viewModel::block)
}

/** Server mengirim paling banyak [PUBLIC_HISTORY_LIMIT] aktivitas terakhir. */
private const val PUBLIC_HISTORY_LIMIT = 10

private fun LazyListScope.publicHistory(p: PublicProfileDto, onOpenRoute: (userId: String, hikeId: String) -> Unit) {
    if (!p.canViewStats) {
        item(key = "closed") {
            if (p.statsVisibility == "friends") {
                PrivateNotice("Statistik & riwayat hanya untuk teman", "Tambahkan sebagai teman untuk melihat aktivitasnya")
            } else {
                PrivateNotice("Statistik & riwayat disembunyikan oleh pengguna ini")
            }
        }
        return
    }
    if (p.recentHikes.isEmpty()) {
        item(key = "empty") { HiqeoStateView(R.drawable.ic_lucide_history, "Belum ada aktivitas", "Pendakian dan jogging ${p.label} tampil di sini setelah tersimpan.", Modifier.padding(top = 12.dp)) }
        return
    }
    if (p.recentHikes.size >= PUBLIC_HISTORY_LIMIT) item(key = "limit") {
        Text("$PUBLIC_HISTORY_LIMIT aktivitas terbaru", Modifier.padding(top = 14.dp), style = hiqeoText(12.5, FontWeight.SemiBold), color = LocalHiqeoColors.current.textSecondary)
    }
    itemsIndexed(p.recentHikes, key = { _, hike -> hike.id }) { i, hike ->
        if (i > 0) OpenCanvasDivider(verticalSpacing = 0.dp)
        RecentHikeRow(hike, onOpenRoute = if (hike.hasRoute) ({ onOpenRoute(p.id, hike.id) }) else null)
    }
}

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
private fun PrivateNotice(title: String, hint: String? = null) {
    val c = LocalHiqeoColors.current
    TelemetrySurface(Modifier.fillMaxWidth().padding(top = 18.dp), framed = true, radius = 22.dp, padding = PaddingValues(horizontal = 18.dp, vertical = 20.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(painterResource(R.drawable.ic_lucide_lock), contentDescription = null, Modifier.size(20.dp), tint = c.textPrimary)
            Spacer(Modifier.width(14.dp))
            Column(Modifier.weight(1f)) {
                Text(title, style = hiqeoText(14.5, FontWeight.Bold, height = 1.35), color = c.textPrimary)
                if (hint != null) Text(hint, Modifier.padding(top = 4.dp), style = hiqeoText(12.5, height = 1.35), color = c.textSecondary)
            }
        }
    }
}

/** Ritme dan lencana pilihan pemiliknya; tidak ditampilkan bila keduanya kosong. */
@Composable
private fun PublicRhythm(achievements: UserAchievementsDto) {
    val weeks = achievements.streak?.weeklyCurrent ?: 0
    val months = achievements.streak?.monthlyCurrent ?: 0
    val badges = achievements.pinnedBadges.mapNotNull { remote ->
        HIQEO_BADGE_BY_ID[remote.badgeId]?.let { EvaluatedBadge(it, isUnlocked = true, progressCurrent = 1.0, progressTarget = 1.0, progressLabel = "") }
    }
    if (weeks == 0 && months == 0 && badges.isEmpty()) return
    RhythmRow(if (weeks > 0) "$weeks minggu beruntun" else "Lencana pilihan", "$months bulan puncak".takeIf { months > 0 }, badges)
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
