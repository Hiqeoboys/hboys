package id.nama.hiqeo.ui.components

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.LocalContentColor
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.ui.theme.HiqeoShadow
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import kotlin.math.PI
import kotlin.math.max

/**
 * Palet mesh 4-hue `HiqeoMeshPaletteSpec` (sama di kedua tema). Hanya palet yang dipakai layar yang sudah di-port (K3);
 * nomor di komentar = nomor di Flutter.
 */
enum class MeshPalette(c0: Long, c1: Long, c2: Long, c3: Long, glow: Long, secondaryGlow: Long) {
    SunburstSummit(0xFFFFB703, 0xFFFFE45E, 0xFFF3E8CE, 0xFF7EB8DC, 0xFFFFB703, 0xFF7EB8DC), // 1. Beranda - Elevasi Maks
    MintGlacier(0xFFE6FFF7, 0xFF6EE7B7, 0xFF2DD4BF, 0xFF38BDF8, 0xFF2DD4BF, 0xFF38BDF8), // 2. Beranda - Hiking Terakhir
    IrisSilk(0xFFF8FAFF, 0xFFD4B3FF, 0xFF5C6CFF, 0xFF85D8FF, 0xFF5C6CFF, 0xFFD4B3FF), // 6. Profil - Pendakian
    PeachSunrise(0xFFFFF4E6, 0xFFFFCC80, 0xFFFF8A65, 0xFFF48FB1, 0xFFFF8A65, 0xFFF48FB1), // 7. Profil - Km Jarak
    AuroraOrchid(0xFF00D4FF, 0xFFC2D9FF, 0xFFD99BFF, 0xFF7C3AED, 0xFF00D4FF, 0xFF7C3AED), // 8. Profil - Maks mdpl
    AlpenglowRose(0xFFFFF1F2, 0xFFFDA4AF, 0xFFC084FC, 0xFF60A5FA, 0xFFC084FC, 0xFFFDA4AF), // 9. Detail Gunung - Hero
    CoralBlossom(0xFFFFF7ED, 0xFFFDBA74, 0xFFFB7185, 0xFFF472B6, 0xFFFB7185, 0xFFFDBA74), // 13. Profil Pendaki Lain - Jarak
    EmeraldBreeze(0xFFECFDF5, 0xFF86EFAC, 0xFF2DD4BF, 0xFF60A5FA, 0xFF2DD4BF, 0xFF86EFAC), // 14. Profil Pendaki Lain - Waktu
    AmberMeadow(0xFFFFFBEB, 0xFFFCD34D, 0xFFA3E635, 0xFF38BDF8, 0xFFFCD34D, 0xFFA3E635), // 16. Detail Riwayat - Hiking
    LimeFjord(0xFFF7FEE7, 0xFFBEF264, 0xFF34D399, 0xFF22D3EE, 0xFF34D399, 0xFF22D3EE), // 17. Detail Riwayat - Jogging
    ApricotRidge(0xFFFFF5EB, 0xFFFDBA74, 0xFFFBBF24, 0xFFC084FC, 0xFFFBBF24, 0xFFC084FC), // 18. Pilih Mode - Hiking
    AquaSprint(0xFFE0FCFF, 0xFF22D3EE, 0xFF34D399, 0xFF60A5FA, 0xFF22D3EE, 0xFF34D399), // 19. Pilih Mode - Jogging
    RosewoodSummit(0xFFFDF2F8, 0xFFF9A8D4, 0xFFFBBF24, 0xFF818CF8, 0xFFF9A8D4, 0xFF818CF8), // 20. Lacak Aktif - Hiking
    JadePulse(0xFFE6FFFA, 0xFF4ADE80, 0xFF2DD4BF, 0xFF38BDF8, 0xFF4ADE80, 0xFF2DD4BF), // 21. Lacak Aktif - Jogging
    PeriwinkleCrest(0xFFEEF2FF, 0xFFA5B4FC, 0xFF67E8F9, 0xFFF9A8D4, 0xFFA5B4FC, 0xFF67E8F9), // 22. Siap Naik - Gunung & Jalur
    CrimsonBeacon(0xFFFFF1F2, 0xFFFCA5A5, 0xFFFB7185, 0xFFFDBA74, 0xFFFB7185, 0xFFFCA5A5), // 23. SOS - Hero
    PlusStarterAmber(0xFFFEFCE8, 0xFFFDE047, 0xFFFDBA74, 0xFFFCA5A5, 0xFFFDBA74, 0xFFFDE047), // 25. Paywall - Starter
    PlusStudentTeal(0xFFECFEFF, 0xFF5EEAD4, 0xFF34D399, 0xFF93C5FD, 0xFF5EEAD4, 0xFF93C5FD), // 26. Paywall - Pelajar
    PlusAnnualViolet(0xFFF5F3FF, 0xFFC4B5FD, 0xFFF0ABFC, 0xFF93C5FD, 0xFFC4B5FD, 0xFFF0ABFC), // 27. Paywall - Tahunan
    PlusUltimaChampagne(0xFFFFFDF2, 0xFFFDE68A, 0xFFFBBF24, 0xFFF472B6, 0xFFFBBF24, 0xFFF472B6), // 28. Paywall - Ultima
    LeaderboardCrown(0xFFFAF3DF, 0xFFE5C158, 0xFFE6B597, 0xFFA8D8C8, 0xFFE5C158, 0xFFE6B597), // 41. Peringkat #1
    StreakPrismAurora(0xFFECFDF7, 0xFF5EEAD4, 0xFF93C5FD, 0xFFFDE68A, 0xFF5EEAD4, 0xFFFDE68A), // 42. Pencapaian - Streak
    ;

    val colors: List<Color> = listOf(Color(c0), Color(c1), Color(c2), Color(c3))
    val glow = Color(glow)
    val secondaryGlow = Color(secondaryGlow)
}

/** Tinta di atas mesh: selalu gelap karena semua palet cerah (`isBrightSurface`), di kedua tema. */
object MeshInk {
    val primary = Color(0xFF0B1020)
    val secondary = Color(0xFF1E293B)
    val chipFill = Color(0x1C0B1020)
    val chipBorder = Color(0x300B1020)
}

/** `Color.lerp` Flutter: interpolasi per kanal sRGB (bukan Oklab seperti `lerp` Compose). */
internal fun lerpSrgb(a: Color, b: Color, t: Float) = Color(
    red = a.red + (b.red - a.red) * t,
    green = a.green + (b.green - a.green) * t,
    blue = a.blue + (b.blue - a.blue) * t,
    alpha = a.alpha + (b.alpha - a.alpha) * t,
)

private val LIFT_TARGET = Color(0xFFF5F8FF)

/** Port `ensureBrightGradientStopContrast`: angkat stop gelap ke #F5F8FF sampai luminansinya ≥ [minLuminance]. */
internal fun ensureBrightStop(stop: Color, minLuminance: Float = 0.34f): Color {
    if (stop.luminance() >= minLuminance) return stop
    for (step in 1..12) {
        val candidate = lerpSrgb(stop, LIFT_TARGET, step / 12f)
        if (candidate.luminance() >= minLuminance) return candidate
    }
    return LIFT_TARGET
}

/** Port `orderFourHues`: urut luminansi menurun lalu [terang, kedua, tergelap, ketiga] = atas, tengah-kiri, kiri-bawah, kanan. */
internal fun orderFourHues(raw: List<Color>): List<Color> {
    val sorted = raw.sortedByDescending { it.luminance() }
    return listOf(sorted[0], sorted[1], sorted[3], sorted[2])
}

/** Empat warna peran painter setelah kalibrasi kontras (dipakai painter dan tes kontras). */
internal fun meshRoleColors(palette: MeshPalette): List<Color> {
    val r = orderFourHues(palette.colors)
    return listOf(r[0], r[1], ensureBrightStop(r[2], 0.24f), ensureBrightStop(r[3], 0.30f))
}

/**
 * Port `HiqeoGradientCard` dengan painter fallback Flutter (tanpa shader AGSL, tanpa animasi; K2): dasar terang,
 * lima elips radial berbobot, bloom putih, berkas cahaya diagonal, lalu tepi kaca. Isi memakai tinta [MeshInk].
 */
@Composable
fun GradientCard(
    palette: MeshPalette,
    modifier: Modifier = Modifier,
    onClick: (() -> Unit)? = null,
    onClickLabel: String? = null,
    radius: Dp = 26.dp,
    padding: PaddingValues = PaddingValues(20.dp),
    glowIntensity: Float = 1f,
    content: @Composable ColumnScope.() -> Unit,
) {
    val dark = LocalHiqeoColors.current.isDark
    val shape = RoundedCornerShape(radius)
    val k = glowIntensity.coerceIn(0f, 1.4f)
    Column(
        modifier
            .then(
                if (k > 0f) {
                    Modifier.dropShadow(shape, HiqeoShadow.meshGlow(palette.glow, dark, k)).dropShadow(shape, HiqeoShadow.meshGlowSecondary(palette.secondaryGlow, dark, k))
                } else Modifier,
            )
            .clip(shape)
            .drawWithCache {
                val roles = meshRoleColors(palette)
                val r = radius.toPx()
                onDrawBehind { drawMesh(roles, r, dark) }
            }
            .then(if (onClick != null) Modifier.clickable(onClickLabel = onClickLabel, role = Role.Button, onClick = onClick) else Modifier)
            .padding(padding),
    ) {
        CompositionLocalProvider(LocalContentColor provides MeshInk.primary) { content() }
    }
}

private val STOPS_A = floatArrayOf(0f, 0.36f, 0.70f, 1f)
private val STOPS_B = floatArrayOf(0f, 0.34f, 0.68f, 1f)
private val STOPS_C = floatArrayOf(0f, 0.40f, 0.75f, 1f)
private val STOPS_D = floatArrayOf(0f, 0.38f, 0.72f, 1f)
private val STOPS_RAY = floatArrayOf(0f, 0.35f, 0.72f, 1f)

private fun alphas(c: Color, vararg a: Float) = a.map { c.copy(alpha = it) }
private fun argb(vararg values: Long) = values.map { Color(it) }

/** `_drawEllipticalBlob`: lingkaran satuan berisi gradien radial, diputar lalu diskalakan menjadi elips. */
private fun DrawScope.blob(cx: Float, cy: Float, rx: Float, ry: Float, angleRad: Float, stops: FloatArray, colors: List<Color>) {
    withTransform({
        translate(size.width * cx, size.height * cy)
        if (angleRad != 0f) rotate((angleRad * 180f / PI).toFloat(), pivot = Offset.Zero)
        scale(max(1f, size.width * rx), max(1f, size.height * ry), pivot = Offset.Zero)
    }) {
        drawCircle(Brush.radialGradient(*Array(4) { stops[it] to colors[it] }, center = Offset.Zero, radius = 1f), radius = 1f, center = Offset.Zero)
    }
}

/** `paintMesh` cabang fallback dengan fase 0 (tanpa drift). [roles] = atas, tengah-kiri, kiri-bawah, kanan-tengah. */
private fun DrawScope.drawMesh(roles: List<Color>, radius: Float, dark: Boolean) {
    val (top, midLeft, bottomLeft, centerRight) = roles
    drawRect(lerpSrgb(Color(0xFFF7F9FF), top, 0.32f))
    blob(0.68f, 0.78f, 0.62f, 0.48f, -0.44f, STOPS_A, alphas(centerRight, 0.78f, 0.46f, 0.14f, 0f))
    blob(0.18f, 0.46f, 0.54f, 0.44f, 0.35f, STOPS_A, alphas(midLeft, 0.74f, 0.42f, 0.14f, 0f))
    blob(0.10f, 0.92f, 0.58f, 0.44f, -0.56f, STOPS_B, alphas(bottomLeft, 0.84f, 0.52f, 0.16f, 0f))
    blob(0.24f, 0.14f, 0.50f, 0.34f, 0.18f, STOPS_C, alphas(lerpSrgb(top, Color.White, 0.35f), 0.42f, 0.20f, 0.06f, 0f))
    blob(0.84f, 0.12f, 0.68f, 0.48f, -0.25f, STOPS_D, argb(0xF2FFFFFF, 0xADFFFFFF, 0x3DFFFFFF, 0x00FFFFFF))
    blob(0.44f, -0.06f, 0.74f, 0.40f, 0f, STOPS_C, argb(0xE0FFFFFF, 0x85FFFFFF, 0x24FFFFFF, 0x00FFFFFF))
    blob(0.54f, 0.44f, 0.15f, 0.76f, -0.68f, STOPS_RAY, argb(0x4DFFFFFF, 0x2EFFFFFF, 0x0FFFFFFF, 0x00FFFFFF))
    blob(0.72f, 0.50f, 0.17f, 0.72f, -0.68f, STOPS_RAY, alphas(lerpSrgb(centerRight, Color.White, 0.76f), 0.24f, 0.14f, 0.04f, 0f))
    blob(0.36f, 0.46f, 0.12f, 0.64f, -0.68f, STOPS_RAY, argb(0x33FFFFFF, 0x1AFFFFFF, 0x08FFFFFF, 0x00FFFFFF))
    // Kilau dalam 1,8 dp lalu tepi 1 dp; di Alpine Frost tepinya gelap tipis agar sisi atas putih terpisah dari kanvas.
    val inner = 1.5.dp.toPx()
    drawRoundRect(
        Brush.linearGradient(argb(*if (dark) longArrayOf(0x66FFFFFF, 0x14FFFFFF, 0x3DFFFFFF) else longArrayOf(0xB3FFFFFF, 0x33FFFFFF, 0x52FFFFFF))),
        topLeft = Offset(inner, inner),
        size = Size(size.width - 2 * inner, size.height - 2 * inner),
        cornerRadius = CornerRadius((radius - inner).coerceAtLeast(0f)),
        style = Stroke(1.8.dp.toPx()),
    )
    val edge = 0.5.dp.toPx()
    drawRoundRect(
        Brush.linearGradient(argb(*if (dark) longArrayOf(0xE6FFFFFF, 0x4DFFFFFF, 0x99FFFFFF) else longArrayOf(0x1F0F172A, 0x140F172A, 0x240F172A))),
        topLeft = Offset(edge, edge),
        size = Size(size.width - 2 * edge, size.height - 2 * edge),
        cornerRadius = CornerRadius((radius - edge).coerceAtLeast(0f)),
        style = Stroke(1.dp.toPx()),
    )
}
