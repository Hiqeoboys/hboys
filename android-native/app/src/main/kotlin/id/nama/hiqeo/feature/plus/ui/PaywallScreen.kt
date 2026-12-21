package id.nama.hiqeo.feature.plus.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.R
import id.nama.hiqeo.core.plus.PlusAccess
import id.nama.hiqeo.core.plus.PlusAccessState
import id.nama.hiqeo.core.plus.PlusDevTools
import id.nama.hiqeo.core.plus.PlusPlan
import id.nama.hiqeo.core.plus.PlusPlansResult
import id.nama.hiqeo.core.plus.PlusRepository
import id.nama.hiqeo.core.plus.SubscriptionRepository
import id.nama.hiqeo.core.plus.SubscriptionResult
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoButtonPair
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.tabular
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

@HiltViewModel
class PaywallViewModel @Inject constructor(
    private val plus: PlusRepository,
    private val subscriptions: SubscriptionRepository,
) : ViewModel() {
    val access: StateFlow<PlusAccess> = plus.access
    private val mutablePlans = MutableStateFlow<PlusPlansResult?>(null)
    val plans: StateFlow<PlusPlansResult?> = mutablePlans.asStateFlow()
    private val mutableBusy = MutableStateFlow(false)
    val busy: StateFlow<Boolean> = mutableBusy.asStateFlow()
    private val mutableMessage = MutableStateFlow<String?>(null)
    val message: StateFlow<String?> = mutableMessage.asStateFlow()

    /** False di build release: padanan release `PlusDevTools` tidak membawa seed. */
    val canIssueTestToken: Boolean = PlusDevTools.canIssueTestToken

    init {
        loadPlans()
        viewModelScope.launch { plus.refresh() }
    }

    fun loadPlans() {
        mutablePlans.value = null
        viewModelScope.launch { mutablePlans.value = plus.plans() }
    }

    fun purchase(plan: PlusPlan) = runBilling { subscriptions.purchase(plan.id) }

    fun restore() = runBilling { subscriptions.restore() }

    private fun runBilling(block: suspend () -> SubscriptionResult) {
        if (mutableBusy.value) return
        mutableBusy.value = true
        viewModelScope.launch {
            mutableMessage.value = when (val r = block()) {
                SubscriptionResult.Purchased -> "Hiqeo Plus aktif."
                SubscriptionResult.Cancelled -> null
                SubscriptionResult.NothingToRestore -> "Tidak ada paket Plus aktif di akun ini."
                is SubscriptionResult.Unavailable -> r.message
            }
            mutableBusy.value = false
        }
    }

    fun activateTestPlus() {
        viewModelScope.launch {
            val token = PlusDevTools.issueTestToken(plus.currentSubject(), TEST_PLAN, Instant.now(), Duration.ofDays(30)) ?: return@launch
            mutableMessage.value = if (plus.installToken(token)) {
                "Plus uji aktif 30 hari. Hanya membuka gerbang di HP ini; server tetap menolak fitur sosial."
            } else {
                "Token uji ditolak verifier."
            }
        }
    }

    fun clearTestPlus() {
        viewModelScope.launch {
            plus.clearToken()
            mutableMessage.value = "Token uji dihapus."
        }
    }

    private companion object {
        const val TEST_PLAN = "annual"
    }
}

private val DATE = DateTimeFormatter.ofPattern("d MMM yyyy", Locale.forLanguageTag("id-ID")).withZone(ZoneId.systemDefault())

internal fun plusStatusText(access: PlusAccess): String = when (access.state) {
    PlusAccessState.Free -> "Kamu memakai akun gratis: satu peta offline, tanpa leaderboard dan chat komunitas."
    PlusAccessState.Active ->
        if (access.lifetime) "Hiqeo Plus aktif seumur hidup." else "Hiqeo Plus aktif sampai ${access.expiresAt?.let(DATE::format)}."
    PlusAccessState.Grace ->
        "Masa aktif sudah berakhir. Peta offline tetap terbuka sampai ${access.graceEndsAt?.let(DATE::format)} (masa tenggang)."
    PlusAccessState.Expired -> "Hiqeo Plus sudah berakhir."
}

private val PLUS_FEATURES = listOf(
    "Peta offline tanpa batas gunung",
    "Cuaca Siap Naik per jam di jalur",
    "Cadangan cloud riwayat pendakian",
    "Peringkat dan fitur sosial penuh",
    "Cincin Plus di avatar",
)

/** Palet kartu paket seperti Flutter (`plusStarterAmber`, `plusStudentTeal`, `plusAnnualViolet`, `plusUltimaChampagne`). */
private fun paletteFor(planId: String): MeshPalette = when (planId) {
    "starter" -> MeshPalette.PlusStarterAmber
    "student_alam" -> MeshPalette.PlusStudentTeal
    "annual" -> MeshPalette.PlusAnnualViolet
    else -> MeshPalette.PlusUltimaChampagne
}

@Composable
fun PaywallScreen(onBack: () -> Unit, viewModel: PaywallViewModel = hiltViewModel()) {
    val colors = LocalHiqeoColors.current
    val access by viewModel.access.collectAsStateWithLifecycle()
    val plans by viewModel.plans.collectAsStateWithLifecycle()
    val busy by viewModel.busy.collectAsStateWithLifecycle()
    val message by viewModel.message.collectAsStateWithLifecycle()
    SnackbarEffect(message)
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar("Hiqeo Plus", onBack)
        Column(
            Modifier.verticalScroll(rememberScrollState()).hiqeoContentWidth().padding(start = 20.dp, end = 20.dp, bottom = HiqeoSpacing.xl),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
        ) {
            TelemetrySurface(Modifier.fillMaxWidth(), framed = true, radius = 22.dp) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(painterResource(R.drawable.ic_lucide_crown), contentDescription = null, Modifier.size(22.dp), tint = colors.primary)
                    Spacer(Modifier.width(HiqeoSpacing.md))
                    Text(plusStatusText(access), Modifier.weight(1f), style = MaterialTheme.typography.titleSmall)
                }
                Spacer(Modifier.height(HiqeoSpacing.md))
                PLUS_FEATURES.forEach { f ->
                    Row(Modifier.padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                        Icon(painterResource(R.drawable.ic_lucide_check), contentDescription = null, Modifier.size(16.dp), tint = colors.successText)
                        Spacer(Modifier.width(10.dp))
                        Text(f, style = MaterialTheme.typography.bodyMedium)
                    }
                }
            }
            val result = plans
            when {
                result == null -> HiqeoSkeleton(rows = 2, rowHeight = 140.dp)
                result.unavailable -> HiqeoStateView(
                    R.drawable.ic_lucide_wifi_off,
                    "Harga belum termuat",
                    "Daftar harga belum bisa dimuat. Periksa koneksi lalu coba lagi.",
                    actionLabel = "Coba lagi",
                    onAction = viewModel::loadPlans,
                    isError = true,
                )
                result.fromCache -> Text("Harga dari data tersimpan; bisa berbeda saat online.", style = MaterialTheme.typography.bodySmall, color = colors.textSecondary)
            }
            result?.plans?.forEach { plan ->
                GradientCard(paletteFor(plan.id), Modifier.fillMaxWidth(), radius = 26.dp) {
                    Text(plan.title, style = MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.ExtraBold), color = MeshInk.primary)
                    Spacer(Modifier.height(4.dp))
                    Text(
                        "${plan.priceLabel} ${if (plan.priceIdr != null) plan.periodLabel else ""}".trim(),
                        style = MaterialTheme.typography.titleSmall.tabular(),
                        color = MeshInk.secondary,
                    )
                    Spacer(Modifier.height(14.dp))
                    HiqeoButton("Pilih paket", { viewModel.purchase(plan) }, variant = HiqeoButtonVariant.Inverse, enabled = plan.priceIdr != null, loading = busy)
                }
            }
            HiqeoButton("Pulihkan pembelian", viewModel::restore, variant = HiqeoButtonVariant.Secondary, enabled = !busy)
            if (viewModel.canIssueTestToken) {
                TelemetrySurface(Modifier.fillMaxWidth(), framed = true, radius = 22.dp) {
                    Text("Debug", Modifier.semantics { heading() }, style = MaterialTheme.typography.titleMedium)
                    Spacer(Modifier.height(HiqeoSpacing.sm))
                    HiqeoButtonPair("Hapus token uji", viewModel::clearTestPlus, "Aktifkan Plus uji", viewModel::activateTestPlus)
                }
            }
        }
    }
}
