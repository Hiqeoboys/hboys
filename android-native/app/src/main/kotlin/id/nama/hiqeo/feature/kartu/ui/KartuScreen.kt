package id.nama.hiqeo.feature.kartu.ui

import android.content.ActivityNotFoundException
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.R
import id.nama.hiqeo.core.media.canSaveToGallery
import id.nama.hiqeo.feature.kartu.domain.KartuStyle
import id.nama.hiqeo.feature.kartu.domain.KartuSubject
import id.nama.hiqeo.feature.kartu.domain.PhotoFrame
import id.nama.hiqeo.feature.kartu.domain.StatsFrame
import id.nama.hiqeo.feature.kartu.render.monochrome
import id.nama.hiqeo.feature.kartu.render.photoWindow
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.HiqeoIconButton
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.LightStatusBarIcons
import id.nama.hiqeo.ui.components.SkeletonBlock
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.glass.LocalHazeState
import id.nama.hiqeo.ui.theme.HiqeoMetrics
import id.nama.hiqeo.ui.theme.HiqeoTheme
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import kotlin.math.roundToInt
import kotlinx.coroutines.delay

/** Aksi editor; dipisah dari ViewModel supaya layar bisa dirender di tes. */
internal class KartuActions(
    val edit: ((KartuStyle) -> KartuStyle) -> Unit = {},
    val selectTool: (KartuTool) -> Unit = {},
    val pickPhoto: () -> Unit = {},
    val clearPhoto: () -> Unit = {},
    val reset: () -> Unit = {},
    val save: () -> Unit = {},
    val share: () -> Unit = {},
)

/** Editor kartu untuk sesi, lencana, dan streak. */
@Composable
fun KartuScreen(onBack: () -> Unit, viewModel: KartuViewModel = hiltViewModel()) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri -> uri?.let(viewModel::setPhoto) }
    // API 26-28 tidak bisa menulis ke galeri tanpa izin penyimpanan, jadi pengguna memilih foldernya lewat pemilih sistem.
    val document = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("image/png")) { uri -> uri?.let(viewModel::saveToDocument) }
    SnackbarEffect(state.message, viewModel::clearMessage)
    LightStatusBarIcons()
    KartuEditor(
        state,
        onBack,
        remember(viewModel, context) {
            KartuActions(
                edit = viewModel::edit,
                selectTool = viewModel::selectTool,
                pickPhoto = { picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) },
                clearPhoto = viewModel::clearPhoto,
                reset = viewModel::resetStyle,
                save = {
                    if (canSaveToGallery) {
                        viewModel.saveToGallery()
                    } else {
                        try {
                            document.launch(viewModel.fileName())
                        } catch (_: ActivityNotFoundException) {
                            viewModel.notify("HP ini tidak punya pemilih berkas. Pakai Bagikan untuk menyimpan kartu.")
                        }
                    }
                },
                share = {
                    viewModel.share { intent ->
                        try {
                            context.startActivity(intent)
                        } catch (_: ActivityNotFoundException) {
                            viewModel.notify("Tidak ada aplikasi untuk membagikan gambar.")
                        }
                    }
                },
            )
        },
    )
}

/** Chrome editor selalu gelap agar warna kartu dinilai terhadap latar yang sama di kedua tema. */
@Composable
internal fun KartuEditor(state: KartuUiState, onBack: () -> Unit, actions: KartuActions) = HiqeoTheme(dark = true) {
    CompositionLocalProvider(LocalHazeState provides null) {
        val subject = state.subject
        Column(Modifier.fillMaxSize().background(LocalHiqeoColors.current.background).safeDrawingPadding()) {
            BackTopBar(
                when (subject) {
                    is KartuSubject.Badge -> "Kartu Lencana"
                    is KartuSubject.Streak -> "Kartu Streak"
                    else -> "Kartu Pendakian"
                },
                onBack,
                trailing = if (subject != null && state.style != KartuStyle(state.style.preset, state.style.ratio)) {
                    { HiqeoIconButton(R.drawable.ic_lucide_rotate_ccw, "Kembalikan teks, warna, dan posisi", actions.reset) }
                } else null,
            )
            when {
                state.loading -> EditorSkeleton()
                subject == null -> HiqeoStateView(
                    R.drawable.ic_lucide_image,
                    "Kartu tidak bisa dibuat",
                    "Sesi atau lencananya tidak ditemukan di HP ini. Buka lagi dari Riwayat atau Pencapaian.",
                    Modifier.padding(16.dp),
                    actionLabel = "Kembali",
                    onAction = onBack,
                )
                else -> EditorBody(state, subject, actions)
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun EditorBody(state: KartuUiState, subject: KartuSubject, actions: KartuActions) = BoxWithConstraints(Modifier.fillMaxSize()) {
    // Saat mengetik hanya kolom teks yang tersisa di bawah kartu, supaya hasilnya tetap terlihat.
    val typing = WindowInsets.isImeVisible
    val controls: @Composable ColumnScope.() -> Unit = {
        Box(Modifier.fillMaxWidth().heightIn(min = PANEL_HEIGHT), contentAlignment = Alignment.CenterStart) { ToolPanel(state, subject, actions) }
        if (!typing) {
            ToolBar(subject.tools, state.tool, subject.statsLabel, actions.selectTool)
            ExportButtons(state, actions)
        }
    }
    if (maxWidth > maxHeight && !typing) {
        Row(Modifier.fillMaxSize()) {
            CardPreview(state, actions.edit, Modifier.weight(1f).fillMaxHeight().padding(horizontal = 16.dp, vertical = 8.dp))
            Column(Modifier.weight(1f).fillMaxHeight(), Arrangement.Bottom, content = controls)
        }
    } else {
        Column(Modifier.fillMaxSize()) {
            CardPreview(state, actions.edit, Modifier.weight(1f).fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp))
            controls()
        }
    }
}

/**
 * Foto dan statistik digeser langsung oleh GPU dari lapis yang sudah jadi, jadi geser dan cubit tidak menunggu kartu digambar
 * ulang. Rumus posisinya sama dengan [id.nama.hiqeo.feature.kartu.render.KartuRenderer].
 *
 * Gestur hanya mengenai satu lapis: foto saat alat Foto terbuka, statistik di semua alat lain.
 */
@Composable
private fun CardPreview(state: KartuUiState, onEdit: ((KartuStyle) -> KartuStyle) -> Unit, modifier: Modifier) = Box(modifier, contentAlignment = Alignment.Center) {
    val layer = state.layer
    if (layer == null) {
        HiqeoSkeleton(Modifier.aspectRatio(state.style.ratio.aspect(null))) { SkeletonBlock(Modifier.fillMaxSize(), 4.dp) }
        return@Box
    }
    val haptic = LocalHapticFeedback.current
    val edit by rememberUpdatedState(onEdit)
    val title = state.subject?.let(state.style::title).orEmpty()
    val name = state.subject?.statsLabel.orEmpty()
    val photo = layer.photo
    val grabbed = photo.takeIf { state.tool == KartuTool.Photo }
    var steps by remember { mutableIntStateOf(0) }
    var moving by remember { mutableStateOf(false) }
    LaunchedEffect(steps) {
        if (steps == 0) return@LaunchedEffect
        moving = true
        delay(900)
        moving = false
    }
    Box(
        Modifier
            .aspectRatio(layer.stats.width.toFloat() / layer.stats.height)
            .pointerInput(grabbed, layer.style.preset) {
                detectTransformGestures { centroid, pan, zoom, _ ->
                    steps++
                    val w = size.width.toFloat()
                    val h = size.height.toFloat()
                    if (grabbed == null) {
                        edit { it.copy(stats = it.stats.moved(w, h, centroid.x, centroid.y, pan.x, pan.y, zoom)) }
                    } else {
                        val window = photoWindow(layer.style.preset, w, h)
                        edit {
                            it.copy(frame = it.frame.moved(grabbed.width.toFloat(), grabbed.height.toFloat(), window.width(), window.height(), centroid.x - window.left, centroid.y - window.top, pan.x, pan.y, zoom))
                        }
                    }
                }
            }
            .pointerInput(grabbed) {
                detectTapGestures(onDoubleTap = {
                    haptic.performHapticFeedback(HapticFeedbackType.Confirm)
                    edit { if (grabbed == null) it.copy(stats = StatsFrame()) else it.copy(frame = PhotoFrame()) }
                })
            }
            .semantics {
                contentDescription = "Pratinjau kartu $title"
                customActions = STATS_STEPS.map { (direction, dx, dy) ->
                    CustomAccessibilityAction("Geser ${name.lowercase()} ke $direction") {
                        edit { it.copy(stats = it.stats.moved(1f, 1f, 0.5f, 0.5f, dx, dy, 1f)) }
                        true
                    }
                }
            }
            .clipToBounds()
            .drawBehind {
                if (photo != null) {
                    val window = photoWindow(layer.style.preset, size.width, size.height)
                    val crop = state.style.frame.crop(photo.width.toFloat(), photo.height.toFloat(), window.width(), window.height())
                    val scale = window.width() / crop.width
                    clipRect(window.left, window.top, window.right, window.bottom) {
                        withTransform({
                            translate(window.left - crop.left * scale, window.top - crop.top * scale)
                            scale(scale, scale, Offset.Zero)
                        }) {
                            drawImage(photo, colorFilter = if (layer.style.preset.monochrome) ColorFilter.colorMatrix(ColorMatrix().apply { setToSaturation(0f) }) else null)
                        }
                    }
                }
                val card = IntSize(size.width.roundToInt(), size.height.roundToInt())
                drawImage(layer.base, dstSize = card)
                val stats = state.style.stats
                val origin = Offset(stats.left(size.width), stats.top(size.height))
                withTransform({
                    translate(origin.x, origin.y)
                    scale(stats.scale, stats.scale, Offset.Zero)
                }) { drawImage(layer.stats, dstSize = card) }
                // Batas lapis yang sedang dipegang; hanya ada di pratinjau.
                if (grabbed == null && (moving || state.tool == KartuTool.Stats)) {
                    val dash = PathEffect.dashPathEffect(floatArrayOf(6.dp.toPx(), 5.dp.toPx()))
                    drawRect(Color(0x99080B12), origin, size * stats.scale, style = Stroke(3.dp.toPx()))
                    drawRect(Color.White, origin, size * stats.scale, style = Stroke(1.5.dp.toPx(), pathEffect = dash))
                }
            }
            // Kartu gelap menyatu dengan latar editor; garis ini hanya ada di pratinjau.
            .border(1.dp, LocalHiqeoColors.current.hairline),
    ) {
        AnimatedVisibility(moving, Modifier.align(Alignment.TopCenter).padding(top = 8.dp).clearAndSetSemantics {}, enter = fadeIn(), exit = fadeOut()) {
            Text(
                if (grabbed == null) name else KartuTool.Photo.label,
                Modifier.background(Color(0xD9080B12), CircleShape).padding(horizontal = 12.dp, vertical = 5.dp),
                style = hiqeoText(11.5, FontWeight.Bold), color = Color.White,
            )
        }
    }
    BusyDot(state.rendering || state.photoLoading, if (state.photoLoading) "Memuat foto" else "Menggambar ulang kartu", Modifier.align(Alignment.TopEnd))
}

/** Padanan geseran jari untuk TalkBack, 5% ukuran kartu setiap kali. */
private val STATS_STEPS = listOf(Triple("kiri", -0.05f, 0f), Triple("kanan", 0.05f, 0f), Triple("atas", 0f, -0.05f), Triple("bawah", 0f, 0.05f))

/** Hanya muncul bila pekerjaan lebih lama dari sekejap, supaya tidak berkedip di setiap ketikan. */
@Composable
private fun BusyDot(busy: Boolean, description: String, modifier: Modifier) {
    var shown by remember { mutableStateOf(false) }
    LaunchedEffect(busy) {
        if (busy) delay(160)
        shown = busy
    }
    AnimatedVisibility(shown, modifier, enter = fadeIn(), exit = fadeOut()) {
        CircularProgressIndicator(
            Modifier.background(Color(0xB3080B12), CircleShape).padding(8.dp).size(16.dp).semantics { contentDescription = description },
            color = Color.White, strokeWidth = 2.dp,
        )
    }
}

@Composable
private fun ExportButtons(state: KartuUiState, actions: KartuActions) = Row(
    Modifier.hiqeoContentWidth().padding(horizontal = 16.dp, vertical = 8.dp),
    horizontalArrangement = Arrangement.spacedBy(HiqeoMetrics.buttonPairGap),
) {
    val ready = state.layer != null && state.exporting == null
    HiqeoButton(
        "Simpan", actions.save, Modifier.weight(1f), HiqeoButtonVariant.Secondary, enabled = ready, loading = state.exporting == KartuExport.Save, minHeight = 52.dp,
        leading = { Icon(painterResource(R.drawable.ic_lucide_download), null, Modifier.size(18.dp)) },
    )
    HiqeoButton(
        "Bagikan", actions.share, Modifier.weight(1f), enabled = ready, loading = state.exporting == KartuExport.Share, minHeight = 52.dp,
        leading = { Icon(painterResource(R.drawable.ic_lucide_share_2), null, Modifier.size(18.dp)) },
    )
}

/** Mengikuti susunan editor: kartu, panel alat, lalu tombol. */
@Composable
private fun EditorSkeleton() = HiqeoSkeleton(Modifier.fillMaxSize().padding(horizontal = 16.dp, vertical = 8.dp), spacing = 12.dp) {
    Box(Modifier.fillMaxWidth().weight(1f), Alignment.Center) { SkeletonBlock(Modifier.aspectRatio(0.8f), 4.dp) }
    SkeletonBlock(Modifier.fillMaxWidth().height(PANEL_HEIGHT - 12.dp))
    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(HiqeoMetrics.buttonPairGap)) { repeat(2) { SkeletonBlock(Modifier.weight(1f).height(52.dp), 26.dp) } }
    Spacer(Modifier.height(0.dp))
}

/** Tinggi tetap supaya kartu tidak melompat saat alat diganti; hanya panel Teks dengan dua kolom dan warna kustom yang lebih tinggi. */
internal val PANEL_HEIGHT = 136.dp
