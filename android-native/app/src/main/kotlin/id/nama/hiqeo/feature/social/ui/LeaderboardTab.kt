package id.nama.hiqeo.feature.social.ui

import android.os.SystemClock
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.R
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.dto.LeaderboardEntryDto
import id.nama.hiqeo.core.plus.hasFullPlusSocial
import id.nama.hiqeo.feature.profile.domain.formatProfileDistance
import id.nama.hiqeo.feature.social.data.LeaderboardCategory
import id.nama.hiqeo.feature.social.data.LeaderboardRepository
import id.nama.hiqeo.feature.tracking.data.RoomTrackingRepository
import id.nama.hiqeo.feature.tracking.sync.FlushResult
import id.nama.hiqeo.feature.tracking.sync.HikeSyncer
import id.nama.hiqeo.ui.components.Avatar
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.HiqeoChip
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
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
)

@HiltViewModel
class LeaderboardViewModel @Inject constructor(
    private val repository: LeaderboardRepository,
    private val tokenStore: TokenStore,
    private val tracking: RoomTrackingRepository,
    private val syncer: HikeSyncer,
) : ViewModel() {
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
        viewModelScope.launch {
            if (me == null) {
                mutable.value = mutable.value.copy(status = LeaderboardStatus.SignedOut)
                return@launch
            }
            refreshPending()
            val cached = fresh[category]
            if (!force && cached != null && SystemClock.elapsedRealtime() - cached.second < STALE_MS) {
                mutable.value = mutable.value.copy(status = LeaderboardStatus.Loaded(cached.first, null))
                return@launch
            }
            if (mutable.value.status !is LeaderboardStatus.Loaded) mutable.value = mutable.value.copy(status = LeaderboardStatus.Loading)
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
        }
    }

    /** Pendakian yang belum tersinkron belum dihitung server; Flutter menawarkan sinkron dari sini. */
    fun syncNow() {
        if (mutable.value.syncing) return
        mutable.value = mutable.value.copy(syncing = true)
        viewModelScope.launch {
            val result = syncer.flushPending()
            mutable.value = mutable.value.copy(syncing = false)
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

/**
 * Isi tab Peringkat di dalam daftar Sosial (satu gulir dengan header + pemilih). Pemanggil memasang
 * `LifecycleResumeEffect` yang memanggil `viewModel.load(force = false)`.
 */
internal fun LazyListScope.leaderboardItems(
    state: LeaderboardUiState,
    viewModel: LeaderboardViewModel,
    onSignIn: () -> Unit,
    onOpenPaywall: () -> Unit,
    onOpenProfile: (String) -> Unit,
) {
    item(key = "lb_categories") {
        LazyRow(horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
            items(LeaderboardCategory.entries) { c -> HiqeoChip(c.label, state.category == c, { viewModel.select(c) }) }
        }
    }
    item(key = "lb_caption") { Text("Peringkat tahun ini", style = MaterialTheme.typography.bodySmall, color = LocalHiqeoColors.current.textSecondary) }
    when (val s = state.status) {
        LeaderboardStatus.Loading -> item(key = "lb_loading") { HiqeoSkeleton(rows = 5, rowHeight = 60.dp) }
        LeaderboardStatus.SignedOut -> item(key = "lb_state") {
            HiqeoStateView(R.drawable.ic_lucide_trophy, "Masuk akun diperlukan", "Masuk dengan akunmu untuk melihat dan memperbarui papan peringkat.", actionLabel = "Masuk", onAction = onSignIn)
        }
        LeaderboardStatus.Offline -> item(key = "lb_state") {
            HiqeoStateView(R.drawable.ic_lucide_wifi_off, "Papan peringkat belum bisa dimuat", "Papan peringkat hanya tersedia saat online.", actionLabel = "Coba lagi", onAction = { viewModel.load(force = true) })
        }
        is LeaderboardStatus.Failed -> item(key = "lb_state") {
            HiqeoStateView(R.drawable.ic_lucide_circle_alert, "Gagal memuat papan peringkat", s.message, actionLabel = "Coba lagi", onAction = { viewModel.load(force = true) }, isError = true)
        }
        is LeaderboardStatus.Loaded -> {
            if (state.pendingSync > 0) {
                item(key = "lb_pending") {
                    TelemetrySurface(Modifier.fillMaxWidth(), framed = true, radius = 20.dp) {
                        Text("${state.pendingSync} pendakian belum tersinkron, jadi belum dihitung di peringkat.", style = MaterialTheme.typography.bodySmall)
                        Spacer(Modifier.height(HiqeoSpacing.md))
                        HiqeoButton("Sinkronkan sekarang", viewModel::syncNow, variant = HiqeoButtonVariant.Secondary, loading = state.syncing)
                    }
                }
            }
            if (!viewModel.canJoin) {
                item(key = "lb_join") {
                    TelemetrySurface(Modifier.fillMaxWidth(), framed = true, onClick = onOpenPaywall, onClickLabel = "Buka Hiqeo Plus", radius = 20.dp) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md)) {
                            Icon(painterResource(R.drawable.ic_lucide_crown), contentDescription = null, Modifier.size(22.dp), tint = LocalHiqeoColors.current.primary)
                            Text(
                                "Kamu dapat melihat papan peringkat. Tingkatkan langganan untuk ikut masuk peringkat pendaki.",
                                Modifier.weight(1f),
                                style = MaterialTheme.typography.bodySmall,
                            )
                        }
                    }
                }
            } else if (viewModel.hiddenByPrivacy) {
                item(key = "lb_hidden") {
                    Text(
                        "Kamu belum tampil di peringkat karena statistikmu tidak untuk semua orang. Ubah di Pengaturan.",
                        style = MaterialTheme.typography.bodySmall,
                        color = LocalHiqeoColors.current.textSecondary,
                    )
                }
            }
            s.notice?.let { item(key = "lb_notice") { Text(it, style = MaterialTheme.typography.bodySmall, color = LocalHiqeoColors.current.textSecondary) } }
            if (s.entries.isEmpty()) {
                item(key = "lb_empty") {
                    HiqeoStateView(R.drawable.ic_lucide_trophy, "Belum ada data peringkat", "Selesaikan pendakian pertamamu untuk masuk papan peringkat!")
                }
            }
            itemsIndexed(s.entries, key = { _, it -> it.userId }) { i, entry ->
                val metric = leaderboardMetric(entry, state.category)
                val isMe = entry.userId == viewModel.myId
                if (i == 0 && entry.rank == 1) {
                    TopEntryCard(entry, metric, isMe) { onOpenProfile(entry.userId) }
                } else {
                    if (i > 0) OpenCanvasDivider(verticalSpacing = 0.dp)
                    EntryRow(entry, metric, isMe) { onOpenProfile(entry.userId) }
                }
            }
        }
    }
}

/** Peringkat #1 di kartu mesh `leaderboardCrown`. */
@Composable
private fun TopEntryCard(entry: LeaderboardEntryDto, metric: String, isMe: Boolean, onOpen: () -> Unit) {
    GradientCard(MeshPalette.LeaderboardCrown, Modifier.fillMaxWidth(), onClick = onOpen, onClickLabel = "Buka profil", radius = 24.dp, padding = PaddingValues(16.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md)) {
            Avatar(entry.avatarUrl, entry.displayName, 52.dp, plusRim = entry.hasPlusRim)
            Column(Modifier.weight(1f)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(painterResource(R.drawable.ic_lucide_crown), contentDescription = "Peringkat 1", Modifier.size(16.dp), tint = MeshInk.primary)
                    Spacer(Modifier.width(6.dp))
                    Text("PERINGKAT 1", style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.ExtraBold, letterSpacing = 1.2.sp), color = MeshInk.secondary)
                }
                Text(if (isMe) "${entry.displayName} (Kamu)" else entry.displayName, style = MaterialTheme.typography.titleMedium, color = MeshInk.primary, maxLines = 2, overflow = TextOverflow.Ellipsis)
                if (entry.username.isNotBlank()) Text("@${entry.username}", style = MaterialTheme.typography.bodySmall, color = MeshInk.secondary)
            }
            Text(metric, style = MaterialTheme.typography.titleMedium.tabular(), color = MeshInk.primary)
        }
    }
}

@Composable
private fun EntryRow(entry: LeaderboardEntryDto, metric: String, isMe: Boolean, onOpen: () -> Unit) {
    val colors = LocalHiqeoColors.current
    TelemetrySurface(Modifier.fillMaxWidth(), onClick = onOpen, onClickLabel = "Buka profil", padding = PaddingValues(horizontal = 4.dp, vertical = 10.dp), radius = 18.dp) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
            Text("${entry.rank}", Modifier.widthIn(min = 28.dp), style = MaterialTheme.typography.titleMedium.tabular(), textAlign = TextAlign.Center, color = colors.textSecondary)
            Avatar(entry.avatarUrl, entry.displayName, 40.dp, plusRim = entry.hasPlusRim)
            Column(Modifier.weight(1f)) {
                Text(if (isMe) "${entry.displayName} (Kamu)" else entry.displayName, style = MaterialTheme.typography.bodyLarge, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (entry.username.isNotBlank()) Text("@${entry.username}", style = MaterialTheme.typography.bodySmall, color = colors.textSecondary)
            }
            Text(metric, style = MaterialTheme.typography.titleSmall.tabular())
        }
    }
}
