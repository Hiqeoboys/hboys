package id.nama.hiqeo.ui.components

import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.isTraversalGroup
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.Velocity
import androidx.compose.ui.unit.dp
import dev.chrisbanes.haze.rememberHazeState
import id.nama.hiqeo.ui.glass.GlassSurface
import id.nama.hiqeo.ui.glass.LocalGlassScrim
import id.nama.hiqeo.ui.glass.LocalHazeState
import id.nama.hiqeo.ui.glass.glassSource
import id.nama.hiqeo.ui.theme.HiqeoRadius
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import kotlinx.coroutines.launch

/**
 * Port `showModalBottomSheet` + `GlassSurface(panel)` dari Beranda/Siap Naik: sheet digambar di dalam layar (bukan
 * jendela terpisah), sehingga kaca benar-benar mem-blur konten di belakangnya dan navbar tetap berada di atas sheet.
 * [sheet] null = tertutup. Tutup lewat tirai, geser ke bawah, atau tombol Back.
 */
@Composable
fun GlassSheetHost(
    sheet: (@Composable BoxScope.() -> Unit)?,
    title: String,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
    maxHeightFraction: Float = 0.86f,
    panelPadding: Dp = 0.dp,
    content: @Composable BoxScope.() -> Unit,
) {
    val haze = rememberHazeState()
    val dismiss by rememberUpdatedState(onDismiss)
    val scope = rememberCoroutineScope()
    // 0 = tertutup, 1 = terbuka; isi terakhir dipertahankan selama animasi keluar.
    val open = remember { Animatable(0f) }
    var shown by remember { mutableStateOf(sheet) }
    if (sheet != null) shown = sheet
    LaunchedEffect(sheet != null) {
        if (sheet != null) {
            open.animateTo(1f, tween(ENTER_MS, easing = SheetEasing))
        } else {
            open.animateTo(0f, tween(EXIT_MS, easing = SheetEasing))
            shown = null
        }
    }
    var panelHeight by remember { mutableIntStateOf(0) }
    val drag = { dy: Float -> scope.launch { open.snapTo((open.value - dy / panelHeight.coerceAtLeast(1)).coerceIn(0f, 1f)) } }
    val settle: suspend (Float) -> Unit = { velocity ->
        if (open.value < 0.5f || velocity > FLING_CLOSE_PX_PER_S) dismiss() else open.animateTo(1f, tween(EXIT_MS, easing = SheetEasing))
    }
    // Isi yang bergulir memakan geseran lebih dulu; sisanya di ujung atas menurunkan sheet, seperti bottom sheet sistem.
    val nested = remember {
        object : NestedScrollConnection {
            override fun onPreScroll(available: Offset, source: NestedScrollSource): Offset {
                if (source != NestedScrollSource.UserInput || available.y >= 0f || open.value >= 1f) return Offset.Zero
                drag(available.y)
                return Offset(0f, available.y)
            }

            override fun onPostScroll(consumed: Offset, available: Offset, source: NestedScrollSource): Offset {
                if (source != NestedScrollSource.UserInput || available.y <= 0f) return Offset.Zero
                drag(available.y)
                return Offset(0f, available.y)
            }

            override suspend fun onPreFling(available: Velocity): Velocity {
                if (open.value >= 1f) return Velocity.Zero
                settle(available.y)
                return available
            }
        }
    }
    BoxWithConstraints(modifier.fillMaxSize()) {
        val maxPanel = maxHeight * maxHeightFraction
        Box(
            // Hanya direkam selama sheet terlihat: isi tab tidak perlu lapisan tambahan saat tidak ada kaca di atasnya.
            Modifier.fillMaxSize().then(if (shown != null) Modifier.glassSource(haze) else Modifier).then(if (sheet != null) Modifier.clearAndSetSemantics {} else Modifier),
            content = content,
        )
        val body = shown ?: return@BoxWithConstraints
        BackHandler(enabled = sheet != null) { dismiss() }
        Box(
            Modifier
                .fillMaxSize()
                .drawBehind { drawRect(SCRIM, alpha = open.value.coerceIn(0f, 1f)) }
                .clickable(remember { MutableInteractionSource() }, indication = null, onClickLabel = "Tutup", onClick = { dismiss() }),
        )
        CompositionLocalProvider(LocalHazeState provides haze, LocalGlassScrim provides SCRIM) {
            Box(
                Modifier
                    .align(Alignment.BottomCenter)
                    .widthIn(max = 640.dp)
                    .fillMaxWidth()
                    .heightIn(max = maxPanel + panelPadding)
                    .imePadding()
                    .onSizeChanged { panelHeight = it.height }
                    .graphicsLayer { translationY = (1f - open.value) * size.height }
                    .semantics {
                        paneTitle = title
                        isTraversalGroup = true
                    }
                    .nestedScroll(nested)
                    .draggable(rememberDraggableState { drag(it) }, Orientation.Vertical, onDragStopped = { settle(it) }),
            ) { body() }
        }
    }
}

/** Panel kaca sheet, semua sudut 28 dp. Ketukan di dalamnya tidak menutup sheet. */
@Composable
fun GlassSheetPanel(modifier: Modifier = Modifier, content: @Composable BoxScope.() -> Unit) {
    GlassSurface(modifier.fillMaxWidth().pointerInput(Unit) {}, shape = RoundedCornerShape(HiqeoRadius.hero), content = content)
}

/**
 * Isi sheet berjudul untuk [GlassSheetHost]: gagang dan judul tetap di tempat, isi di bawahnya bergulir. Panel mengambang
 * 12 dp dari tepi dan di atas bilah gestur, jadi baris terakhir selalu terjangkau di layar pendek. [bottomInset] = ruang
 * navbar bila sheet dibuka dari layar tab.
 */
@Composable
fun HiqeoSheet(title: String, subtitle: String? = null, bottomInset: Dp = 0.dp, content: @Composable ColumnScope.() -> Unit) {
    GlassSheetPanel(Modifier.navigationBarsPadding().padding(start = 12.dp, end = 12.dp, bottom = 12.dp)) {
        Column(Modifier.fillMaxWidth().padding(top = 12.dp)) {
            SheetHandle(Modifier.align(Alignment.CenterHorizontally))
            Column(Modifier.padding(start = 20.dp, top = 14.dp, end = 20.dp, bottom = 10.dp)) {
                Text(title, Modifier.semantics { heading() }, style = MaterialTheme.typography.headlineSmall)
                if (subtitle != null) Text(subtitle, Modifier.padding(top = 2.dp), style = MaterialTheme.typography.bodySmall, color = LocalHiqeoColors.current.textSecondary)
            }
            Column(
                Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()).padding(start = 20.dp, end = 20.dp, bottom = 20.dp + bottomInset),
                content = content,
            )
        }
    }
}

/** Gagang sheet 36×4 dp. */
@Composable
fun SheetHandle(modifier: Modifier = Modifier) {
    Box(modifier.size(36.dp, 4.dp).background(LocalHiqeoColors.current.textSecondary.copy(alpha = 0.4f), CircleShape))
}

/** `Colors.black54`, tirai bawaan `showModalBottomSheet`. */
private val SCRIM = Color(0x8A000000)
private const val ENTER_MS = 250
private const val EXIT_MS = 200
private const val FLING_CLOSE_PX_PER_S = 1800f
private val SheetEasing = CubicBezierEasing(0f, 0f, 0.2f, 1f)
