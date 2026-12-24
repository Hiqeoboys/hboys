package id.nama.hiqeo.feature.kartu.ui

import android.graphics.Color as AndroidColor
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.kartu.domain.InkOn
import id.nama.hiqeo.feature.kartu.domain.KARTU_SUBTITLE_MAX
import id.nama.hiqeo.feature.kartu.domain.KARTU_TITLE_MAX
import id.nama.hiqeo.feature.kartu.domain.KartuPreset
import id.nama.hiqeo.feature.kartu.domain.KartuRatio
import id.nama.hiqeo.feature.kartu.domain.KartuStyle
import id.nama.hiqeo.feature.kartu.domain.KartuSubject
import id.nama.hiqeo.feature.kartu.domain.PhotoFrame
import id.nama.hiqeo.feature.kartu.domain.StatsFrame
import id.nama.hiqeo.feature.kartu.domain.readableInkOn
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.HiqeoChip
import id.nama.hiqeo.ui.components.HiqeoOutlinedField
import id.nama.hiqeo.ui.components.HiqeoPillButton
import id.nama.hiqeo.ui.components.HiqeoTextButton
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
import java.util.Locale
import kotlin.math.max
import kotlin.math.roundToInt

/** Pilihan alat di zona ibu jari. Satu panel terbuka pada satu waktu, jadi kartu mendapat ruang yang di Flutter dipakai empat baris kontrol. */
@Composable
internal fun ToolBar(tools: List<KartuTool>, selected: KartuTool, statsLabel: String, onSelect: (KartuTool) -> Unit) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    Row(Modifier.hiqeoContentWidth().padding(horizontal = 8.dp).selectableGroup()) {
        tools.forEach { tool ->
            val active = tool == selected
            Column(
                Modifier.weight(1f).heightIn(min = 56.dp).clip(RoundedCornerShape(16.dp)).selectable(active, role = Role.Tab) {
                    haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                    onSelect(tool)
                }.padding(vertical = 4.dp),
                Arrangement.Center,
                Alignment.CenterHorizontally,
            ) {
                Box(Modifier.background(if (active) c.secondary else Color.Transparent, CircleShape).padding(horizontal = 16.dp, vertical = 5.dp)) {
                    Icon(painterResource(tool.icon), null, Modifier.size(20.dp), tint = if (active) c.textPrimary else c.textSecondary)
                }
                Spacer(Modifier.height(2.dp))
                Text(if (tool == KartuTool.Stats) statsLabel else tool.label, style = hiqeoText(11.5, if (active) FontWeight.ExtraBold else FontWeight.SemiBold), color = if (active) c.textPrimary else c.textSecondary, maxLines = 1)
            }
        }
    }
}

@Composable
internal fun ToolPanel(state: KartuUiState, subject: KartuSubject, actions: KartuActions) = when (state.tool) {
    KartuTool.Preset -> PresetPanel(subject.presets, state.style, state.photo?.let { it.width.toFloat() / it.height }, state.thumbs, actions.edit)
    KartuTool.Ratio -> RatioPanel(state.style, state.photo?.let { it.width.toFloat() / it.height }, actions.edit)
    KartuTool.Photo -> PhotoPanel(state, actions)
    KartuTool.Stats -> StatsPanel(state.style.stats, subject.statsLabel.lowercase(), actions)
    KartuTool.Text -> TextPanel(state.style, subject, actions.edit)
    KartuTool.Color -> ColorPanel(state.style, state.photo != null, actions.edit)
}

private val EDGE = PaddingValues(horizontal = 16.dp)

/** Kotak terbesar berasio [aspect] di dalam [side] × [side]. */
private fun Modifier.within(side: Dp, aspect: Float) = if (aspect >= 1f) width(side).height(side / aspect) else height(side).width(side * aspect)

/** Thumbnail kartu pengguna sendiri, bukan nama preset. */
@Composable
private fun PresetPanel(presets: List<KartuPreset>, style: KartuStyle, photoAspect: Float?, thumbs: Map<KartuPreset, ImageBitmap>, onEdit: ((KartuStyle) -> KartuStyle) -> Unit) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    val list = rememberLazyListState(presets.indexOf(style.preset).coerceAtLeast(0))
    LazyRow(Modifier.fillMaxWidth().selectableGroup(), list, EDGE, horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.Bottom) {
        items(presets, key = { it.name }) { preset ->
            val selected = preset == style.preset
            Column(
                Modifier.width(88.dp).clip(RoundedCornerShape(10.dp)).selectable(selected, role = Role.RadioButton) {
                    haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                    onEdit { it.withPreset(preset) }
                }.padding(vertical = 2.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Box(Modifier.height(104.dp), Alignment.Center) {
                    val frame = RoundedCornerShape(6.dp)
                    Box(Modifier.border(2.dp, if (selected) c.textPrimary else Color.Transparent, frame).padding(4.dp)) {
                        val slot = Modifier.within(if (style.ratio.aspect(photoAspect) >= 1f) 80.dp else 96.dp, style.ratio.aspect(photoAspect)).clip(RoundedCornerShape(3.dp))
                        val thumb = thumbs[preset]
                        if (thumb != null) Image(thumb, null, slot) else Box(slot.background(c.secondary))
                    }
                }
                Text(
                    preset.title, Modifier.padding(top = 2.dp), style = hiqeoText(11.5, if (selected) FontWeight.ExtraBold else FontWeight.SemiBold),
                    color = if (selected) c.textPrimary else c.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}

@Composable
private fun RatioPanel(style: KartuStyle, photoAspect: Float?, onEdit: ((KartuStyle) -> KartuStyle) -> Unit) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    LazyRow(Modifier.fillMaxWidth().selectableGroup(), contentPadding = EDGE, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        items(KartuRatio.entries.filter { it != KartuRatio.Original || photoAspect != null }, key = { it.name }) { ratio ->
            val selected = ratio == style.ratio
            val tint = if (selected) c.textPrimary else c.textSecondary
            Column(
                Modifier.width(76.dp).clip(RoundedCornerShape(16.dp)).background(if (selected) c.secondary else Color.Transparent).selectable(selected, role = Role.RadioButton) {
                    haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                    onEdit { it.copy(ratio = ratio) }
                }.padding(vertical = 10.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Box(Modifier.size(44.dp), Alignment.Center) { Box(Modifier.within(38.dp, ratio.aspect(photoAspect)).border(1.8.dp, tint, RoundedCornerShape(4.dp))) }
                Text(ratio.label, Modifier.padding(top = 6.dp), style = hiqeoText(14.0, FontWeight.Bold), color = tint, maxLines = 1)
                Text(ratio.hint, style = hiqeoText(11.5, FontWeight.Medium), color = c.textSecondary, maxLines = 1)
            }
        }
    }
}

@Composable
private fun PhotoPanel(state: KartuUiState, actions: KartuActions) {
    val c = LocalHiqeoColors.current
    Column(Modifier.hiqeoContentWidth().padding(horizontal = 16.dp), Arrangement.spacedBy(8.dp)) {
        if (state.photo == null) {
            Text("Jadikan fotomu latar kartu. Tanpa foto, kartu memakai gradien preset atau warna polos.", style = hiqeoText(13.0, FontWeight.Medium, 1.4), color = c.textSecondary)
            HiqeoButton("Pilih foto", actions.pickPhoto, variant = HiqeoButtonVariant.Secondary, loading = state.photoLoading, minHeight = 48.dp, leading = { Icon(painterResource(R.drawable.ic_lucide_image_plus), null, Modifier.size(18.dp)) })
            return@Column
        }
        ScaleSlider("Zoom", "Zoom foto", state.style.frame.zoom, 1f..PhotoFrame.MAX_ZOOM) { value -> actions.edit { it.copy(frame = it.frame.copy(zoom = value)) } }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            HiqeoPillButton("Ganti", actions.pickPhoto, enabled = !state.photoLoading)
            HiqeoPillButton("Hapus", actions.clearPhoto)
            Text("Geser foto di kartu. Ketuk dua kali untuk posisi awal.", Modifier.weight(1f), style = hiqeoText(11.5, FontWeight.Medium, 1.35), color = c.textSecondary)
        }
    }
}

/** Penggeser ukuran: bisa dipakai satu tangan dan oleh TalkBack, tidak seperti cubitan. */
@Composable
private fun ScaleSlider(title: String, description: String, value: Float, range: ClosedFloatingPointRange<Float>, onChange: (Float) -> Unit) {
    val c = LocalHiqeoColors.current
    val label = String.format(Locale.ROOT, "%.1f", value).replace('.', ',') + "×"
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(title, style = hiqeoText(13.0, FontWeight.Bold), color = c.textPrimary)
        Slider(
            value,
            onChange,
            Modifier.weight(1f).padding(horizontal = 12.dp).semantics { contentDescription = description; stateDescription = label },
            valueRange = range,
            colors = SliderDefaults.colors(thumbColor = c.textPrimary, activeTrackColor = c.textPrimary, inactiveTrackColor = c.secondary),
        )
        Text(label, Modifier.width(38.dp), style = hiqeoText(13.0, FontWeight.Bold).tabular(), color = c.textPrimary, textAlign = TextAlign.End)
    }
}

@Composable
private fun StatsPanel(stats: StatsFrame, name: String, actions: KartuActions) {
    Column(Modifier.hiqeoContentWidth().padding(horizontal = 16.dp), Arrangement.spacedBy(8.dp)) {
        ScaleSlider("Ukuran", "Ukuran $name", stats.scale, StatsFrame.MIN_SCALE..StatsFrame.MAX_SCALE) { value ->
            actions.edit { it.copy(stats = it.stats.moved(1f, 1f, 0.5f, 0.5f, 0f, 0f, value / it.stats.scale)) }
        }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            HiqeoPillButton("Reset posisi", { actions.edit { it.copy(stats = StatsFrame()) } }, enabled = stats != StatsFrame())
            HiqeoPillButton("Warna", { actions.selectTool(KartuTool.Color) })
            Text("Geser atau cubit $name di kartu.", Modifier.weight(1f), style = hiqeoText(11.5, FontWeight.Medium, 1.35), color = LocalHiqeoColors.current.textSecondary)
        }
    }
}

@Composable
private fun TextPanel(style: KartuStyle, subject: KartuSubject, onEdit: ((KartuStyle) -> KartuStyle) -> Unit) {
    val hasSubtitle = subject is KartuSubject.Badge || style.preset.defaultSubtitle != null
    Column(Modifier.hiqeoContentWidth().padding(horizontal = 16.dp), Arrangement.spacedBy(12.dp)) {
        // Nama lencana tidak bisa diganti: kartunya menyatakan lencana yang benar-benar didapat.
        if (subject is KartuSubject.Hike) {
            HiqeoOutlinedField(
                style.title ?: subject.defaultTitle, { value -> onEdit { it.copy(title = value) } }, "Judul", KARTU_TITLE_MAX,
                imeAction = if (hasSubtitle) ImeAction.Next else ImeAction.Done,
            )
        }
        if (hasSubtitle) {
            HiqeoOutlinedField(style.subtitle ?: style.subtitle(subject), { value -> onEdit { it.copy(subtitle = value) } }, if (subject is KartuSubject.Badge) "Keterangan" else "Subjudul", KARTU_SUBTITLE_MAX, imeAction = ImeAction.Done)
        }
    }
}

private enum class ColorTarget { Ink, Accent, Background }

/** Nama dibacakan TalkBack. Gabungan warna pilihan `kCuratedTextColors` dan `kCuratedAccentColors` Flutter. */
private val PALETTE = listOf(
    "Putih" to 0xFFFFFFFF, "Gading" to 0xFFF4F1EA, "Perak" to 0xFFE2E8F0, "Kuning lembut" to 0xFFFDE68A, "Limau" to 0xFFD8EE1B, "Hijau daun" to 0xFF92D42B,
    "Hijau es" to 0xFF99F6E4, "Toska" to 0xFF2DD4BF, "Biru langit" to 0xFF38BDF8, "Oranye" to 0xFFF97316, "Merah jingga" to 0xFFFF551F, "Bata" to 0xFFC84E1A,
    "Hijau hutan" to 0xFF0C6A60, "Hijau lumut" to 0xFF1A241B, "Biru malam" to 0xFF0C1B33, "Arang" to 0xFF141820,
).map { (name, value) -> name to value.toInt() }

@Composable
private fun ColorPanel(style: KartuStyle, hasPhoto: Boolean, onEdit: ((KartuStyle) -> KartuStyle) -> Unit) {
    val c = LocalHiqeoColors.current
    var target by rememberSaveable { mutableStateOf(ColorTarget.Ink) }
    var custom by rememberSaveable { mutableStateOf(false) }
    val locked = target == ColorTarget.Background && hasPhoto
    Column(Modifier.fillMaxWidth()) {
        Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 8.dp).selectableGroup(), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            ColorTarget.entries.forEach {
                val label = when (it) {
                    ColorTarget.Ink -> "Teks"
                    ColorTarget.Accent -> if (style.preset.inkOn == InkOn.Accent) "Kertas" else "Aksen"
                    ColorTarget.Background -> "Latar"
                }
                HiqeoChip(label, it == target, { target = it })
            }
            Spacer(Modifier.weight(1f))
            if (!locked) HiqeoTextButton(if (custom) "Palet" else "Kustom", { custom = !custom }, color = c.textPrimary, contentPadding = PaddingValues(horizontal = 8.dp), style = hiqeoText(13.0, FontWeight.Bold))
        }
        Spacer(Modifier.height(8.dp))
        Box(Modifier.fillMaxWidth().heightIn(min = 64.dp), Alignment.CenterStart) {
            if (locked) {
                Text("Latar sedang memakai foto. Hapus fotonya di alat Foto untuk memilih warna polos.", Modifier.padding(EDGE), style = hiqeoText(13.0, FontWeight.Medium, 1.4), color = c.textSecondary)
            } else {
                val current = when (target) {
                    ColorTarget.Ink -> style.ink
                    ColorTarget.Accent -> style.accent
                    ColorTarget.Background -> style.background
                }
                val pick = { color: Int? ->
                    onEdit {
                        when (target) {
                            ColorTarget.Ink -> it.copy(ink = color)
                            ColorTarget.Accent -> it.copy(accent = color)
                            ColorTarget.Background -> it.copy(background = color)
                        }
                    }
                }
                if (custom) {
                    val (ink, accent) = style.colors(hasPhoto)
                    val shown = current ?: when (target) {
                        ColorTarget.Ink -> ink
                        ColorTarget.Accent -> accent
                        ColorTarget.Background -> style.preset.backdrop[1]
                    }
                    key(target) { ColorSliders(shown, isDefault = current == null, pick) }
                    return@Box
                }
                LazyRow(Modifier.fillMaxWidth().selectableGroup(), contentPadding = PaddingValues(horizontal = 12.dp)) {
                    item(key = "default") { Swatch("Warna bawaan preset", null, current == null) { pick(null) } }
                    if (current != null && PALETTE.none { it.second == current }) item(key = "custom") { Swatch("Warna kustom", current, true) { custom = true } }
                    items(PALETTE, key = { it.first }) { (name, color) -> Swatch(name, color, current == color) { pick(color) } }
                }
            }
        }
    }
}

/** Warna sebagai rona 0..360, kepekatan 0..1, dan terang 0..1. */
internal data class CardHsv(val hue: Float, val saturation: Float, val value: Float) {
    fun toArgb(): Int = AndroidColor.HSVToColor(floatArrayOf(hue, saturation, value))

    /** Rona tidak terlihat pada putih, abu-abu, dan hitam, jadi menggesernya dari sana sekaligus memberi warna. */
    fun withHue(next: Float) = if (saturation < 0.05f || value < 0.05f) CardHsv(next, max(saturation, 0.7f), max(value, 0.8f)) else copy(hue = next)

    companion object {
        fun of(color: Int) = FloatArray(3).also { AndroidColor.colorToHSV(color, it) }.let { CardHsv(it[0], it[1], it[2]) }
    }
}

private val HUES = List(7) { Color(AndroidColor.HSVToColor(floatArrayOf(it * 60f, 1f, 1f))) }

/** Pemilih warna bebas; jalur tiap penggeser menunjukkan warna yang akan didapat. */
@Composable
private fun ColorSliders(shown: Int, isDefault: Boolean, onPick: (Int) -> Unit) {
    // Rona dan kepekatan hilang saat warnanya menjadi hitam atau abu-abu, jadi pilihan terakhir disimpan apa adanya.
    var picked by remember { mutableStateOf<CardHsv?>(null) }
    val hsv = picked.takeUnless { isDefault } ?: CardHsv.of(shown)
    fun pick(next: CardHsv) {
        picked = next
        onPick(next.toArgb())
    }
    Column(Modifier.hiqeoContentWidth().padding(horizontal = 16.dp)) {
        ColorSlider("Rona", hsv.hue, 360f, "${hsv.hue.roundToInt()} derajat", HUES, hsv) { pick(hsv.withHue(it)) }
        ColorSlider("Pekat", hsv.saturation, 1f, "${(hsv.saturation * 100).roundToInt()} persen", listOf(0f, 1f).map { Color(hsv.copy(saturation = it).toArgb()) }, hsv) { pick(hsv.copy(saturation = it)) }
        ColorSlider("Terang", hsv.value, 1f, "${(hsv.value * 100).roundToInt()} persen", listOf(0f, 1f).map { Color(hsv.copy(value = it).toArgb()) }, hsv) { pick(hsv.copy(value = it)) }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ColorSlider(label: String, value: Float, max: Float, spoken: String, track: List<Color>, hsv: CardHsv, onChange: (Float) -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(label, Modifier.width(56.dp), style = hiqeoText(13.0, FontWeight.Bold), color = LocalHiqeoColors.current.textPrimary)
        Slider(
            value,
            onChange,
            Modifier.weight(1f).height(48.dp).semantics { contentDescription = label; stateDescription = spoken },
            thumb = { Box(Modifier.size(26.dp).background(Color(hsv.toArgb()), CircleShape).border(1.dp, Color(0xFF080B12), CircleShape).padding(1.dp).border(3.dp, Color.White, CircleShape)) },
            track = { Box(Modifier.fillMaxWidth().height(12.dp).background(Brush.horizontalGradient(track), CircleShape).border(1.dp, Color.White.copy(alpha = 0.28f), CircleShape)) },
            valueRange = 0f..max,
        )
    }
}

/** Bulatan 34 dp dengan area sentuh 48 dp; yang terpilih bertanda centang, bukan hanya cincin. */
@Composable
private fun Swatch(name: String, color: Int?, selected: Boolean, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    Box(
        Modifier.size(48.dp).clip(CircleShape).selectable(selected, role = Role.RadioButton) {
            haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
            onClick()
        }.semantics { contentDescription = name }.border(2.dp, if (selected) c.textPrimary else Color.Transparent, CircleShape),
        Alignment.Center,
    ) {
        Box(Modifier.size(34.dp).background(color?.let(::Color) ?: c.secondary, CircleShape).border(1.dp, Color.White.copy(alpha = 0.28f), CircleShape), Alignment.Center) {
            val tint = color?.let { Color(readableInkOn(it)) } ?: c.textPrimary
            if (selected || color == null) Icon(painterResource(if (selected) R.drawable.ic_lucide_check else R.drawable.ic_lucide_rotate_ccw), null, Modifier.size(16.dp), tint = tint)
        }
    }
}
