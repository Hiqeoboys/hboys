package id.nama.hiqeo.ui.theme

import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color

/** Port `HiqeoColors` dari app/lib/design/tokens.dart. */
@Immutable
data class HiqeoColors(
    val isDark: Boolean,
    val background: Color,
    val primary: Color,
    val onPrimary: Color,
    val secondary: Color,
    val surface: Color,
    val textPrimary: Color,
    val textSecondary: Color,
    val warning: Color,
    val warningText: Color,
    val success: Color,
    val successText: Color,
    val hairline: Color,
    val blobTopLeft: Color,
    val blobBottomRight: Color,
    val glassFill: Color,
    /** Tanpa blur: lebih pekat agar teks tetap terbaca. */
    val glassFillFallback: Color,
    val glassFillSafe: Color,
    /** Di atas peta: tidak pernah di-blur. */
    val glassFillMap: Color,
    val glassBorder: Color,
    val glassHighlight: Color,
    val glassShadow: Color,
    val notificationBadge: Color,
    /** Kisi mikro-titik latar (`HiqeoPrismTheme.microDotColor`). */
    val microDot: Color,
) {
    companion object {
        val Light = HiqeoColors(
            isDark = false,
            background = Color(0xFFEEF2F7),
            primary = Color(0xFF182032),
            onPrimary = Color(0xFFF8FAFC),
            secondary = Color(0xFFD6DFEB),
            surface = Color(0xFFFFFFFF),
            textPrimary = Color(0xFF111827),
            textSecondary = Color(0xFF475569),
            warning = Color(0xFFB82934),
            warningText = Color(0xFFB82934),
            success = Color(0xFF16A34A),
            successText = Color(0xFF166534),
            hairline = Color(0x1A0F172A),
            blobTopLeft = Color(0xFFD2DCE8),
            blobBottomRight = Color(0x28182032),
            glassFill = Color(0x99FFFFFF),
            glassFillFallback = Color(0xFAFFFFFF),
            glassFillSafe = Color(0xDBFFFFFF),
            glassFillMap = Color(0xEBFFFFFF),
            glassBorder = Color(0xE6FFFFFF),
            glassHighlight = Color(0xFFFFFFFF),
            glassShadow = Color(0x1A0F172A),
            notificationBadge = Color(0xFFD32F2F),
            microDot = Color(0x16111827),
        )

        val Dark = HiqeoColors(
            isDark = true,
            background = Color(0xFF080B12),
            primary = Color(0xFFF4F1EA),
            onPrimary = Color(0xFF121622),
            secondary = Color(0xFF252D3F),
            surface = Color(0xFF161B27),
            textPrimary = Color(0xFFF5F7FA),
            textSecondary = Color(0xFF9BA6B8),
            warning = Color(0xFFE0705C),
            warningText = Color(0xFFF7A191),
            success = Color(0xFF4ADE80),
            successText = Color(0xFF86EFAC),
            hairline = Color(0x1FFFFFFF),
            blobTopLeft = Color(0xFF1E2638),
            blobBottomRight = Color(0x1FF5F7FA),
            glassFill = Color(0x8C161B27),
            glassFillFallback = Color(0xFA161B27),
            glassFillSafe = Color(0xC7161B27),
            glassFillMap = Color(0xEB080B12),
            glassBorder = Color(0x38FFFFFF),
            glassHighlight = Color(0x40FFFFFF),
            glassShadow = Color(0x59000000),
            notificationBadge = Color(0xFFEF4444),
            microDot = Color(0x1AF5F7FA),
        )
    }
}

/** Port `HiqeoAnalyticsColors` dari app/lib/design/tokens.dart: warna data (elevasi, cuaca), kontras aman per tema. */
@Immutable
data class HiqeoAnalyticsColors(
    val zoneClimb: Color,
    val zoneFlat: Color,
    val zoneDescent: Color,
    val zoneStop: Color,
    /** `acwrHighRisk`, `statCaution`, dan `altitudeHigh` Flutter, yang nilainya sama. */
    val highRisk: Color,
    val weatherRain: Color,
    val weatherSolar: Color,
    val weatherStorm: Color,
) {
    companion object {
        val Light = HiqeoAnalyticsColors(
            zoneClimb = Color(0xFF9A4406),
            zoneFlat = Color(0xFF2B5C9E),
            zoneDescent = Color(0xFF0F766E),
            zoneStop = Color(0xFF526074),
            highRisk = Color(0xFFB82934),
            weatherRain = Color(0xFF0369A1),
            weatherSolar = Color(0xFF9A4406),
            weatherStorm = Color(0xFF4338CA),
        )

        val Dark = HiqeoAnalyticsColors(
            zoneClimb = Color(0xFFF2A65A),
            zoneFlat = Color(0xFF7FA8D9),
            zoneDescent = Color(0xFF56B89A),
            zoneStop = Color(0xFF9BA6B8),
            highRisk = Color(0xFFF07C69),
            weatherRain = Color(0xFF60BDF5),
            weatherSolar = Color(0xFFF5BF42),
            weatherStorm = Color(0xFFA5B4FC),
        )
    }
}

val HiqeoColors.analytics: HiqeoAnalyticsColors get() = if (isDark) HiqeoAnalyticsColors.Dark else HiqeoAnalyticsColors.Light

/**
 * Warna tanda grafik Rekap dan perbandingan segmen, urutan tetap: biru, hijau, oranye, merah anggur. Dipilih per tema dan lolos
 * uji jarak warna (buta warna dan penglihatan normal) serta kontras ≥ 3:1 terhadap `background`; `zone*` di atas terlalu mirip.
 */
val HiqeoColors.chart: List<Color> get() = if (isDark) CHART_DARK else CHART_LIGHT
private val CHART_LIGHT = listOf(Color(0xFF2563EB), Color(0xFF0E8A5F), Color(0xFFC2620A), Color(0xFFA61B4A))
private val CHART_DARK = listOf(Color(0xFF5B8DEF), Color(0xFF2FA874), Color(0xFFD98A1F), Color(0xFFE0486B))

/** `HiqeoPrismTheme.accentTeal`. */
val HiqeoColors.accentTeal: Color get() = if (isDark) Color(0xFF2DD4BF) else Color(0xFF0F766E)

/** `HiqeoPrismTheme.emerald`. */
val HiqeoColors.emerald: Color get() = if (isDark) Color(0xFF4ADE80) else Color(0xFF15803D)

val LocalHiqeoColors = staticCompositionLocalOf { HiqeoColors.Light }
