package id.nama.hiqeo.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.runtime.Composable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.ui.theme.HiqeoShadow
import id.nama.hiqeo.ui.theme.LocalHiqeoColors

/**
 * `HiqeoSurfaceStyleScope(framedCards: true)`: Beranda, Panduan/Keselamatan, dan Pengaturan memakai kartu berbingkai.
 * Layar lain memakai gaya Open Canvas (tanpa bingkai).
 */
val LocalFramedCards = staticCompositionLocalOf { false }

/**
 * Port `HiqeoTelemetrySurface`. Tanpa bingkai secara default (Open Canvas: isi langsung di atas latar). Versi
 * berbingkai ([framed], [LocalFramedCards], atau radius pil ≥ 900 dp): fill `cardSurface`, tepi 1 dp gradien
 * `cardSpecularTop` ke `cardBorderSubtle`, dan bayangan [HiqeoShadow.telemetry].
 */
@Composable
fun TelemetrySurface(
    modifier: Modifier = Modifier,
    framed: Boolean? = null,
    onClick: (() -> Unit)? = null,
    onClickLabel: String? = null,
    padding: PaddingValues = PaddingValues(16.dp),
    radius: Dp = 24.dp,
    content: @Composable ColumnScope.() -> Unit,
) {
    val colors = LocalHiqeoColors.current
    val shape = RoundedCornerShape(radius)
    val useFramed = framed ?: (LocalFramedCards.current || radius >= 900.dp)
    Column(
        modifier
            .then(if (useFramed) Modifier.dropShadow(shape, HiqeoShadow.telemetry(colors.isDark)).background(colors.glassFillSafe, shape) else Modifier)
            .clip(shape)
            .then(if (onClick != null) Modifier.clickable(onClickLabel = onClickLabel, role = Role.Button, onClick = onClick) else Modifier)
            .then(if (useFramed) Modifier.border(1.dp, Brush.linearGradient(listOf(colors.glassBorder, colors.hairline)), shape) else Modifier)
            .padding(padding),
        content = content,
    )
}

/** Port `HiqeoOpenCanvasDivider`: garis 0,75 dp `cardBorderSubtle` dengan jarak vertikal total [verticalSpacing]. */
@Composable
fun OpenCanvasDivider(modifier: Modifier = Modifier, verticalSpacing: Dp = 24.dp) {
    HorizontalDivider(modifier.padding(vertical = verticalSpacing / 2), thickness = 0.75.dp, color = LocalHiqeoColors.current.hairline)
}
