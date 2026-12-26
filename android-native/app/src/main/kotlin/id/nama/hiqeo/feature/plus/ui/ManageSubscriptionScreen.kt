package id.nama.hiqeo.feature.plus.ui

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.BuildConfig
import id.nama.hiqeo.R
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.dto.ProfileDto
import id.nama.hiqeo.core.plus.PlusAccess
import id.nama.hiqeo.core.plus.PlusAccessState
import id.nama.hiqeo.core.plus.PlusRepository
import id.nama.hiqeo.core.plus.isActivePlus
import id.nama.hiqeo.data.AccountPrefs
import id.nama.hiqeo.feature.auth.AuthRepository
import id.nama.hiqeo.feature.auth.plusStatusTitle
import id.nama.hiqeo.feature.plus.domain.SubscriptionEntry
import id.nama.hiqeo.feature.plus.domain.SubscriptionStatus
import id.nama.hiqeo.feature.plus.domain.daysLeft
import id.nama.hiqeo.feature.plus.domain.instantOrNull
import id.nama.hiqeo.feature.plus.domain.subscriptionEntries
import id.nama.hiqeo.feature.profile.ui.backupStatus
import id.nama.hiqeo.ui.components.DotMatrixText
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoLoadingRow
import id.nama.hiqeo.ui.components.LocalHiqeoSnackbar
import id.nama.hiqeo.ui.components.MenuRow
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.insetBorder
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.emerald
import java.time.Instant
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

internal sealed interface HistoryState {
    data object Loading : HistoryState

    data object Failed : HistoryState

    data class Loaded(val entries: List<SubscriptionEntry>) : HistoryState
}

@HiltViewModel
class ManageSubscriptionViewModel @Inject constructor(
    private val plus: PlusRepository,
    private val auth: AuthRepository,
    private val accountPrefs: AccountPrefs,
) : ViewModel() {
    val access: StateFlow<PlusAccess> = plus.access
    val user: StateFlow<ProfileDto?> = auth.session.map { it?.user }.stateIn(viewModelScope, SharingStarted.Eagerly, auth.session.value?.user)
    private val mutableHistory = MutableStateFlow<HistoryState>(HistoryState.Loading)
    internal val history: StateFlow<HistoryState> = mutableHistory.asStateFlow()
    private val mutableLastBackup = MutableStateFlow<Instant?>(null)
    val lastBackup: StateFlow<Instant?> = mutableLastBackup.asStateFlow()

    /** Dipanggil setiap layar kembali ke depan: paket bisa berubah di Play Store atau panel admin, cadangan di Pengaturan. */
    fun refresh() {
        viewModelScope.launch { mutableLastBackup.value = auth.session.value?.user?.id?.let { accountPrefs.lastBackupAt(it) } }
        viewModelScope.launch {
            if (auth.session.value != null) {
                try {
                    auth.refreshProfile()
                } catch (_: ApiException) {
                    // Offline: status dihitung dari profil tersimpan.
                }
            }
            plus.refresh()
        }
        loadHistory()
    }

    fun loadHistory() {
        if (mutableHistory.value !is HistoryState.Loaded) mutableHistory.value = HistoryState.Loading
        viewModelScope.launch {
            mutableHistory.value = try {
                HistoryState.Loaded(subscriptionEntries(plus.subscriptionHistory(), Instant.now()))
            } catch (_: ApiException) {
                mutableHistory.value as? HistoryState.Loaded ?: HistoryState.Failed
            }
        }
    }
}

/** Isi kartu status. [days] null bila tidak ada hitungan hari (gratis, seumur hidup, berakhir). */
internal data class SubscriptionHero(val palette: MeshPalette, val status: String, val title: String, val days: Int?, val daysLabel: String, val detail: String)

/**
 * [profileExpiresAt]: akun yang paketnya sudah dicabut kehilangan tanggal di [PlusAccess], jadi dibaca dari profil.
 * [startedAt] juga dari profil, karena `PlusAccess.issuedAt` bukan tanggal mulai.
 */
internal fun subscriptionHero(access: PlusAccess, startedAt: Instant?, profileExpiresAt: Instant?, now: Instant): SubscriptionHero {
    val planTitle = planKind(access.planId)?.title ?: "Hiqeo Plus"
    val since = startedAt?.let { "Mulai ${formatPlusDate(it)}. " }.orEmpty()
    return when (access.state) {
        PlusAccessState.Free -> SubscriptionHero(MeshPalette.SubFreeSlate, "Gratis", "Paket Gratis", null, "", "Rekam aktivitas, SOS, dan panduan darurat tetap gratis selamanya.")
        PlusAccessState.Active -> {
            val until = access.expiresAt
            if (access.lifetime || until == null) {
                SubscriptionHero(MeshPalette.SubActiveEmerald, "Aktif", plusStatusTitle(access), null, "", "${since}Berlaku seumur hidup.")
            } else {
                SubscriptionHero(MeshPalette.SubActiveEmerald, "Aktif", planTitle, daysLeft(until, now), "hari lagi", "${since}Berlaku sampai ${formatPlusDate(until)}.")
            }
        }
        PlusAccessState.Grace -> SubscriptionHero(
            MeshPalette.SubGraceOchre,
            "Masa tenggang",
            planTitle,
            access.graceEndsAt?.let { daysLeft(it, now) },
            "hari sebelum terkunci",
            access.expiresAt?.let { "Masa aktif berakhir ${formatPlusDate(it)}." }.orEmpty(),
        )
        PlusAccessState.Expired -> SubscriptionHero(
            MeshPalette.SubExpiredPlum,
            "Berakhir",
            planTitle,
            null,
            "",
            (access.expiresAt ?: profileExpiresAt)?.takeIf { !it.isAfter(now) }?.let { "Berakhir ${formatPlusDate(it)}." } ?: "Masa aktifnya sudah berakhir.",
        )
    }
}

/** False bila tidak ada aplikasi yang bisa membukanya; tautannya sudah disalin. */
private fun openStoreSubscriptions(context: Context): Boolean {
    val url = "https://play.google.com/store/account/subscriptions?package=${BuildConfig.APPLICATION_ID}"
    return try {
        context.startActivity(Intent(Intent.ACTION_VIEW, url.toUri()))
        true
    } catch (_: ActivityNotFoundException) {
        context.getSystemService(ClipboardManager::class.java)?.setPrimaryClip(ClipData.newPlainText("Langganan Hiqeo Plus", url))
        false
    }
}

/** Port `ManageSubscriptionPage` tanpa kartu Perangkat dan ekspor GPX (K13). */
@Composable
fun ManageSubscriptionScreen(
    onBack: () -> Unit,
    onOpenPlans: () -> Unit,
    onVerifyStudent: () -> Unit,
    onOpenBackup: () -> Unit,
    viewModel: ManageSubscriptionViewModel = hiltViewModel(),
) {
    val access by viewModel.access.collectAsStateWithLifecycle()
    val user by viewModel.user.collectAsStateWithLifecycle()
    val history by viewModel.history.collectAsStateWithLifecycle()
    val lastBackup by viewModel.lastBackup.collectAsStateWithLifecycle()
    LifecycleResumeEffect(Unit) {
        viewModel.refresh()
        onPauseOrDispose {}
    }
    ManageSubscriptionContent(access, user, history, lastBackup, onBack, onOpenPlans, onVerifyStudent, onOpenBackup, viewModel::loadHistory)
}

@Composable
internal fun ManageSubscriptionContent(
    access: PlusAccess,
    user: ProfileDto?,
    history: HistoryState,
    lastBackup: Instant?,
    onBack: () -> Unit,
    onOpenPlans: () -> Unit,
    onVerifyStudent: () -> Unit,
    onOpenBackup: () -> Unit,
    onRetryHistory: () -> Unit,
) {
    val context = LocalContext.current
    val snackbar = LocalHiqeoSnackbar.current
    val scope = rememberCoroutineScope()
    val managedByStore = access.hasPlus && !access.lifetime
    val bottomBar: @Composable () -> Unit = {
        if (managedByStore) {
            HiqeoButton("Kelola di Google Play", {
                if (!openStoreSubscriptions(context)) scope.launch { snackbar.showSnackbar("Google Play tidak bisa dibuka. Tautan langganan sudah disalin.") }
            })
        } else {
            HiqeoButton("Lihat paket", onOpenPlans)
        }
    }
    PlusPage("Kelola Langganan", onBack, bottomBar = bottomBar.takeUnless { access.lifetime || access.state == PlusAccessState.Expired }) {
        StatusHero(subscriptionHero(access, instantOrNull(user?.plusStartedAt), instantOrNull(user?.plusExpiresAt), Instant.now()))
        if (access.isGrace || access.state == PlusAccessState.Expired) {
            Spacer(Modifier.height(HiqeoSpacing.lg))
            PlusGraceWarningCard(access, onOpenPlans)
        }
        Spacer(Modifier.height(HiqeoSpacing.lg))
        if (access.hasPlus) MenuRow(R.drawable.ic_lucide_crown, "Keuntungan paket", onOpenPlans, subtitle = "Fitur yang terbuka di paketmu")
        MenuRow(
            R.drawable.ic_lucide_graduation_cap,
            "Verifikasi pelajar",
            onVerifyStudent,
            subtitle = if (user?.studentVerifiedAt != null) "Terverifikasi" else "Syarat untuk membeli Paket Pelajar",
        )
        if (user != null) {
            MenuRow(R.drawable.ic_lucide_cloud, "Cadangan cloud", onOpenBackup, subtitle = backupStatus(lastBackup, isActivePlus(user.isPlus, user.plusPlanId, user.plusExpiresAt)))
        }
        when (history) {
            HistoryState.Loading -> if (user != null) HiqeoLoadingRow("Memuat riwayat langganan…", Modifier.padding(top = HiqeoSpacing.lg))
            HistoryState.Failed -> PlusNotice(
                "Riwayat langganan belum bisa dimuat.",
                R.drawable.ic_lucide_wifi_off,
                Modifier.padding(top = HiqeoSpacing.lg),
                actionLabel = "Coba lagi",
                onAction = onRetryHistory,
            )
            is HistoryState.Loaded -> if (history.entries.isNotEmpty()) HistorySection(history.entries)
        }
        if (managedByStore) {
            PlusNotice(
                "Membatalkan langganan tidak menghapus riwayat, data, atau peta yang sudah diunduh.",
                R.drawable.ic_lucide_info,
                Modifier.padding(top = HiqeoSpacing.lg),
            )
        }
    }
}

@Composable
private fun StatusHero(hero: SubscriptionHero) {
    val type = MaterialTheme.typography
    val description = listOfNotNull(hero.title, hero.status, hero.days?.let { "$it ${hero.daysLabel}" }, hero.detail).joinToString(", ")
    PlusHeroCard(hero.palette, null, description, chip = {
        Box(Modifier.background(MeshInk.chipFill, CircleShape).insetBorder(1.dp, MeshInk.chipBorder, CircleShape).padding(horizontal = 11.dp, vertical = 5.dp)) {
            Text(hero.status, style = type.labelSmall, color = MeshInk.primary)
        }
    }) {
        Spacer(Modifier.height(16.dp))
        Text(hero.title, style = type.headlineSmall.copy(fontWeight = FontWeight.ExtraBold), color = MeshInk.primary)
        if (hero.days != null) {
            Spacer(Modifier.height(14.dp))
            Row {
                DotMatrixText(hero.days.toString(), Modifier.alignBy { it.measuredHeight }, dot = 3.3.dp, gap = 1.15.dp, letterSpacing = 3.dp, color = MeshInk.primary)
                Text(hero.daysLabel, Modifier.alignByBaseline().padding(start = 10.dp), style = type.titleSmall, color = MeshInk.secondary)
            }
        }
        Spacer(Modifier.height(10.dp))
        Text(hero.detail, style = type.bodyMedium, color = MeshInk.secondary)
    }
}

@Composable
private fun HistorySection(entries: List<SubscriptionEntry>) {
    val c = LocalHiqeoColors.current
    val type = MaterialTheme.typography
    OpenCanvasDivider(verticalSpacing = 20.dp)
    Text("Riwayat langganan", Modifier.semantics { heading() }, style = type.titleMedium, color = c.textPrimary)
    entries.forEach { entry ->
        Row(Modifier.fillMaxWidth().padding(top = 14.dp).semantics(mergeDescendants = true) {}, verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(entry.title ?: planKind(entry.planId)?.title ?: "Hiqeo Plus", style = type.titleSmall, color = c.textPrimary)
                val until = entry.expiresAt?.takeIf { entry.status != SubscriptionStatus.Lifetime }
                Text(
                    if (until == null) "Sejak ${formatPlusDate(entry.startedAt)}" else "${formatPlusDate(entry.startedAt)} – ${formatPlusDate(until)}",
                    Modifier.padding(top = 2.dp),
                    style = type.bodySmall,
                    color = c.textSecondary,
                )
            }
            Spacer(Modifier.width(12.dp))
            Text(
                entry.status.label,
                style = type.labelMedium.copy(fontWeight = FontWeight.Bold),
                color = when (entry.status) {
                    SubscriptionStatus.Active, SubscriptionStatus.Lifetime -> c.emerald
                    SubscriptionStatus.Grace -> c.warningText
                    SubscriptionStatus.Expired, SubscriptionStatus.Cancelled -> c.textSecondary
                },
            )
        }
    }
}
