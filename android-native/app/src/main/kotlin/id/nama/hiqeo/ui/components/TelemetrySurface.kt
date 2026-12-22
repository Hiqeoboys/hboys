package id.nama.hiqeo.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.VerticalDivider
import androidx.compose.runtime.Composable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import id.nama.hiqeo.ui.theme.HiqeoShadow
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.tabular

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

/** Border `Container` Flutter: garisnya ikut mendorong isi ke dalam selebar [width], tidak seperti `Modifier.border`. */
fun Modifier.insetBorder(width: Dp, color: Color, shape: Shape): Modifier = border(width, color, shape).padding(width)

/** Port `HiqeoOpenCanvasDivider`: garis 0,75 dp `cardBorderSubtle` dengan jarak vertikal total [verticalSpacing]. */
@Composable
fun OpenCanvasDivider(modifier: Modifier = Modifier, verticalSpacing: Dp = 24.dp) {
    HorizontalDivider(modifier.padding(vertical = verticalSpacing / 2), thickness = 0.75.dp, color = LocalHiqeoColors.current.hairline)
}

/** Port `_TwoColHairlineRow`: dua kolom sama lebar, dipisah garis tegak 0,75 dp di tengah ruang [gap]. */
@Composable
fun TwoColumnRow(modifier: Modifier = Modifier, gap: Dp = 24.dp, right: (@Composable () -> Unit)?, left: @Composable () -> Unit) {
    Row(modifier.fillMaxWidth().height(IntrinsicSize.Min)) {
        Box(Modifier.weight(1f).fillMaxHeight()) { left() }
        if (right != null) VerticalDivider(Modifier.padding(horizontal = (gap - 0.75.dp) / 2), thickness = 0.75.dp, color = LocalHiqeoColors.current.hairline)
        Box(Modifier.weight(1f).fillMaxHeight()) { right?.invoke() }
    }
}

/** Port `_EstimateMetricCell`/`_TelemetryCell`: label kecil, angka tebal, dan keterangan opsional. */
@Composable
fun MetricCell(label: String, value: String, detail: String? = null) {
    val c = LocalHiqeoColors.current
    val small = MaterialTheme.typography.bodySmall
    Column {
        Text(label, style = small.copy(fontSize = 11.5.sp), color = c.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text(value, Modifier.padding(top = 3.dp), style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.ExtraBold).tabular(), color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
        if (detail != null) Text(detail, Modifier.padding(top = 2.dp), style = small.copy(fontSize = 10.5.sp).tabular(), color = c.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}
