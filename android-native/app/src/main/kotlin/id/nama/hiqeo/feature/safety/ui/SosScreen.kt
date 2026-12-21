package id.nama.hiqeo.feature.safety.ui

import android.content.ClipData
import android.content.ClipboardManager
import androidx.annotation.DrawableRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.safety.domain.EMERGENCY_NUMBER_BASARNAS
import id.nama.hiqeo.feature.safety.domain.EMERGENCY_NUMBER_NATIONAL
import id.nama.hiqeo.feature.safety.domain.SosCategory
import id.nama.hiqeo.feature.safety.domain.buildSosStatusBanners
import id.nama.hiqeo.feature.safety.domain.formatSosCoordinatesForCopy
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.DotMatrixText
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.HiqeoChip
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.MenuRow
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors

/** Kartu info/peringatan berikon (berbingkai). Ketuk = [onClick] bila ada (mis. tutup pemberitahuan). */
@Composable
internal fun InfoCard(text: String, warning: Boolean = false, onClick: (() -> Unit)? = null, @DrawableRes icon: Int? = null) {
    val colors = LocalHiqeoColors.current
    TelemetrySurface(Modifier.fillMaxWidth(), framed = true, onClick = onClick, radius = 20.dp, padding = PaddingValues(14.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md)) {
            Icon(
                painterResource(icon ?: if (warning) R.drawable.ic_lucide_triangle_alert else R.drawable.ic_lucide_info),
                contentDescription = null,
                Modifier.size(20.dp),
                tint = if (warning) colors.warningText else colors.primary,
            )
            Text(text, Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium, color = if (warning) colors.warningText else colors.textPrimary)
        }
    }
}

@Composable
fun SosScreen(onBack: () -> Unit, onContacts: () -> Unit, onFirstAid: () -> Unit, viewModel: SosViewModel = hiltViewModel()) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val contacts by viewModel.contacts.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val colors = LocalHiqeoColors.current

    LaunchedEffect(state.request) {
        val opened = when (val request = state.request ?: return@LaunchedEffect) {
            is ExternalRequest.Whatsapp -> context.openWhatsapp(request.phone, request.message)
            is ExternalRequest.Sms -> context.openSms(request.phones, request.message)
        }
        viewModel.onRequestHandled(opened)
    }

    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar("SOS Darurat", onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).hiqeoContentWidth().padding(horizontal = 20.dp).padding(bottom = HiqeoSpacing.xl),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
        ) {
            state.notice?.let { InfoCard(it, warning = true, onClick = viewModel::clearNotice) }
            when (state.phase) {
                SosPhase.Idle -> {
                    SosHero("Darurat di jalur?", "Geser untuk mengirim lokasi dan sinyal SOS ke tim Hiqeo dan pendaki terdekat.")
                    if (!state.hikeActive) {
                        InfoCard("Geser SOS hanya aktif saat sesi mendaki (lewat Siap Naik) atau mode turun berlangsung. Telepon 112/115 dan SMS tetap bisa dipakai.")
                    }
                    SlideToConfirm(
                        label = "Geser untuk SOS",
                        confirmText = "Kirim SOS darurat? Hitung mundur 5 detik dimulai dan masih bisa dibatalkan.",
                        onConfirm = viewModel::startCountdown,
                        enabled = state.hikeActive,
                        icon = R.drawable.ic_lucide_siren,
                    )
                }
                SosPhase.Countdown -> {
                    GradientCard(MeshPalette.CrimsonBeacon, Modifier.fillMaxWidth(), radius = 26.dp) {
                        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
                            Text("SOS TERKIRIM DALAM", style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.ExtraBold, letterSpacing = 1.2.sp), color = MeshInk.secondary)
                            Spacer(Modifier.height(12.dp))
                            DotMatrixText(
                                "${state.countdownSeconds}",
                                dot = 6.dp,
                                gap = 1.6.dp,
                                color = MeshInk.primary,
                                contentDescription = "SOS terkirim dalam ${state.countdownSeconds} detik",
                                modifier = Modifier.semantics { liveRegion = LiveRegionMode.Assertive },
                            )
                            Spacer(Modifier.height(12.dp))
                            Text("detik", style = MaterialTheme.typography.labelMedium, color = MeshInk.secondary)
                        }
                    }
                    Text("Pilih kategori (opsional)", style = MaterialTheme.typography.titleSmall)
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
                        SosCategory.entries.forEach { c -> HiqeoChip(c.label, state.category == c, { viewModel.selectCategory(c) }) }
                    }
                    HiqeoButton("Batal", viewModel::cancelCountdown, variant = HiqeoButtonVariant.Secondary)
                }
                SosPhase.Sending, SosPhase.Active, SosPhase.Cancelling -> ActiveSos(state, viewModel)
            }

            Text("Bantuan cepat", Modifier.padding(top = HiqeoSpacing.sm).semantics { heading() }, style = MaterialTheme.typography.titleMedium)
            SlideToConfirm(
                label = "Geser untuk telepon $EMERGENCY_NUMBER_NATIONAL",
                confirmText = "Buka dialer dengan nomor darurat $EMERGENCY_NUMBER_NATIONAL?",
                onConfirm = { context.dialEmergency(EMERGENCY_NUMBER_NATIONAL) },
                color = colors.primary,
                icon = R.drawable.ic_lucide_phone_call,
            )
            SlideToConfirm(
                label = "Geser untuk telepon $EMERGENCY_NUMBER_BASARNAS (Basarnas)",
                confirmText = "Buka dialer dengan nomor Basarnas $EMERGENCY_NUMBER_BASARNAS?",
                onConfirm = { context.dialEmergency(EMERGENCY_NUMBER_BASARNAS) },
                color = colors.primary,
                icon = R.drawable.ic_lucide_phone_call,
            )
            if (contacts.isEmpty()) {
                HiqeoStateView(
                    R.drawable.ic_lucide_phone,
                    "Belum ada kontak darurat",
                    "Tambahkan supaya SMS/WhatsApp darurat bisa dikirim.",
                    actionLabel = "Tambah kontak",
                    onAction = onContacts,
                )
            } else {
                HiqeoButton(
                    "Kirim SMS darurat ke ${contacts.size} kontak",
                    { viewModel.sendSms() },
                    leading = { Icon(painterResource(R.drawable.ic_lucide_send), contentDescription = null, Modifier.size(18.dp)) },
                )
                TelemetrySurface(Modifier.fillMaxWidth(), framed = true, padding = PaddingValues(6.dp), radius = 22.dp) {
                    contacts.forEach { c ->
                        MenuRow(R.drawable.ic_lucide_phone_call, c.name, { viewModel.sendWhatsapp(c.phoneE164) }, subtitle = "Kirim WhatsApp darurat")
                    }
                }
            }
            TelemetrySurface(Modifier.fillMaxWidth(), framed = true, padding = PaddingValues(6.dp), radius = 22.dp) {
                MenuRow(R.drawable.ic_lucide_users, "Kelola kontak darurat", onContacts)
                MenuRow(R.drawable.ic_lucide_briefcase_medical, "Panduan P3K", onFirstAid)
            }
        }
    }
}

/** Hero `crimsonBeacon` halaman SOS. */
@Composable
private fun SosHero(title: String, body: String) {
    GradientCard(MeshPalette.CrimsonBeacon, Modifier.fillMaxWidth(), radius = 26.dp) {
        Icon(painterResource(R.drawable.ic_lucide_siren), contentDescription = null, Modifier.size(30.dp), tint = MeshInk.primary)
        Spacer(Modifier.height(12.dp))
        Text(title, Modifier.semantics { heading() }, style = MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.ExtraBold), color = MeshInk.primary)
        Spacer(Modifier.height(4.dp))
        Text(body, style = MaterialTheme.typography.bodyMedium, color = MeshInk.secondary)
    }
}

@Composable
private fun ActiveSos(state: SosUiState, viewModel: SosViewModel) {
    val context = LocalContext.current
    SosHero(
        when (state.phase) {
            SosPhase.Sending -> "Mengirim SOS…"
            SosPhase.Cancelling -> "Membatalkan SOS…"
            else -> "SOS aktif"
        },
        "Tetap di tempat aman bila memungkinkan dan hemat baterai.",
    )
    Box(Modifier.semantics { liveRegion = LiveRegionMode.Polite }) {
        Column(verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
            buildSosStatusBanners(state.outcome).forEach {
                InfoCard(it.text, warning = it.isWarning, icon = if (it.isWarning) R.drawable.ic_lucide_wifi_off else R.drawable.ic_lucide_circle_check)
            }
        }
    }
    state.fix?.let { fix ->
        val text = formatSosCoordinatesForCopy(fix)
        InfoCard("Koordinat: $text", icon = R.drawable.ic_lucide_map_pin)
        HiqeoButton(
            "Salin koordinat",
            { context.getSystemService(ClipboardManager::class.java)?.setPrimaryClip(ClipData.newPlainText("Koordinat SOS", text)) },
            variant = HiqeoButtonVariant.Secondary,
            leading = { Icon(painterResource(R.drawable.ic_lucide_copy), contentDescription = null, Modifier.size(18.dp)) },
        )
    }
    if (state.phase == SosPhase.Active && state.outcome == null) {
        HiqeoButton("Coba kirim SOS lagi", viewModel::retrySend)
    }
    HiqeoButton(
        if (state.alarmOn) "Matikan senter & sirene" else "Nyalakan senter & sirene",
        viewModel::toggleAlarm,
        variant = HiqeoButtonVariant.Secondary,
        enabled = state.phase != SosPhase.Cancelling,
    )
    HiqeoButton("Batalkan SOS", viewModel::cancelSos, enabled = state.phase != SosPhase.Cancelling)
}
