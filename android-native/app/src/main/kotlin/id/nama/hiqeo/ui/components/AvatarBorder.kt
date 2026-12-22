package id.nama.hiqeo.ui.components

import androidx.annotation.DrawableRes
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import id.nama.hiqeo.R
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

/** Port `HiqeoAvatarBorderTier`: [scale] ukuran aset terhadap foto, [restTime] detik jam saat bingkai diam. */
enum class AvatarBorder(@param:DrawableRes val asset: Int, val scale: Float, val restTime: Float) {
    Annual(R.drawable.avatar_border_annual, 1.58f, 1.1f),
    Ultima(R.drawable.avatar_border_ultima, 1.46f, 1.4f),
    Student(R.drawable.avatar_border_student, 1.36f, 0.85f),
}

private val ULTIMA_PLANS = setOf("lifetime", "founding", "founder", "ultima", "plus_ultima", "plus_founding")
private val ANNUAL_PLANS = setOf("annual", "tahunan", "yearly", "plus_annual")

// `student_alam` adalah id paket pelajar di `GET /v1/plus/config`; daftar Flutter belum memuatnya.
private val STUDENT_PLANS = setOf("student_annual", "mahasiswa", "student", "pelajar", "plus_student", "student_alam")

/**
 * Port `_resolveBorderTier`: [plusRim] = `has_plus_rim` server atau Plus aktif milik sendiri. Tanpa [planId] server
 * hanya menjamin rim, yang di Flutter tampil sebagai bingkai tahunan. Paket Starter memakai avatar polos.
 */
fun avatarBorderFor(plusRim: Boolean, planId: String? = null): AvatarBorder? {
    if (!plusRim) return null
    val plan = planId?.trim()?.lowercase().orEmpty()
    return when {
        plan.isEmpty() || plan in ANNUAL_PLANS -> AvatarBorder.Annual
        plan in ULTIMA_PLANS -> AvatarBorder.Ultima
        plan in STUDENT_PLANS -> AvatarBorder.Student
        else -> null
    }
}

/** `_ultimaObsidianInkFilter`: tinta naga hitam dibalik jadi krem pucat di tema gelap. */
internal val ULTIMA_DARK_INK = ColorMatrix(
    floatArrayOf(
        -0.90f, 0f, 0f, 0f, 246f,
        0f, -0.90f, 0f, 0f, 246f,
        0f, 0f, -0.90f, 0f, 250f,
        0f, 0f, 0f, 1f, 0f,
    ),
)

private const val TWO_PI = (PI * 2).toFloat()

/** Rotasi (derajat) dan skala gambar bingkai pada detik [t]. */
internal fun AvatarBorder.motion(t: Float): Pair<Float, Float> = when (this) {
    AvatarBorder.Annual -> (t / 28f * 360f) % 360f to 1.015f + 0.015f * sin(t * TWO_PI / 3.8f)
    AvatarBorder.Ultima -> (t * TWO_PI / 6f).let { 2.2f * sin(it) to 1.014f + 0.014f * sin(it + 0.6f) }
    AvatarBorder.Student -> 0f to 1f
}

/** Efek cahaya di kanvas seukuran aset bingkai; [photo] diameter foto dalam px, [compact] untuk avatar ≤ 42 dp. */
internal fun DrawScope.drawBorderEffect(border: AvatarBorder, photo: Float, t: Float, dark: Boolean, compact: Boolean) = when (border) {
    AvatarBorder.Annual -> annualSweep(photo, t, dark)
    AvatarBorder.Ultima -> ultimaAura(photo, t, dark, compact)
    AvatarBorder.Student -> studentSheen(t, dark)
}

private fun DrawScope.ring(brush: Brush, radius: Float, width: Float, degrees: Float) =
    rotate(degrees) { drawCircle(brush, radius, style = Stroke(width)) }

private fun DrawScope.annualSweep(photo: Float, t: Float, dark: Boolean) {
    val r = photo * 0.56f
    val breath = 0.5f + 0.5f * sin(t * TWO_PI / 3.8f)
    drawCircle(Color(0xFFEF4444).copy(alpha = (if (dark) 0.14f else 0.08f) + 0.06f * breath), r, style = Stroke((photo * 0.14f).coerceIn(2.4f * density, 7f * density)))
    val sweep = Brush.sweepGradient(
        0f to Color(0x00F97316), 0.09f to Color(0x66FB923C), 0.15f to Color(0xCCFFF7ED), 0.22f to Color(0x66EF4444), 0.34f to Color(0x00EF4444), 1f to Color(0x00EF4444),
        center = center,
    )
    ring(sweep, r, (photo * 0.055f).coerceIn(1.2f * density, 3f * density), t / 4.2f * 360f)
}

private fun DrawScope.ultimaAura(photo: Float, t: Float, dark: Boolean, compact: Boolean) {
    val gold = Color(0xFFE5C47A)
    val r = photo * 0.56f
    val breath = 0.5f + 0.5f * sin(t * TWO_PI / 6f)
    drawCircle((if (dark) Color(0xFFE2E8F0) else gold).copy(alpha = (if (dark) 0.09f else 0.07f) + 0.05f * breath), r, style = Stroke((photo * 0.15f).coerceIn(2.4f * density, 7.5f * density)))
    val sweep = Brush.sweepGradient(
        0f to gold.copy(alpha = 0f), 0.08f to gold.copy(alpha = 0.42f), 0.14f to Color(0xFFFFF4D2).copy(alpha = 0.86f), 0.21f to gold.copy(alpha = 0.38f), 0.34f to gold.copy(alpha = 0f), 1f to gold.copy(alpha = 0f),
        center = center,
    )
    ring(sweep, r, (photo * 0.045f).coerceIn(1.1f * density, 2.5f * density), t / 6f * 360f - Math.toDegrees(2.3).toFloat())

    val ink = if (dark) Color(0xFFF1F5F9) else Color(0xFF0F172A)
    val dot = ((if (compact) 0.030f else 0.026f) * photo).coerceIn(0.75f * density, 1.9f * density)
    PARTICLE_ANGLES.take(if (compact) 2 else 5).forEachIndexed { i, base ->
        val p = t / 6f * TWO_PI + i * 1.35f
        val angle = base + 0.05f * sin(p)
        val distance = size.minDimension * 0.45f + photo * 0.025f * cos(p * 0.9f)
        val alpha = (0.45f + 0.35f * sin(p + 0.4f)).coerceIn(0.18f, 0.88f)
        drawCircle((if (i % 2 == 0) gold else ink).copy(alpha = alpha), dot, Offset(center.x + distance * cos(angle), center.y + distance * sin(angle)))
    }
}

private val PARTICLE_ANGLES = floatArrayOf(0.75f, -0.35f, 1.85f, -1.05f, 2.70f).toList()

private fun DrawScope.studentSheen(t: Float, dark: Boolean) {
    val side = size.minDimension
    val r = side * 0.436f
    val width = (side * 0.050f).coerceIn(1.3f * density, 3.8f * density)
    drawCircle(Color(0xFF34D399).copy(alpha = if (dark) 0.14f else 0.09f), r, style = Stroke(width * 1.9f))
    // Kilau melintas pada 30% awal siklus 6,5 detik, lalu diam.
    val phase = (t % 6.5f) / 6.5f
    if (phase > 0.30f) return
    val u = phase / 0.30f
    val band = -0.6f + u * 2.2f
    fun at(x: Float, y: Float, s: Size) = Offset((x + 1) / 2 * s.width, (y + 1) / 2 * s.height)
    val glint = Brush.linearGradient(
        0f to Color(0x00FFFBEB), 0.25f to Color(0x55FDE68A), 0.5f to Color(0xDDFFFFFF), 0.75f to Color(0x55FDE68A), 1f to Color(0x00FFFBEB),
        start = at(band - 0.35f, -1f, size), end = at(band + 0.35f, 1f, size),
    )
    drawCircle(glint, r, style = Stroke(width * (0.8f + 0.2f * sin(u * PI.toFloat()))))
}
