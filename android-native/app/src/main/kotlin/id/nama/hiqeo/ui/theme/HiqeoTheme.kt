package id.nama.hiqeo.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalContext
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.glass.VisualEffectPolicy

@Composable
fun HiqeoTheme(dark: Boolean = isSystemInDarkTheme(), content: @Composable () -> Unit) {
    val colors = if (dark) HiqeoColors.Dark else HiqeoColors.Light
    val context = LocalContext.current
    val policy = remember(context) { VisualEffectPolicy.detect(context) }
    val scheme = (if (dark) darkColorScheme() else lightColorScheme()).copy(
        primary = colors.primary,
        onPrimary = colors.onPrimary,
        secondary = colors.secondary,
        onSecondary = colors.textPrimary,
        secondaryContainer = colors.secondary,
        onSecondaryContainer = colors.textPrimary,
        background = colors.background,
        onBackground = colors.textPrimary,
        surface = colors.surface,
        onSurface = colors.textPrimary,
        onSurfaceVariant = colors.textSecondary,
        outline = colors.hairline,
        outlineVariant = colors.hairline,
        error = colors.warning,
        onError = colors.onPrimary,
    )
    CompositionLocalProvider(LocalHiqeoColors provides colors, LocalVisualEffectPolicy provides policy) {
        MaterialTheme(colorScheme = scheme, typography = HiqeoTypography) {
            // Layar tidak dibungkus Surface, jadi tanpa ini Text jatuh ke Color.Black di tema gelap.
            CompositionLocalProvider(LocalContentColor provides scheme.onBackground, content = content)
        }
    }
}
