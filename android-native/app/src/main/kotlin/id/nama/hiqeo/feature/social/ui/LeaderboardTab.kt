package id.nama.hiqeo.feature.social.ui

import android.os.SystemClock
import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.R
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.dto.LeaderboardEntryDto
import id.nama.hiqeo.core.plus.PlusAccess
import id.nama.hiqeo.core.plus.PlusRepository
import id.nama.hiqeo.core.plus.hasFullPlusSocial
import id.nama.hiqeo.feature.plus.ui.PlusGraceWarningCard
import id.nama.hiqeo.feature.profile.domain.formatProfileDistance
import id.nama.hiqeo.feature.social.data.LeaderboardCategory
import id.nama.hiqeo.feature.social.data.LeaderboardRepository
import id.nama.hiqeo.feature.tracking.data.RoomTrackingRepository
import id.nama.hiqeo.feature.tracking.sync.FlushResult
import id.nama.hiqeo.feature.tracking.sync.HikeSyncer
import id.nama.hiqeo.ui.components.Avatar
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.HiqeoTextButton
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.OfficialBadge
import id.nama.hiqeo.ui.components.ScaleDownText
import id.nama.hiqeo.ui.components.SkeletonBlock
import id.nama.hiqeo.ui.components.SkeletonRow
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.components.insetBorder
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
import javax.inject.Inject
import kotlin.math.roundToInt
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

/** Status papan peringkat, port kondisi SocialLeaderboardTab Flutter (offline, belum login, kosong, galat). */
sealed interface LeaderboardStatus {
    data object Loading : LeaderboardStatus
    data object SignedOut : LeaderboardStatus
    data object Offline : LeaderboardStatus
    data class Failed(val message: String) : LeaderboardStatus
    data class Loaded(val entries: List<LeaderboardEntryDto>, val notice: String?) : LeaderboardStatus
}

data class LeaderboardUiState(
    val category: LeaderboardCategory = LeaderboardCategory.Mountains,
    val status: LeaderboardStatus = LeaderboardStatus.Loading,
    val pendingSync: Int = 0,
    val syncing: Boolean = false,
    val syncFailed: Boolean = false,
    /** Kategori yang sedang dimuat ulang atas permintaan pengguna; null bila tidak ada. */
    val reloading: LeaderboardCategory? = null,
) {
    /** Indikator tarik: hanya untuk kategori yang sedang tampil. */
    val refreshing: Boolean get() = reloading == category
}

@HiltViewModel
class LeaderboardViewModel @Inject constructor(
    private val repository: LeaderboardRepository,
    private val tokenStore: TokenStore,
    private val tracking: RoomTrackingRepository,
    private val syncer: HikeSyncer,
    plus: PlusRepository,
) : ViewModel() {
    /** Hanya untuk membedakan masa tenggang; yang berhak ikut peringkat tetap [canJoin]. */
    val access: StateFlow<PlusAccess> = plus.access

    private val mutable = MutableStateFlow(LeaderboardUiState())
    val state: StateFlow<LeaderboardUiState> = mutable.asStateFlow()

    /** Halaman segar dari server per kategori, dengan waktu ambil (SWR 20 menit seperti Flutter). */
    private val fresh = mutableMapOf<LeaderboardCategory, Pair<List<LeaderboardEntryDto>, Long>>()

    private val me get() = tokenStore.current()?.user
    val myId: String? get() = me?.id

    /** Server hanya memasukkan Plus sosial penuh dengan statistik `everyone`. */
    val canJoin: Boolean get() = me?.let { hasFullPlusSocial(it.isPlus, it.plusPlanId, it.plusExpiresAt) } == true
    val hiddenByPrivacy: Boolean get() = canJoin && (me?.statsVisibility ?: "everyone") != "everyone"

    fun select(category: LeaderboardCategory) {
        if (category == mutable.value.category) return
        mutable.value = mutable.value.copy(category = category)
        load(force = false)
    }

    fun load(force: Boolean) {
        val category = mutable.value.category
        if (force && mutable.value.refreshing) return
        viewModelScope.launch {
            if (me == null) {
                mutable.value = mutable.value.copy(status = LeaderboardStatus.SignedOut)
                return@launch
            }
            if (force) mutable.value = mutable.value.copy(reloading = category)
            refreshPending()
            val cached = fresh[category]
            if (!force && cached != null && SystemClock.elapsedRealtime() - cached.second < STALE_MS) {
                mutable.value = mutable.value.copy(status = LeaderboardStatus.Loaded(cached.first, null))
                return@launch
            }
            // Muat ulang mempertahankan isi layar; kerangka hanya untuk muat pertama.
            if (!force && mutable.value.status !is LeaderboardStatus.Loaded) mutable.value = mutable.value.copy(status = LeaderboardStatus.Loading)
            val status = try {
                val page = repository.load(category)
                if (!page.fromCache) fresh[category] = page.entries to SystemClock.elapsedRealtime()
                LeaderboardStatus.Loaded(page.entries, if (page.fromCache) "Menampilkan data tersimpan (mode offline)." else null)
            } catch (e: ApiException) {
                when {
                    e.statusCode == 401 || e.code == "SESSION_EXPIRED" -> LeaderboardStatus.SignedOut
                    e.statusCode == 0 || e.statusCode == 504 -> LeaderboardStatus.Offline
                    else -> LeaderboardStatus.Failed("Gagal memuat papan peringkat. Periksa sinyal lalu coba lagi.")
                }
            }
            if (mutable.value.category == category) mutable.value = mutable.value.copy(status = status)
            if (force && mutable.value.reloading == category) mutable.value = mutable.value.copy(reloading = null)
        }
    }

    /** Pendakian yang belum tersinkron belum dihitung server; Flutter menawarkan sinkron dari sini. */
    fun syncNow() {
        if (mutable.value.syncing) return
        mutable.value = mutable.value.copy(syncing = true, syncFailed = false)
        viewModelScope.launch {
            val result = syncer.flushPending()
            mutable.value = mutable.value.copy(syncing = false, syncFailed = result != FlushResult.Done)
            refreshPending()
            if (result == FlushResult.Done) {
                fresh.clear()
                load(force = true)
            }
        }
    }

    private suspend fun refreshPending() {
        mutable.value = mutable.value.copy(pendingSync = tracking.pendingSyncSessions().size)
    }

    private companion object {
        const val STALE_MS = 20 * 60 * 1000L
    }
}

internal fun leaderboardMetric(entry: LeaderboardEntryDto, category: LeaderboardCategory): String = when (category) {
    LeaderboardCategory.Mountains -> "${entry.mountainsCount} gunung"
    LeaderboardCategory.Distance -> formatProfileDistance(entry.totalDistanceM)
    LeaderboardCategory.Elevation -> "${entry.maxElevationM.roundToInt()} mdpl"
}

/** Isi tab Leaderboard. Pemanggil memasang `LifecycleResumeEffect` yang memanggil `viewModel.load(force = false)`. */
internal fun LazyListScope.leaderboardItems(
    state: LeaderboardUiState,
    viewModel: LeaderboardViewModel,
    access: PlusAccess,
    onSignIn: () -> Unit,
    onOpenPaywall: () -> Unit,
    onUpgrade: () -> Unit,
    onOpenProfile: (String) -> Unit,
    onOpenSettings: () -> Unit,
) {
    val retry = { viewModel.load(force = true) }
    if (state.pendingSync > 0) {
        item(key = "lb_pending") {
            NoticeRow(
                R.drawable.ic_lucide_cloud,
                "${state.pendingSync} pendakian offline menunggu sinkronisasi",
                "Coba lagi",
                viewModel::syncNow,
                error = "Belum tersinkron. Periksa sinyal lalu coba lagi.".takeIf { state.syncFailed },
                busy = state.syncing,
            )
        }
    }
    item(key = "lb_categories") {
        Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min).selectableGroup(), Arrangement.spacedBy(6.dp)) {
            LeaderboardCategory.entries.forEach { CategoryTile(it.label, it == state.category, Modifier.weight(1f)) { viewModel.select(it) } }
        }
    }
    item(key = "lb_join") {
        when {
            viewModel.canJoin -> if (viewModel.hiddenByPrivacy) {
                Spacer(Modifier.height(10.dp))
                NoticeRow(R.drawable.ic_lucide_lock, "Kamu belum tampil di peringkat karena statistikmu tidak untuk semua orang.", "Buka Pengaturan", onOpenSettings, quiet = true)
            }
            access.isGrace -> PlusGraceWarningCard(access, onOpenPaywall, Modifier.padding(top = 10.dp))
            else -> UpgradeNote(
                "Kamu dapat melihat papan peringkat. Tingkatkan langganan untuk ikut masuk peringkat pendaki.",
                onUpgrade,
                Modifier.padding(top = 10.dp),
                radius = 16.dp,
                vertical = 10.dp,
            )
        }
        Spacer(Modifier.height(14.dp))
    }
    when (val s = state.status) {
        LeaderboardStatus.Loading -> item(key = "lb_loading") {
            HiqeoSkeleton(spacing = 8.dp) {
                SkeletonBlock(Modifier.fillMaxWidth().height(64.dp), 20.dp)
                repeat(5) { SkeletonRow(38.dp, Modifier.padding(horizontal = 14.dp, vertical = 12.dp)) }
            }
        }
        LeaderboardStatus.SignedOut -> item(key = "lb_state") {
            HiqeoStateView(R.drawable.ic_lucide_log_in, "Masuk akun diperlukan", "Masuk dengan akunmu untuk melihat dan memperbarui papan peringkat.", actionLabel = "Masuk", onAction = onSignIn)
        }
        LeaderboardStatus.Offline -> item(key = "lb_state") {
            HiqeoStateView(R.drawable.ic_lucide_wifi_off, "Papan peringkat belum bisa dimuat", "Papan peringkat hanya tersedia saat online.", actionLabel = "Coba lagi", onAction = retry, isError = true)
        }
        is LeaderboardStatus.Failed -> item(key = "lb_state") {
            HiqeoStateView(R.drawable.ic_lucide_cloud, "Gagal memuat papan peringkat", s.message, actionLabel = "Coba lagi", onAction = retry, isError = true)
        }
        is LeaderboardStatus.Loaded -> {
            s.notice?.let { item(key = "lb_notice") { NoticeRow(R.drawable.ic_lucide_database, it, "Muat ulang", retry, quiet = true) } }
            if (s.entries.isEmpty()) {
                item(key = "lb_empty") {
                    HiqeoStateView(R.drawable.ic_lucide_trophy, "Belum ada data peringkat", "Belum ada data peringkat. Selesaikan pendakian pertamamu untuk masuk papan peringkat!")
                }
            }
            itemsIndexed(s.entries, key = { _, it -> it.userId }) { i, entry ->
                val metric = leaderboardMetric(entry, state.category)
                val isMe = entry.userId == viewModel.myId
                val open = { onOpenProfile(entry.userId) }
                if (i == 0 && entry.rank == 1) TopEntryCard(entry, metric, isMe, open) else EntryRow(entry, metric, isMe, open)
            }
        }
    }
}

/** Baris pemberitahuan tanpa bingkai: sinkronisasi tertunda, atau data tersimpan ([quiet]). */
@Composable
private fun NoticeRow(@DrawableRes icon: Int, text: String, action: String, onAction: () -> Unit, error: String? = null, busy: Boolean = false, quiet: Boolean = false) {
    val c = LocalHiqeoColors.current
    TelemetrySurface(Modifier.padding(bottom = 10.dp).fillMaxWidth(), padding = PaddingValues(horizontal = 12.dp, vertical = 6.dp), radius = 16.dp) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(painterResource(icon), contentDescription = null, Modifier.size(if (quiet) 16.dp else 18.dp), tint = if (quiet) c.textSecondary else c.primary)
            Spacer(Modifier.width(8.dp))
            Column(Modifier.weight(1f).semantics { liveRegion = LiveRegionMode.Polite }) {
                Text(text, style = if (quiet) hiqeoText(12.0, FontWeight.Medium) else hiqeoText(12.5, FontWeight.SemiBold), color = if (quiet) c.textSecondary else c.textPrimary)
                if (error != null) Text(error, Modifier.padding(top = 2.dp), style = hiqeoText(11.0, FontWeight.Medium), color = c.warningText, maxLines = 2, overflow = TextOverflow.Ellipsis)
            }
            Spacer(Modifier.width(6.dp))
            if (busy) {
                Box(Modifier.size(44.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(Modifier.size(14.dp), color = c.primary, strokeWidth = 2.dp) }
            } else {
                HiqeoTextButton(action, onAction, color = c.primary, contentPadding = PaddingValues(horizontal = if (quiet) 8.dp else 10.dp), style = hiqeoText(if (quiet) 12.0 else 12.5, FontWeight.Bold))
            }
        }
    }
}

@Composable
private fun CategoryTile(label: String, selected: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    val shape = RoundedCornerShape(16.dp)
    Box(
        modifier
            .fillMaxHeight()
            .heightIn(min = 54.dp)
            .clip(shape)
            .background(if (selected) c.primary else c.surface)
            .selectable(selected, role = Role.Tab) {
                haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                onClick()
            }
            .insetBorder(1.dp, if (selected) c.primary else c.hairline, shape)
            .padding(horizontal = 8.dp, vertical = 10.dp),
        contentAlignment = Alignment.Center,
    ) { ScaleDownText(label, hiqeoText(11.5, FontWeight.Bold), if (selected) c.onPrimary else c.textPrimary) }
}

/** Peringkat #1 di kartu mesh `leaderboardCrown`. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun TopEntryCard(entry: LeaderboardEntryDto, metric: String, isMe: Boolean, onOpen: () -> Unit) {
    GradientCard(
        MeshPalette.LeaderboardCrown,
        Modifier.padding(bottom = 8.dp).fillMaxWidth(),
        onClick = onOpen,
        onClickLabel = "Buka profil",
        radius = 20.dp,
        padding = PaddingValues(horizontal = 14.dp, vertical = 13.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Row(Modifier.meshChip(RoundedCornerShape(10.dp), 8.dp, 5.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(painterResource(R.drawable.ic_lucide_crown), contentDescription = "Peringkat", Modifier.size(13.dp), tint = MeshInk.primary)
                Spacer(Modifier.width(4.dp))
                Text("#1", style = hiqeoText(13.0, FontWeight.ExtraBold), color = MeshInk.primary)
            }
            Spacer(Modifier.width(8.dp))
            Avatar(entry.avatarUrl, entry.displayName, 38.dp, plusRim = entry.hasPlusRim, planId = entry.plusPlanId, fill = MeshInk.chipFill, ink = MeshInk.primary)
            Spacer(Modifier.width(8.dp))
            // Nama dan metrik berbagi ruang sama besar, seperti `Expanded` + `Flexible` Flutter.
            FlowRow(Modifier.weight(1f), Arrangement.spacedBy(5.dp), Arrangement.spacedBy(3.dp), Alignment.CenterVertically) {
                Text(entry.displayName, style = hiqeoText(14.5, FontWeight.ExtraBold), color = MeshInk.primary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (entry.isOfficial) OfficialBadge(size = 15.dp)
                if (isMe) Text("Kamu", Modifier.meshChip(CircleShape, 6.dp, 2.dp), style = hiqeoText(11.0, FontWeight.Bold), color = MeshInk.primary)
            }
            Spacer(Modifier.width(8.dp))
            Text(
                metric,
                Modifier.weight(1f, fill = false).meshChip(RoundedCornerShape(12.dp), 9.dp, 6.dp),
                style = hiqeoText(13.5, FontWeight.ExtraBold).tabular(),
                color = MeshInk.primary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

private fun Modifier.meshChip(shape: Shape, horizontal: Dp, vertical: Dp) =
    background(MeshInk.chipFill, shape).insetBorder(1.dp, MeshInk.chipBorder, shape).padding(horizontal = horizontal, vertical = vertical)

@Composable
private fun EntryRow(entry: LeaderboardEntryDto, metric: String, isMe: Boolean, onOpen: () -> Unit) {
    val c = LocalHiqeoColors.current
    val shape = RoundedCornerShape(20.dp)
    TelemetrySurface(
        Modifier.padding(bottom = 8.dp).fillMaxWidth().then(if (isMe) Modifier.background(c.primary.copy(alpha = 0.10f), shape).border(1.dp, c.primary, shape) else Modifier),
        onClick = onOpen,
        onClickLabel = "Buka profil",
        padding = PaddingValues(horizontal = 14.dp, vertical = 12.dp),
        radius = 20.dp,
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("#${entry.rank}", Modifier.widthIn(min = 28.dp), style = hiqeoText(15.0, FontWeight.ExtraBold).tabular(), color = if (entry.rank <= 3) c.primary else c.textSecondary)
            Spacer(Modifier.width(8.dp))
            Avatar(entry.avatarUrl, entry.displayName, 38.dp, plusRim = entry.hasPlusRim, planId = entry.plusPlanId, fill = c.hairline)
            Spacer(Modifier.width(10.dp))
            Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically) {
                Text(entry.displayName, Modifier.weight(1f, fill = false), style = hiqeoText(14.5, FontWeight.Bold), color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (entry.isOfficial) OfficialBadge(Modifier.padding(start = 4.dp), size = 15.dp)
            }
            Spacer(Modifier.width(8.dp))
            Text(metric, Modifier.weight(1f, fill = false), style = hiqeoText(14.0, FontWeight.Bold).tabular(), color = c.primary, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}
