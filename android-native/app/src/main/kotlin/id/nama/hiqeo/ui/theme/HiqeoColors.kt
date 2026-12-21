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
            glassFillFallback = Color(0xEBFFFFFF),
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
            glassFillFallback = Color(0xEB161B27),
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

val LocalHiqeoColors = staticCompositionLocalOf { HiqeoColors.Light }
