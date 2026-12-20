package id.nama.hiqeo.feature.safety.ui

import android.content.ClipData
import android.content.ClipboardManager
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.feature.safety.domain.EMERGENCY_NUMBER_BASARNAS
import id.nama.hiqeo.feature.safety.domain.EMERGENCY_NUMBER_NATIONAL
import id.nama.hiqeo.feature.safety.domain.SosCategory
import id.nama.hiqeo.feature.safety.domain.buildSosStatusBanners
import id.nama.hiqeo.feature.safety.domain.formatSosCoordinatesForCopy
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.glass.GlassSurface
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors

@Composable
internal fun InfoCard(text: String, warning: Boolean = false, onClick: (() -> Unit)? = null) {
    GlassSurface(Modifier.fillMaxWidth().let { if (onClick != null) it.clickable(onClick = onClick) else it }) {
        Text(
            text,
            style = MaterialTheme.typography.bodyMedium,
            color = if (warning) LocalHiqeoColors.current.warningText else MaterialTheme.colorScheme.onSurface,
            modifier = Modifier.padding(HiqeoSpacing.lg),
        )
    }
}

@Composable
fun SosScreen(onBack: () -> Unit, onContacts: () -> Unit, onFirstAid: () -> Unit, viewModel: SosViewModel = hiltViewModel()) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val contacts by viewModel.contacts.collectAsStateWithLifecycle()
    val context = LocalContext.current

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
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = HiqeoSpacing.lg),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
        ) {
            state.notice?.let { InfoCard(it, warning = true, onClick = viewModel::clearNotice) }
            when (state.phase) {
                SosPhase.Idle -> {
                    if (!state.hikeActive) {
                        InfoCard("Geser SOS hanya aktif saat sesi mendaki (lewat Siap Naik) atau mode turun berlangsung. Telepon 112/115 dan SMS tetap bisa dipakai.")
                    }
                    SlideToConfirm(
                        label = "Geser untuk SOS",
                        confirmText = "Kirim SOS darurat? Hitung mundur 5 detik dimulai dan masih bisa dibatalkan.",
                        onConfirm = viewModel::startCountdown,
                        enabled = state.hikeActive,
                    )
                }
                SosPhase.Countdown -> {
                    Text(
                        "SOS terkirim dalam ${state.countdownSeconds} detik",
                        style = MaterialTheme.typography.headlineSmall,
                        color = MaterialTheme.colorScheme.error,
                        modifier = Modifier.semantics { liveRegion = LiveRegionMode.Assertive },
                    )
                    Text("Pilih kategori (opsional)", style = MaterialTheme.typography.titleSmall)
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
                        SosCategory.entries.forEach { c ->
                            FilterChip(selected = state.category == c, onClick = { viewModel.selectCategory(c) }, label = { Text(c.label) })
                        }
                    }
                    OutlinedButton(onClick = viewModel::cancelCountdown, modifier = Modifier.fillMaxWidth()) { Text("Batal") }
                }
                SosPhase.Sending, SosPhase.Active, SosPhase.Cancelling -> ActiveSos(state, viewModel)
            }

            Text("Bantuan cepat", style = MaterialTheme.typography.titleMedium)
            SlideToConfirm(
                label = "Geser untuk telepon $EMERGENCY_NUMBER_NATIONAL",
                confirmText = "Buka dialer dengan nomor darurat $EMERGENCY_NUMBER_NATIONAL?",
                onConfirm = { context.dialEmergency(EMERGENCY_NUMBER_NATIONAL) },
                color = MaterialTheme.colorScheme.primary,
            )
            SlideToConfirm(
                label = "Geser untuk telepon $EMERGENCY_NUMBER_BASARNAS (Basarnas)",
                confirmText = "Buka dialer dengan nomor Basarnas $EMERGENCY_NUMBER_BASARNAS?",
                onConfirm = { context.dialEmergency(EMERGENCY_NUMBER_BASARNAS) },
                color = MaterialTheme.colorScheme.primary,
            )
            if (contacts.isEmpty()) {
                InfoCard("Belum ada kontak darurat. Tambahkan supaya SMS/WhatsApp darurat bisa dikirim.", onClick = onContacts)
            } else {
                Button(onClick = { viewModel.sendSms() }, modifier = Modifier.fillMaxWidth()) { Text("Kirim SMS darurat ke ${contacts.size} kontak") }
                contacts.forEach { c ->
                    OutlinedButton(onClick = { viewModel.sendWhatsapp(c.phoneE164) }, modifier = Modifier.fillMaxWidth()) { Text("WhatsApp ke ${c.name}") }
                }
            }
            OutlinedButton(onClick = onContacts, modifier = Modifier.fillMaxWidth()) { Text("Kelola kontak darurat") }
            OutlinedButton(onClick = onFirstAid, modifier = Modifier.fillMaxWidth()) { Text("Panduan P3K") }
        }
    }
}

@Composable
private fun ActiveSos(state: SosUiState, viewModel: SosViewModel) {
    val context = LocalContext.current
    Text(
        when (state.phase) {
            SosPhase.Sending -> "Mengirim SOS…"
            SosPhase.Cancelling -> "Membatalkan SOS…"
            else -> "SOS aktif"
        },
        style = MaterialTheme.typography.headlineSmall,
        color = MaterialTheme.colorScheme.error,
        modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
    )
    buildSosStatusBanners(state.outcome).forEach { InfoCard(it.text, warning = it.isWarning) }
    state.fix?.let { fix ->
        val text = formatSosCoordinatesForCopy(fix)
        InfoCard("Koordinat: $text")
        OutlinedButton(onClick = {
            context.getSystemService(ClipboardManager::class.java)?.setPrimaryClip(ClipData.newPlainText("Koordinat SOS", text))
        }, modifier = Modifier.fillMaxWidth()) { Text("Salin koordinat") }
    }
    if (state.phase == SosPhase.Active && state.outcome == null) {
        Button(onClick = viewModel::retrySend, modifier = Modifier.fillMaxWidth()) { Text("Coba kirim SOS lagi") }
    }
    OutlinedButton(onClick = viewModel::toggleAlarm, enabled = state.phase != SosPhase.Cancelling, modifier = Modifier.fillMaxWidth()) {
        Text(if (state.alarmOn) "Matikan senter & sirene" else "Nyalakan senter & sirene")
    }
    Button(
        onClick = viewModel::cancelSos,
        enabled = state.phase != SosPhase.Cancelling,
        colors = ButtonDefaults.buttonColors(containerColor = MaterialTheme.colorScheme.error),
        modifier = Modifier.fillMaxWidth(),
    ) { Text("Batalkan SOS") }
}
