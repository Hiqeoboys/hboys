package id.nama.hiqeo.ui.theme

import androidx.compose.material3.Typography
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import id.nama.hiqeo.R

val PlusJakartaSans = FontFamily(
    Font(R.font.plus_jakarta_sans_regular, FontWeight.Normal),
    Font(R.font.plus_jakarta_sans_medium, FontWeight.Medium),
    Font(R.font.plus_jakarta_sans_bold, FontWeight.Bold),
    Font(R.font.plus_jakarta_sans_extrabold, FontWeight.ExtraBold),
)

// letterSpacing Flutter dalam logical pixel; di sini dalam sp agar sama persis.
private fun style(size: Int, weight: FontWeight, height: Double, spacing: Double = 0.0) = TextStyle(
    fontFamily = PlusJakartaSans,
    fontWeight = weight,
    fontSize = size.sp,
    lineHeight = (size * height).sp,
    letterSpacing = spacing.sp,
)

/** Port app/lib/design/typography.dart. */
val HiqeoTypography = Typography(
    displayLarge = style(40, FontWeight.ExtraBold, 1.1, -0.8),
    displayMedium = style(32, FontWeight.ExtraBold, 1.15, -0.6),
    displaySmall = style(26, FontWeight.ExtraBold, 1.2, -0.4),
    headlineMedium = style(22, FontWeight.Bold, 1.25, -0.2),
    headlineSmall = style(20, FontWeight.Bold, 1.3, -0.2),
    titleLarge = style(18, FontWeight.Bold, 1.35),
    titleMedium = style(16, FontWeight.Bold, 1.4),
    titleSmall = style(15, FontWeight.Medium, 1.4),
    bodyLarge = style(16, FontWeight.Normal, 1.5),
    bodyMedium = style(14, FontWeight.Normal, 1.5),
    bodySmall = style(13, FontWeight.Normal, 1.45),
    labelLarge = style(15, FontWeight.Bold, 1.3),
    labelMedium = style(13, FontWeight.Medium, 1.35),
    labelSmall = style(11, FontWeight.Bold, 1.3, 0.8),
)

/** `overline` tidak ada di Material 3. */
val HiqeoOverline = style(11, FontWeight.Bold, 1.3, 1.1)

/** Judul tab `HiqeoTabHeader`: 30 sp ExtraBold, tinggi baris 1,2, letter-spacing −0,6. */
val HiqeoTabTitle = style(30, FontWeight.ExtraBold, 1.2, -0.6)


/** Angka telemetri (timer, jarak, pace, mdpl): digit selebar sama agar tidak bergoyang (`kHiqeoTabularFigures`). Font bundel punya fitur `tnum`. */
fun TextStyle.tabular(): TextStyle = copy(fontFeatureSettings = "tnum")
