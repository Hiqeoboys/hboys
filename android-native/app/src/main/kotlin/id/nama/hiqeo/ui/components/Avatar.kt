package id.nama.hiqeo.ui.components

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.FloatState
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import id.nama.hiqeo.R
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.FlutterTextMotion
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.PlusJakartaSans

/**
 * Port `HiqeoUserAvatar`: foto bulat dengan inisial (atau ikon orang) sebagai cadangan. Hanya URL https yang dimuat
 * (lewat klien Coil tanpa token). [plusRim] + [planId] memilih bingkai [avatarBorderFor]; bingkai boleh melewati [size]
 * seperti `Clip.none` Flutter, dan bergerak hanya bila [size] > 40 dp. [fill] dan [ink] = `backgroundColor`/`textColor`.
 */
@Composable
fun Avatar(
    url: String?,
    label: String,
    size: Dp,
    modifier: Modifier = Modifier,
    plusRim: Boolean = false,
    planId: String? = null,
    fill: Color = LocalHiqeoColors.current.glassFillSafe,
    ink: Color = LocalHiqeoColors.current.textPrimary,
    onClick: (() -> Unit)? = null,
    onClickLabel: String = "Lihat profil $label",
) {
    val colors = LocalHiqeoColors.current
    val border = avatarBorderFor(plusRim, planId)
    // Foto kecil sedikit dirapatkan agar bingkai tidak menabrak nama di sebelahnya.
    val photo = if (border != null && size <= 44.dp) (size * 0.84f).coerceIn(minOf(24.dp, size), size) else size
    val initial = label.trim().removePrefix("@").trim().firstOrNull()?.uppercase()
    Box(modifier.size(size), contentAlignment = Alignment.Center) {
        Box(
            Modifier
                .size(photo)
                .clip(CircleShape)
                .then(if (onClick != null) Modifier.clickable(onClickLabel = onClickLabel, role = Role.Button, onClick = onClick) else Modifier)
                .then(if (border != null) Modifier.background(colors.background) else Modifier)
                .background(fill)
                .then(if (border == null) Modifier.border(1.dp, colors.hairline, CircleShape) else Modifier),
            contentAlignment = Alignment.Center,
        ) {
            if (initial != null) {
                val fontSize = with(LocalDensity.current) { (photo * 0.42f).coerceIn(11.dp, 30.dp).toSp() }
                Text(initial, style = TextStyle(textMotion = FlutterTextMotion, fontFamily = PlusJakartaSans, fontSize = fontSize, fontWeight = FontWeight.ExtraBold), color = ink)
            } else {
                Icon(painterResource(R.drawable.ic_lucide_user), contentDescription = null, Modifier.size((photo * 0.48f).coerceIn(14.dp, 36.dp)), tint = ink)
            }
            url?.takeIf { it.startsWith("https://") }?.let {
                AsyncImage(model = it, contentDescription = "Foto profil $label", contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
            }
        }
        if (border != null) BorderFrame(border, photo, compact = size <= 42.dp, animated = size > 40.dp && !LocalVisualEffectPolicy.current.reduceMotion)
    }
}

/** Lebar bingkai di luar foto [size] pada tiap sisi: jarak minimal supaya bingkai tidak menimpa teks di sebelahnya. */
fun avatarFrameOverflow(size: Dp, plusRim: Boolean, planId: String? = null): Dp = avatarBorderFor(plusRim, planId)?.let { size * ((it.scale - 1f) / 2) } ?: 0.dp

@Composable
private fun BoxScope.BorderFrame(border: AvatarBorder, photo: Dp, compact: Boolean, animated: Boolean) {
    val dark = LocalHiqeoColors.current.isDark
    val clock = borderClock(border.restTime, animated)
    val frame = Modifier.align(Alignment.Center).requiredSize(photo * border.scale)
    val effect = @Composable { Canvas(frame) { drawBorderEffect(border, photo.toPx(), clock.floatValue, dark, compact) } }
    val image = @Composable {
        Image(
            painterResource(border.asset),
            contentDescription = null,
            modifier = frame.graphicsLayer {
                if (animated) {
                    val (degrees, scale) = border.motion(clock.floatValue)
                    rotationZ = degrees
                    scaleX = scale
                    scaleY = scale
                }
            },
            colorFilter = if (border == AvatarBorder.Ultima && dark) ColorFilter.colorMatrix(ULTIMA_DARK_INK) else null,
        )
    }
    // Naga dan rangkaian daun disapu cahaya di atasnya; kompas tahunan di bawah gambarnya. Versi diam selalu di bawah.
    if (animated && border != AvatarBorder.Annual) {
        image()
        effect()
    } else {
        effect()
        image()
    }
}

/** Jam bingkai dalam detik dari waktu frame, jadi semua avatar di layar bergerak serempak (`HiqeoBorderClock`). */
@Composable
private fun borderClock(rest: Float, running: Boolean): FloatState {
    val time = remember { mutableFloatStateOf(rest) }
    LaunchedEffect(running) {
        if (running) while (true) withFrameNanos { time.floatValue = (it % CLOCK_WRAP_NANOS) / 1e9f } else time.floatValue = rest
    }
    return time
}

/** Kelipatan bersama semua periode (28, 3,8, 4,2, 6, dan 6,5 detik) agar tidak meloncat: 103.740 detik. */
private const val CLOCK_WRAP_NANOS = 103_740L * 1_000_000_000L
