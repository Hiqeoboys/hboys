package id.nama.hiqeo.feature.safety.ui

import androidx.activity.compose.BackHandler
import androidx.annotation.DrawableRes
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.safety.domain.EMERGENCY_NUMBER_BASARNAS
import id.nama.hiqeo.feature.safety.domain.EMERGENCY_NUMBER_NATIONAL
import id.nama.hiqeo.feature.safety.domain.SOS_COUNTDOWN_SECONDS
import id.nama.hiqeo.feature.safety.domain.SosCategory
import id.nama.hiqeo.feature.safety.domain.SosDelivery
import id.nama.hiqeo.feature.safety.domain.SosDeliveryStep
import id.nama.hiqeo.feature.safety.domain.SosStepState
import id.nama.hiqeo.feature.safety.domain.formatSosCoordinatesForCopy
import id.nama.hiqeo.feature.safety.domain.sosDelivery
import id.nama.hiqeo.feature.safety.domain.sosDeliverySteps
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.DotMatrixText
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.HiqeoChip
import id.nama.hiqeo.ui.components.HiqeoDialog
import id.nama.hiqeo.ui.components.MenuRow
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.RadialTicks
import id.nama.hiqeo.ui.components.ScaleDownText
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.components.pressFeedback
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.HiqeoColors
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
import kotlin.math.roundToInt

private val SosUiState.delivery: SosDelivery get() = sosDelivery(outcome, phase == SosPhase.Sending)

@Composable
fun SosScreen(onBack: () -> Unit, onContacts: () -> Unit, onFirstAid: () -> Unit, onSignIn: () -> Unit, viewModel: SosViewModel = hiltViewModel()) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val contacts by viewModel.contacts.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val haptic = LocalHapticFeedback.current
    var confirmSend by remember { mutableStateOf(false) }
    var confirmStop by remember { mutableStateOf(false) }
    // Bukan rememberSaveable: setelah proses dimatikan sistem, tahap awalnya Idle dan layar akan tertutup sendiri padahal SOS masih aktif.
    var leaveWhenIdle by remember { mutableStateOf(false) }

    LaunchedEffect(state.request) {
        val opened = when (val request = state.request ?: return@LaunchedEffect) {
            is ExternalRequest.Whatsapp -> context.openWhatsapp(request.phone, request.message)
            is ExternalRequest.Sms -> context.openSms(request.phones, request.message)
        }
        viewModel.onRequestHandled(opened)
    }
    LifecycleResumeEffect(Unit) {
        viewModel.locate()
        onPauseOrDispose {}
    }
    LaunchedEffect(state.phase) {
        if (state.phase != SosPhase.Idle) confirmSend = false
        if (state.phase == SosPhase.Idle || state.phase == SosPhase.Cancelling) confirmStop = false
        if (state.phase == SosPhase.Idle && leaveWhenIdle) onBack()
    }
    LaunchedEffect(state.phase, state.countdownSeconds) {
        if (state.phase == SosPhase.Countdown) haptic.performHapticFeedback(HapticFeedbackType.LongPress)
    }
    SnackbarEffect(state.notice.takeUnless { leaveWhenIdle }, viewModel::clearNotice)

    val back = {
        when (sosBackAction(state.phase)) {
            SosBackAction.Leave -> onBack()
            SosBackAction.Confirm -> {
                leaveWhenIdle = true
                confirmStop = true
            }
            SosBackAction.LeaveWhenDone -> leaveWhenIdle = true
        }
    }
    BackHandler(sosBackAction(state.phase) != SosBackAction.Leave, back)

    fun dial(number: String) {
        if (!context.dialEmergency(number)) viewModel.notify("Aplikasi telepon tidak terbuka. Hubungi $number secara manual.")
    }

    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar("SOS Darurat", back, trailing = { StatusPill(state) })
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).hiqeoContentWidth().padding(start = 16.dp, top = 4.dp, end = 16.dp, bottom = 28.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            SosHero(state, viewModel, onTapSlide = { confirmSend = true }, onStop = { confirmStop = true })
            QuickActions(
                contactCount = contacts.size,
                state = state,
                onDial = ::dial,
                onSms = { viewModel.sendSms() },
                onLocate = { viewModel.locate(announce = true) },
            )
            // Di bawah aksi cepat, supaya tombol telepon tidak bergeser saat SOS mulai dikirim.
            if (state.phase == SosPhase.Sending || state.phase == SosPhase.Active || state.phase == SosPhase.Cancelling) {
                DeliveryCard(sosDeliverySteps(state.outcome, state.phase == SosPhase.Sending))
            }
            TelemetrySurface(Modifier.fillMaxWidth(), framed = true, padding = PaddingValues(6.dp), radius = 22.dp) {
                contacts.forEach { c ->
                    MenuRow(R.drawable.ic_lucide_message_square, c.name, { viewModel.sendWhatsapp(c.phoneE164) }, subtitle = "Kirim WhatsApp darurat")
                }
                if (contacts.isEmpty()) {
                    MenuRow(R.drawable.ic_lucide_user_plus, "Tambah kontak darurat", onContacts, subtitle = "Supaya SMS dan WhatsApp darurat langsung terisi")
                } else {
                    MenuRow(R.drawable.ic_lucide_users, "Kelola kontak darurat", onContacts)
                }
                if (!state.signedIn) MenuRow(R.drawable.ic_lucide_log_in, "Masuk akun", onSignIn, subtitle = "Supaya SOS terkirim ke pendaki sekitar dan kontak darurat")
                MenuRow(R.drawable.ic_lucide_briefcase_medical, "Panduan P3K", onFirstAid)
            }
        }
    }

    if (confirmSend) {
        HiqeoDialog(
            title = "Kirim SOS darurat?",
            message = "Hitung mundur $SOS_COUNTDOWN_SECONDS detik dimulai dan masih bisa dibatalkan.",
            confirmLabel = "Kirim SOS",
            onConfirm = {
                confirmSend = false
                viewModel.startCountdown()
            },
            onDismiss = { confirmSend = false },
            icon = R.drawable.ic_lucide_siren,
        )
    }
    if (confirmStop && sosBackAction(state.phase) == SosBackAction.Confirm) {
        val counting = state.phase == SosPhase.Countdown
        val keep = {
            confirmStop = false
            leaveWhenIdle = false
        }
        // Tombol utama, ketuk luar, dan Back selalu mempertahankan SOS. Hitung mundur tetap berjalan di balik dialog.
        HiqeoDialog(
            title = if (counting) "Batalkan SOS?" else "Matikan SOS?",
            message = if (counting) {
                "SOS terkirim dalam ${state.countdownSeconds} detik. Hitung mundur tetap berjalan sampai kamu membatalkannya."
            } else {
                "Senter, sirene, dan status SOS aktif akan dimatikan. Lakukan hanya bila kamu sudah aman."
            },
            confirmLabel = if (counting) "Lanjutkan SOS" else "Biarkan aktif",
            onConfirm = keep,
            onDismiss = keep,
            dismissLabel = if (counting) "Batalkan SOS" else "Matikan SOS",
            onSecondary = {
                confirmStop = false
                viewModel.stopSos()
            },
            icon = R.drawable.ic_lucide_siren,
        )
    }
}

/** Pil status di kanan judul. Merah pekat begitu SOS berjalan, dan hanya menulis "Terkirim" bila server sudah menerima. */
@Composable
private fun StatusPill(state: SosUiState) {
    val c = LocalHiqeoColors.current
    val idle = state.phase == SosPhase.Idle
    val label = when (state.phase) {
        SosPhase.Idle -> "Siaga"
        SosPhase.Countdown -> "Hitung mundur"
        SosPhase.Cancelling -> "Mematikan"
        else -> state.delivery.pill
    }
    Text(
        label,
        Modifier
            .background(if (idle) Color.Transparent else SOS_RED, CircleShape)
            .border(1.dp, if (idle) c.warningText.copy(alpha = 0.45f) else SOS_RED, CircleShape)
            .padding(horizontal = 14.dp, vertical = 6.dp),
        style = hiqeoText(12.0, FontWeight.Bold),
        color = if (idle) c.warningText else Color.White,
        maxLines = 1,
    )
}

/**
 * Hero `crimsonBeacon` dengan cincin 42 garis di tepi atasnya: judul dan pesan status, koordinat, lalu aksi utama tahap ini.
 * Isinya memakai palet terang di kedua tema karena mesh selalu cerah.
 */
@Composable
private fun SosHero(state: SosUiState, viewModel: SosViewModel, onTapSlide: () -> Unit, onStop: () -> Unit) {
    var slide by remember { mutableFloatStateOf(0f) }
    val (title, body) = when (state.phase) {
        SosPhase.Idle -> "Darurat di jalur?" to when {
            !state.hikeActive -> "Geser SOS aktif saat sesi mendaki atau turun. Telepon 112/115 dan SMS selalu bisa."
            !state.signedIn -> "Mode tamu: hanya senter dan sirene di HP ini. Masuk akun agar SOS terkirim."
            else -> "Geser untuk memberi tahu pendaki dalam radius 5 km dan kontak daruratmu."
        }
        SosPhase.Countdown -> "SOS segera dikirim" to "Pilih jenis darurat bila sempat. Batalkan bila tidak sengaja."
        SosPhase.Cancelling -> "Mematikan SOS…" to "Tunggu sebentar. Senter dan sirene sudah mati."
        else -> state.delivery.title to state.delivery.body
    }
    Box(contentAlignment = Alignment.TopCenter) {
        CompositionLocalProvider(LocalHiqeoColors provides HiqeoColors.Light) {
            GradientCard(
                MeshPalette.CrimsonBeacon,
                Modifier.padding(top = 52.dp).fillMaxWidth(),
                radius = 28.dp,
                padding = PaddingValues(start = 18.dp, top = 66.dp, end = 18.dp, bottom = 18.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Column(Modifier.semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite }, horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(title, Modifier.semantics { heading() }, style = MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.ExtraBold), color = MeshInk.primary, textAlign = TextAlign.Center)
                    Spacer(Modifier.height(4.dp))
                    // Ruang dua baris dipesan tetap, jadi pergantian pesan tidak menggeser tombol di bawahnya.
                    Text(body, style = MaterialTheme.typography.bodyMedium, color = MeshInk.secondary, textAlign = TextAlign.Center, minLines = 2)
                }
                Spacer(Modifier.height(14.dp))
                if (state.phase == SosPhase.Countdown) {
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally)) {
                        SosCategory.entries.forEach { c -> HiqeoChip(c.label, state.category == c, { viewModel.selectCategory(c) }, large = true) }
                    }
                } else {
                    PositionPanel(state)
                }
                Spacer(Modifier.height(16.dp))
                when (state.phase) {
                    SosPhase.Idle -> SlideToConfirm(
                        label = "Geser untuk kirim SOS",
                        onConfirm = {
                            slide = 0f
                            viewModel.startCountdown()
                        },
                        onTap = onTapSlide,
                        onProgress = { slide = it },
                        enabled = state.hikeActive,
                        icon = R.drawable.ic_lucide_siren,
                    )
                    SosPhase.Countdown -> HiqeoButton("Batalkan SOS", viewModel::stopSos, minHeight = 64.dp)
                    else -> ActiveActions(state, viewModel, onStop)
                }
            }
        }
        SosRing(state, slide)
    }
}

/** Cincin 110 dp di tepi atas hero: mengikuti geseran, menghitung mundur dengan angka besar, lalu penuh saat SOS aktif. */
@Composable
private fun SosRing(state: SosUiState, slide: Float) {
    val counting = state.phase == SosPhase.Countdown
    val target = when (state.phase) {
        SosPhase.Idle -> slide
        // Garis menyusut menuju detik berikutnya selama satu detik penuh, jadi habis tepat saat SOS dikirim.
        SosPhase.Countdown -> (state.countdownSeconds - 1).coerceAtLeast(0) / SOS_COUNTDOWN_SECONDS.toFloat()
        else -> 1f
    }
    val smooth = counting && !LocalVisualEffectPolicy.current.reduceMotion
    val progress by animateFloatAsState(target, if (smooth) tween(1_000, easing = LinearEasing) else snap(), label = "sosRing")
    val white = Color(0xFFF8FAFC)
    Box(
        Modifier
            .size(110.dp)
            .dropShadow(CircleShape, Shadow(radius = 16.dp, color = Color(0x40000000), offset = DpOffset(0.dp, 6.dp)))
            .background(SOS_MAROON, CircleShape)
            .border(1.5.dp, Color.White.copy(alpha = 0.16f), CircleShape),
        contentAlignment = Alignment.Center,
    ) {
        RadialTicks(progress, 98.dp, active = white, inactive = white.copy(alpha = 0.36f), tickLength = 6.dp, extraLength = 8.5.dp) {
            if (counting) {
                DotMatrixText(
                    "${state.countdownSeconds}",
                    Modifier.semantics { liveRegion = LiveRegionMode.Assertive },
                    dot = 4.6.dp,
                    gap = 1.4.dp,
                    color = white,
                    contentDescription = "SOS terkirim dalam ${state.countdownSeconds} detik",
                )
            } else {
                Text("SOS", Modifier.clearAndSetSemantics {}, style = hiqeoText(19.0, FontWeight.ExtraBold, height = 1.2, spacing = 1.2), color = white, maxLines = 1)
            }
        }
    }
}

/** Status GPS, koordinat, dan elevasi/akurasi/baterai. Nilai yang belum ada ditulis "–", jadi tingginya tetap. */
@Composable
private fun ColumnScope.PositionPanel(state: SosUiState) {
    val fix = state.fix
    Text(
        when {
            fix != null && state.sosId != null -> "KOORDINAT SAAT SOS"
            fix != null -> "KOORDINAT GPS TERKUNCI"
            state.locating || state.phase == SosPhase.Sending -> "MENCARI KOORDINAT GPS"
            else -> "GPS BELUM TERSEDIA"
        },
        style = hiqeoText(11.0, FontWeight.Bold, spacing = 1.2),
        color = MeshInk.secondary,
    )
    Spacer(Modifier.height(8.dp))
    CoordinateBox(fix?.lat, fix?.lon, MeshInk.chipFill, MeshInk.primary)
    Spacer(Modifier.height(12.dp))
    Row(Modifier.fillMaxWidth()) {
        listOf(
            "Elevasi" to fix?.altitudeM?.let { "${it.roundToInt()} mdpl" },
            "Akurasi" to fix?.accuracyM?.let { "±${it.roundToInt()} m" },
            "Baterai" to state.batteryPercent?.let { "$it%" },
        ).forEach { (label, value) ->
            Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}, horizontalAlignment = Alignment.CenterHorizontally) {
                Text(label, style = hiqeoText(12.0), color = MeshInk.secondary)
                Text(value ?: "–", style = hiqeoText(14.0, FontWeight.ExtraBold).tabular(), color = MeshInk.primary, maxLines = 1)
            }
        }
    }
}

@Composable
private fun ActiveActions(state: SosUiState, viewModel: SosViewModel, onStop: () -> Unit) {
    val stopping = state.phase == SosPhase.Cancelling
    val unsent = state.phase == SosPhase.Active && state.outcome == null
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        if (unsent) {
            HiqeoButton("Coba kirim SOS lagi", viewModel::retrySend, leading = { Icon(painterResource(R.drawable.ic_lucide_refresh_cw), contentDescription = null, Modifier.size(18.dp)) })
        }
        HiqeoButton(
            if (state.alarmOn) "Matikan senter & sirene" else "Nyalakan senter & sirene",
            viewModel::toggleAlarm,
            variant = HiqeoButtonVariant.Secondary,
            enabled = !stopping,
            leading = { Icon(painterResource(if (state.alarmOn) R.drawable.ic_material_volume_off else R.drawable.ic_material_volume_up), contentDescription = null, Modifier.size(18.dp)) },
        )
        HiqeoButton(if (stopping) "Mematikan…" else "Matikan SOS", onStop, variant = if (unsent) HiqeoButtonVariant.Secondary else HiqeoButtonVariant.Primary, loading = stopping)
    }
}

/** Kisi 2 × 2 yang selalu tampil di posisi yang sama. Dialer dan SMS hanya terbuka terisi; pengguna yang menekan kirim. */
@Composable
private fun QuickActions(contactCount: Int, state: SosUiState, onDial: (String) -> Unit, onSms: () -> Unit, onLocate: () -> Unit) {
    val c = LocalHiqeoColors.current
    val copier = rememberCoordinateCopier()
    TelemetrySurface(Modifier.fillMaxWidth(), framed = true) {
        Text("Aksi darurat cepat", Modifier.semantics { heading() }, style = hiqeoText(14.0, FontWeight.Bold), color = c.textPrimary)
        Text("Tanpa internet. Telepon dan SMS cukup sinyal seluler.", style = hiqeoText(12.0), color = c.textSecondary)
        Spacer(Modifier.height(12.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            ActionTile(R.drawable.ic_lucide_phone_call, "Telepon $EMERGENCY_NUMBER_NATIONAL", { onDial(EMERGENCY_NUMBER_NATIONAL) }, Modifier.weight(1f), primary = true)
            ActionTile(R.drawable.ic_lucide_life_buoy, "Basarnas $EMERGENCY_NUMBER_BASARNAS", { onDial(EMERGENCY_NUMBER_BASARNAS) }, Modifier.weight(1f), primary = true)
        }
        Spacer(Modifier.height(10.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            ActionTile(R.drawable.ic_lucide_send, if (contactCount > 0) "SMS $contactCount kontak" else "SMS darurat", onSms, Modifier.weight(1f))
            val fix = state.fix
            when {
                fix != null -> ActionTile(
                    if (copier.copied) R.drawable.ic_lucide_check else R.drawable.ic_lucide_copy,
                    if (copier.copied) "Tersalin" else "Salin lokasi",
                    { copier.copy(formatSosCoordinatesForCopy(fix)) },
                    Modifier.weight(1f),
                )
                state.locating || state.phase == SosPhase.Sending -> ActionTile(R.drawable.ic_lucide_crosshair, "Mencari GPS…", {}, Modifier.weight(1f), enabled = false)
                // SOS tanpa lokasi: cari ulang lewat "Coba kirim SOS lagi", supaya posisi tampil selalu sama dengan yang dikirim.
                else -> ActionTile(R.drawable.ic_lucide_crosshair, "Cari lokasi", onLocate, Modifier.weight(1f), enabled = state.sosId == null)
            }
        }
    }
}

@Composable
private fun ActionTile(@DrawableRes icon: Int, label: String, onClick: () -> Unit, modifier: Modifier, primary: Boolean = false, enabled: Boolean = true) {
    val c = LocalHiqeoColors.current
    val interaction = remember { MutableInteractionSource() }
    val ink = if (primary) c.onPrimary else c.textPrimary
    Row(
        modifier
            .heightIn(min = 60.dp)
            .pressFeedback(interaction, enabled)
            .clip(RoundedCornerShape(18.dp))
            .background(if (primary) c.primary else c.secondary)
            .clickable(interaction, indication = null, enabled = enabled, role = Role.Button, onClick = onClick)
            .semantics { liveRegion = LiveRegionMode.Polite }
            .padding(horizontal = 12.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(painterResource(icon), contentDescription = null, Modifier.size(20.dp), tint = ink)
        ScaleDownText(label, hiqeoText(14.0, FontWeight.Bold), ink)
    }
}

/** Tangga status: jumlah baris tetap, hanya ikon dan keterangannya yang berubah. */
@Composable
private fun DeliveryCard(steps: List<SosDeliveryStep>) {
    val c = LocalHiqeoColors.current
    TelemetrySurface(Modifier.fillMaxWidth(), framed = true) {
        Text("Status pengiriman", Modifier.semantics { heading() }, style = hiqeoText(14.0, FontWeight.Bold), color = c.textPrimary)
        Spacer(Modifier.height(10.dp))
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            steps.forEach { step ->
                val (icon, tint) = when (step.state) {
                    SosStepState.Done -> R.drawable.ic_lucide_circle_check to c.successText
                    SosStepState.Waiting -> R.drawable.ic_lucide_clock to c.textPrimary
                    SosStepState.Problem -> R.drawable.ic_lucide_triangle_alert to c.warningText
                    SosStepState.Skipped -> R.drawable.ic_lucide_info to c.textSecondary
                }
                Row(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp)) {
                    Icon(painterResource(icon), contentDescription = null, Modifier.padding(top = 1.dp).size(20.dp), tint = tint)
                    Column(Modifier.weight(1f)) {
                        Text(step.title, style = hiqeoText(14.0, FontWeight.Bold, height = 1.4), color = c.textPrimary)
                        Text(step.detail, style = hiqeoText(13.0, height = 1.4), color = if (step.state == SosStepState.Problem) c.warningText else c.textSecondary)
                    }
                }
            }
        }
    }
}
