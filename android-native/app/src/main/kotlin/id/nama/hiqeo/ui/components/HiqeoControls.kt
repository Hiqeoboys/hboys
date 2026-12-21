package id.nama.hiqeo.ui.components

import androidx.annotation.DrawableRes
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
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
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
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
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import id.nama.hiqeo.R
import id.nama.hiqeo.ui.glass.GlassSurface
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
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

/**
 * Pengganti `GooeySelector` (K5): pil kaca dengan indikator `primary` yang bergeser (480 ms; langsung pindah saat
 * reduce motion). Tiap opsi ber-`Role.Tab` + `selected`, tinggi minimal 48 dp, haptik `SegmentTick` saat berganti.
 */
@Composable
fun <T> SegmentedSelector(options: List<T>, selected: T, onSelect: (T) -> Unit, label: (T) -> String, modifier: Modifier = Modifier) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    val reduce = LocalVisualEffectPolicy.current.reduceMotion
    val index = options.indexOf(selected).coerceAtLeast(0)
    val position by animateFloatAsState(index.toFloat(), tween(if (reduce) 0 else SLIDE_MS), label = "segmentIndicator")
    GlassSurface(modifier.fillMaxWidth(), shape = CircleShape) {
        // Indikator digambar di belakang baris agar tingginya selalu sama dengan opsi (label boleh 2 baris).
        Row(
            Modifier
                .padding(4.dp)
                .fillMaxWidth()
                .drawBehind {
                    val w = size.width / options.size.coerceAtLeast(1)
                    drawRoundRect(c.primary, topLeft = Offset(position * w, 0f), size = Size(w, size.height), cornerRadius = CornerRadius(size.height / 2))
                }
                .selectableGroup(),
        ) {
                options.forEachIndexed { i, option ->
                    val active = i == index
                    val textColor by animateColorAsState(if (active) c.onPrimary else c.textSecondary, tween(if (reduce) 0 else SLIDE_MS), label = "segmentText")
                    Box(
                        Modifier
                            .weight(1f)
                            .heightIn(min = SEGMENT_HEIGHT)
                            .clip(CircleShape)
                            .selectable(active, role = Role.Tab) {
                                if (!active) {
                                    haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                                    onSelect(option)
                                }
                            }
                            .padding(horizontal = 16.dp, vertical = 8.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(label(option), style = MaterialTheme.typography.labelLarge, color = textColor, maxLines = 2, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center)
                    }
                }
        }
    }
}

/**
 * Pil filter (`_ChapterChip` Flutter, pengganti `FilterChip`): tinggi visual 34 dp, area sentuh minimal 48 dp,
 * terpilih = `primary`/`onPrimary`, semantik `selected`, tekan skala 0,97, haptik `SegmentTick`. Label tidak dipotong.
 */
@Composable
fun HiqeoChip(label: String, selected: Boolean, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    val interaction = remember { MutableInteractionSource() }
    Box(
        modifier
            .minimumInteractiveComponentSize()
            .pressFeedback(interaction)
            .heightIn(min = 34.dp)
            .clip(CircleShape)
            .background(if (selected) c.primary else Color.Transparent)
            .border(0.9.dp, if (selected) c.primary else c.hairline, CircleShape)
            .selectable(selected, interaction, indication = null, role = Role.Button) {
                haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                onClick()
            }
            .padding(horizontal = 14.dp, vertical = 6.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(label, style = CHIP_TEXT, color = if (selected) c.onPrimary else c.textSecondary)
    }
}

/** Bilah cari pil berbingkai (`mountain_list_page` Flutter): ikon `search`, teks 14,5 sp, tombol hapus saat terisi. */
@Composable
fun HiqeoSearchField(value: String, onValueChange: (String) -> Unit, placeholder: String, modifier: Modifier = Modifier) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    TelemetrySurface(modifier.fillMaxWidth(), framed = true, radius = 999.dp, padding = PaddingValues(start = 16.dp, end = if (value.isEmpty()) 16.dp else 0.dp)) {
        Row(Modifier.heightIn(min = 48.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(painterResource(R.drawable.ic_lucide_search), contentDescription = null, Modifier.size(18.dp), tint = c.textSecondary)
            Spacer(Modifier.width(10.dp))
            val style = TextStyle(fontFamily = PlusJakartaSans, fontSize = 14.5.sp, color = c.textPrimary)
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
 * `Switch` M3 dengan warna Hiqeo (K6). Menyimpang dari `switchTheme` Flutter (track mati `hairline`, thumb `surface`)
 * karena kombinasi itu hampir tak terlihat di kartu putih: posisi mati memakai track `secondary` + tepi/thumb
 * `textSecondary` (≥ 3:1).
 */
@Composable
fun HiqeoSwitch(checked: Boolean, onCheckedChange: ((Boolean) -> Unit)?, modifier: Modifier = Modifier, enabled: Boolean = true) {
    val c = LocalHiqeoColors.current
    Switch(
        checked, onCheckedChange, modifier, enabled = enabled,
        colors = SwitchDefaults.colors(
            checkedThumbColor = c.onPrimary,
            checkedTrackColor = c.primary,
            checkedBorderColor = c.primary,
            uncheckedThumbColor = c.textSecondary,
            uncheckedTrackColor = c.secondary,
            uncheckedBorderColor = c.textSecondary,
        ),
    )
}

/**
 * Baris menu (K13, pengganti `FoldedPaperMenuRow`): ubin ikon, judul 17 sp tebal, subjudul 13 sp, lalu [trailing] atau
 * chevron kanan. Tinggi minimal 56 dp.
 */
@Composable
fun MenuRow(
    @DrawableRes icon: Int,
    title: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    subtitle: String? = null,
    trailing: (@Composable () -> Unit)? = null,
) {
    val c = LocalHiqeoColors.current
    Row(
        modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(16.dp))
            .clickable(role = Role.Button, onClick = onClick)
            .heightIn(min = 56.dp)
            .padding(horizontal = 12.dp, vertical = 10.dp),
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

private const val SLIDE_MS = 480
private val SEGMENT_HEIGHT = 48.dp
private val CHIP_TEXT = TextStyle(fontFamily = PlusJakartaSans, fontSize = 12.5.sp, fontWeight = FontWeight.Bold)
private val MENU_TITLE = TextStyle(fontFamily = PlusJakartaSans, fontSize = 17.sp, fontWeight = FontWeight.Bold)
private val MENU_SUBTITLE = TextStyle(fontFamily = PlusJakartaSans, fontSize = 13.sp, lineHeight = 17.sp)
