package id.nama.hiqeo.ui.components

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import id.nama.hiqeo.R
import id.nama.hiqeo.ui.theme.FlutterTextMotion
import id.nama.hiqeo.ui.theme.HiqeoRadius
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.PlusJakartaSans

/**
 * Port `HiqeoStateView` (kosong/galat/offline): lencana ikon 48 dp, judul heading, pesan, dan aksi Secondary opsional,
 * di dalam kartu berbingkai radius 20.
 */
@Composable
fun HiqeoStateView(
    @DrawableRes icon: Int,
    title: String,
    message: String,
    modifier: Modifier = Modifier,
    actionLabel: String? = null,
    onAction: (() -> Unit)? = null,
    isError: Boolean = false,
) {
    val c = LocalHiqeoColors.current
    TelemetrySurface(modifier.fillMaxWidth(), framed = true, radius = 20.dp, padding = PaddingValues(24.dp)) {
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
            Box(Modifier.size(48.dp).background(if (isError) c.warning.copy(alpha = 0.14f) else c.primary.copy(alpha = 0.10f), CircleShape), contentAlignment = Alignment.Center) {
                Icon(painterResource(icon), contentDescription = null, Modifier.size(24.dp), tint = if (isError) c.warningText else c.primary)
            }
            Spacer(Modifier.height(12.dp))
            Text(title, Modifier.semantics { heading() }, style = MaterialTheme.typography.titleMedium, textAlign = TextAlign.Center)
            Spacer(Modifier.height(6.dp))
            Text(message, style = MaterialTheme.typography.bodySmall, color = c.textSecondary, textAlign = TextAlign.Center)
            if (actionLabel != null && onAction != null) {
                Spacer(Modifier.height(16.dp))
                HiqeoButton(actionLabel, onAction, variant = HiqeoButtonVariant.Secondary)
            }
        }
    }
}

/** `GooeySelector` di dalam pil berbingkai (tepi luar 4 dp), dipakai untuk memilih satu dari beberapa tampilan. */
@Composable
fun <T> SegmentedSelector(options: List<T>, selected: T, onSelect: (T) -> Unit, label: (T) -> String, modifier: Modifier = Modifier) {
    TelemetrySurface(modifier.fillMaxWidth(), framed = true, radius = HiqeoRadius.pill, padding = PaddingValues(4.dp)) {
        GooeySelector(options, selected, onSelect, label)
    }
}

/**
 * Pil filter (`_ChapterChip` Flutter, pengganti `FilterChip`): tinggi visual 34 dp, area sentuh minimal 48 dp,
 * terpilih = `primary`/`onPrimary`, semantik `selected`, tekan skala 0,97, haptik `SegmentTick`. Label tidak dipotong.
 * [large] = chip provinsi `mountain_list_page`: tinggi visual 44 dp, teks 13,5 sp, dan label nonaktif `textPrimary`.
 * [fill] = lebarnya ditentukan induk (`weight`): labelnya di tengah dan menyusut bila tidak muat, tidak membungkus.
 */
@Composable
fun HiqeoChip(label: String, selected: Boolean, onClick: () -> Unit, modifier: Modifier = Modifier, large: Boolean = false, fill: Boolean = false) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    val interaction = remember { MutableInteractionSource() }
    Box(
        modifier
            .minimumInteractiveComponentSize()
            .pressFeedback(interaction)
            .heightIn(min = if (large) 44.dp else 34.dp)
            .clip(CircleShape)
            .background(if (selected) c.primary else Color.Transparent)
            .selectable(selected, interaction, indication = null, role = Role.Button) {
                haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                onClick()
            }
            .insetBorder(if (large) 1.dp else 0.9.dp, if (selected) c.primary else c.hairline, CircleShape)
            .padding(horizontal = if (fill) 8.dp else if (large) 16.dp else 14.dp, vertical = 5.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            label,
            if (fill) Modifier.scaleDownToWidth() else Modifier,
            style = if (large) CHIP_TEXT.copy(fontSize = 13.5.sp) else CHIP_TEXT,
            color = if (selected) c.onPrimary else if (large) c.textPrimary else c.textSecondary,
        )
    }
}

/**
 * Bilah cari pil berbingkai (`mountain_list_page` Flutter): ikon `search`, teks 14,5 sp, tombol hapus saat terisi.
 * [compact] = varian `first_aid_guide_page`: isian putih tipis tanpa bingkai kartu dan teks 13,5 sp.
 */
@Composable
fun HiqeoSearchField(value: String, onValueChange: (String) -> Unit, placeholder: String, modifier: Modifier = Modifier, compact: Boolean = false) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    // 14 dp ditambah border 0,9 dp, seperti `Container` Flutter.
    val edge = if (compact) 14.9.dp else 16.dp
    TelemetrySurface(
        if (compact) modifier.fillMaxWidth().background(Color.White.copy(alpha = if (c.isDark) 0.05f else 0.72f), CircleShape).border(0.9.dp, c.hairline, CircleShape) else modifier.fillMaxWidth(),
        framed = !compact,
        radius = 999.dp,
        padding = PaddingValues(start = edge, end = if (value.isEmpty()) edge else 0.dp),
    ) {
        Row(Modifier.heightIn(min = 48.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(painterResource(R.drawable.ic_lucide_search), contentDescription = null, Modifier.size(18.dp), tint = c.textSecondary)
            Spacer(Modifier.width(if (compact) 8.dp else 10.dp))
            val style = TextStyle(textMotion = FlutterTextMotion, fontFamily = PlusJakartaSans, fontSize = if (compact) 13.5.sp else 14.5.sp, letterSpacing = 0.5.sp, color = c.textPrimary)
            BasicTextField(
                value = value,
                onValueChange = onValueChange,
                modifier = Modifier.weight(1f),
                singleLine = true,
                textStyle = style,
                cursorBrush = SolidColor(c.textPrimary),
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                decorationBox = { inner ->
                    Box(contentAlignment = Alignment.CenterStart) {
                        if (value.isEmpty()) Text(placeholder, style = style.copy(color = c.textSecondary), maxLines = 1, overflow = TextOverflow.Ellipsis)
                        inner()
                    }
                },
            )
            if (value.isNotEmpty()) {
                Box(
                    Modifier
                        .minimumInteractiveComponentSize()
                        .clip(CircleShape)
                        .clickable(onClickLabel = "Hapus pencarian", role = Role.Button) {
                            haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                            onValueChange("")
                        },
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(painterResource(R.drawable.ic_lucide_x), contentDescription = "Hapus pencarian", Modifier.size(17.dp), tint = c.textSecondary)
                }
            }
        }
    }
}

/**
 * Baris menu (K13, pengganti `FoldedPaperMenuRow`): ubin ikon, judul 17 sp tebal, subjudul 13 sp, lalu [trailing] atau
 * chevron kanan. Tinggi minimal 56 dp. [inset] 0 dp: ikonnya sejajar dengan isi lain di kanvas terbuka.
 */
@Composable
fun MenuRow(
    @DrawableRes icon: Int,
    title: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    subtitle: String? = null,
    inset: Dp = 12.dp,
    trailing: (@Composable () -> Unit)? = null,
) {
    val c = LocalHiqeoColors.current
    Row(
        modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(16.dp))
            .clickable(role = Role.Button, onClick = onClick)
            .heightIn(min = 56.dp)
            .padding(horizontal = inset, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Box(Modifier.size(40.dp).background(c.secondary, RoundedCornerShape(12.dp)), contentAlignment = Alignment.Center) {
            Icon(painterResource(icon), contentDescription = null, Modifier.size(20.dp), tint = c.textPrimary)
        }
        Column(Modifier.weight(1f)) {
            Text(title, style = MENU_TITLE)
            if (!subtitle.isNullOrEmpty()) {
                Spacer(Modifier.height(3.dp))
                Text(subtitle, style = MENU_SUBTITLE, color = c.textSecondary)
            }
        }
        if (trailing != null) trailing() else Icon(painterResource(R.drawable.ic_lucide_chevron_right), contentDescription = null, Modifier.size(18.dp), tint = c.textSecondary)
    }
}

private val CHIP_TEXT = TextStyle(textMotion = FlutterTextMotion, fontFamily = PlusJakartaSans, fontSize = 12.5.sp, fontWeight = FontWeight.Bold, letterSpacing = 0.25.sp)
private val MENU_TITLE = TextStyle(textMotion = FlutterTextMotion, fontFamily = PlusJakartaSans, fontSize = 17.sp, fontWeight = FontWeight.Bold, letterSpacing = 0.25.sp)
private val MENU_SUBTITLE = TextStyle(textMotion = FlutterTextMotion, fontFamily = PlusJakartaSans, fontSize = 13.sp, lineHeight = 17.sp, letterSpacing = 0.25.sp)

/** `FittedBox(scaleDown)`: satu baris yang mengecil bila tidak muat. */
@Composable
internal fun ScaleDownText(text: String, style: TextStyle, color: Color) {
    BasicText(
        text,
        style = style.copy(color = color),
        maxLines = 1,
        softWrap = false,
        autoSize = TextAutoSize.StepBased(minFontSize = 8.sp, maxFontSize = style.fontSize, stepSize = 0.25.sp),
    )
}
