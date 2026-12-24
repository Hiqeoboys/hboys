package id.nama.hiqeo.ui.background

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.CacheDrawScope
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PointMode
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.unit.dp
import dev.chrisbanes.haze.rememberHazeState
import id.nama.hiqeo.ui.glass.LocalHazeState
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.glass.glassSource
import id.nama.hiqeo.ui.theme.HiqeoMotion
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import kotlin.math.roundToInt

/**
 * Port `AppBackgroundPage` + `kPageBackgroundConfigs` (app/lib/design/background/app_background.dart).
 * [intensity] mengali opasitas ketiga elips aura; [showAura] false hanya menyisakan warna dasar + kisi titik.
 */
enum class BackgroundPage(val intensity: Float, val allowDrift: Boolean, val showAura: Boolean = true) {
    Beranda(1f, allowDrift = true),
    PetaDaftar(1f, allowDrift = true),
    PetaPenuh(0f, allowDrift = false, showAura = false),
    Track(0.5f, allowDrift = false),
    Grup(1f, allowDrift = true),
    Profil(1f, allowDrift = true),
    Pengaturan(1f, allowDrift = true),
    HiqeoPlus(1f, allowDrift = true),
    DetailGunung(1f, allowDrift = true),
    Lainnya(1f, allowDrift = false),
}

/** Kisi mikro-titik Prism (`HiqeoMicroDotGrid`): jarak 18 dp, radius 0,85 dp, mulai setengah jarak dari tepi. */
private val DOT_SPACING = 18.dp
private val DOT_RADIUS = 0.85.dp

/**
 * Port AppBackground: warna dasar + kisi mikro-titik + tiga elips radial. Dua elips berayun pelan (setengah periode
 * 15 detik) bila halaman mengizinkan dan reduce motion mati; saat berpindah ke halaman tanpa drift, posisi kembali
 * ke 0 dalam 600 ms dan intensitas berganti dalam 300 ms, sama dengan Flutter.
 */
@Composable
fun AppBackground(modifier: Modifier = Modifier, page: BackgroundPage = BackgroundPage.Lainnya, content: @Composable BoxScope.() -> Unit) {
    val colors = LocalHiqeoColors.current
    val policy = LocalVisualEffectPolicy.current
    val driftActive = page.allowDrift && policy.backgroundDrift
    val drift = remember { Animatable(0f) }
    LaunchedEffect(driftActive) {
        if (driftActive) {
            while (true) {
                drift.animateTo(1f, tween(HiqeoMotion.BACKGROUND_DRIFT_HALF_PERIOD_MS, easing = EaseInOut))
                drift.animateTo(0f, tween(HiqeoMotion.BACKGROUND_DRIFT_HALF_PERIOD_MS, easing = EaseInOut))
            }
        } else {
            drift.animateTo(0f, tween(DRIFT_RESET_MS, easing = HiqeoMotion.standard))
        }
    }
    val intensity = animateFloatAsState(if (page.showAura) page.intensity else 0f, if (policy.light) snap() else tween(INTENSITY_MS, easing = HiqeoMotion.standard), label = "auraIntensity")
    // Dibulatkan ke 150 langkah per ayunan 15 detik (±10 fps, Flutter 20): tiap langkah menggambar ulang layar dan blur navbar,
    // dan geseran 0,6 px per langkah pada gradasi selebar layar tidak terlihat patah.
    val driftStep = remember { derivedStateOf { (drift.value * DRIFT_STEPS).roundToInt() / DRIFT_STEPS } }
    val backdrop = rememberHazeState()
    Box(modifier.fillMaxSize()) {
        // Warna dasar + titik digambar sekali per ukuran/tema; hanya aura yang digambar ulang saat drift.
        Spacer(
            Modifier.fillMaxSize().glassSource(backdrop).drawWithCache {
                val step = DOT_SPACING.toPx()
                val (w, h) = size
                val points = buildList {
                    var y = step / 2
                    while (y < h) {
                        var x = step / 2
                        while (x < w) {
                            add(Offset(x, y))
                            x += step
                        }
                        y += step
                    }
                }
                val stroke = DOT_RADIUS.toPx() * 2
                onDrawBehind {
                    drawRect(colors.background)
                    drawPoints(points, PointMode.Points, colors.microDot, strokeWidth = stroke, cap = StrokeCap.Round)
                }
            },
        )
        Spacer(
            Modifier.fillMaxSize().glassSource(backdrop).drawWithCache {
                val dx = 0.084f * size.width
                val dy = 0.056f * size.height
                val topLeft = aura(0.756f, 0.567f, colors.blobTopLeft, 0.88f)
                val bottomRight = aura(0.756f, 0.567f, colors.blobBottomRight, 0.90f)
                val middle = aura(0.70f, 0.42f, colors.surface, 0.77f)
                onDrawBehind {
                    val k = intensity.value
                    if (k <= 0f) return@onDrawBehind
                    val t = driftStep.value
                    topLeft(Offset(-0.028f * size.width + t * dx, -0.112f * size.height + t * dy), k)
                    bottomRight(Offset(1.082f * size.width + (1 - t) * dx, 1.128f * size.height + (1 - t) * dy), k)
                    middle(Offset(0.668f * size.width, 0.36f * size.height), k)
                }
            },
        )
        // Kaca di dalam konten (tombol bulat, bilah) hanya mem-blur latar; memakai sumber yang memuat dirinya sendiri akan rekursif.
        CompositionLocalProvider(LocalHazeState provides backdrop) { content() }
    }
}

/** Satu elips aura. Gradasinya dibuat sekali per ukuran dan tema; saat berayun hanya posisi dan opasitasnya yang berubah. */
private fun CacheDrawScope.aura(rxFraction: Float, ryFraction: Float, color: Color, opacity: Float): DrawScope.(Offset, Float) -> Unit {
    val rx = rxFraction * size.width
    val ry = ryFraction * size.height
    val c = color.copy(alpha = color.alpha * opacity)
    val brush = Brush.radialGradient(0f to c, 0.7f to c.copy(alpha = 0f), center = Offset.Zero, radius = rx)
    return { center, alpha ->
        // Lingkaran radius rx diskalakan vertikal menjadi elips rx × ry.
        withTransform({
            translate(center.x, center.y)
            scale(1f, ry / rx, pivot = Offset.Zero)
        }) { drawCircle(brush, radius = rx, center = Offset.Zero, alpha = alpha) }
    }
}

private const val DRIFT_STEPS = 150f
private const val DRIFT_RESET_MS = 600
private const val INTENSITY_MS = 300

/** Flutter `Curves.easeInOut`. */
private val EaseInOut = CubicBezierEasing(0.42f, 0f, 0.58f, 1f)
