package id.nama.hiqeo.feature.tracking.ui

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.plus.ui.FULL_PLAN_LABEL
import id.nama.hiqeo.feature.plus.ui.GATEWAY_PIKO_OFFSET
import id.nama.hiqeo.feature.plus.ui.PlusGatewaySheet
import id.nama.hiqeo.feature.tracking.application.TrackingPhase
import id.nama.hiqeo.feature.tracking.application.TrackingUiState
import id.nama.hiqeo.feature.tracking.application.liveMovingSeconds
import id.nama.hiqeo.feature.tracking.domain.formatTimer
import id.nama.hiqeo.ui.components.GlassSheetHost
import id.nama.hiqeo.ui.components.LocalTabActive
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.MenuRow
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.nav.NavBarReservedHeight
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
import java.time.Instant
import java.time.LocalDate
import kotlinx.coroutines.delay

/** Pintu Plus di Hub Lacak; [feature] dipakai di sheet gerbang. */
private enum class HubFeature(val feature: String, val summary: String) {
    Analytics("Analitik lanjutan", "Pantau beban latihan, VAM, dan daya tahan dari sesi di HP ini."),
    Recap("Rekap tahunan", "Lihat setahun langkahmu dan bagikan posternya."),
}

/** Tab Lacak (port `tracking_picker_page.dart`): pilih Hiking atau Jogging, lanjutkan sesi aktif, buka Analitik dan Rekap. */
@Composable
fun LacakHomeScreen(
    onHiking: () -> Unit,
    onOpenLive: (prepareJogging: Boolean) -> Unit,
    onRiwayat: () -> Unit,
    onAnalytics: () -> Unit,
    onRecap: () -> Unit,
    onSignIn: () -> Unit,
    onOpenPaywall: () -> Unit,
    viewModel: TrackingViewModel = hiltViewModel(),
) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val access by viewModel.hubAccess.collectAsStateWithLifecycle()
    var message by remember { mutableStateOf<String?>(null) }
    var gate by rememberSaveable { mutableStateOf<HubFeature?>(null) }
    SnackbarEffect(message ?: state.error ?: state.notice) {
        message = null
        viewModel.clearMessages()
    }
    // Sesi yang sedang berjalan menang: mode yang sama membuka rekaman, mode lain diberi tahu alasannya.
    fun choose(jogging: Boolean, start: () -> Unit) = when {
        !state.isActive -> start()
        state.isJogging == jogging -> onOpenLive(false)
        else -> message = "Selesaikan sesi ${if (state.isJogging) "jogging" else "hiking"} dulu sebelum mulai yang baru."
    }
    fun open(feature: HubFeature) = when {
        !access.fullPlan -> gate = feature
        feature == HubFeature.Analytics -> onAnalytics()
        else -> onRecap()
    }
    GlassSheetHost(
        sheet = gate?.let { open ->
            {
                PlusGatewaySheet(
                    feature = open.feature,
                    signedIn = access.signedIn,
                    onSignIn = { gate = null; onSignIn() },
                    onOpenPlans = { gate = null; onOpenPaywall() },
                    onDismiss = { gate = null },
                    bottomInset = NavBarReservedHeight - 16.dp,
                    summary = open.summary,
                    subtitle = FULL_PLAN_LABEL,
                )
            }
        },
        title = gate?.let { "${it.feature} di Hiqeo Plus" }.orEmpty(),
        onDismiss = { gate = null },
        panelPadding = GATEWAY_PIKO_OFFSET,
    ) {
        BoxWithConstraints(Modifier.fillMaxSize().safeDrawingPadding()) {
            // Isi di tengah layar agar kartu mode terjangkau ibu jari; tetap bergulir di layar pendek atau teks besar.
            Column(
                Modifier.verticalScroll(rememberScrollState()).hiqeoContentWidth().heightIn(min = maxHeight).padding(start = 20.dp, top = 16.dp, end = 20.dp, bottom = NavBarReservedHeight),
                verticalArrangement = Arrangement.Center,
            ) {
                Text(
                    "Mau aktivitas apa\nhari ini?",
                    Modifier.semantics { heading() },
                    style = hiqeoText(30.0, FontWeight.ExtraBold, 1.15, -0.7),
                    color = LocalHiqeoColors.current.textPrimary,
                )
                Spacer(Modifier.height(20.dp))
                if (state.isActive) {
                    ActiveSessionBanner(state) { onOpenLive(false) }
                    Spacer(Modifier.height(14.dp))
                }
                PairRow(
                    { ModeCard(MeshPalette.ApricotRidge, R.drawable.ic_lucide_mountain, "Hiking", "Elevasi & puncak", it) { choose(jogging = false, onHiking) } },
                    {
                        ModeCard(MeshPalette.AquaSprint, R.drawable.ic_lucide_footprints, "Jogging", "Jarak & ritme pace", it) {
                            choose(jogging = true) {
                                viewModel.prepareJogging()
                                onOpenLive(true)
                            }
                        }
                    },
                )
                Spacer(Modifier.height(14.dp))
                PairRow(
                    { ShortcutCard(R.drawable.ic_lucide_chart_column, "Analitik", "VAM & ACWR", !access.fullPlan, it) { open(HubFeature.Analytics) } },
                    { ShortcutCard(R.drawable.ic_lucide_calendar, "Rekap ${LocalDate.now().year}", "Tahunan", !access.fullPlan, it) { open(HubFeature.Recap) } },
                )
                Spacer(Modifier.height(8.dp))
                MenuRow(R.drawable.ic_lucide_history, "Riwayat", onRiwayat, subtitle = "Semua sesi hiking dan jogging")
            }
        }
    }
}

/** Dua kartu sama lebar dan sama tinggi. */
@Composable
private fun PairRow(first: @Composable (Modifier) -> Unit, second: @Composable (Modifier) -> Unit) {
    Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        first(Modifier.weight(1f).fillMaxHeight())
        second(Modifier.weight(1f).fillMaxHeight())
    }
}

@Composable
private fun ModeCard(palette: MeshPalette, @DrawableRes icon: Int, title: String, subtitle: String, modifier: Modifier, onClick: () -> Unit) {
    GradientCard(
        palette,
        modifier.heightIn(min = 172.dp),
        onClick = onClick,
        onClickLabel = "Pilih $title",
        padding = PaddingValues(horizontal = 14.dp, vertical = 18.dp),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Icon(painterResource(icon), null, Modifier.size(34.dp), tint = MeshInk.primary)
        Spacer(Modifier.height(16.dp))
        Text(title, style = hiqeoText(20.0, FontWeight.ExtraBold, 1.2, -0.3), color = MeshInk.primary, maxLines = 1)
        Spacer(Modifier.height(4.dp))
        Text(subtitle, style = hiqeoText(12.5, FontWeight.SemiBold, 1.3, 0.1), color = MeshInk.secondary, textAlign = TextAlign.Center)
    }
}

/** [locked]: gembok kecil memberi tahu sebelum diketuk bahwa fitur ini butuh paket Plus. */
@Composable
private fun ShortcutCard(@DrawableRes icon: Int, title: String, subtitle: String, locked: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    TelemetrySurface(modifier, framed = true, onClick = onClick, onClickLabel = "Buka $title", radius = 22.dp) {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Icon(painterResource(icon), null, Modifier.size(20.dp), tint = c.textPrimary)
            if (locked) Icon(painterResource(R.drawable.ic_lucide_lock), "Terkunci", Modifier.size(15.dp), tint = c.textSecondary)
        }
        Spacer(Modifier.height(14.dp))
        Text(title, style = hiqeoText(15.0, FontWeight.ExtraBold, 1.25, -0.1).tabular(), color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text(subtitle, style = hiqeoText(12.0, FontWeight.Medium, 1.35, 0.2), color = c.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
private fun ActiveSessionBanner(state: TrackingUiState, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    val paused = state.phase == TrackingPhase.Paused
    val visible = LocalTabActive.current
    val now by produceState(Instant.now(), visible) {
        while (visible) {
            value = Instant.now()
            delay(1_000)
        }
    }
    val time = formatTimer(liveMovingSeconds(state.status, state.statusReceivedAt, now))
    TelemetrySurface(Modifier.fillMaxWidth(), framed = true, onClick = onClick, onClickLabel = "Kembali ke rekaman", radius = 22.dp, padding = PaddingValues(horizontal = 16.dp, vertical = 14.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Box(Modifier.size(10.dp).background(if (paused) c.textSecondary else c.notificationBadge, CircleShape))
            Column(Modifier.weight(1f)) {
                Text(
                    "Sesi ${if (state.isJogging) "Jogging" else "Hiking"} ${if (paused) "dijeda" else "sedang berjalan"}",
                    style = MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.Bold),
                    color = c.textPrimary,
                )
                Text(if (paused) "Terjeda di $time · Ketuk untuk membuka" else "Waktu bergerak $time · Ketuk untuk membuka", style = hiqeoText(12.5, height = 1.35).tabular(), color = c.textSecondary)
            }
            Icon(painterResource(R.drawable.ic_lucide_chevron_right), null, Modifier.size(18.dp), tint = c.textSecondary)
        }
    }
}
