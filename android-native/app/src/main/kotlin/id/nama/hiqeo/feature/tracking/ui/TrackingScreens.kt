package id.nama.hiqeo.feature.tracking.ui

import android.content.Intent
import android.provider.Settings
import androidx.annotation.DrawableRes
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.R
import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.feature.map.offline.OfflinePackRepository.Companion.downloadKeyFor
import id.nama.hiqeo.feature.safety.ui.SlideToConfirm
import id.nama.hiqeo.feature.tracking.application.TrackingPhase
import id.nama.hiqeo.feature.tracking.application.TrackingStopOutcome
import id.nama.hiqeo.feature.tracking.application.TrackingUiState
import id.nama.hiqeo.feature.tracking.application.liveMovingSeconds
import id.nama.hiqeo.feature.tracking.domain.formatDistanceValue
import id.nama.hiqeo.feature.tracking.domain.formatElevationValue
import id.nama.hiqeo.feature.tracking.domain.formatJoggingDistanceKm
import id.nama.hiqeo.feature.tracking.domain.formatPaceValue
import id.nama.hiqeo.feature.tracking.domain.formatTimer
import id.nama.hiqeo.feature.tracking.domain.isValidSessionDistance
import id.nama.hiqeo.feature.tracking.domain.shortSessionConfirmMessage
import id.nama.hiqeo.feature.weather.ui.WeatherGlanceCard
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.DotMatrixText
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoDialog
import id.nama.hiqeo.ui.components.HiqeoTabColumn
import id.nama.hiqeo.ui.components.MenuRow
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.components.pressFeedback
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.tabular
import java.time.Duration
import java.time.Instant
import kotlin.math.roundToInt
import kotlinx.coroutines.delay

/** Tab Lacak: pilih Hiking (lewat Siap Naik) atau Jogging, dan lanjutkan sesi aktif. */
@Composable
fun LacakHomeScreen(onHiking: () -> Unit, onOpenLive: (jogging: Boolean) -> Unit, onRiwayat: () -> Unit, viewModel: TrackingViewModel = hiltViewModel()) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    var message by remember { mutableStateOf<String?>(null) }
    val requestJogging = rememberTrackingPermissionRequest { readiness ->
        message = readinessMessage(readiness)
        if (message == null) {
            viewModel.startJogging()
            onOpenLive(true)
        }
    }
    SnackbarEffect(message ?: state.error ?: state.notice) {
        message = null
        viewModel.clearMessages()
    }
    HiqeoTabColumn("Track") {
        if (state.isActive) {
            item(key = "active") { ActiveSessionBanner(state.isJogging) { onOpenLive(state.isJogging) } }
        } else {
            item(key = "modes") {
                Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md)) {
                    ModeCard(MeshPalette.ApricotRidge, R.drawable.ic_lucide_mountain, "Hiking", "Pilih gunung dan jalur di Siap Naik", Modifier.weight(1f).fillMaxHeight(), onHiking)
                    ModeCard(MeshPalette.AquaSprint, R.drawable.ic_lucide_footprints, "Jogging", "Mulai rekam jogging sekarang", Modifier.weight(1f).fillMaxHeight(), requestJogging)
                }
            }
        }
        item(key = "history") { MenuRow(R.drawable.ic_lucide_history, "Riwayat", onRiwayat, subtitle = "Semua sesi hiking dan jogging") }
    }
}

@Composable
private fun ModeCard(palette: MeshPalette, @DrawableRes icon: Int, title: String, subtitle: String, modifier: Modifier, onClick: () -> Unit) {
    GradientCard(palette, modifier, onClick = onClick, onClickLabel = "Mulai $title", radius = 24.dp, padding = PaddingValues(18.dp)) {
        Row(Modifier.fillMaxWidth()) {
            Icon(painterResource(icon), contentDescription = null, Modifier.size(28.dp), tint = MeshInk.primary)
            Spacer(Modifier.weight(1f))
            Icon(painterResource(R.drawable.ic_lucide_arrow_up_right), contentDescription = null, Modifier.size(20.dp), tint = MeshInk.secondary)
        }
        Spacer(Modifier.weight(1f).heightIn(min = 36.dp))
        Text(title, style = MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.ExtraBold), color = MeshInk.primary)
        Spacer(Modifier.height(4.dp))
        Text(subtitle, style = MaterialTheme.typography.bodySmall, color = MeshInk.secondary, minLines = 2)
    }
}

@Composable
private fun ActiveSessionBanner(jogging: Boolean, onClick: () -> Unit) {
    val colors = LocalHiqeoColors.current
    TelemetrySurface(Modifier.fillMaxWidth(), framed = true, onClick = onClick, onClickLabel = "Kembali ke rekaman", radius = 22.dp) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md)) {
            Box(Modifier.size(44.dp).background(colors.primary, CircleShape), contentAlignment = Alignment.Center) {
                Icon(painterResource(R.drawable.ic_lucide_activity), contentDescription = null, Modifier.size(22.dp), tint = colors.onPrimary)
            }
            Column(Modifier.weight(1f)) {
                Text(if (jogging) "Jogging sedang berjalan" else "Pendakian sedang berjalan", style = MaterialTheme.typography.titleMedium)
                Text("Ketuk untuk kembali ke rekaman", style = MaterialTheme.typography.bodySmall, color = colors.textSecondary)
            }
            Icon(painterResource(R.drawable.ic_lucide_chevron_right), contentDescription = null, Modifier.size(18.dp), tint = colors.textSecondary)
        }
    }
}

@Composable
fun SiapNaikScreen(onBack: () -> Unit, onStarted: () -> Unit, onOpenPaywall: () -> Unit, viewModel: TrackingViewModel = hiltViewModel()) {
    val packs by viewModel.packs.collectAsStateWithLifecycle()
    val downloaded by viewModel.downloadedPacks.collectAsStateWithLifecycle()
    val starting by viewModel.starting.collectAsStateWithLifecycle()
    val state by viewModel.state.collectAsStateWithLifecycle()
    val plusAccess by viewModel.plusAccess.collectAsStateWithLifecycle()
    val weatherState by viewModel.weatherState.collectAsStateWithLifecycle()
    var mountainId by rememberSaveable { mutableStateOf<String?>(null) }
    var trailId by rememberSaveable { mutableStateOf<String?>(null) }
    var message by remember { mutableStateOf<String?>(null) }
    val context = LocalContext.current
    val pack = packs.firstOrNull { it.id == mountainId }
    val trail = pack?.pack?.trailById(trailId.orEmpty())
    val request = rememberTrackingPermissionRequest { readiness ->
        message = readinessMessage(readiness)
        if (message == null && pack != null && trail != null) viewModel.startHiking(pack, trail)
    }
    LaunchedEffect(state.phase) { if (state.phase == TrackingPhase.Preparing || state.phase == TrackingPhase.Recording) onStarted() }
    LaunchedEffect(pack?.id, trail?.id, plusAccess.hasPlus) {
        if (pack != null && trail != null) viewModel.loadWeather(pack, trail)
    }

    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar("Siap Naik", onBack = if (trail != null || pack != null) ({ if (trailId != null) trailId = null else mountainId = null }) else onBack)
        LazyColumn(
            Modifier.weight(1f).hiqeoContentWidth(),
            contentPadding = PaddingValues(start = 20.dp, end = 20.dp, bottom = HiqeoSpacing.lg),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
        ) {
            message?.let { msg ->
                item(key = "message") {
                    TelemetrySurface(
                        Modifier.fillMaxWidth(),
                        framed = true,
                        onClick = {
                            message = null
                            context.startActivity(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        },
                        onClickLabel = "Buka pengaturan lokasi",
                        radius = 20.dp,
                        padding = PaddingValues(14.dp),
                    ) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md)) {
                            Icon(painterResource(R.drawable.ic_lucide_map_pin_off), contentDescription = null, Modifier.size(20.dp), tint = LocalHiqeoColors.current.warningText)
                            Text(msg, Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium, color = LocalHiqeoColors.current.warningText)
                        }
                    }
                }
            }
            when {
                pack == null -> {
                    item(key = "step") { StepCaption("LANGKAH 1 DARI 3", "Pilih gunung") }
                    items(packs, key = { it.id }) { p -> MenuRow(R.drawable.ic_lucide_mountain_snow, p.name, { mountainId = p.id }, subtitle = p.subtitle) }
                }
                trail == null -> {
                    item(key = "picked") { SelectionCard("GUNUNG TERPILIH", pack.name, pack.subtitle) }
                    item(key = "step") { StepCaption("LANGKAH 2 DARI 3", "Pilih jalur") }
                    items(pack.pack.trails, key = { it.id }) { t ->
                        MenuRow(R.drawable.ic_lucide_route, t.name, { trailId = t.id }, subtitle = "${formatDistanceValue(t.distanceM ?: 0.0)} km · naik ${formatElevationValue(t.elevationGainM ?: 0.0)} m")
                    }
                }
                else -> {
                    item(key = "picked") {
                        SelectionCard(
                            "SIAP NAIK",
                            "${pack.name} · ${trail.name}",
                            "${formatDistanceValue(trail.distanceM ?: 0.0)} km · naik ${formatElevationValue(trail.elevationGainM ?: 0.0)} m",
                        )
                    }
                    item(key = "step") { StepCaption("LANGKAH 3 DARI 3", "Periksa sebelum mulai") }
                    item(key = "checklist") { Checklist(downloadKeyFor(pack.id, trail.id) in downloaded || pack.id in downloaded, viewModel.batteryPercent()) }
                    item(key = "weather") {
                        WeatherGlanceCard(
                            state = weatherState,
                            onRetry = { viewModel.loadWeather(pack, trail, forceRefresh = true) },
                            onRefresh = { viewModel.loadWeather(pack, trail, forceRefresh = true) },
                            onOpenPaywall = onOpenPaywall,
                        )
                    }
                }
            }
        }
        if (pack != null && trail != null) {
            SlideToConfirm(
                label = if (starting) "Menyiapkan..." else "Geser untuk mulai mendaki",
                confirmText = "Mulai merekam pendakian ${pack.name} lewat jalur ${trail.name}?",
                onConfirm = request,
                enabled = !starting && !state.isActive,
                color = LocalHiqeoColors.current.primary,
                icon = R.drawable.ic_lucide_footprints,
                modifier = Modifier.hiqeoContentWidth().padding(horizontal = 20.dp, vertical = HiqeoSpacing.md),
            )
        }
    }
}

@Composable
private fun StepCaption(step: String, title: String) {
    Column(Modifier.padding(top = HiqeoSpacing.sm)) {
        Text(step, style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.ExtraBold, letterSpacing = 1.2.sp), color = LocalHiqeoColors.current.textSecondary)
        Text(title, Modifier.semantics { heading() }, style = MaterialTheme.typography.titleLarge)
    }
}

/** Kartu pilihan `periwinkleCrest` (gunung/jalur terpilih). */
@Composable
private fun SelectionCard(overline: String, title: String, subtitle: String) {
    GradientCard(MeshPalette.PeriwinkleCrest, Modifier.fillMaxWidth(), radius = 24.dp, padding = PaddingValues(18.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(overline, style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.ExtraBold, letterSpacing = 1.2.sp), color = MeshInk.secondary)
                Spacer(Modifier.height(4.dp))
                Text(title, style = MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.ExtraBold), color = MeshInk.primary)
                Text(subtitle, style = MaterialTheme.typography.bodySmall.tabular(), color = MeshInk.secondary)
            }
            Icon(painterResource(R.drawable.ic_lucide_mountain), contentDescription = null, Modifier.size(30.dp), tint = MeshInk.primary)
        }
    }
}

@Composable
private fun Checklist(offlineReady: Boolean, battery: Int?) {
    val batteryOk = battery == null || battery >= 40
    TelemetrySurface(Modifier.fillMaxWidth(), framed = true, radius = 22.dp, padding = PaddingValues(horizontal = 16.dp, vertical = 8.dp)) {
        CheckRow(offlineReady, if (offlineReady) "Peta offline tersedia" else "Peta offline belum diunduh (unduh di tab Peta)")
        CheckRow(true, "Izin lokasi diminta saat mulai; notifikasi dan langkah opsional")
        CheckRow(batteryOk, battery?.let { "Baterai $it%" } ?: "Baterai tidak terbaca")
    }
}

@Composable
private fun CheckRow(ok: Boolean, text: String) {
    val colors = LocalHiqeoColors.current
    Row(
        Modifier.fillMaxWidth().padding(vertical = 8.dp).semantics(mergeDescendants = true) { stateDescription = if (ok) "Siap" else "Perlu perhatian" },
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
    ) {
        Icon(
            painterResource(if (ok) R.drawable.ic_lucide_circle_check else R.drawable.ic_lucide_triangle_alert),
            contentDescription = null,
            Modifier.size(20.dp),
            tint = if (ok) colors.successText else colors.warningText,
        )
        Text(text, Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium, color = if (ok) colors.textPrimary else colors.warningText)
    }
}

/** Rekaman live (hiking atau jogging), konfirmasi selesai, dialog puncak, dan mode turun. */
@Composable
fun LiveTrackingScreen(onBack: () -> Unit, onClosed: () -> Unit, onSos: () -> Unit, viewModel: TrackingViewModel = hiltViewModel()) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val descent by viewModel.descent.collectAsStateWithLifecycle()
    val now by produceState(Instant.now()) {
        while (true) {
            delay(1_000)
            value = Instant.now()
        }
    }
    var confirmStop by remember { mutableStateOf(false) }
    // Mode turun berhenti di TrackingViewModel.onCleared, bukan saat layar ini tertutup layar SOS atau dirotasi.
    LaunchedEffect(state.lastOutcome) {
        if (state.lastOutcome == TrackingStopOutcome.DiscardedTooShort) onClosed()
    }
    SnackbarEffect(state.error ?: state.notice, viewModel::clearMessages)

    val title = if (state.isJogging) "Jogging" else state.selection?.let { "${it.mountainName} · ${it.trailName}" } ?: "Hiking"
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar(title, onBack, trailing = if (state.isActive && !state.isJogging || descent != null) ({ SosPill(onSos) }) else null)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).hiqeoContentWidth().padding(horizontal = 20.dp),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
        ) {
            if (descent != null) {
                DescentPanel(state, descent!!)
            } else {
                LivePanel(state, now)
            }
        }
        Controls(state, descentActive = descent != null, onPause = viewModel::pause, onResume = viewModel::resume, onStop = { confirmStop = true }, onClose = {
            viewModel.close()
            onClosed()
        })
    }

    if (confirmStop) {
        StopDialog(state, onDismiss = { confirmStop = false }, onStop = {
            confirmStop = false
            viewModel.stop()
        }, onDiscard = {
            confirmStop = false
            viewModel.stop()
        })
    }
    if (state.phase == TrackingPhase.Finished && state.summitReached && descent == null) {
        HiqeoDialog(
            title = "Sampai di Puncak!",
            message = "Pendakian tersimpan. Hati-hati saat turun.",
            confirmLabel = "Mulai turun",
            onConfirm = viewModel::startDescent,
            onDismiss = {
                viewModel.close()
                onClosed()
            },
            dismissLabel = "Tutup",
            icon = R.drawable.ic_lucide_mountain_snow,
            confirmEnabled = state.route?.startPoint != null,
            dismissible = false,
        )
    }
    if (descent?.arrived == true) {
        HiqeoDialog(
            title = "Sampai di Basecamp!",
            message = "Selamat, kamu sudah kembali dengan selamat.",
            confirmLabel = "Tutup",
            onConfirm = {
                viewModel.close()
                onClosed()
            },
            onDismiss = {},
            dismissLabel = null,
            icon = R.drawable.ic_lucide_tent,
            dismissible = false,
        )
    }
}

/** Pil SOS `warning` di header Lacak Live. */
@Composable
private fun SosPill(onSos: () -> Unit) {
    val colors = LocalHiqeoColors.current
    Row(
        Modifier
            .heightIn(min = 44.dp)
            .clip(CircleShape)
            .background(colors.warning)
            .clickable(onClickLabel = "Buka SOS Darurat", role = Role.Button, onClick = onSos)
            .padding(horizontal = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(painterResource(R.drawable.ic_lucide_siren), contentDescription = null, Modifier.size(18.dp), tint = Color.White)
        Spacer(Modifier.width(6.dp))
        Text("SOS", style = MaterialTheme.typography.labelLarge.copy(fontWeight = FontWeight.ExtraBold), color = Color.White)
    }
}

@Composable
private fun StopDialog(state: TrackingUiState, onDismiss: () -> Unit, onStop: () -> Unit, onDiscard: () -> Unit) {
    val distance = state.status?.distanceM ?: 0.0
    if (!isValidSessionDistance(state.activityType, distance)) {
        HiqeoDialog(
            title = "Sesi terlalu pendek",
            message = shortSessionConfirmMessage(state.activityType, distance),
            confirmLabel = "Lanjut merekam",
            onConfirm = onDismiss,
            onDismiss = onDismiss,
            dismissLabel = "Akhiri tanpa simpan",
            onSecondary = onDiscard,
            icon = R.drawable.ic_lucide_ruler,
        )
        return
    }
    HiqeoDialog(
        title = if (state.isJogging) "Selesaikan jogging?" else "Belum sampai puncak",
        message = if (state.isJogging) "Sesi jogging akan disimpan ke riwayat." else "Puncak belum terdeteksi. Akhiri pendakian dan simpan ke riwayat?",
        confirmLabel = "Selesai",
        onConfirm = onStop,
        onDismiss = onDismiss,
        icon = R.drawable.ic_lucide_square,
    )
}

/** Kontrol bulat: jeda/lanjut dan selesai; tombol Tutup setelah sesi berakhir. */
@Composable
private fun Controls(state: TrackingUiState, descentActive: Boolean, onPause: () -> Unit, onResume: () -> Unit, onStop: () -> Unit, onClose: () -> Unit) {
    Box(Modifier.fillMaxWidth().hiqeoContentWidth().padding(horizontal = 20.dp, vertical = HiqeoSpacing.md)) {
        when {
            descentActive || state.phase == TrackingPhase.Finished || state.phase == TrackingPhase.Idle || state.phase == TrackingPhase.Error ->
                HiqeoButton("Tutup", onClose)
            else -> {
                val paused = state.phase == TrackingPhase.Paused
                val active = state.phase == TrackingPhase.Recording || paused
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceEvenly) {
                    RoundControl(
                        if (paused) R.drawable.ic_lucide_play else R.drawable.ic_lucide_pause,
                        if (paused) "Lanjutkan" else "Jeda",
                        if (paused) onResume else onPause,
                        enabled = active,
                        primary = false,
                    )
                    RoundControl(R.drawable.ic_lucide_square, if (state.phase == TrackingPhase.Stopping) "Menyimpan..." else "Selesai", onStop, enabled = active, primary = true)
                }
            }
        }
    }
}

@Composable
private fun RoundControl(@DrawableRes icon: Int, label: String, onClick: () -> Unit, enabled: Boolean, primary: Boolean) {
    val colors = LocalHiqeoColors.current
    val interaction = remember { MutableInteractionSource() }
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        Box(
            Modifier
                .pressFeedback(interaction, enabled)
                .size(68.dp)
                .clip(CircleShape)
                .background(if (primary) colors.primary else colors.secondary)
                .clickable(interaction, indication = null, enabled = enabled, onClickLabel = label, role = Role.Button, onClick = onClick),
            contentAlignment = Alignment.Center,
        ) {
            Icon(painterResource(icon), contentDescription = null, Modifier.size(26.dp), tint = if (primary) colors.onPrimary else colors.textPrimary)
        }
        Spacer(Modifier.height(6.dp))
        Text(label, style = MaterialTheme.typography.labelMedium, color = colors.textSecondary)
    }
}

@Composable
private fun LivePanel(state: TrackingUiState, now: Instant) {
    val status = state.status
    val colors = LocalHiqeoColors.current
    val moving = liveMovingSeconds(status, state.statusReceivedAt, now)
    val phaseText = when (state.phase) {
        TrackingPhase.Preparing -> "Menunggu sinyal GPS..."
        TrackingPhase.Paused -> "Dijeda"
        TrackingPhase.Stopping -> "Menyimpan..."
        TrackingPhase.Finished -> "Sesi tersimpan"
        else -> if (status?.hasValidFix == true) "Merekam" else "Menunggu sinyal GPS..."
    }
    GradientCard(if (state.isJogging) MeshPalette.JadePulse else MeshPalette.RosewoodSummit, Modifier.fillMaxWidth(), radius = 26.dp) {
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
            Text(
                phaseText.uppercase(),
                Modifier.semantics { liveRegion = LiveRegionMode.Polite },
                style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.ExtraBold, letterSpacing = 1.2.sp),
                color = MeshInk.secondary,
            )
            Spacer(Modifier.height(12.dp))
            val timer = formatTimer(moving)
            DotMatrixText(timer, dot = 4.dp, gap = 1.2.dp, letterSpacing = 3.dp, color = MeshInk.primary, contentDescription = "Waktu bergerak $timer")
            state.progress?.takeIf { !state.isJogging }?.let {
                Spacer(Modifier.height(12.dp))
                Text("${it.percent}% menuju ${it.nextPostName}", style = MaterialTheme.typography.titleSmall, color = MeshInk.primary, textAlign = TextAlign.Center)
            }
        }
    }
    if (!state.isJogging) TrackCanvas(state.route?.positions.orEmpty(), state.track)
    val distance = status?.distanceM ?: 0.0
    val stats = buildList {
        add(Triple(R.drawable.ic_lucide_ruler, "Jarak", if (state.isJogging) "${formatJoggingDistanceKm(distance)} km" else "${formatDistanceValue(distance)} km"))
        if (state.isJogging) {
            add(Triple(R.drawable.ic_lucide_gauge, "Pace", "${formatPaceValue(status?.paceSecPerKm)} /km"))
        } else {
            add(Triple(R.drawable.ic_lucide_gauge, "Vertikal", status?.verticalSpeedMph?.let { "${it.roundToInt()} m/jam" } ?: "—"))
            add(Triple(R.drawable.ic_lucide_arrow_up, "Naik", "${formatElevationValue(status?.elevationGainM ?: 0.0)} m"))
            add(Triple(R.drawable.ic_lucide_arrow_down, "Turun", "${formatElevationValue(status?.elevationLossM ?: 0.0)} m"))
            add(Triple(R.drawable.ic_lucide_mountain, "Ketinggian", status?.lastPoint?.altitudeM?.let { "${formatElevationValue(it)} mdpl" } ?: "—"))
        }
        add(Triple(R.drawable.ic_lucide_footprints, "Langkah", state.steps?.toString() ?: "—"))
        add(Triple(R.drawable.ic_lucide_flame, "Kalori", if ((status?.kcalPerKg ?: 0.0) > 0) "${(status!!.kcalPerKg * 65).roundToInt()} kkal" else "—"))
        add(Triple(R.drawable.ic_lucide_crosshair, "Akurasi GPS", status?.lastPoint?.accuracyM?.takeIf { it.isFinite() }?.let { "±${it.roundToInt()} m" } ?: "—"))
    }
    stats.chunked(2).forEach { row ->
        Row(Modifier.height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md)) {
            row.forEach { (icon, label, value) ->
                TelemetrySurface(Modifier.weight(1f).fillMaxHeight().semantics(mergeDescendants = true) {}, framed = true, radius = 18.dp, padding = PaddingValues(14.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(painterResource(icon), contentDescription = null, Modifier.size(15.dp), tint = colors.textSecondary)
                        Spacer(Modifier.width(6.dp))
                        Text(label, style = MaterialTheme.typography.labelMedium, color = colors.textSecondary)
                    }
                    Spacer(Modifier.height(6.dp))
                    Text(value, style = MaterialTheme.typography.titleLarge.tabular())
                }
            }
            if (row.size == 1) Spacer(Modifier.weight(1f))
        }
    }
    status?.lastValidFixAtUtc?.let { fixAt ->
        val age = Duration.between(fixAt, now).seconds
        if (age >= 10 && state.phase == TrackingPhase.Recording) Text("Fix GPS terakhir $age detik lalu", color = colors.warningText)
    }
}

@Composable
private fun DescentPanel(state: TrackingUiState, descent: DescentState) {
    GradientCard(MeshPalette.RosewoodSummit, Modifier.fillMaxWidth(), radius = 26.dp) {
        Text("MODE TURUN", style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.ExtraBold, letterSpacing = 1.2.sp), color = MeshInk.secondary)
        Spacer(Modifier.height(6.dp))
        Text("${descent.progress.percent}% menuju ${descent.progress.nextPostName}", style = MaterialTheme.typography.titleLarge, color = MeshInk.primary)
        Spacer(Modifier.height(4.dp))
        Text("Mode turun tidak merekam sesi baru.", style = MaterialTheme.typography.bodySmall, color = MeshInk.secondary)
    }
    TrackCanvas(state.route?.positions.orEmpty(), state.track)
}

/** Pratinjau rute GPX dan jejak terekam tanpa peta dasar, cukup untuk orientasi saat offline. */
@Composable
private fun TrackCanvas(route: List<LatLng>, track: List<LatLng>) {
    val colors = LocalHiqeoColors.current
    val all = route + track
    // Open Canvas: jejak langsung di atas latar (tanpa kartu), rute GPX abu-abu, jejak terekam warna primer.
    Box(Modifier.fillMaxWidth().height(220.dp).semantics { contentDescription = "Pratinjau jejak" }) {
        if (all.size < 2) {
            Text("Jejak muncul setelah GPS terkunci", modifier = Modifier.align(Alignment.Center), color = colors.textSecondary)
            return@Box
        }
        val minLat = all.minOf { it.lat }
        val maxLat = all.maxOf { it.lat }
        val minLon = all.minOf { it.lon }
        val maxLon = all.maxOf { it.lon }
        Canvas(Modifier.fillMaxSize().padding(HiqeoSpacing.lg)) {
            val cosLat = kotlin.math.cos(Math.toRadians((minLat + maxLat) / 2))
            val spanX = ((maxLon - minLon) * cosLat).coerceAtLeast(1e-9)
            val spanY = (maxLat - minLat).coerceAtLeast(1e-9)
            val scale = minOf(size.width / spanX, size.height / spanY)
            val offsetX = (size.width - spanX * scale) / 2
            val offsetY = (size.height - spanY * scale) / 2
            fun project(p: LatLng) = Offset(
                (offsetX + (p.lon - minLon) * cosLat * scale).toFloat(),
                (offsetY + (maxLat - p.lat) * scale).toFloat(),
            )
            fun line(points: List<LatLng>, color: Color, width: Float) {
                if (points.size < 2) return
                val path = Path().apply {
                    val first = project(points.first())
                    moveTo(first.x, first.y)
                    points.drop(1).forEach { val o = project(it); lineTo(o.x, o.y) }
                }
                drawPath(path, color, style = Stroke(width))
            }
            line(route, colors.textSecondary.copy(alpha = 0.45f), 6f)
            line(track, colors.primary, 8f)
            track.lastOrNull()?.let { drawCircle(colors.primary, 12f, project(it)) }
        }
    }
}
