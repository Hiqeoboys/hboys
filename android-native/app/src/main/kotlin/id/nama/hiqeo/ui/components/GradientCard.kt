package id.nama.hiqeo.ui.components

import android.os.Build
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.LocalContentColor
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.ShaderBrush
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.HiqeoMotion
import id.nama.hiqeo.ui.theme.HiqeoShadow
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import kotlin.math.ceil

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
    GlacierSapphire(0xFFECFEFF, 0xFF67E8F9, 0xFF60A5FA, 0xFFA5B4FC, 0xFF67E8F9, 0xFFA5B4FC), // 12. Profil Pendaki Lain - Gunung Didaki
    CoralBlossom(0xFFFFF7ED, 0xFFFDBA74, 0xFFFB7185, 0xFFF472B6, 0xFFFB7185, 0xFFFDBA74), // 13. Profil Pendaki Lain - Jarak
    EmeraldBreeze(0xFFECFDF5, 0xFF86EFAC, 0xFF2DD4BF, 0xFF60A5FA, 0xFF2DD4BF, 0xFF86EFAC), // 14. Profil Pendaki Lain - Waktu
    VeridianLagoon(0xFFF0FDFA, 0xFF5EEAD4, 0xFF38BDF8, 0xFFA78BFA, 0xFF5EEAD4, 0xFFA78BFA), // 15. Analitik Lanjutan - Hero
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
    SubActiveEmerald(0xFFECFDF5, 0xFF6EE7B7, 0xFFA3E635, 0xFF67E8F9, 0xFF6EE7B7, 0xFF67E8F9), // 29. Kelola Langganan - Aktif
    SubGraceOchre(0xFFFFFBEB, 0xFFFDE047, 0xFFFB923C, 0xFFFDA4AF, 0xFFFB923C, 0xFFFDE047), // 30. Kelola Langganan - Masa tenggang
    SubExpiredPlum(0xFFFDF4FF, 0xFFF0ABFC, 0xFFFDA4AF, 0xFFC4B5FD, 0xFFF0ABFC, 0xFFC4B5FD), // 31. Kelola Langganan - Berakhir
    SubFreeSlate(0xFFF1F5F9, 0xFFBAE6FD, 0xFFC7D2FE, 0xFF99F6E4, 0xFFBAE6FD, 0xFFC7D2FE), // 32. Kelola Langganan - Gratis
    LeaderboardCrown(0xFFFAF3DF, 0xFFE5C158, 0xFFE6B597, 0xFFA8D8C8, 0xFFE5C158, 0xFFE6B597), // 41. Peringkat #1
    CobaltMist(0xFFE0F2FE, 0xFF7DD3FC, 0xFF818CF8, 0xFF34D399, 0xFF7DD3FC, 0xFF818CF8), // 10. Cuaca rute - Hero
    TwilightCitrus(0xFFFEF9C3, 0xFFFDE047, 0xFFFB923C, 0xFFE879F9, 0xFFFB923C, 0xFFE879F9), // Estimasi & itinerary - Hero
    AlpineSky(0xFF87CEFA, 0xFFF4EDE4, 0xFF60A5FA, 0xFF2563EB, 0xFF60A5FA, 0xFF2563EB), // Beranda - Cuaca cerah
    AlpineCloudMist(0xFFF0F7FF, 0xFFCBD5E1, 0xFF93C5FD, 0xFF818CF8, 0xFF93C5FD, 0xFF818CF8), // Beranda - Cuaca berawan
    AlpineMonsoon(0xFFE0F7FF, 0xFF7DD3FC, 0xFF60A5FA, 0xFF3B82F6, 0xFF3B82F6, 0xFF7DD3FC), // Beranda - Cuaca hujan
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

/** Warna kartu yang sudah diurutkan per peran; bisa di-lerp untuk transisi palet (`HiqeoResolvedMeshSpec`). */
internal data class MeshSpec(val roles: List<Color>, val glow: Color, val secondaryGlow: Color)

internal fun MeshPalette.spec() = MeshSpec(orderFourHues(colors), glow, secondaryGlow)

internal fun lerpMesh(a: MeshSpec, b: MeshSpec, t: Float) =
    MeshSpec(a.roles.zip(b.roles) { x, y -> lerpSrgb(x, y, t) }, lerpSrgb(a.glow, b.glow, t), lerpSrgb(a.secondaryGlow, b.secondaryGlow, t))

/** Empat warna yang masuk ke shader: peran 2 dan 3 dikalibrasi kontras (dipakai painter dan tes kontras). */
internal fun liftMeshRoles(roles: List<Color>): List<Color> =
    listOf(roles[0], roles[1], ensureBrightStop(roles[2], 0.24f), ensureBrightStop(roles[3], 0.30f))

/** Transisi palet `HiqeoAnimatedGradientCard`: 700 ms easeInOutCubic, langsung berganti saat reduce motion. */
@Composable
private fun animatedMeshSpec(palette: MeshPalette): MeshSpec {
    // Tanpa shader GPU, setiap langkah transisi berarti satu bitmap mesh baru.
    val reduce = LocalVisualEffectPolicy.current.let { it.reduceMotion || it.light }
    val progress = remember { Animatable(1f) }
    var from by remember { mutableStateOf(palette.spec()) }
    var to by remember { mutableStateOf(from) }
    LaunchedEffect(palette) {
        val next = palette.spec()
        if (next == to) return@LaunchedEffect
        from = lerpMesh(from, to, HiqeoMotion.easeInOutCubic.transform(progress.value))
        to = next
        progress.snapTo(if (reduce) 1f else 0f)
        progress.animateTo(1f, tween(HiqeoMotion.PALETTE_MS, easing = LinearEasing))
    }
    return lerpMesh(from, to, HiqeoMotion.easeInOutCubic.transform(progress.value))
}

/**
 * Port `HiqeoGradientCard`: mesh `hiqeo_mesh.frag` (AGSL di API 33+, bitmap CPU dengan rumus sama di bawahnya dan di mode ringan), tepi
 * kaca ganda, dan dua glow berwarna. [animatePalette] = `HiqeoAnimatedGradientCard`. Isi memakai tinta [MeshInk].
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
    animatePalette: Boolean = false,
    verticalArrangement: Arrangement.Vertical = Arrangement.Top,
    horizontalAlignment: Alignment.Horizontal = Alignment.Start,
    content: @Composable ColumnScope.() -> Unit,
) {
    val dark = LocalHiqeoColors.current.isDark
    val policy = LocalVisualEffectPolicy.current
    val shape = RoundedCornerShape(radius)
    val k = glowIntensity.coerceIn(0f, 1.4f)
    val spec = if (animatePalette) animatedMeshSpec(palette) else remember(palette) { palette.spec() }
    Column(
        modifier
            .then(
                if (k > 0f) {
                    Modifier.layeredShadow(shape, HiqeoShadow.meshGlow(spec.glow, dark, k), HiqeoShadow.meshGlowSecondary(spec.secondaryGlow, dark, k))
                } else Modifier,
            )
            .clip(shape)
            .drawWithCache {
                val roles = liftMeshRoles(spec.roles)
                val r = radius.toPx()
                val shader = if (policy.meshShader && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) ShaderBrush(meshRuntimeShader(roles, size.width, size.height)) else null
                val bitmap by lazy(LazyThreadSafetyMode.NONE) { cachedMeshBitmap(roles, size.width, size.height).asImageBitmap() }
                onDrawBehind {
                    // RuntimeShader tidak didukung kanvas perangkat lunak (tangkapan layar View.draw).
                    if (shader != null && drawContext.canvas.nativeCanvas.isHardwareAccelerated) {
                        drawRect(shader)
                    } else {
                        drawImage(bitmap, dstSize = IntSize(ceil(size.width).toInt(), ceil(size.height).toInt()), filterQuality = FilterQuality.Low)
                    }
                    drawMeshEdges(r, dark)
                }
            }
            .then(if (onClick != null) Modifier.clickable(onClickLabel = onClickLabel, role = Role.Button, onClick = onClick) else Modifier)
            .padding(padding),
        verticalArrangement = verticalArrangement,
        horizontalAlignment = horizontalAlignment,
    ) {
        CompositionLocalProvider(LocalContentColor provides MeshInk.primary) { content() }
    }
}

/** Dua bayangan bertumpuk Prism; mode ringan hanya menggambar [first]. */
@Composable
internal fun Modifier.layeredShadow(shape: Shape, first: Shadow, second: Shadow): Modifier =
    dropShadow(shape, first).then(if (LocalVisualEffectPolicy.current.layeredShadows) Modifier.dropShadow(shape, second) else Modifier)

private fun argb(vararg values: Long) = values.map { Color(it) }

private fun DrawScope.drawMeshEdges(radius: Float, dark: Boolean) {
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
