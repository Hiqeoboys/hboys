package id.nama.hiqeo.feature.plus.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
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
import androidx.compose.ui.Modifier
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.core.plus.PlusAccess
import id.nama.hiqeo.core.plus.PlusAccessState
import id.nama.hiqeo.core.plus.PlusDevTools
import id.nama.hiqeo.core.plus.PlusPlan
import id.nama.hiqeo.core.plus.PlusPlansResult
import id.nama.hiqeo.core.plus.PlusRepository
import id.nama.hiqeo.core.plus.SubscriptionRepository
import id.nama.hiqeo.core.plus.SubscriptionResult
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.glass.GlassSurface
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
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

@Composable
fun PaywallScreen(onBack: () -> Unit, viewModel: PaywallViewModel = hiltViewModel()) {
    val colors = LocalHiqeoColors.current
    val access by viewModel.access.collectAsStateWithLifecycle()
    val plans by viewModel.plans.collectAsStateWithLifecycle()
    val busy by viewModel.busy.collectAsStateWithLifecycle()
    val message by viewModel.message.collectAsStateWithLifecycle()
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar("Hiqeo Plus", onBack)
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(HiqeoSpacing.lg),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
        ) {
            GlassSurface(Modifier.fillMaxWidth()) {
                Text(plusStatusText(access), Modifier.padding(HiqeoSpacing.lg))
            }
            message?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = colors.textSecondary) }
            val result = plans
            when {
                result == null -> CircularProgressIndicator()
                result.unavailable -> {
                    Text(
                        "Daftar harga belum bisa dimuat. Periksa koneksi lalu coba lagi.",
                        style = MaterialTheme.typography.bodySmall,
                        color = colors.warningText,
                    )
                    OutlinedButton(onClick = viewModel::loadPlans, modifier = Modifier.fillMaxWidth()) { Text("Coba lagi") }
                }
                result.fromCache -> Text("Harga dari data tersimpan; bisa berbeda saat online.", style = MaterialTheme.typography.bodySmall, color = colors.textSecondary)
            }
            result?.plans?.forEach { plan ->
                GlassSurface(Modifier.fillMaxWidth()) {
                    Column(Modifier.padding(HiqeoSpacing.lg), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
                        Text(plan.title, style = MaterialTheme.typography.titleMedium)
                        Text("${plan.priceLabel} ${if (plan.priceIdr != null) plan.periodLabel else ""}".trim(), color = colors.textSecondary)
                        Button(
                            onClick = { viewModel.purchase(plan) },
                            enabled = !busy && plan.priceIdr != null,
                            modifier = Modifier.fillMaxWidth(),
                        ) { Text("Pilih paket") }
                    }
                }
            }
            TextButton(onClick = viewModel::restore, enabled = !busy) { Text("Pulihkan pembelian") }
            if (viewModel.canIssueTestToken) {
                GlassSurface(Modifier.fillMaxWidth()) {
                    Column(Modifier.padding(HiqeoSpacing.lg), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
                        Text("Debug", style = MaterialTheme.typography.titleMedium)
                        OutlinedButton(onClick = viewModel::activateTestPlus, modifier = Modifier.fillMaxWidth()) { Text("Aktifkan Plus uji") }
                        TextButton(onClick = viewModel::clearTestPlus) { Text("Hapus token uji") }
                    }
                }
            }
        }
    }
}
