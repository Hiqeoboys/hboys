package id.nama.hiqeo.feature.tracking.ui

import androidx.activity.compose.BackHandler
import androidx.annotation.DrawableRes
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.R
import id.nama.hiqeo.core.format.groupDigits
import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.feature.plus.ui.PlusNotice
import id.nama.hiqeo.feature.safety.ui.SOS_RED
import id.nama.hiqeo.feature.tracking.application.TrackingPhase
import id.nama.hiqeo.feature.tracking.application.TrackingStopOutcome
import id.nama.hiqeo.feature.tracking.application.TrackingUiState
import id.nama.hiqeo.feature.tracking.application.liveMovingSeconds
import id.nama.hiqeo.feature.tracking.domain.DEFAULT_WEIGHT_KG
import id.nama.hiqeo.feature.tracking.domain.formatDistanceValue
import id.nama.hiqeo.feature.tracking.domain.formatElevationValue
import id.nama.hiqeo.feature.tracking.domain.formatJoggingDistanceKm
import id.nama.hiqeo.feature.tracking.domain.formatPaceValue
import id.nama.hiqeo.feature.tracking.domain.formatTimer
import id.nama.hiqeo.feature.tracking.domain.formatVerticalSpeedValue
import id.nama.hiqeo.feature.tracking.domain.hasGpsFix
import id.nama.hiqeo.feature.tracking.domain.hikingVerticalScale
import id.nama.hiqeo.feature.tracking.domain.isValidSessionDistance
import id.nama.hiqeo.feature.tracking.domain.joggingPaceScale
import id.nama.hiqeo.feature.tracking.domain.livePace
import id.nama.hiqeo.feature.tracking.domain.shortSessionConfirmMessage
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.DotMatrixText
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoDialog
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.components.TwoColumnRow
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.components.pressFeedback
import id.nama.hiqeo.ui.components.scaleDownToWidth
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.HiqeoMotion
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.accentTeal
import id.nama.hiqeo.ui.theme.analytics
import id.nama.hiqeo.ui.theme.emerald
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
import java.time.Duration
import java.time.Instant
import kotlin.math.max
import kotlin.math.roundToInt
import kotlinx.coroutines.delay

/**
 * Rekaman live (port `tracking_page.dart`): hero waktu, pengukur garis, dan rincian bergulir; jarak dan kontrol menetap
 * di dok bawah. [prepareJogging] membuka layar siap mulai jogging sebelum ada sesi.
 */
@Composable
fun LiveTrackingScreen(prepareJogging: Boolean, onBack: () -> Unit, onClosed: () -> Unit, onSos: () -> Unit, viewModel: TrackingViewModel = hiltViewModel()) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val descent by viewModel.descent.collectAsStateWithLifecycle()
    val now by produceState(Instant.now()) {
        while (true) {
            delay(1_000)
            value = Instant.now()
        }
    }
    var confirmStop by remember { mutableStateOf(false) }
    val requestJogging = rememberTrackingPermissionRequest(viewModel::startJogging)
    val ready = prepareJogging && (state.phase == TrackingPhase.Idle || state.phase == TrackingPhase.Error)
    val jogging = ready || state.isJogging
    // Jogging baru dihitung setelah GPS terkunci; sampai saat itu sesi bisa dibatalkan tanpa konfirmasi.
    val searching = jogging && (state.phase == TrackingPhase.Preparing || state.phase == TrackingPhase.Recording) && !hasGpsFix(state.status)
    // `status` terisi setelah service benar-benar memegang sesi, jadi pembatalan tidak balapan dengan start.
    val canCancel = searching && state.status != null
    val cancelSearch = {
        viewModel.discard()
        onClosed()
    }
    BackHandler(enabled = canCancel, onBack = cancelSearch)
    // Mode turun berhenti di TrackingViewModel.onCleared, bukan saat layar ini tertutup layar SOS atau dirotasi.
    LaunchedEffect(state.lastOutcome) {
        if (state.lastOutcome == TrackingStopOutcome.DiscardedTooShort) onClosed()
    }
    SnackbarEffect(state.error ?: state.notice, viewModel::clearMessages)

    val place = state.selection?.takeIf { !jogging }
    val close = {
        viewModel.close()
        onClosed()
    }
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar(
            title = if (jogging) "Tracking Jogging" else "Tracking Hiking",
            onBack = if (canCancel) cancelSearch else onBack,
            subtitle = place?.let { "${it.mountainName} · ${it.trailName}" },
            trailing = if (state.isActive && !jogging || descent != null) ({ SosPill(onSos) }) else null,
        )
        val panel = @Composable { modifier: Modifier ->
            BoxWithConstraints(modifier) {
                // Isi minimal setinggi layar, supaya kartu Langkah dan Kalori mengisi sisa ruang dan bukan menyisakannya kosong.
                Column(
                    Modifier.verticalScroll(rememberScrollState()).heightIn(min = maxHeight).padding(horizontal = 20.dp, vertical = 8.dp).height(IntrinsicSize.Min),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    descent?.let { DescentPanel(state, it) } ?: LivePanel(state, now, jogging, ready, searching)
                }
            }
        }
        val dock = @Composable { modifier: Modifier ->
            LiveDock(state, jogging, modifier.padding(horizontal = 20.dp, vertical = 12.dp)) {
                when {
                    ready -> DockAction("Mulai", R.drawable.ic_lucide_play, DockStyle.Primary, onClick = requestJogging)
                    searching -> DockAction("Batalkan", R.drawable.ic_lucide_x, DockStyle.Outlined, enabled = canCancel, onClick = cancelSearch)
                    descent == null && state.isActive -> {
                        val paused = state.phase == TrackingPhase.Paused
                        val enabled = paused || state.phase == TrackingPhase.Recording
                        DockAction(if (paused) "Lanjut" else "Jeda", if (paused) R.drawable.ic_lucide_play else R.drawable.ic_lucide_pause, DockStyle.Outlined, enabled, if (paused) viewModel::resume else viewModel::pause)
                        DockAction(if (state.phase == TrackingPhase.Stopping) "Menyimpan" else "Selesai", R.drawable.ic_lucide_square, DockStyle.Danger, enabled) { confirmStop = true }
                    }
                    else -> DockAction("Tutup", R.drawable.ic_lucide_check, DockStyle.Primary, onClick = close)
                }
            }
        }
        BoxWithConstraints(Modifier.weight(1f)) {
            if (maxWidth > maxHeight) {
                Row(Modifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
                    panel(Modifier.weight(1f).fillMaxHeight())
                    dock(Modifier.weight(1f))
                }
            } else {
                Column(Modifier.fillMaxSize()) {
                    panel(Modifier.weight(1f).hiqeoContentWidth())
                    dock(Modifier.hiqeoContentWidth())
                }
            }
        }
    }

    if (confirmStop) {
        StopDialog(state, onDismiss = { confirmStop = false }, onStop = {
            confirmStop = false
            viewModel.stop()
        }, onDiscard = {
            // Jarak diperiksa ulang oleh controller: sesi yang sempat mencapai batas saat dialog terbuka tetap disimpan.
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
            onDismiss = close,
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
            onConfirm = close,
            onDismiss = {},
            dismissLabel = null,
            icon = R.drawable.ic_lucide_tent,
            dismissible = false,
        )
    }
}

/** Pil SOS di header Lacak Live. Merahnya [SOS_RED] di kedua tema: teks putih di atas `warning` tema gelap hanya 3,16:1. */
@Composable
private fun SosPill(onSos: () -> Unit) {
    Row(
        Modifier
            .heightIn(min = 48.dp)
            .clip(CircleShape)
            .background(SOS_RED)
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
            secondaryDestructive = true,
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

/** Dok bawah: angka utama di kiri, kontrol bertumpuk di kanan. Tidak ikut bergulir, jadi selalu terjangkau saat bergerak. */
@Composable
private fun LiveDock(state: TrackingUiState, jogging: Boolean, modifier: Modifier, controls: @Composable ColumnScope.() -> Unit) {
    val c = LocalHiqeoColors.current
    val status = state.status
    val altitude = status?.lastPoint?.altitudeM
    val value = if (jogging) formatJoggingDistanceKm(if (hasGpsFix(status)) status!!.distanceM else 0.0) else altitude?.let(::formatElevationValue) ?: "--"
    val unit = if (jogging) "km" else "mdpl"
    // Setinggi dua tombol di semua fase, agar dok tidak melompat saat satu tombol berganti jadi dua.
    Row(modifier.fillMaxWidth().heightIn(min = 146.dp).height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        TelemetrySurface(Modifier.weight(6f).fillMaxHeight(), framed = true, radius = 28.dp, padding = PaddingValues(18.dp)) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                Text(if (jogging) "Jarak" else "Ketinggian", style = hiqeoText(15.0, FontWeight.Bold, 1.3, 0.1), color = c.textPrimary)
                Text(unit, style = hiqeoText(13.0, FontWeight.SemiBold, 1.5, 0.2), color = c.textSecondary)
            }
            Spacer(Modifier.weight(1f).heightIn(min = 14.dp))
            DotMatrixText(value, Modifier.scaleDownToWidth(), dot = 3.8.dp, gap = 1.25.dp, letterSpacing = 3.dp, color = c.textPrimary, contentDescription = "$value $unit")
            Spacer(Modifier.weight(1f).heightIn(min = 14.dp))
            val moving = state.phase == TrackingPhase.Recording && status?.isMoving == true
            if (jogging) DoubleHelixWave(moving, c.accentTeal, c.analytics.zoneFlat) else DoubleHelixWave(moving, c.analytics.zoneClimb, HIKING_STRAND)
        }
        Column(Modifier.weight(4f).fillMaxHeight(), verticalArrangement = Arrangement.spacedBy(10.dp), content = controls)
    }
}

private enum class DockStyle { Primary, Outlined, Danger }

/** Pil kontrol setinggi minimal 68 dp; satu aksi mengisi seluruh dok, dua aksi berbagi rata. */
@Composable
private fun ColumnScope.DockAction(label: String, @DrawableRes icon: Int, style: DockStyle, enabled: Boolean = true, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    val interaction = remember { MutableInteractionSource() }
    val shape = RoundedCornerShape(26.dp)
    val ink = when (style) {
        DockStyle.Primary -> c.onPrimary
        DockStyle.Outlined -> c.textPrimary
        DockStyle.Danger -> Color.White
    }
    Column(
        Modifier
            .weight(1f)
            .fillMaxWidth()
            .heightIn(min = 68.dp)
            .pressFeedback(interaction, enabled)
            .clip(shape)
            .background(
                when (style) {
                    DockStyle.Primary -> c.primary
                    DockStyle.Outlined -> c.surface
                    DockStyle.Danger -> STOP_RED
                },
            )
            .then(if (style == DockStyle.Outlined) Modifier.border(1.2.dp, c.textSecondary.copy(alpha = 0.35f), shape) else Modifier)
            .clickable(interaction, indication = null, enabled = enabled, role = Role.Button) {
                haptic.performHapticFeedback(HapticFeedbackType.Confirm)
                onClick()
            }
            .padding(8.dp),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Icon(painterResource(icon), null, Modifier.size(22.dp), tint = ink)
        Spacer(Modifier.height(4.dp))
        Text(label, style = hiqeoText(15.0, FontWeight.ExtraBold, 1.25, 0.1), color = ink, maxLines = 1)
    }
}

/** Merah selesai: sama di kedua tema agar label putih tetap ≥ 4,5:1. */
private val STOP_RED = Color(0xFFB82934)
private val HIKING_STRAND = Color(0xFFB0607A)

private fun liveCaption(state: TrackingUiState, ready: Boolean, searching: Boolean): String = when {
    ready -> "Siap memulai perekaman"
    state.phase == TrackingPhase.Paused -> "Rekaman dijeda · Siap dilanjutkan"
    state.phase == TrackingPhase.Stopping -> "Menyimpan sesi..."
    state.phase == TrackingPhase.Finished -> "Sesi tersimpan di Riwayat"
    state.phase == TrackingPhase.Idle || state.phase == TrackingPhase.Error -> "Tidak ada rekaman aktif"
    searching || !hasGpsFix(state.status) -> "Mencari sinyal GPS..."
    else -> "GPS terkunci · Perekaman aktif"
}

@Composable
private fun ColumnScope.LivePanel(state: TrackingUiState, now: Instant, jogging: Boolean, ready: Boolean, searching: Boolean) {
    val status = state.status
    val c = LocalHiqeoColors.current
    val moving = if (searching || ready) 0 else liveMovingSeconds(status, state.statusReceivedAt, now)
    GradientCard(
        if (jogging) MeshPalette.JadePulse else MeshPalette.RosewoodSummit,
        // Layar siaga hanya berisi tiga blok, jadi sisa tingginya dibagi antara kartu waktu dan kartu di bawah pengukur.
        Modifier.fillMaxWidth().then(if (ready) Modifier.weight(1.35f) else Modifier),
        radius = 28.dp,
        padding = PaddingValues(horizontal = 20.dp, vertical = 24.dp),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text("WAKTU BERGERAK", style = hiqeoText(12.0, FontWeight.Bold, 1.3, 1.8), color = MeshInk.secondary)
        Spacer(Modifier.height(16.dp))
        val timer = formatTimer(moving)
        DotMatrixText(timer, Modifier.scaleDownToWidth(), dot = 4.2.dp, gap = 1.3.dp, letterSpacing = 3.4.dp, color = MeshInk.primary, contentDescription = "Waktu bergerak $timer")
        Spacer(Modifier.height(16.dp))
        Text(
            liveCaption(state, ready, searching),
            Modifier.semantics { liveRegion = LiveRegionMode.Polite },
            style = hiqeoText(13.5, FontWeight.SemiBold, 1.35, 0.1),
            color = MeshInk.primary,
            textAlign = TextAlign.Center,
        )
        if (searching) Text("Waktu dan jarak dihitung setelah GPS terkunci.", Modifier.padding(top = 2.dp), style = hiqeoText(12.5, height = 1.35), color = MeshInk.secondary, textAlign = TextAlign.Center)
        state.progress?.takeIf { !jogging }?.let { PostProgress(it.percent, it.nextPostName) }
    }
    status?.lastValidFixAtUtc?.let { fixAt ->
        val age = Duration.between(fixAt, now).seconds
        if (age >= 10 && state.phase == TrackingPhase.Recording) PlusNotice("Titik GPS terakhir $age detik lalu. Rekaman lanjut otomatis saat sinyal kembali.", R.drawable.ic_lucide_triangle_alert, warning = true)
    }
    GaugeCard(state, now, jogging)
    Row(Modifier.fillMaxWidth().weight(1f).heightIn(min = 112.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        val steps = state.steps ?: 0.takeIf { ready || searching }
        EffortCard("Langkah", R.drawable.ic_lucide_footprints, c.accentTeal, steps?.let(::groupDigits) ?: "--", null)
        EffortCard("Kalori", R.drawable.ic_lucide_flame, c.analytics.zoneClimb, groupDigits(((status?.kcalPerKg ?: 0.0) * DEFAULT_WEIGHT_KG).roundToInt()), "kkal")
    }
    if (ready) return
    if (!jogging) TrackCanvas(state.route?.positions.orEmpty(), state.track)
    val distance = status?.distanceM ?: 0.0
    val stats = buildList {
        if (jogging) {
            add("Pace rata-rata" to "${formatPaceValue(if (distance >= 100) moving / (distance / 1000) else null)} /km")
        } else {
            add("Jarak" to "${formatDistanceValue(distance)} km")
            add("Naik" to "${formatElevationValue(status?.elevationGainM ?: 0.0)} m")
            add("Turun" to "${formatElevationValue(status?.elevationLossM ?: 0.0)} m")
        }
        add("Akurasi GPS" to (status?.lastPoint?.accuracyM?.takeIf { it.isFinite() }?.let { "±${it.roundToInt()} m" } ?: "--"))
    }
    Column(Modifier.padding(horizontal = 4.dp)) {
        stats.chunked(2).forEachIndexed { i, row ->
            if (i > 0) OpenCanvasDivider()
            TwoColumnRow(right = row.getOrNull(1)?.let { (label, value) -> { LiveStat(label, value) } }) { LiveStat(row[0].first, row[0].second) }
        }
    }
    Spacer(Modifier.height(4.dp))
}

/** Kartu Langkah atau Kalori: label di atas, angka di kaki, seperti kartu jarak di dok. "--" berarti HP ini tidak menghitung langkah. */
@Composable
private fun RowScope.EffortCard(label: String, @DrawableRes icon: Int, tint: Color, value: String, unit: String?) {
    val c = LocalHiqeoColors.current
    TelemetrySurface(
        Modifier.weight(1f).fillMaxHeight().clearAndSetSemantics { contentDescription = listOfNotNull(label, value.replace("--", "tidak tersedia"), unit).joinToString(" ") },
        framed = true,
        radius = 26.dp,
        padding = PaddingValues(horizontal = 18.dp, vertical = 16.dp),
    ) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text(label, Modifier.weight(1f), style = hiqeoText(15.0, FontWeight.Bold, 1.3, 0.1), color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Icon(painterResource(icon), null, Modifier.size(20.dp), tint = tint)
        }
        Spacer(Modifier.weight(1f).heightIn(min = 12.dp))
        Row(Modifier.scaleDownToWidth()) {
            Text(value, Modifier.alignByBaseline(), style = hiqeoText(32.0, FontWeight.ExtraBold, 1.15, -0.6).tabular(), color = c.textPrimary, maxLines = 1)
            if (unit != null) Text(" $unit", Modifier.alignByBaseline(), style = hiqeoText(13.0, FontWeight.SemiBold, 1.3, 0.1), color = c.textSecondary, maxLines = 1)
        }
    }
}

/** Lebih besar dari `MetricCell`: dibaca sekilas sambil berjalan di bawah matahari. */
@Composable
private fun LiveStat(label: String, value: String) {
    val c = LocalHiqeoColors.current
    Column(Modifier.semantics(mergeDescendants = true) {}) {
        Text(label, style = hiqeoText(12.5, FontWeight.Medium, 1.35, 0.1), color = c.textSecondary)
        Text(value, Modifier.padding(top = 2.dp), style = hiqeoText(20.0, FontWeight.ExtraBold, 1.25, -0.2).tabular(), color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
private fun PostProgress(percent: Int, nextPost: String) {
    val fraction by animateFloatAsState(percent.coerceIn(0, 100) / 100f, tween(if (LocalVisualEffectPolicy.current.reduceMotion) 0 else 500), label = "postProgress")
    Spacer(Modifier.height(18.dp))
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
        Text("Menuju $nextPost", Modifier.weight(1f), style = hiqeoText(13.0, FontWeight.Bold, 1.35, 0.1), color = MeshInk.primary, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text("$percent%", style = hiqeoText(13.0, FontWeight.ExtraBold, 1.35, 0.1).tabular(), color = MeshInk.primary)
    }
    Spacer(
        Modifier.padding(top = 8.dp).fillMaxWidth().height(6.dp).drawBehind {
            val radius = CornerRadius(size.height / 2)
            drawRoundRect(MeshInk.chipBorder, cornerRadius = radius)
            drawRoundRect(MeshInk.primary, size = size.copy(width = max(size.height, size.width * fraction)), cornerRadius = radius)
        },
    )
}

/** Pace (jogging) atau kecepatan vertikal (hiking) pada pengukur garis; penanda di bawahnya menunjukkan arah tren. */
@Composable
private fun GaugeCard(state: TrackingUiState, now: Instant, jogging: Boolean) {
    val c = LocalHiqeoColors.current
    val recording = state.phase == TrackingPhase.Recording && hasGpsFix(state.status)
    val pace = livePace(state.status, now)
    val vertical = state.status?.verticalSpeedMph
    val scale = if (jogging) joggingPaceScale(pace, recording) else hikingVerticalScale(vertical, recording)
    val value = if (jogging) formatPaceValue(pace) else formatVerticalSpeedValue(vertical?.takeIf { recording })
    val unit = if (jogging) "/km" else "m/jam"
    val reduce = LocalVisualEffectPolicy.current.reduceMotion
    val normalized = animateFloatAsState(scale.normalized, tween(if (reduce) 0 else 520, easing = HiqeoMotion.standard), label = "gauge")
    var last by remember { mutableFloatStateOf(0f) }
    var rising by remember { mutableStateOf(true) }
    LaunchedEffect(scale.normalized) {
        if (scale.normalized != last) rising = scale.normalized > last
        last = scale.normalized
    }
    TelemetrySurface(
        Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = "${if (jogging) "Pace" else "Kecepatan vertikal"} $value $unit" },
        framed = true,
        radius = 26.dp,
        padding = PaddingValues(horizontal = 18.dp, vertical = 16.dp),
    ) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Bottom) {
            Text(if (jogging) "Ritme pace" else "Kecepatan vertikal", Modifier.weight(1f).alignByBaseline(), style = hiqeoText(15.0, FontWeight.Bold, 1.3, 0.1), color = c.textPrimary)
            Text(value, Modifier.alignByBaseline(), style = hiqeoText(22.0, FontWeight.ExtraBold, 1.2, -0.2).tabular(), color = c.textPrimary)
            Text(" $unit", Modifier.alignByBaseline(), style = hiqeoText(13.0, FontWeight.SemiBold, 1.3, 0.1), color = c.textSecondary)
        }
        Spacer(Modifier.height(12.dp))
        TickGauge(normalized, recording && state.status?.isMoving == true, c.emerald, c.textSecondary.copy(alpha = 0.3f))
        Spacer(Modifier.height(8.dp))
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text(scale.leftLabel, style = hiqeoText(12.0, FontWeight.SemiBold, 1.3, 0.1).tabular(), color = c.textSecondary)
            Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
                if (scale.normalized > 0f) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(painterResource(if (rising) R.drawable.ic_lucide_arrow_up else R.drawable.ic_lucide_arrow_down), null, Modifier.size(13.dp), tint = c.emerald)
                        Spacer(Modifier.width(3.dp))
                        Text(if (rising) "Makin cepat" else "Melambat", style = hiqeoText(12.0, FontWeight.Bold, 1.3, 0.1), color = c.emerald)
                    }
                }
            }
            Text(scale.rightLabel, style = hiqeoText(12.0, FontWeight.SemiBold, 1.3, 0.1).tabular(), color = c.textSecondary)
        }
    }
}

@Composable
private fun DescentPanel(state: TrackingUiState, descent: DescentState) {
    GradientCard(MeshPalette.RosewoodSummit, Modifier.fillMaxWidth(), radius = 28.dp, padding = PaddingValues(horizontal = 20.dp, vertical = 24.dp)) {
        Text("MODE TURUN", style = hiqeoText(12.0, FontWeight.Bold, 1.3, 1.8), color = MeshInk.secondary)
        Text("Turun pelan, jaga lutut", Modifier.padding(top = 6.dp), style = hiqeoText(22.0, FontWeight.ExtraBold, 1.2, -0.3), color = MeshInk.primary)
        PostProgress(descent.progress.percent, descent.progress.nextPostName)
        Text("Mode turun tidak merekam sesi baru.", Modifier.padding(top = 12.dp), style = hiqeoText(12.5, height = 1.35), color = MeshInk.secondary)
    }
    TrackCanvas(state.route?.positions.orEmpty(), state.track)
}

/** Pratinjau rute GPX dan jejak terekam tanpa peta dasar, cukup untuk orientasi saat offline. */
@Composable
private fun TrackCanvas(route: List<LatLng>, track: List<LatLng>) {
    val colors = LocalHiqeoColors.current
    val all = route + track
    // Open Canvas: jejak langsung di atas latar (tanpa kartu), rute GPX abu-abu, jejak terekam warna primer.
    Box(Modifier.fillMaxWidth().height(200.dp).semantics { contentDescription = "Pratinjau jejak" }) {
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
