package id.nama.hiqeo.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.LocalRippleConfiguration
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.RippleConfiguration
import androidx.compose.material3.lightColorScheme
import androidx.compose.material.ripple.RippleAlpha
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.platform.LocalContext
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.glass.VisualEffectPolicy

/** Scrim modal: Obsidian di kedua tema (komponen M3 menambahkan alfanya sendiri). */
internal val HiqeoScrim = HiqeoColors.Dark.background

/**
 * Semua peran M3 diisi dari [HiqeoColors] seperti default konstruktor `ColorScheme` Flutter (container = `surface`),
 * supaya warna baseline ungu M3 tidak bocor ke dialog, sheet, switch, dan date picker.
 * Pengecualian: `surfaceContainerHighest` = `secondary` agar track switch mati tetap terlihat di atas kartu putih.
 */
internal fun hiqeoColorScheme(c: HiqeoColors): ColorScheme {
    val errorContainer = c.warning.copy(alpha = 0.14f).compositeOver(c.surface)
    // Semua peran diisi, jadi light/darkColorScheme menghasilkan objek yang sama; ColorScheme tidak menyimpan mode.
    return lightColorScheme(
        primary = c.primary,
        onPrimary = c.onPrimary,
        primaryContainer = c.secondary,
        onPrimaryContainer = c.textPrimary,
        inversePrimary = c.onPrimary,
        secondary = c.secondary,
        onSecondary = c.textPrimary,
        secondaryContainer = c.secondary,
        onSecondaryContainer = c.textPrimary,
        tertiary = c.primary,
        onTertiary = c.onPrimary,
        tertiaryContainer = c.secondary,
        onTertiaryContainer = c.textPrimary,
        background = c.background,
        onBackground = c.textPrimary,
        surface = c.surface,
        onSurface = c.textPrimary,
        surfaceVariant = c.secondary,
        onSurfaceVariant = c.textSecondary,
        surfaceTint = Color.Transparent, // tanpa rona elevasi
        inverseSurface = c.textPrimary, // snackbar
        inverseOnSurface = c.surface,
        error = c.warning,
        onError = c.onPrimary,
        errorContainer = errorContainer,
        onErrorContainer = c.warningText,
        outline = c.hairline,
        outlineVariant = c.hairline,
        scrim = HiqeoScrim,
        surfaceBright = c.surface,
        surfaceContainer = c.surface,
        surfaceContainerHigh = c.surface,
        surfaceContainerHighest = c.secondary,
        surfaceContainerLow = c.surface,
        surfaceContainerLowest = c.surface,
        surfaceDim = c.surface,
        primaryFixed = c.secondary,
        primaryFixedDim = c.secondary,
        onPrimaryFixed = c.textPrimary,
        onPrimaryFixedVariant = c.textPrimary,
        secondaryFixed = c.secondary,
        secondaryFixedDim = c.secondary,
        onSecondaryFixed = c.textPrimary,
        onSecondaryFixedVariant = c.textPrimary,
        tertiaryFixed = c.secondary,
        tertiaryFixedDim = c.secondary,
        onTertiaryFixed = c.textPrimary,
        onTertiaryFixedVariant = c.textPrimary,
    )
}

/** Setara highlight `primary` 8% Flutter: ripple tetap ada tetapi tipis (K7). Warna mengikuti warna konten. */
private val HiqeoRipple = RippleConfiguration(rippleAlpha = RippleAlpha(draggedAlpha = 0.12f, focusedAlpha = 0.10f, hoveredAlpha = 0.08f, pressedAlpha = 0.08f))

@Composable
fun HiqeoTheme(dark: Boolean = isSystemInDarkTheme(), content: @Composable () -> Unit) {
    val colors = if (dark) HiqeoColors.Dark else HiqeoColors.Light
    val context = LocalContext.current
    val policy = remember(context) { VisualEffectPolicy.detect(context) }
    val scheme = remember(colors) { hiqeoColorScheme(colors) }
    CompositionLocalProvider(LocalHiqeoColors provides colors, LocalVisualEffectPolicy provides policy) {
        MaterialTheme(colorScheme = scheme, typography = HiqeoTypography) {
            // Layar tidak dibungkus Surface, jadi tanpa ini Text jatuh ke Color.Black di tema gelap.
            CompositionLocalProvider(LocalContentColor provides scheme.onBackground, LocalRippleConfiguration provides HiqeoRipple, content = content)
        }
    }
}
