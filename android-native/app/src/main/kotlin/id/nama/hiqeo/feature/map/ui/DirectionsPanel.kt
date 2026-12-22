package id.nama.hiqeo.feature.map.ui

import androidx.annotation.DrawableRes
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.trails.domain.GuidanceState
import id.nama.hiqeo.feature.trails.domain.GuidanceUnavailableReason
import id.nama.hiqeo.feature.trails.domain.HeadingReading
import id.nama.hiqeo.feature.trails.domain.StraightLineGuidanceTexts
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.HiqeoMotion
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
import kotlin.math.roundToInt

private class UnavailableCopy(val title: String, val body: String, val action: String?)

private fun unavailableCopy(reason: GuidanceUnavailableReason) = when (reason) {
    GuidanceUnavailableReason.NeedsLocation -> UnavailableCopy("Lokasi mati", "Nyalakan lokasi di HP agar posisimu terbaca di peta.", "Buka pengaturan lokasi")
    GuidanceUnavailableReason.NeedsPermission -> UnavailableCopy("Izin lokasi belum diberikan", "Beri izin lokasi agar petunjuk jalur tahu posisimu.", "Beri izin")
    GuidanceUnavailableReason.NoRoute -> UnavailableCopy("Belum ada rute aktif", "Rute belum termuat. Tutup panel ini lalu coba lagi.", null)
    GuidanceUnavailableReason.WaitingGps -> UnavailableCopy("Mencari sinyal GPS", "Tunggu sebentar atau pindah ke tempat terbuka. Petunjuk jalur aktif begitu posisimu ditemukan.", null)
}

/** Ringkasan pil saat panel diperkecil. */
internal fun guidanceSummary(state: GuidanceState, headingDeg: Double?): String {
    fun toward(distanceM: Double, bearing: Double) =
        "${formatDistance(distanceM)} · ${if (headingDeg == null) cardinalName(bearing) else turnLabel(bearing, headingDeg)}"
    return when (state) {
        is GuidanceState.StraightLine -> toward(state.distToRouteM, state.bearingDeg)
        is GuidanceState.FollowingTrail -> toward(state.distToNextM, state.bearingDeg)
        is GuidanceState.OnRoute -> "Kamu masih di jalur · ${formatDistance(state.distanceToRouteM)}"
        GuidanceState.CheckingPosition -> "Memeriksa posisi..."
        GuidanceState.Returned -> "Kamu sudah kembali di jalur"
        is GuidanceState.Unavailable -> unavailableCopy(state.reason).title
    }
}

/**
 * Port `directions_panel.dart`: petunjuk kembali ke jalur. Panah selalu relatif terhadap arah hadap HP; tanpa kompas,
 * panah menunjuk dari utara peta dan judul memakai nama mata angin.
 */
@Composable
internal fun DirectionsPanel(
    state: GuidanceState,
    fix: TrackPoint?,
    minimized: Boolean,
    onMinimize: (Boolean) -> Unit,
    onClose: () -> Unit,
    onFixLocation: () -> Unit,
    onSos: () -> Unit,
) {
    val reading = rememberHeading(fix)
    if (minimized) MinimizedDirections(state, reading, onExpand = { onMinimize(false) }, onClose) else ExpandedDirections(state, reading, { onMinimize(true) }, onClose, onFixLocation, onSos)
}

@Composable
private fun MinimizedDirections(state: GuidanceState, reading: State<HeadingReading?>, onExpand: () -> Unit, onClose: () -> Unit) {
    val summary by remember(state) { derivedStateOf { guidanceSummary(state, reading.value?.headingDeg) } }
    MapGlass(Modifier.fillMaxWidth(), CircleShape) {
        Row(
            Modifier.clickable(onClickLabel = "Perbesar petunjuk jalur", role = Role.Button, onClick = onExpand).heightIn(min = 56.dp).padding(horizontal = 9.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            GuidanceArrow(state, reading, 38)
            Spacer(Modifier.width(10.dp))
            Text(summary, Modifier.weight(1f), style = hiqeoText(14.0, FontWeight.Bold, height = 1.35).tabular(), maxLines = 1)
            Icon(painterResource(R.drawable.ic_lucide_chevron_up), contentDescription = null, Modifier.size(20.dp), tint = LocalHiqeoColors.current.textPrimary)
            Spacer(Modifier.width(4.dp))
            PanelIconButton(R.drawable.ic_lucide_x, "Tutup petunjuk jalur", onClose)
        }
    }
}

@Composable
private fun ExpandedDirections(
    state: GuidanceState,
    reading: State<HeadingReading?>,
    onMinimize: () -> Unit,
    onClose: () -> Unit,
    onFixLocation: () -> Unit,
    onSos: () -> Unit,
) {
    MapGlass(Modifier.fillMaxWidth()) {
        Column(Modifier.fillMaxWidth().padding(16.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.weight(1f)) { ModeTag(state) }
                RoundPanelButton(R.drawable.ic_lucide_chevron_down, "Perkecil petunjuk jalur", onMinimize)
                RoundPanelButton(R.drawable.ic_lucide_x, "Tutup petunjuk jalur", onClose)
            }
            Spacer(Modifier.height(10.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                DirectionOrb(state, reading)
                Spacer(Modifier.width(14.dp))
                GuidanceText(state, reading, Modifier.weight(1f))
            }
            when (state) {
                is GuidanceState.StraightLine -> {
                    Spacer(Modifier.height(14.dp))
                    StraightLineWarning()
                    Spacer(Modifier.height(10.dp))
                    PanelAction("SOS", onSos, background = Color(0xFFB82934), icon = R.drawable.ic_lucide_siren, minHeight = 48)
                }
                is GuidanceState.FollowingTrail -> {
                    Spacer(Modifier.height(14.dp))
                    PanelAction("Selesai memandu", onClose)
                }
                is GuidanceState.Unavailable -> unavailableCopy(state.reason).action?.let {
                    Spacer(Modifier.height(14.dp))
                    PanelAction(it, onFixLocation)
                }
                GuidanceState.Returned -> AutoCloseBar(onClose)
                is GuidanceState.OnRoute, GuidanceState.CheckingPosition -> Unit
            }
        }
    }
}

@Composable
private fun ModeTag(state: GuidanceState) {
    val c = LocalHiqeoColors.current
    val (label, color) = when (state) {
        is GuidanceState.StraightLine -> StraightLineGuidanceTexts.MODE_LABEL to c.warningText
        is GuidanceState.Unavailable -> "Petunjuk belum tersedia" to c.warningText
        GuidanceState.CheckingPosition -> "Memeriksa posisi" to c.textSecondary
        is GuidanceState.OnRoute, GuidanceState.Returned -> "Di jalur utama" to TrailColors.start
        is GuidanceState.FollowingTrail -> "Jejak rekamanmu" to TrailColors.guidance
    }
    Row(
        Modifier.background(c.hairline, CircleShape).border(1.dp, c.textPrimary.copy(alpha = 0.16f), CircleShape).padding(horizontal = 10.dp, vertical = 5.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(7.dp).background(color, CircleShape))
        Spacer(Modifier.width(6.dp))
        Text(label, style = hiqeoText(12.0, FontWeight.Bold, height = 1.35), color = if (color == c.warningText) color else c.textPrimary)
    }
}

/** Lingkaran 36 dp dengan area sentuh 44 dp. */
@Composable
private fun RoundPanelButton(@DrawableRes icon: Int, description: String, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    Box(Modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button, onClick = onClick), contentAlignment = Alignment.Center) {
        Box(Modifier.size(36.dp).background(c.hairline, CircleShape), contentAlignment = Alignment.Center) {
            Icon(painterResource(icon), contentDescription = description, Modifier.size(18.dp), tint = c.textPrimary)
        }
    }
}

private val GuidanceState.bearing: Double?
    get() = when (this) {
        is GuidanceState.StraightLine -> bearingDeg
        is GuidanceState.FollowingTrail -> bearingDeg
        else -> null
    }

private val GuidanceState.orbProgress: Float
    get() = when (this) {
        is GuidanceState.StraightLine -> progress.toFloat()
        is GuidanceState.FollowingTrail -> progress.toFloat()
        is GuidanceState.OnRoute, GuidanceState.Returned -> 1f
        else -> 0f
    }

/** Cincin progres 84 dp dengan panah arah di tengah. */
@Composable
private fun DirectionOrb(state: GuidanceState, reading: State<HeadingReading?>) {
    val c = LocalHiqeoColors.current
    val color = when (state) {
        is GuidanceState.StraightLine, is GuidanceState.Unavailable -> c.warning
        is GuidanceState.OnRoute, GuidanceState.Returned -> TrailColors.start
        else -> c.primary
    }
    val progress by animateFloatAsState(state.orbProgress.coerceIn(0f, 1f), tween(HiqeoMotion.PALETTE_MS, easing = HiqeoMotion.standard), label = "orbProgress")
    Box(
        Modifier.size(84.dp).drawBehind {
            val stroke = Stroke(5.dp.toPx(), cap = StrokeCap.Round)
            val inset = stroke.width / 2
            val arc = Size(size.width - stroke.width, size.height - stroke.width)
            drawCircle(c.textPrimary.copy(alpha = 0.14f), size.minDimension / 2 - inset, style = stroke)
            if (progress > 0f) drawArc(color, -90f, 360f * progress, useCenter = false, Offset(inset, inset), arc, style = stroke)
        },
        contentAlignment = Alignment.Center,
    ) { GuidanceArrow(state, reading, 66) }
}

/** Isi orb: panah relatif arah hadap, atau ikon keadaan. */
@Composable
private fun GuidanceArrow(state: GuidanceState, reading: State<HeadingReading?>, sizeDp: Int) {
    val c = LocalHiqeoColors.current
    val reduceMotion = LocalVisualEffectPolicy.current.reduceMotion
    Box(
        Modifier.size(sizeDp.dp).background(c.hairline, CircleShape).border(1.dp, c.textPrimary.copy(alpha = 0.14f), CircleShape),
        contentAlignment = Alignment.Center,
    ) {
        val iconSize = Modifier.size((sizeDp * 0.48f).dp)
        val bearing = state.bearing
        when {
            bearing != null -> {
                // Dibulatkan 2 derajat: getaran kecil sensor tidak memicu animasi baru.
                val relative by remember(bearing) { derivedStateOf { ((bearing - (reading.value?.headingDeg ?: 0.0)) / 2).roundToInt() * 2.0 } }
                val angle = animateAngle(relative, if (reduceMotion) tween(0) else tween(500, easing = HiqeoMotion.easeOutBack))
                Icon(painterResource(R.drawable.ic_lucide_navigation_2), contentDescription = null, iconSize.graphicsLayer { rotationZ = angle.value }, tint = c.textPrimary)
            }
            state == GuidanceState.CheckingPosition || (state as? GuidanceState.Unavailable)?.reason == GuidanceUnavailableReason.WaitingGps ->
                CircularProgressIndicator(iconSize, color = c.textPrimary, strokeWidth = 2.5.dp)
            state is GuidanceState.Unavailable -> Icon(painterResource(R.drawable.ic_lucide_map_pin_off), contentDescription = null, iconSize, tint = c.warningText)
            else -> Icon(painterResource(R.drawable.ic_lucide_check), contentDescription = null, iconSize, tint = c.textPrimary)
        }
    }
}

@Composable
private fun GuidanceText(state: GuidanceState, reading: State<HeadingReading?>, modifier: Modifier = Modifier) {
    val c = LocalHiqeoColors.current
    val title by remember(state) {
        derivedStateOf {
            val bearing = state.bearing
            val heading = reading.value?.headingDeg
            when {
                bearing != null && heading != null -> turnLabel(bearing, heading)
                bearing != null -> "Ke arah ${cardinalName(bearing)}"
                state is GuidanceState.OnRoute -> "Kamu masih di jalur"
                state == GuidanceState.Returned -> "Kamu sudah kembali di jalur"
                state is GuidanceState.Unavailable -> unavailableCopy(state.reason).title
                else -> "Memeriksa posisi..."
            }
        }
    }
    val warnings = when (state) {
        is GuidanceState.StraightLine -> listOfNotNull(
            StraightLineGuidanceTexts.FAR_FROM_ROUTE_WARNING.takeIf { state.distToRouteM > 1000 },
            StraightLineGuidanceTexts.LOW_ACCURACY_WARNING.takeIf { (state.accuracyM ?: 0.0) > 30 },
        )
        else -> emptyList()
    }
    Column(modifier) {
        Text(title, Modifier.semantics { heading() }, style = hiqeoText(20.0, FontWeight.Bold, height = 1.25, spacing = -0.3).tabular())
        Spacer(Modifier.height(4.dp))
        val style = hiqeoText(13.0, height = 1.4).tabular()
        when (state) {
            is GuidanceState.StraightLine -> DistanceLine(state.distToRouteM, "ke titik jalur terdekat")
            is GuidanceState.FollowingTrail -> {
                DistanceLine(state.distToNextM, "ke titik jejak berikutnya")
                DistanceLine(state.remainingTrailM, "menyusuri jejak ke jalur")
            }
            is GuidanceState.OnRoute -> DistanceLine(state.distanceToRouteM, "dari garis jalur")
            GuidanceState.Returned -> Text("Lanjutkan mengikuti jalur utama.", style = style, color = c.textSecondary)
            GuidanceState.CheckingPosition -> Text("Menunggu posisi GPS terbaru.", style = style, color = c.textSecondary)
            is GuidanceState.Unavailable -> Text(unavailableCopy(state.reason).body, style = style, color = c.textSecondary)
        }
        warnings.forEach { Text(it, Modifier.padding(top = 4.dp).semantics { liveRegion = LiveRegionMode.Polite }, style = hiqeoText(12.0, FontWeight.Medium, height = 1.4), color = c.warningText) }
    }
}

@Composable
private fun DistanceLine(meters: Double, suffix: String) {
    Text(
        buildAnnotatedString {
            withStyle(SpanStyle(fontWeight = FontWeight.Bold, color = LocalHiqeoColors.current.textPrimary)) { append(formatDistance(meters)) }
            append(" $suffix")
        },
        style = hiqeoText(13.0, height = 1.4).tabular(),
        color = LocalHiqeoColors.current.textSecondary,
    )
}

/**
 * Peringatan keselamatan mode garis lurus. Terbuka sejak awal dan hanya mengecil setelah pengguna menekan "Mengerti";
 * teksnya berasal dari [StraightLineGuidanceTexts].
 */
@Composable
private fun StraightLineWarning() {
    val c = LocalHiqeoColors.current
    var open by rememberSaveable { mutableStateOf(true) }
    val turn by animateFloatAsState(if (open) 180f else 0f, tween(200), label = "warningChevron")
    val shape = RoundedCornerShape(16.dp)
    Column(Modifier.fillMaxWidth().clip(shape).background(c.warning.copy(alpha = 0.14f)).border(1.5.dp, c.warning, shape)) {
        Row(
            Modifier.fillMaxWidth().clickable(role = Role.Button) { open = !open }.heightIn(min = 44.dp).padding(horizontal = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(painterResource(R.drawable.ic_lucide_triangle_alert), contentDescription = null, Modifier.size(18.dp), tint = c.warningText)
            Spacer(Modifier.width(8.dp))
            Text(StraightLineGuidanceTexts.DIALOG_TITLE, Modifier.weight(1f), style = hiqeoText(13.5, FontWeight.Bold, height = 1.35))
            Text(if (open) "Tutup" else "Baca", style = hiqeoText(12.5, FontWeight.Bold, height = 1.3), color = c.textSecondary)
            Spacer(Modifier.width(4.dp))
            Icon(painterResource(R.drawable.ic_lucide_chevron_down), contentDescription = null, Modifier.size(16.dp).rotate(turn), tint = c.textSecondary)
        }
        AnimatedVisibility(open) {
            Column(Modifier.padding(start = 14.dp, end = 14.dp, bottom = 14.dp)) {
                Text(StraightLineGuidanceTexts.WARNING_CARD_TEXT, style = hiqeoText(13.0, height = 1.4))
                Spacer(Modifier.height(10.dp))
                PanelAction("Mengerti", { open = false }, background = c.warning)
            }
        }
    }
}

@Composable
private fun PanelAction(label: String, onClick: () -> Unit, background: Color? = null, @DrawableRes icon: Int? = null, minHeight: Int = 44) {
    val c = LocalHiqeoColors.current
    val fg = when (background) {
        null -> c.onPrimary
        // Terakota terang butuh teks gelap; merah SOS butuh teks putih.
        c.warning -> c.background
        else -> Color.White
    }
    Row(
        Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(16.dp))
            .background(background ?: c.primary)
            .clickable(role = Role.Button, onClick = onClick)
            .heightIn(min = minHeight.dp)
            .semantics { if (label == "SOS") contentDescription = "Buka SOS Darurat" },
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (icon != null) {
            Icon(painterResource(icon), contentDescription = null, Modifier.size(18.dp), tint = fg)
            Spacer(Modifier.width(8.dp))
        }
        Text(label, style = hiqeoText(14.0, FontWeight.Bold, height = 1.3), color = fg)
    }
}

/** Bilah hitung mundur 4 detik; panel menutup sendiri setelah pengguna kembali ke jalur. */
@Composable
private fun AutoCloseBar(onClose: () -> Unit) {
    val close by rememberUpdatedState(onClose)
    val remaining = remember { Animatable(1f) }
    LaunchedEffect(Unit) {
        remaining.animateTo(0f, tween(4_000, easing = LinearEasing))
        close()
    }
    val c = LocalHiqeoColors.current
    Box(
        Modifier.padding(top = 14.dp).fillMaxWidth().height(3.dp).clip(CircleShape).background(c.textPrimary.copy(alpha = 0.14f))
            .drawBehind { drawRect(TrailColors.start, size = Size(size.width * remaining.value, size.height)) },
    )
}
