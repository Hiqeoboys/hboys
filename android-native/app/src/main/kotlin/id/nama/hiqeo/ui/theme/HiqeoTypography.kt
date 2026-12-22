package id.nama.hiqeo.ui.theme

import androidx.compose.material3.Typography
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.LineHeightStyle
import androidx.compose.ui.text.style.TextMotion
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import id.nama.hiqeo.R

val PlusJakartaSans = FontFamily(
    Font(R.font.plus_jakarta_sans_regular, FontWeight.Normal),
    Font(R.font.plus_jakarta_sans_medium, FontWeight.Medium),
    Font(R.font.plus_jakarta_sans_bold, FontWeight.Bold),
    Font(R.font.plus_jakarta_sans_extrabold, FontWeight.ExtraBold),
)

// Flutter memberi tinggi baris penuh juga pada baris pertama dan terakhir; bawaan Compose memangkasnya (`Trim.Both`).
private val FlutterLineHeight = LineHeightStyle(LineHeightStyle.Alignment.Proportional, LineHeightStyle.Trim.None)

// Flutter menempatkan glif di posisi pecahan piksel. Bawaan Compose membulatkannya, sehingga teks menyempit 3-6% di layar 320 dpi.
val FlutterTextMotion = TextMotion.Animated

// Tinggi baris dalam em, seperti `height` Flutter: `copy(fontSize = …)` ikut mengubahnya.
// letterSpacing Flutter dalam logical pixel; di sini dalam sp agar sama persis.
private fun style(size: Int, weight: FontWeight, height: Double, spacing: Double = 0.0) = TextStyle(
    fontFamily = PlusJakartaSans,
    fontWeight = weight,
    fontSize = size.sp,
    lineHeight = height.em,
    letterSpacing = spacing.sp,
    lineHeightStyle = FlutterLineHeight,
    textMotion = FlutterTextMotion,
)

/**
 * Port app/lib/design/typography.dart. Gaya tanpa letterSpacing di sana mewarisi geometri Material 3 Flutter
 * (`englishLike2021`), misalnya 0,25 untuk bodyMedium.
 */
val HiqeoTypography = Typography(
    displayLarge = style(40, FontWeight.ExtraBold, 1.1, -0.8),
    displayMedium = style(32, FontWeight.ExtraBold, 1.15, -0.6),
    displaySmall = style(26, FontWeight.ExtraBold, 1.2, -0.4),
    headlineMedium = style(22, FontWeight.Bold, 1.25, -0.2),
    headlineSmall = style(20, FontWeight.Bold, 1.3, -0.2),
    titleLarge = style(18, FontWeight.Bold, 1.35),
    titleMedium = style(16, FontWeight.Bold, 1.4, 0.15),
    titleSmall = style(15, FontWeight.Medium, 1.4, 0.1),
    bodyLarge = style(16, FontWeight.Normal, 1.5, 0.5),
    bodyMedium = style(14, FontWeight.Normal, 1.5, 0.25),
    bodySmall = style(13, FontWeight.Normal, 1.45, 0.4),
    labelLarge = style(15, FontWeight.Bold, 1.3, 0.1),
    labelMedium = style(13, FontWeight.Medium, 1.35, 0.5),
    labelSmall = style(11, FontWeight.Bold, 1.3, 0.8),
)

/** `overline` tidak ada di Material 3. */
val HiqeoOverline = style(11, FontWeight.Bold, 1.3, 1.1)

/** Judul tab `HiqeoTabHeader`: 30 sp ExtraBold, tinggi baris 1,2, letter-spacing −0,6. */
val HiqeoTabTitle = style(30, FontWeight.ExtraBold, 1.2, -0.6)

/** `TextStyle(fontSize: …)` polos Flutter: PlusJakartaSans dengan tinggi baris 1,5 dan letterSpacing 0,25 warisan `bodyMedium`. */
fun hiqeoText(size: Double, weight: FontWeight = FontWeight.Normal, height: Double = 1.5, spacing: Double = 0.25) = TextStyle(
    fontFamily = PlusJakartaSans,
    fontWeight = weight,
    fontSize = size.sp,
    lineHeight = height.em,
    letterSpacing = spacing.sp,
    lineHeightStyle = FlutterLineHeight,
    textMotion = FlutterTextMotion,
)

/** Angka telemetri (timer, jarak, pace, mdpl): digit selebar sama agar tidak bergoyang (`kHiqeoTabularFigures`). Font bundel punya fitur `tnum`. */
fun TextStyle.tabular(): TextStyle = copy(fontFeatureSettings = "tnum")
