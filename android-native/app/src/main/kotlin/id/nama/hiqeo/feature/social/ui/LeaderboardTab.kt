package id.nama.hiqeo.feature.social.ui

import android.os.SystemClock
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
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
import id.nama.hiqeo.ui.glass.GlassSurface
import id.nama.hiqeo.ui.nav.NavBarReservedHeight
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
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

@Composable
fun LeaderboardTab(
    onSignIn: () -> Unit,
    onOpenPaywall: () -> Unit,
    onOpenProfile: (String) -> Unit,
    viewModel: LeaderboardViewModel = hiltViewModel(),
) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val colors = LocalHiqeoColors.current
    LifecycleResumeEffect(Unit) {
        viewModel.load(force = false)
        onPauseOrDispose {}
    }
    LazyColumn(
        contentPadding = PaddingValues(start = HiqeoSpacing.lg, end = HiqeoSpacing.lg, top = HiqeoSpacing.md, bottom = NavBarReservedHeight),
        verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm),
    ) {
        item {
            Row(horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
                LeaderboardCategory.entries.forEach { c ->
                    FilterChip(selected = state.category == c, onClick = { viewModel.select(c) }, label = { Text(c.label) })
                }
            }
        }
        item { Text("Peringkat tahun ini", style = MaterialTheme.typography.bodySmall, color = colors.textSecondary) }
        when (val s = state.status) {
            LeaderboardStatus.Loading -> item { CircularProgressIndicator(Modifier.padding(HiqeoSpacing.lg)) }
            LeaderboardStatus.SignedOut -> item {
                Message("Masuk akun diperlukan", "Masuk dengan akunmu untuk melihat dan memperbarui papan peringkat.", "Masuk", primary = true, onAction = onSignIn)
            }
            LeaderboardStatus.Offline -> item {
                Message("Papan peringkat belum bisa dimuat", "Papan peringkat hanya tersedia saat online.", "Coba lagi") { viewModel.load(force = true) }
            }
            is LeaderboardStatus.Failed -> item { Message("Gagal memuat papan peringkat", s.message, "Coba lagi") { viewModel.load(force = true) } }
            is LeaderboardStatus.Loaded -> {
                if (state.pendingSync > 0) {
                    item {
                        GlassSurface(Modifier.fillMaxWidth()) {
                            Column(Modifier.padding(HiqeoSpacing.md), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.xs)) {
                                Text("${state.pendingSync} pendakian belum tersinkron, jadi belum dihitung di peringkat.", style = MaterialTheme.typography.bodySmall)
                                TextButton(onClick = viewModel::syncNow, enabled = !state.syncing) { Text(if (state.syncing) "Menyinkronkan…" else "Sinkronkan sekarang") }
                            }
                        }
                    }
                }
                if (!viewModel.canJoin) {
                    item {
                        GlassSurface(Modifier.fillMaxWidth().clickable(role = Role.Button, onClick = onOpenPaywall)) {
                            Text(
                                "Kamu dapat melihat papan peringkat. Tingkatkan langganan untuk ikut masuk peringkat pendaki.",
                                Modifier.padding(HiqeoSpacing.md),
                                style = MaterialTheme.typography.bodySmall,
                            )
                        }
                    }
                } else if (viewModel.hiddenByPrivacy) {
                    item {
                        Text(
                            "Kamu belum tampil di peringkat karena statistikmu tidak untuk semua orang. Ubah di Pengaturan.",
                            style = MaterialTheme.typography.bodySmall,
                            color = colors.textSecondary,
                        )
                    }
                }
                s.notice?.let { item { Text(it, style = MaterialTheme.typography.bodySmall, color = colors.textSecondary) } }
                if (s.entries.isEmpty()) {
                    item {
                        Text(
                            "Belum ada data peringkat. Selesaikan pendakian pertamamu untuk masuk papan peringkat!",
                            color = colors.textSecondary,
                        )
                    }
                }
                items(s.entries, key = { it.userId }) { entry ->
                    EntryRow(entry, leaderboardMetric(entry, state.category), isMe = entry.userId == viewModel.myId) { onOpenProfile(entry.userId) }
                }
            }
        }
    }
}

@Composable
private fun EntryRow(entry: LeaderboardEntryDto, metric: String, isMe: Boolean, onOpen: () -> Unit) {
    val colors = LocalHiqeoColors.current
    GlassSurface(Modifier.fillMaxWidth().clickable(role = Role.Button, onClickLabel = "Buka profil", onClick = onOpen)) {
        Row(
            Modifier.padding(HiqeoSpacing.md),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm),
        ) {
            Text("${entry.rank}", Modifier.widthIn(min = 28.dp), style = MaterialTheme.typography.titleMedium, textAlign = TextAlign.Center)
            Avatar(entry.avatarUrl, entry.displayName, 40.dp, plusRim = entry.hasPlusRim)
            Column(Modifier.weight(1f)) {
                Text(if (isMe) "${entry.displayName} (Kamu)" else entry.displayName, style = MaterialTheme.typography.bodyLarge)
                if (entry.username.isNotBlank()) Text("@${entry.username}", style = MaterialTheme.typography.bodySmall, color = colors.textSecondary)
            }
            Text(metric, style = MaterialTheme.typography.titleSmall)
        }
    }
}

@Composable
private fun Message(title: String, body: String, action: String, primary: Boolean = false, onAction: () -> Unit) {
    Column(Modifier.padding(vertical = HiqeoSpacing.lg), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
        Text(title, style = MaterialTheme.typography.titleMedium)
        Text(body, color = LocalHiqeoColors.current.textSecondary)
        if (primary) Button(onClick = onAction) { Text(action) } else OutlinedButton(onClick = onAction) { Text(action) }
    }
}
