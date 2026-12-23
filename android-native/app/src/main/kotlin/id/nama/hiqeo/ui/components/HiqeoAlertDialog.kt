package id.nama.hiqeo.ui.components

import androidx.annotation.DrawableRes
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.ClipOp
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.error
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.util.lerp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import id.nama.hiqeo.ui.theme.LocalHiqeoColors

/**
 * Port `AlertDialog` Flutter: panel `surface` 40 dp dari tepi layar, tepi dalam 24 dp, dan aksi rata kanan ("Batal" lalu pil
 * `FilledButton` setinggi 40 dp berwarna [confirmColor]). [busy] mematikan kedua tombol dan ketukan di luar panel.
 */
@Composable
fun HiqeoAlertDialog(
    title: String,
    confirmLabel: String,
    onConfirm: () -> Unit,
    onDismiss: () -> Unit,
    radius: Dp = 28.dp,
    confirmEnabled: Boolean = true,
    confirmColor: Color = LocalHiqeoColors.current.primary,
    busy: Boolean = false,
    content: @Composable ColumnScope.() -> Unit,
) {
    val c = LocalHiqeoColors.current
    val dismiss = { if (!busy) onDismiss() }
    Dialog(dismiss, DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        val window = (LocalView.current.parent as? DialogWindowProvider)?.window
        SideEffect { window?.setDimAmount(BARRIER_ALPHA) }
        Box(
            Modifier
                .fillMaxSize()
                .clickable(remember { MutableInteractionSource() }, indication = null, onClickLabel = "Tutup", onClick = dismiss)
                .safeDrawingPadding()
                .padding(horizontal = 40.dp, vertical = 24.dp),
            contentAlignment = Alignment.Center,
        ) {
            Column(Modifier.widthIn(max = 560.dp).fillMaxWidth().background(c.surface, RoundedCornerShape(radius)).pointerInput(Unit) {}.padding(24.dp)) {
                Text(title, Modifier.semantics { heading() }, style = MaterialTheme.typography.headlineSmall, color = c.textPrimary)
                CompositionLocalProvider(LocalContentColor provides c.textPrimary, LocalTextStyle provides MaterialTheme.typography.bodyMedium) {
                    Column(Modifier.padding(vertical = 16.dp).weight(1f, fill = false).verticalScroll(rememberScrollState()), content = content)
                }
                Row(Modifier.fillMaxWidth().padding(top = 8.dp), Arrangement.spacedBy(8.dp, Alignment.End), Alignment.CenterVertically) {
                    HiqeoTextButton("Batal", dismiss, enabled = !busy)
                    Button(
                        onConfirm,
                        Modifier.weight(1f, fill = false).heightIn(min = 40.dp),
                        enabled = confirmEnabled && !busy,
                        colors = ButtonDefaults.buttonColors(
                            containerColor = confirmColor,
                            contentColor = c.onPrimary,
                            disabledContainerColor = c.textPrimary.copy(alpha = 0.12f),
                            disabledContentColor = c.textPrimary.copy(alpha = 0.38f),
                        ),
                        contentPadding = PaddingValues(horizontal = 24.dp),
                    ) { Text(confirmLabel, style = MaterialTheme.typography.labelLarge) }
                }
            }
        }
    }
}

/**
 * Port `TextField` ber-`OutlineInputBorder` Flutter: garis 1 dp `hairline` r4 (2 dp `primary` saat fokus), label yang naik ke
 * garis atas saat fokus atau terisi, dan penghitung `n/maks` di kanan bawah. Isi dipotong di [maxLength].
 * [radius] dan [fill] = varian form Akun (r16, isian `surface`); [prefix] tampil saat label naik; [error] mewarnai garis dan,
 * seperti [note], menggantikan penghitung. [icon] dan [trailing] (area 48 dp) mengapit isian.
 */
@Composable
fun HiqeoOutlinedField(
    value: String,
    onValueChange: (String) -> Unit,
    label: String,
    maxLength: Int,
    modifier: Modifier = Modifier,
    lines: Int = 1,
    enabled: Boolean = true,
    capitalization: KeyboardCapitalization = KeyboardCapitalization.Sentences,
    imeAction: ImeAction = ImeAction.Default,
    radius: Dp = 4.dp,
    fill: Color = Color.Transparent,
    prefix: String? = null,
    error: String? = null,
    note: String? = null,
    @DrawableRes icon: Int? = null,
    trailing: (@Composable () -> Unit)? = null,
    keyboardType: KeyboardType = KeyboardType.Unspecified,
    onDone: (() -> Unit)? = null,
) {
    val c = LocalHiqeoColors.current
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    val raised by animateFloatAsState(if (focused || value.isNotEmpty()) 1f else 0f, tween(LABEL_MS), label = "fieldLabel")
    var labelWidth by remember { mutableIntStateOf(0) }
    val text = MaterialTheme.typography.bodyLarge
    val textStart = if (icon != null) 46.dp else 16.dp
    val line = if (error != null) c.warningText else if (focused) c.primary else c.hairline
    // Isian yang sudah terisi dibuka dengan kursor di akhir teks, bukan di awal.
    var field by remember { mutableStateOf(TextFieldValue(value, TextRange(value.length))) }
    Column(modifier.fillMaxWidth()) {
        BasicTextField(
            if (field.text == value) field else field.copy(text = value, selection = TextRange(value.length)),
            {
                field = if (it.text.length <= maxLength) it else it.copy(text = it.text.take(maxLength))
                if (field.text != value) onValueChange(field.text)
            },
            Modifier.fillMaxWidth().semantics {
                contentDescription = label
                if (error != null) error(error)
            },
            enabled = enabled,
            singleLine = lines == 1,
            minLines = lines,
            maxLines = lines,
            textStyle = text.copy(color = c.textPrimary),
            cursorBrush = SolidColor(c.primary),
            keyboardOptions = KeyboardOptions(capitalization = capitalization, autoCorrectEnabled = if (keyboardType == KeyboardType.Ascii) false else null, keyboardType = keyboardType, imeAction = imeAction),
            keyboardActions = KeyboardActions(onDone = onDone?.let { { it() } }),
            interactionSource = interaction,
            decorationBox = { inner ->
                Box(
                    Modifier
                        .fillMaxWidth()
                        .drawBehind {
                            val stroke = (if (focused) 2.dp else 1.dp).toPx()
                            val start = 12.dp.toPx()
                            val gap = (labelWidth * LABEL_SCALE + 8.dp.toPx()) * raised
                            drawRoundRect(fill, cornerRadius = CornerRadius(radius.toPx()))
                            // Garis atas terputus selebar label (+4 dp di tiap sisi).
                            clipRect(start, -stroke, start + gap, stroke * 2, ClipOp.Difference) {
                                drawRoundRect(
                                    line,
                                    Offset(stroke / 2, stroke / 2),
                                    Size(size.width - stroke, size.height - stroke),
                                    CornerRadius(radius.toPx()),
                                    Stroke(stroke),
                                )
                            }
                        },
                    contentAlignment = Alignment.CenterStart,
                ) {
                    if (icon != null) {
                        Icon(painterResource(icon), contentDescription = null, Modifier.padding(start = 16.dp).size(18.dp), tint = if (focused) c.primary else c.textSecondary)
                    }
                    Row(Modifier.fillMaxWidth().padding(start = textStart, top = 16.dp, end = if (trailing != null) 52.dp else 16.dp, bottom = 16.dp)) {
                        if (prefix != null) Text(prefix, Modifier.clearAndSetSemantics {}.graphicsLayer { alpha = raised }, style = text, color = c.textSecondary)
                        Box(Modifier.weight(1f)) { inner() }
                    }
                    var labelBox by remember { mutableIntStateOf(0) }
                    Box(Modifier.matchParentSize().onSizeChanged { labelBox = it.height }.padding(horizontal = 16.dp), contentAlignment = Alignment.CenterStart) {
                        Text(
                            label,
                            Modifier
                                .clearAndSetSemantics {}
                                .onSizeChanged { labelWidth = it.width }
                                .graphicsLayer {
                                    transformOrigin = TransformOrigin(0f, 0.5f)
                                    scaleX = lerp(1f, LABEL_SCALE, raised)
                                    scaleY = scaleX
                                    translationX = (textStart - 16.dp).toPx() * (1 - raised)
                                    translationY = -labelBox / 2f * raised
                                },
                            style = text,
                            color = if (error != null) c.warningText else if (focused) c.primary else c.textSecondary,
                            maxLines = 1,
                        )
                    }
                    if (trailing != null) Box(Modifier.align(Alignment.CenterEnd).padding(end = 4.dp).size(48.dp), contentAlignment = Alignment.Center) { trailing() }
                }
            },
        )
        val message = error ?: note
        Text(
            message ?: "${value.length}/$maxLength",
            Modifier
                .align(if (message != null) Alignment.Start else Alignment.End)
                .padding(start = 16.dp, top = 4.dp, end = 16.dp)
                .then(if (message != null) Modifier.semantics { liveRegion = LiveRegionMode.Polite } else Modifier),
            style = MaterialTheme.typography.bodySmall,
            color = if (error != null) c.warningText else c.textSecondary,
        )
    }
}

/** `Colors.black54`, tirai bawaan `showDialog`. */
private const val BARRIER_ALPHA = 0.54f
private const val LABEL_SCALE = 0.75f
private const val LABEL_MS = 167
