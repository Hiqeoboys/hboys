package id.nama.hiqeo.feature.tracking.ui

import android.content.Intent
import android.provider.Settings
import androidx.annotation.DrawableRes
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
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
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.R
import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.feature.map.domain.MapTrail
import id.nama.hiqeo.feature.map.domain.MountainPack
import id.nama.hiqeo.feature.map.offline.OfflinePackRepository.Companion.downloadKeyFor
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
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoTabColumn
import id.nama.hiqeo.ui.components.MenuRow
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.glass.GlassSurface
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.tabular
import java.time.Duration
import java.time.Instant
import kotlin.math.roundToInt
import kotlinx.coroutines.delay

@Composable
private fun Banner(text: String, onDismiss: (() -> Unit)? = null) {
    GlassSurface(Modifier.fillMaxWidth(), onClick = onDismiss) {
        Text(text, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.padding(HiqeoSpacing.lg))
    }
}

@Composable
private fun Card(title: String, subtitle: String?, onClick: () -> Unit) {
    GlassSurface(Modifier.fillMaxWidth(), onClick = onClick) {
        Column(Modifier.padding(horizontal = HiqeoSpacing.xl, vertical = 18.dp)) {
            Text(title, style = MaterialTheme.typography.titleMedium)
            subtitle?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = LocalHiqeoColors.current.textSecondary) }
        }
    }
}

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
            Modifier.weight(1f).padding(horizontal = HiqeoSpacing.lg),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
        ) {
            message?.let { msg ->
                item {
                    Banner(msg) {
                        message = null
                        context.startActivity(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    }
                }
            }
            when {
                pack == null -> items(packs, key = { it.id }) { p -> Card(p.name, p.subtitle) { mountainId = p.id } }
                trail == null -> items(pack.pack.trails, key = { it.id }) { t ->
                    Card(t.name, "${formatDistanceValue(t.distanceM ?: 0.0)} km · naik ${formatElevationValue(t.elevationGainM ?: 0.0)} m") { trailId = t.id }
                }
                else -> {
                    item { Checklist(pack, trail, downloadKeyFor(pack.id, trail.id) in downloaded || pack.id in downloaded, viewModel.batteryPercent()) }
                    item {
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
            Button(
                onClick = request,
                enabled = !starting && !state.isActive,
                modifier = Modifier.fillMaxWidth().padding(HiqeoSpacing.lg),
            ) { Text(if (starting) "Menyiapkan..." else "Mulai mendaki") }
        }
    }
}

@Composable
private fun Checklist(pack: MountainPack, trail: MapTrail, offlineReady: Boolean, battery: Int?) {
    val colors = LocalHiqeoColors.current
    GlassSurface(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(HiqeoSpacing.xl), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
            Text("${pack.name} · ${trail.name}", style = MaterialTheme.typography.titleMedium)
            fun line(ok: Boolean, text: String) = (if (ok) "✓ " else "! ") + text
            Text(line(offlineReady, if (offlineReady) "Peta offline tersedia" else "Peta offline belum diunduh (unduh di tab Peta)"), color = if (offlineReady) colors.successText else colors.warningText)
            Text(line(true, "Izin lokasi diminta saat mulai; notifikasi dan langkah opsional"))
            val batteryOk = battery == null || battery >= 40
            Text(line(batteryOk, battery?.let { "Baterai $it%" } ?: "Baterai tidak terbaca"), color = if (batteryOk) colors.textPrimary else colors.warningText)
        }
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

    val title = if (state.isJogging) "Jogging" else state.selection?.let { "${it.mountainName} · ${it.trailName}" } ?: "Hiking"
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar(title, onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = HiqeoSpacing.lg),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
        ) {
            (state.error ?: state.notice)?.let { Banner(it, viewModel::clearMessages) }
            if (state.isActive && !state.isJogging || descent != null) {
                Button(
                    onClick = onSos,
                    colors = ButtonDefaults.buttonColors(containerColor = MaterialTheme.colorScheme.error),
                    modifier = Modifier.fillMaxWidth(),
                ) { Text("SOS Darurat") }
            }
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
        AlertDialog(
            onDismissRequest = {},
            title = { Text("Sampai di Puncak!") },
            text = { Text("Pendakian tersimpan. Hati-hati saat turun.") },
            confirmButton = { TextButton(onClick = viewModel::startDescent, enabled = state.route?.startPoint != null) { Text("Mulai turun") } },
            dismissButton = {
                TextButton(onClick = {
                    viewModel.close()
                    onClosed()
                }) { Text("Tutup") }
            },
        )
    }
    if (descent?.arrived == true) {
        AlertDialog(
            onDismissRequest = {},
            title = { Text("Sampai di Basecamp!") },
            text = { Text("Selamat, kamu sudah kembali dengan selamat.") },
            confirmButton = {
                TextButton(onClick = {
                    viewModel.close()
                    onClosed()
                }) { Text("Tutup") }
            },
        )
    }
}

@Composable
private fun StopDialog(state: TrackingUiState, onDismiss: () -> Unit, onStop: () -> Unit, onDiscard: () -> Unit) {
    val distance = state.status?.distanceM ?: 0.0
    if (!isValidSessionDistance(state.activityType, distance)) {
        AlertDialog(
            onDismissRequest = onDismiss,
            title = { Text("Sesi terlalu pendek") },
            text = { Text(shortSessionConfirmMessage(state.activityType, distance)) },
            confirmButton = { TextButton(onClick = onDiscard) { Text("Akhiri tanpa simpan") } },
            dismissButton = { TextButton(onClick = onDismiss) { Text("Lanjut merekam") } },
        )
        return
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(if (state.isJogging) "Selesaikan jogging?" else "Belum sampai puncak") },
        text = {
            Text(if (state.isJogging) "Sesi jogging akan disimpan ke riwayat." else "Puncak belum terdeteksi. Akhiri pendakian dan simpan ke riwayat?")
        },
        confirmButton = { TextButton(onClick = onStop) { Text("Selesai") } },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Batal") } },
    )
}

@Composable
private fun Controls(state: TrackingUiState, descentActive: Boolean, onPause: () -> Unit, onResume: () -> Unit, onStop: () -> Unit, onClose: () -> Unit) {
    Row(Modifier.fillMaxWidth().padding(HiqeoSpacing.lg), horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md)) {
        when {
            descentActive || state.phase == TrackingPhase.Finished || state.phase == TrackingPhase.Idle || state.phase == TrackingPhase.Error ->
                Button(onClick = onClose, modifier = Modifier.weight(1f)) { Text("Tutup") }
            else -> {
                val paused = state.phase == TrackingPhase.Paused
                OutlinedButton(onClick = if (paused) onResume else onPause, enabled = state.phase == TrackingPhase.Recording || paused, modifier = Modifier.weight(1f)) {
                    Text(if (paused) "Lanjutkan" else "Jeda")
                }
                Button(onClick = onStop, enabled = state.phase == TrackingPhase.Recording || paused, modifier = Modifier.weight(1f)) {
                    Text(if (state.phase == TrackingPhase.Stopping) "Menyimpan..." else "Selesai")
                }
            }
        }
    }
}

@Composable
private fun LivePanel(state: TrackingUiState, now: Instant) {
    val status = state.status
    val colors = LocalHiqeoColors.current
    val moving = liveMovingSeconds(status, state.statusReceivedAt, now)
    if (!state.isJogging) {
        TrackCanvas(state.route?.positions.orEmpty(), state.track)
        state.progress?.let { Text("${it.percent}% menuju ${it.nextPostName}", style = MaterialTheme.typography.titleMedium) }
    }
    val phaseText = when (state.phase) {
        TrackingPhase.Preparing -> "Menunggu sinyal GPS..."
        TrackingPhase.Paused -> "Dijeda"
        TrackingPhase.Stopping -> "Menyimpan..."
        TrackingPhase.Finished -> "Sesi tersimpan"
        else -> if (status?.hasValidFix == true) "Merekam" else "Menunggu sinyal GPS..."
    }
    Text(phaseText, color = colors.textSecondary)
    Text(formatTimer(moving), style = MaterialTheme.typography.displayMedium.tabular())
    val distance = status?.distanceM ?: 0.0
    val stats = buildList {
        add("Jarak" to if (state.isJogging) "${formatJoggingDistanceKm(distance)} km" else "${formatDistanceValue(distance)} km")
        if (state.isJogging) {
            add("Pace" to "${formatPaceValue(status?.paceSecPerKm)} /km")
        } else {
            add("Vertikal" to (status?.verticalSpeedMph?.let { "${it.roundToInt()} m/jam" } ?: "—"))
            add("Naik" to "${formatElevationValue(status?.elevationGainM ?: 0.0)} m")
            add("Turun" to "${formatElevationValue(status?.elevationLossM ?: 0.0)} m")
            add("Ketinggian" to (status?.lastPoint?.altitudeM?.let { "${formatElevationValue(it)} mdpl" } ?: "—"))
        }
        add("Langkah" to (state.steps?.toString() ?: "—"))
        add("Kalori" to if ((status?.kcalPerKg ?: 0.0) > 0) "${(status!!.kcalPerKg * 65).roundToInt()} kkal" else "—")
        add("Akurasi GPS" to (status?.lastPoint?.accuracyM?.takeIf { it.isFinite() }?.let { "±${it.roundToInt()} m" } ?: "—"))
    }
    stats.chunked(2).forEach { row ->
        Row(horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md)) {
            row.forEach { (label, value) ->
                GlassSurface(Modifier.weight(1f)) {
                    Column(Modifier.padding(HiqeoSpacing.lg)) {
                        Text(label, style = MaterialTheme.typography.labelMedium, color = colors.textSecondary)
                        Text(value, style = MaterialTheme.typography.titleLarge.tabular())
                    }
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
    TrackCanvas(state.route?.positions.orEmpty(), state.track)
    Text("Mode turun", style = MaterialTheme.typography.titleLarge)
    Text("${descent.progress.percent}% menuju ${descent.progress.nextPostName}", style = MaterialTheme.typography.titleMedium)
    Text("Mode turun tidak merekam sesi baru.", color = LocalHiqeoColors.current.textSecondary)
}

/** Pratinjau rute GPX dan jejak terekam tanpa peta dasar, cukup untuk orientasi saat offline. */
@Composable
private fun TrackCanvas(route: List<LatLng>, track: List<LatLng>) {
    val colors = LocalHiqeoColors.current
    val all = route + track
    GlassSurface(Modifier.fillMaxWidth().height(220.dp)) {
        if (all.size < 2) {
            Text("Jejak muncul setelah GPS terkunci", modifier = Modifier.align(Alignment.Center), color = colors.textSecondary)
            return@GlassSurface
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
            line(route, colors.secondary, 6f)
            line(track, colors.primary, 8f)
            track.lastOrNull()?.let { drawCircle(colors.primary, 12f, project(it)) }
        }
    }
}
