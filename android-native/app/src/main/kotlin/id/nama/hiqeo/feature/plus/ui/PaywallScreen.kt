package id.nama.hiqeo.feature.plus.ui

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.R
import id.nama.hiqeo.core.plus.ANNUAL_PLANS
import id.nama.hiqeo.core.plus.LIFETIME_PLANS
import id.nama.hiqeo.core.plus.PLUS_GRACE_DAYS
import id.nama.hiqeo.core.plus.PlusAccess
import id.nama.hiqeo.core.plus.PlusAccessState
import id.nama.hiqeo.core.plus.PlusDevTools
import id.nama.hiqeo.core.plus.PlusPlan
import id.nama.hiqeo.core.plus.PlusPlansResult
import id.nama.hiqeo.core.plus.PlusRepository
import id.nama.hiqeo.core.plus.SOCIAL_PLANS
import id.nama.hiqeo.core.plus.STUDENT_PLANS
import id.nama.hiqeo.core.plus.SubscriptionRepository
import id.nama.hiqeo.core.plus.SubscriptionResult
import id.nama.hiqeo.core.plus.normalizePlanId
import id.nama.hiqeo.feature.profile.ui.openPrivacyPolicy
import id.nama.hiqeo.feature.auth.AuthRepository
import id.nama.hiqeo.ui.components.DotMatrixText
import id.nama.hiqeo.ui.components.GlassSheetHost
import id.nama.hiqeo.ui.components.GlassSheetPanel
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoButtonPair
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.HiqeoDialog
import id.nama.hiqeo.ui.components.HiqeoTextButton
import id.nama.hiqeo.ui.components.LocalHiqeoSnackbar
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.ScaleDownText
import id.nama.hiqeo.ui.components.SheetHandle
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.insetBorder
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.HiqeoMotion
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.emerald
import java.time.Duration
import java.time.Instant
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

@HiltViewModel
class PaywallViewModel @Inject constructor(
    private val plus: PlusRepository,
    private val subscriptions: SubscriptionRepository,
    auth: AuthRepository,
) : ViewModel() {
    val access: StateFlow<PlusAccess> = plus.access
    val studentVerified: StateFlow<Boolean> = auth.session.map { it?.user?.studentVerifiedAt != null }.stateIn(viewModelScope, SharingStarted.Eagerly, false)
    private val mutablePlans = MutableStateFlow<PlusPlansResult?>(null)
    val plans: StateFlow<PlusPlansResult?> = mutablePlans.asStateFlow()
    private val mutableBusy = MutableStateFlow(false)
    val busy: StateFlow<Boolean> = mutableBusy.asStateFlow()
    private val mutableMessage = MutableStateFlow<String?>(null)
    val message: StateFlow<String?> = mutableMessage.asStateFlow()

    /** Pembelian dan pemulihan perlu akun supaya Plus menempel ke akun, bukan ke HP. */
    val signedIn: Boolean get() = plus.currentSubject() != PlusRepository.GUEST_SUBJECT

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

    fun messageShown() {
        mutableMessage.value = null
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

/** Kelompok paket: label tab, judul, dan palet kartu (`_shortPlanLabelById`, `_canonicalActivePlanTitle`, `_paletteForPlanId`). */
internal enum class PlanKind(val label: String, val title: String, val palette: MeshPalette, val tagline: String = "Akses penuh seluruh fitur Hiqeo Plus") {
    Starter("Starter", "Hiqeo Plus Starter", MeshPalette.PlusStarterAmber, "Pas untuk satu perjalanan akhir pekan"),
    // Bulanan hanya ada di konfigurasi backend, tidak di Flutter; memakai palet Tahunan.
    Monthly("Bulanan", "Hiqeo Plus Bulanan", MeshPalette.PlusAnnualViolet, "Semua fitur umum Hiqeo Plus selama sebulan"),
    Student("Pelajar", "Hiqeo Plus Pelajar", MeshPalette.PlusStudentTeal, "Akses penuh dengan tarif khusus pelajar"),
    Annual("Tahunan", "Hiqeo Plus Tahunan", MeshPalette.PlusAnnualViolet),
    Founding("Founding", "Founding Member", MeshPalette.PlusUltimaChampagne),
}

/** Null = ID baru dari server yang belum dikenal; kartunya memakai judul server. */
internal fun planKind(planId: String?): PlanKind? = when (normalizePlanId(planId)) {
    "starter", "trip_pass_3d" -> PlanKind.Starter
    "alam_monthly", "monthly" -> PlanKind.Monthly
    in STUDENT_PLANS -> PlanKind.Student
    in ANNUAL_PLANS -> PlanKind.Annual
    in LIFETIME_PLANS -> PlanKind.Founding
    else -> null
}

/** K8: server belum memeriksa status pelajar saat pembelian, jadi Paket Pelajar ditahan di sini. */
internal fun needsStudentProof(planId: String?, verified: Boolean): Boolean = !verified && planKind(planId) == PlanKind.Student

private val PlusPlan.shortLabel: String get() = planKind(id)?.label ?: title

private fun PlusPlan.durationLabel(): String = when {
    durationDays == null -> "Seumur Hidup"
    durationDays >= 360 -> "1 Tahun"
    else -> "$durationDays Hari"
}

/** `_splitPrice`: "Rp149.000" menjadi awalan, angka untuk DotMatrix, dan akhiran. Null bila tidak ada angka. */
internal fun splitPrice(raw: String): Triple<String, String, String>? =
    Regex("^([^0-9]*)([0-9][0-9.,:-]*)(.*)$").find(raw.trim())?.destructured?.let { (prefix, digits, suffix) -> Triple(prefix.trim(), digits, suffix.trim()) }

/** `_benefitsForPlan`; dua keuntungan sosial hanya untuk paket yang memang diterima server ([SOCIAL_PLANS]). */
internal fun planBenefits(planId: String?): List<Pair<String, String>> {
    val kind = planKind(planId)
    if (kind == PlanKind.Starter) {
        return listOf(
            "Durasi Hiqeo Plus 3 Hari" to "Akses langsung aktif selama 72 jam penuh",
            "Cuaca Rute Per Pos & Puncak" to "Prakiraan suhu, peluang hujan & peringatan angin per pos",
            "Estimasi & Itinerary" to "Kalkulasi waktu tempuh, air minum & kalori per pos",
            "Peta Offline & Impor Strava Tanpa Batas" to "Unduh banyak peta gunung dan impor riwayat Strava tanpa kuota (Gratis: 1 peta & 3x impor)",
        )
    }
    return listOfNotNull(
        when (kind) {
            PlanKind.Founding -> "Durasi Hiqeo Plus Seumur Hidup" to "Aktif selamanya tanpa batas pendakian"
            PlanKind.Monthly -> "Durasi Hiqeo Plus 30 Hari" to "Aktif penuh selama sebulan tanpa batas pendakian"
            else -> "Durasi Hiqeo Plus 1 Tahun" to "Aktif penuh selama 12 bulan tanpa batas pendakian"
        },
        "Peta Offline & Impor Strava Tanpa Batas" to "Simpan peta gunung sebanyaknya dan impor Strava bebas kuota (Gratis: 1 peta & 3x impor)",
        "Semua Fitur di Paket Starter" to "Cuaca rute per pos & estimasi itinerary lengkap",
        "Analitik Lanjutan" to "Pantau VAM, ACWR, beban turun & fatigue drift GAP",
        "Rekap Tahunan" to "Ringkasan pencapaian tahunan siap dibagikan",
    ) + if (normalizePlanId(planId) !in SOCIAL_PLANS) emptyList() else listOf(
        "Membangun & Berinteraksi di Komunitas" to "Buat komunitas pendaki dan berbagi info jalur",
        "Masuk ke Papan Leaderboard" to "Catat puncakmu dan tampil di peringkat global",
    )
}

private enum class InfoSheet(val title: String, vararg val body: String) {
    Terms(
        "Syarat layanan",
        "Merekam aktivitas, SOS, dan panduan darurat tidak membutuhkan langganan. Hiqeo Plus membuka fitur tambahan selama paketmu berlaku.",
        "Pembelian Hiqeo Plus mengikuti ketentuan aplikasi serta kebijakan Google Play, termasuk untuk pembatalan dan pengembalian dana.",
        "Setelah paket berakhir ada masa tenggang $PLUS_GRACE_DAYS hari untuk fitur umum. Sesudahnya fitur Plus terkunci kembali, tetapi riwayat dan peta yang sudah diunduh tetap ada di HP ini.",
        "Cuaca, estimasi waktu, dan petunjuk arah adalah alat bantu, bukan jaminan keselamatan. Ikuti arahan petugas dan kondisi di lapangan.",
    ),
    // Flutter menulis "terenkripsi"; bundel cadangan sebenarnya hanya gzip+base64, jadi kata itu tidak dibawa.
    Privacy(
        "Kebijakan privasi",
        "Data pendakian tersimpan di HP ini. Bila kamu masuk akun, ringkasan dan rute sesi yang selesai juga disinkronkan ke akunmu.",
        "Pelanggan Hiqeo Plus dapat mengaktifkan cadangan cloud otomatis agar riwayat tetap aman saat berganti perangkat.",
        "Koordinat SOS hanya dibagikan saat kamu mengirim SOS, ke kontak darurat dan pendaki terdekat (radius 5 km).",
        "Siapa yang boleh melihat statistikmu bisa diatur di Pengaturan.",
    ),
}

/**
 * Port `PaywallPage`. [requireFullSocial]: dibuka dari gerbang sosial, jadi Starter aktif tetap ditawari paket sosial.
 * [student]: dibuka setelah verifikasi pelajar, jadi Paket Pelajar langsung terpilih.
 */
@Composable
fun PaywallScreen(
    onBack: () -> Unit,
    onSignIn: () -> Unit,
    onManage: () -> Unit,
    onVerifyStudent: () -> Unit,
    requireFullSocial: Boolean = false,
    student: Boolean = false,
    viewModel: PaywallViewModel = hiltViewModel(),
) {
    val studentVerified by viewModel.studentVerified.collectAsStateWithLifecycle()
    val access by viewModel.access.collectAsStateWithLifecycle()
    val plans by viewModel.plans.collectAsStateWithLifecycle()
    val busy by viewModel.busy.collectAsStateWithLifecycle()
    val message by viewModel.message.collectAsStateWithLifecycle()
    var askSignIn by rememberSaveable { mutableStateOf(false) }
    SnackbarEffect(message, viewModel::messageShown)
    fun withAccount(action: () -> Unit) = if (viewModel.signedIn) action() else askSignIn = true
    PaywallContent(
        access, plans, busy, requireFullSocial, student, studentVerified, onBack,
        onManage = onManage,
        onVerifyStudent = onVerifyStudent,
        onPurchase = { withAccount { viewModel.purchase(it) } },
        onRestore = { withAccount(viewModel::restore) },
        onRetry = viewModel::loadPlans,
    ) {
        if (viewModel.canIssueTestToken) {
            Spacer(Modifier.height(HiqeoSpacing.lg))
            Text("Debug", Modifier.padding(bottom = HiqeoSpacing.sm).semantics { heading() }, style = MaterialTheme.typography.titleSmall, color = LocalHiqeoColors.current.textPrimary)
            HiqeoButtonPair("Hapus token uji", viewModel::clearTestPlus, "Aktifkan Plus uji", viewModel::activateTestPlus)
        }
    }
    if (askSignIn) {
        HiqeoDialog(
            "Masuk akun dulu",
            "Silakan masuk dengan Google atau Apple terlebih dahulu supaya langganan Hiqeo Plus terhubung aman ke akunmu.",
            confirmLabel = "Masuk sekarang",
            onConfirm = {
                askSignIn = false
                onSignIn()
            },
            onDismiss = { askSignIn = false },
            dismissLabel = "Nanti saja",
        )
    }
}

@Composable
internal fun PaywallContent(
    access: PlusAccess,
    result: PlusPlansResult?,
    busy: Boolean,
    requireFullSocial: Boolean,
    student: Boolean,
    studentVerified: Boolean,
    onBack: () -> Unit,
    onManage: () -> Unit,
    onVerifyStudent: () -> Unit,
    onPurchase: (PlusPlan) -> Unit,
    onRestore: () -> Unit,
    onRetry: () -> Unit,
    footer: @Composable () -> Unit = {},
) {
    var selectedId by rememberSaveable { mutableStateOf<String?>(null) }
    var info by rememberSaveable { mutableStateOf<InfoSheet?>(null) }
    val socialUpgrade = requireFullSocial && access.hasPlus && !access.hasFullSocialAccess
    val plans = result?.plans.orEmpty().filter { !socialUpgrade || normalizePlanId(it.id) in SOCIAL_PLANS }
    val selected = plans.firstOrNull { it.id == selectedId } ?: plans.firstOrNull { student && planKind(it.id) == PlanKind.Student } ?: plans.firstOrNull()
    val needsProof = needsStudentProof(selected?.id, studentVerified)
    val active = access.state == PlusAccessState.Active && !socialUpgrade
    GlassSheetHost(info?.let { sheet -> { InfoSheetPanel(sheet) { info = null } } }, info?.title.orEmpty(), { info = null }) {
        PlusPage("Hiqeo Plus", onBack, bottomBar = {
            when {
                active -> HiqeoButton("Kelola Langganan", onManage)
                needsProof -> HiqeoButton("Verifikasi Pelajar", onVerifyStudent)
                selected?.priceIdr == null -> HiqeoButton("Paket belum tersedia", {}, enabled = false)
                else -> HiqeoButton(if (busy) "Memproses..." else "Langganan Sekarang", { onPurchase(selected) }, enabled = !busy)
            }
        }) {
            if (active) {
                val kind = planKind(access.planId) ?: PlanKind.Annual
                SubscribedHero(access, kind)
                Spacer(Modifier.height(HiqeoSpacing.lg))
                BenefitsCard(kind.label, planBenefits(access.planId))
                Spacer(Modifier.height(HiqeoSpacing.lg))
            } else {
                if (!socialUpgrade && (access.isGrace || access.state == PlusAccessState.Expired)) {
                    PlusGraceWarningCard(access, {
                        when {
                            needsProof -> onVerifyStudent()
                            selected?.priceIdr != null -> onPurchase(selected)
                        }
                    })
                    Spacer(Modifier.height(HiqeoSpacing.lg))
                }
                if (result == null || result.unavailable || selected == null) {
                    PlansUnavailable(loading = result == null, onRetry)
                    Spacer(Modifier.height(HiqeoSpacing.lg))
                }
                if (selected != null) {
                    PlanTabs(plans, selected) { selectedId = it.id }
                    Spacer(Modifier.height(HiqeoSpacing.lg))
                    PriceCard(selected)
                    Spacer(Modifier.height(HiqeoSpacing.lg))
                    if (needsProof) {
                        PlusNotice("Paket ini untuk pelajar dan mahasiswa. Verifikasi dulu lewat email kampus atau foto kartu.", R.drawable.ic_lucide_graduation_cap)
                        Spacer(Modifier.height(HiqeoSpacing.lg))
                    }
                    BenefitsCard(selected.shortLabel, planBenefits(selected.id))
                    Spacer(Modifier.height(HiqeoSpacing.md))
                    PlusNotice("Paket Gratis: maksimal 1 peta offline tersimpan & 3x impor riwayat Strava. Hiqeo Plus membuka keduanya tanpa batas.", R.drawable.ic_lucide_map)
                    Spacer(Modifier.height(HiqeoSpacing.lg))
                }
                LegalLinks(!busy, onRestore, onManage, { info = InfoSheet.Terms }, { info = InfoSheet.Privacy })
                Spacer(Modifier.height(HiqeoSpacing.md))
            }
            PlusNotice("Status Plus tetap aktif tanpa sinyal sampai masa berlakumu berakhir.", R.drawable.ic_lucide_lock)
            footer()
        }
    }
}

/** Tab paket berbentuk pil; label mengecil bila sempit. */
@Composable
private fun PlanTabs(plans: List<PlusPlan>, selected: PlusPlan, onSelect: (PlusPlan) -> Unit) {
    val c = LocalHiqeoColors.current
    val reduceMotion = LocalVisualEffectPolicy.current.reduceMotion
    val style = MaterialTheme.typography.labelLarge.copy(fontWeight = FontWeight.Bold)
    Row(Modifier.fillMaxWidth().background(c.glassFillSafe, CircleShape).insetBorder(1.dp, c.hairline, CircleShape).padding(4.dp).selectableGroup()) {
        plans.forEach { plan ->
            val active = plan.id == selected.id
            val fill by animateColorAsState(if (active) c.primary else c.primary.copy(alpha = 0f), if (reduceMotion) snap() else tween(220, easing = HiqeoMotion.standard), label = "tab")
            Box(
                Modifier
                    .weight(1f)
                    .clip(CircleShape)
                    .drawBehind { drawRect(fill) }
                    .selectable(active, role = Role.Tab) { onSelect(plan) }
                    .semantics { contentDescription = "${plan.title}, ${plan.priceLabel} ${plan.periodLabel}" }
                    .heightIn(min = 48.dp)
                    .padding(horizontal = 8.dp, vertical = 10.dp),
                contentAlignment = Alignment.Center,
            ) { ScaleDownText(plan.shortLabel, style, if (active) c.onPrimary else c.textSecondary) }
        }
    }
}

/** Kerangka kartu mesh hero: baris "HIQEO PLUS · PAKET" dengan chip di kanan. */
@Composable
internal fun PlusHeroCard(palette: MeshPalette, label: String?, description: String, chip: @Composable () -> Unit, content: @Composable () -> Unit) {
    GradientCard(
        palette,
        Modifier.fillMaxWidth().semantics(mergeDescendants = true) { contentDescription = description },
        radius = 26.dp,
        padding = PaddingValues(22.dp),
        glowIntensity = 1.05f,
        animatePalette = true,
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                listOfNotNull("HIQEO PLUS", label?.uppercase()).joinToString(" · "),
                Modifier.weight(1f),
                style = MaterialTheme.typography.labelSmall.copy(letterSpacing = 1.2.sp),
                color = MeshInk.secondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Spacer(Modifier.width(8.dp))
            chip()
        }
        content()
    }
}

@Composable
private fun PriceCard(plan: PlusPlan) {
    val type = MaterialTheme.typography
    val kind = planKind(plan.id) ?: PlanKind.Annual
    PlusHeroCard(kind.palette, plan.shortLabel, "${plan.title}, ${plan.priceLabel}, ${plan.durationLabel()}", chip = {
        Box(Modifier.background(MeshInk.chipFill, CircleShape).insetBorder(1.dp, MeshInk.chipBorder, CircleShape).padding(horizontal = 11.dp, vertical = 5.dp)) {
            Text(plan.durationLabel(), style = type.labelSmall, color = MeshInk.primary)
        }
    }) {
        Spacer(Modifier.height(18.dp))
        val price = if (plan.priceIdr != null) splitPrice(plan.priceLabel) else null
        if (price == null) {
            Text(plan.priceLabel, style = type.titleMedium, color = MeshInk.primary)
        } else {
            val (prefix, digits, suffix) = price
            Row {
                if (prefix.isNotEmpty()) Text(prefix, Modifier.alignByBaseline().padding(end = 8.dp), style = type.titleMedium, color = MeshInk.secondary)
                // Titik terbawah digit duduk di garis dasar teks, seperti `CrossAxisAlignment.baseline` Flutter.
                DotMatrixText(digits, Modifier.alignBy { it.measuredHeight }, dot = 3.3.dp, gap = 1.15.dp, letterSpacing = 3.dp, color = MeshInk.primary, contentDescription = plan.priceLabel)
                if (suffix.isNotEmpty()) Text(suffix, Modifier.alignByBaseline().padding(start = 6.dp), style = type.labelMedium.copy(fontWeight = FontWeight.Bold), color = MeshInk.secondary)
            }
        }
        Spacer(Modifier.height(16.dp))
        Text(kind.tagline, style = type.bodyMedium.copy(fontWeight = FontWeight.Medium), color = MeshInk.secondary)
    }
}

@Composable
private fun SubscribedHero(access: PlusAccess, kind: PlanKind) {
    val type = MaterialTheme.typography
    val validity = when {
        access.lifetime -> "Berlaku seumur hidup"
        access.expiresAt != null -> "Berlaku sampai ${formatPlusDate(access.expiresAt)}"
        else -> "Status langganan aktif"
    }
    PlusHeroCard(kind.palette, kind.label, "${kind.title}, Aktif, $validity", chip = {
        Row(
            Modifier.background(MeshInk.chipFill, CircleShape).insetBorder(1.dp, MeshInk.chipBorder, CircleShape).padding(horizontal = 10.dp, vertical = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(painterResource(R.drawable.ic_lucide_check), null, Modifier.size(13.dp), tint = MeshInk.primary)
            Spacer(Modifier.width(4.dp))
            Text("Aktif", style = type.labelSmall, color = MeshInk.primary)
        }
    }) {
        Spacer(Modifier.height(16.dp))
        Text(kind.title, style = type.headlineSmall.copy(fontWeight = FontWeight.ExtraBold), color = MeshInk.primary)
        Spacer(Modifier.height(8.dp))
        Text(validity, style = type.bodyMedium.copy(fontWeight = FontWeight.SemiBold), color = MeshInk.secondary)
    }
}

@Composable
private fun BenefitsCard(planLabel: String, benefits: List<Pair<String, String>>) {
    val c = LocalHiqeoColors.current
    val type = MaterialTheme.typography
    val shape = RoundedCornerShape(16.dp)
    Column(Modifier.fillMaxWidth()) {
        Text("KEUNTUNGAN PAKET ${planLabel.uppercase()}", style = type.labelSmall.copy(letterSpacing = 1.1.sp), color = c.textSecondary)
        Spacer(Modifier.height(14.dp))
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            benefits.forEach { (title, subtitle) ->
                Row(
                    Modifier
                        .fillMaxWidth()
                        .background(if (c.isDark) Color(0x14FFFFFF) else Color(0x080F172A), shape)
                        .insetBorder(1.dp, c.hairline, shape)
                        .semantics(mergeDescendants = true) {}
                        .padding(horizontal = 14.dp, vertical = 12.dp),
                ) {
                    Icon(painterResource(R.drawable.ic_lucide_check), null, Modifier.padding(top = 2.dp).size(16.dp), tint = c.emerald)
                    Spacer(Modifier.width(12.dp))
                    Column(Modifier.weight(1f)) {
                        Text(title, style = type.titleSmall.copy(fontWeight = FontWeight.Bold), color = c.textPrimary)
                        Spacer(Modifier.height(2.dp))
                        Text(subtitle, style = type.bodySmall.copy(lineHeight = 1.35.em), color = c.textSecondary)
                    }
                }
            }
        }
    }
}

@Composable
private fun PlansUnavailable(loading: Boolean, onRetry: () -> Unit) {
    val c = LocalHiqeoColors.current
    Column(Modifier.fillMaxWidth()) {
        Text(if (loading) "Paket sedang dimuat" else "Paket belum dapat dimuat", style = MaterialTheme.typography.titleMedium, color = c.textPrimary)
        Spacer(Modifier.height(HiqeoSpacing.xs))
        Text("Daftar paket sedang diperbarui. Sambungkan ke internet lalu coba muat ulang.", style = MaterialTheme.typography.bodySmall, color = c.textSecondary)
        Spacer(Modifier.height(HiqeoSpacing.md))
        HiqeoButton("Coba lagi", onRetry, variant = HiqeoButtonVariant.Secondary, loading = loading)
    }
}

@Composable
private fun LegalLinks(enabled: Boolean, onRestore: () -> Unit, onManage: () -> Unit, onTerms: () -> Unit, onPrivacy: () -> Unit) {
    val style = MaterialTheme.typography.bodySmall.copy(textDecoration = TextDecoration.Underline)
    val color = LocalHiqeoColors.current.textSecondary
    FlowRow(
        Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md, Alignment.CenterHorizontally),
        verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.xs),
    ) {
        HiqeoTextButton("Pulihkan pembelian", onRestore, enabled = enabled, color = color, style = style)
        HiqeoTextButton("Kelola langganan", onManage, color = color, style = style)
        HiqeoTextButton("Syarat", onTerms, color = color, style = style)
        HiqeoTextButton("Privasi", onPrivacy, color = color, style = style)
    }
}

@Composable
private fun InfoSheetPanel(sheet: InfoSheet, onDismiss: () -> Unit) {
    val c = LocalHiqeoColors.current
    val type = MaterialTheme.typography
    val context = LocalContext.current
    val snackbar = LocalHiqeoSnackbar.current
    val scope = rememberCoroutineScope()
    GlassSheetPanel(Modifier.navigationBarsPadding().padding(start = HiqeoSpacing.md, end = HiqeoSpacing.md, bottom = HiqeoSpacing.md)) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(start = 20.dp, top = 12.dp, end = 20.dp, bottom = 20.dp)) {
            SheetHandle(Modifier.align(Alignment.CenterHorizontally))
            Spacer(Modifier.height(14.dp))
            Text(sheet.title, Modifier.semantics { heading() }, style = type.headlineSmall, color = c.textPrimary)
            Spacer(Modifier.height(HiqeoSpacing.sm))
            sheet.body.forEach { Text(it, Modifier.padding(bottom = 10.dp), style = type.bodyMedium, color = c.textSecondary) }
            Spacer(Modifier.height(6.dp))
            if (sheet == InfoSheet.Privacy) {
                HiqeoButton("Buka kebijakan privasi lengkap", {
                    if (!context.openPrivacyPolicy()) scope.launch { snackbar.showSnackbar("Tidak ada peramban di HP ini. Tautan kebijakan privasi sudah disalin.") }
                })
                Spacer(Modifier.height(10.dp))
            }
            HiqeoButton("Tutup", onDismiss, variant = HiqeoButtonVariant.Secondary)
        }
    }
}
