package id.nama.hiqeo.feature.recap.ui

import android.content.ActivityNotFoundException
import android.graphics.Bitmap
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onVisibilityChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.R
import id.nama.hiqeo.core.format.formatDayMonth
import id.nama.hiqeo.core.format.formatDurationShort
import id.nama.hiqeo.core.format.formatKm
import id.nama.hiqeo.core.format.groupDigits
import id.nama.hiqeo.core.media.canSaveToGallery
import id.nama.hiqeo.feature.analytics.ui.Bar
import id.nama.hiqeo.feature.analytics.ui.BarChart
import id.nama.hiqeo.feature.analytics.ui.ComparisonBar
import id.nama.hiqeo.feature.kartu.domain.KartuData
import id.nama.hiqeo.feature.kartu.domain.NormalizedPoint
import id.nama.hiqeo.feature.kartu.ui.KartuSharer
import id.nama.hiqeo.feature.plus.ui.PlusEmptyState
import id.nama.hiqeo.feature.plus.ui.PlusLockedPage
import id.nama.hiqeo.feature.plus.ui.PlusPage
import id.nama.hiqeo.feature.recap.domain.AnnualRecap
import id.nama.hiqeo.feature.recap.domain.HardestSession
import id.nama.hiqeo.feature.recap.domain.HighestPoint
import id.nama.hiqeo.feature.recap.domain.Landmark
import id.nama.hiqeo.feature.recap.domain.PreviousYear
import id.nama.hiqeo.feature.recap.domain.RecapDestination
import id.nama.hiqeo.feature.recap.domain.RecapWeek
import id.nama.hiqeo.feature.recap.render.MONTH_INITIALS
import id.nama.hiqeo.feature.recap.render.POSTER_HEIGHT
import id.nama.hiqeo.feature.recap.render.POSTER_WIDTH
import id.nama.hiqeo.feature.recap.render.RECAP_COVER
import id.nama.hiqeo.feature.recap.render.RecapPosterVariant
import id.nama.hiqeo.feature.recap.render.atWeek
import id.nama.hiqeo.feature.recap.render.farRidge
import id.nama.hiqeo.feature.recap.render.nearRidge
import id.nama.hiqeo.feature.recap.render.palette
import id.nama.hiqeo.feature.recap.render.ridgeHeights
import id.nama.hiqeo.feature.recap.render.ridgePoints
import id.nama.hiqeo.feature.social.ui.ChatPlayerSurface
import id.nama.hiqeo.feature.social.ui.rememberChatPlayer
import id.nama.hiqeo.ui.components.DotMatrixText
import id.nama.hiqeo.ui.components.GlassSheetHost
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.HiqeoChip
import id.nama.hiqeo.ui.components.HiqeoSheet
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.HiqeoSwitch
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MetricCell
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.SegmentedSelector
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.TwoColumnRow
import id.nama.hiqeo.ui.components.scaleDownToWidth
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.HiqeoMotion
import id.nama.hiqeo.ui.theme.HiqeoShadow
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.chart
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
import java.io.File
import java.time.LocalDate
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.roundToInt

private const val TITLE = "Rekap tahunan"

/**
 * Rekap tahunan, dirancang ulang dari nol (hanya angkanya yang berasal dari Flutter). Satu gagasan memegang halaman ini:
 * setahun digambar sebagai punggungan gunung, satu titik per minggu. Bab di bawahnya masing-masing satu kalimat berisi
 * fakta tahun itu, lalu satu gambar buktinya. Bab tanpa data tidak ditampilkan.
 */
@Composable
fun RecapScreen(onBack: () -> Unit, onStartActivity: () -> Unit, onOpenPlans: () -> Unit, viewModel: RecapViewModel = hiltViewModel()) {
    val ui by viewModel.ui.collectAsStateWithLifecycle()
    val message by viewModel.message.collectAsStateWithLifecycle()
    val video by viewModel.video.collectAsStateWithLifecycle()
    SnackbarEffect(message) { viewModel.message.value = null }
    val done = video as? RecapVideoUi.Done
    GlassSheetHost(done?.let { { VideoSheet(it, viewModel) } }, "Video rekap siap", viewModel::closeVideo) {
        RecapPage(ui, onBack, onStartActivity, onOpenPlans, viewModel)
    }
}

@Composable
private fun RecapPage(ui: RecapUi, onBack: () -> Unit, onStartActivity: () -> Unit, onOpenPlans: () -> Unit, viewModel: RecapViewModel) {
    when (val state = ui) {
        RecapUi.Locked -> PlusLockedPage(TITLE, "Lihat setahun langkahmu sebagai punggungan gunung, dari hari terberat sampai titik tertinggi, lalu bagikan posternya.", onBack, onOpenPlans)
        RecapUi.Loading -> PlusPage(TITLE, onBack) { HiqeoSkeleton(rows = 3, rowHeight = 220.dp) }
        RecapUi.Failed -> PlusPage(TITLE, onBack) {
            PlusEmptyState("Rekap belum bisa dibuka", "Riwayat aktivitas belum dapat dibaca.", R.drawable.ic_lucide_circle_alert, "Coba lagi", viewModel::retry)
        }
        is RecapUi.Ready -> PlusPage(TITLE, onBack, subtitle = "Dari sesi selesai di HP ini") {
            if (state.years.size > 1) {
                Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(bottom = 12.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    state.years.forEach { year -> HiqeoChip(year.toString(), year == state.recap.year, { viewModel.selectYear(year) }) }
                }
            }
            // Ganti tahun = halaman baru: pilihan minggu dan animasi mulai dari awal.
            key(state.recap.year) {
                if (state.recap.isEmpty) EmptyYear(state.recap, onStartActivity) else Story(state.recap, viewModel)
            }
        }
    }
}

@Composable
private fun EmptyYear(recap: AnnualRecap, onStartActivity: () -> Unit) {
    Cover(recap)
    Spacer(Modifier.height(24.dp))
    PlusEmptyState("Belum ada aktivitas di ${recap.year}", "Sesi pertamamu akan menjadi puncak pertama di garis ini.", R.drawable.ic_lucide_mountain, "Mulai aktivitas", onStartActivity)
}

@Composable
private fun Story(recap: AnnualRecap, viewModel: RecapViewModel) {
    Cover(recap)
    if (recap.elevationGainM >= 1) {
        ChapterBreak()
        ClimbChapter(recap)
    }
    ChapterBreak()
    ArchetypeChapter(recap)
    recap.hardest?.let {
        ChapterBreak()
        HardestChapter(it)
    }
    recap.highest?.let {
        ChapterBreak()
        HighestChapter(it, recap.year)
    }
    ChapterBreak()
    RhythmChapter(recap)
    if (recap.destinations.isNotEmpty()) {
        ChapterBreak()
        DestinationChapter(recap.destinations)
    }
    recap.previous?.let { previous ->
        previous.distanceChangePercent(recap.distanceM)?.let {
            ChapterBreak()
            PreviousChapter(recap, previous, it)
        }
    }
    ChapterBreak()
    TotalsChapter(recap)
    ChapterBreak()
    PosterChapter(viewModel)
    recap.hardest?.let {
        ChapterBreak()
        VideoChapter(hasRoute = it.route.size >= 2, viewModel)
    }
}

@Composable
private fun ChapterBreak() = OpenCanvasDivider(verticalSpacing = 64.dp)

/** [headline] adalah kalimat berisi fakta, bukan nama bagian. */
@Composable
private fun Chapter(headline: String, body: String? = null, content: @Composable ColumnScope.() -> Unit = {}) {
    val c = LocalHiqeoColors.current
    Column(Modifier.fillMaxWidth()) {
        Text(headline, Modifier.semantics { heading() }, style = hiqeoText(27.0, FontWeight.ExtraBold, 1.18, -0.6).tabular(), color = c.textPrimary)
        if (body != null) Text(body, Modifier.padding(top = 8.dp), style = hiqeoText(14.5, height = 1.5, spacing = 0.1).tabular(), color = c.textSecondary)
        content()
    }
}

/** 0 ke 1 saat pertama kali terlihat, bukan saat dikomposisi di luar layar. Pasang [Modifier] pada gambarnya. */
@Composable
private fun drawnOnView(durationMs: Int = 1_100, visibleAtStart: Boolean = false): Pair<Modifier, () -> Float> {
    val reduce = LocalVisualEffectPolicy.current.reduceMotion
    val progress = remember { Animatable(if (reduce) 1f else 0f) }
    var seen by remember { mutableStateOf(reduce || visibleAtStart) }
    LaunchedEffect(seen) { if (seen) progress.animateTo(1f, tween(durationMs, easing = HiqeoMotion.easeInOutCubic)) }
    return Modifier.onVisibilityChanged(minFractionVisible = 0.35f) { if (it) seen = true } to { progress.value }
}

@Composable
private fun Cover(recap: AnnualRecap) {
    val peak = remember(recap) { recap.weeks.indices.maxBy { recap.weeks[it].effort } }
    var selected by remember { mutableIntStateOf(-1) }
    GradientCard(RECAP_COVER, Modifier.fillMaxWidth(), padding = PaddingValues(0.dp)) {
        Column(Modifier.fillMaxWidth().padding(start = 22.dp, top = 26.dp, end = 22.dp)) {
            DotMatrixText(recap.year.toString(), Modifier.scaleDownToWidth(), dot = 7.dp, gap = 2.1.dp, letterSpacing = 7.dp, color = MeshInk.primary)
            if (!recap.isEmpty) {
                Text(
                    "${groupDigits(recap.sessionCount)} sesi\n${formatKm(recap.distanceM)}\n${groupDigits(recap.elevationGainM.roundToInt())} m naik",
                    Modifier.padding(top = 26.dp),
                    style = hiqeoText(33.0, FontWeight.ExtraBold, 1.14, -0.9).tabular(),
                    color = MeshInk.primary,
                )
                if (recap.statusLabel.isNotEmpty()) Text(recap.statusLabel, Modifier.padding(top = 10.dp), style = hiqeoText(14.0, FontWeight.SemiBold, 1.35, 0.1), color = MeshInk.secondary)
            }
            Spacer(Modifier.height(30.dp))
            if (!recap.isEmpty) {
                val index = if (selected >= 0) selected else peak
                Text(
                    if (selected >= 0 || recap.weeks.count { it.sessions > 0 } == 1) weekRange(recap.weeks[index]) else "Minggu terberat, ${weekRange(recap.weeks[index])}",
                    style = hiqeoText(13.0, FontWeight.Bold, 1.35, 0.0).tabular(), color = MeshInk.primary,
                )
                Text(weekDetail(recap.weeks[index], recap.through), Modifier.padding(bottom = 8.dp), style = hiqeoText(13.0, FontWeight.Medium, 1.35, 0.0).tabular(), color = MeshInk.secondary)
            }
        }
        YearRidge(recap, if (selected >= 0) selected else peak) { selected = it }
    }
}

private fun weekRange(week: RecapWeek): String = "${formatDayMonth(week.from)}–${formatDayMonth(week.to)}"

private fun weekDetail(week: RecapWeek, through: LocalDate): String = when {
    week.sessions > 0 -> "${week.sessions} sesi, ${formatKm(week.distanceM)}"
    week.from > through -> "Belum dijalani"
    else -> "Istirahat"
}

/** Punggungan setahun. Geser atau ketuk untuk membaca satu minggu; garis tipis menandai minggu yang dibaca. */
@Composable
private fun YearRidge(recap: AnnualRecap, marked: Int, onSelect: (Int) -> Unit) {
    val near = remember(recap) { nearRidge(ridgeHeights(recap.weeks)) }
    val far = remember(recap) { farRidge(ridgeHeights(recap.weeks)) }
    val weeks = recap.weeks.size
    val (onView, progress) = drawnOnView(visibleAtStart = true)
    val description = "Punggungan ${recap.year}: ${recap.days.size} hari aktif di ${recap.activeMonths} bulan"
    Column(Modifier.fillMaxWidth()) {
        Canvas(
            onView.fillMaxWidth().height(190.dp).semantics { contentDescription = description }.then(
                if (recap.isEmpty) Modifier else Modifier
                    .pointerInput(recap) { detectTapGestures { onSelect(weekAt(it.x, size.width, weeks)) } }
                    .pointerInput(recap) { detectHorizontalDragGestures { change, _ -> onSelect(weekAt(change.position.x, size.width, weeks)) } },
            ),
        ) {
            val top = 18.dp.toPx()
            val room = size.height - top
            val rise = progress()
            fun silhouette(values: List<Float>, scale: Float) = Path().apply {
                moveTo(0f, size.height)
                ridgePoints(values.map { it * scale * rise }, size.width, room).forEach { lineTo(it.x, top + it.y) }
                lineTo(size.width, size.height)
                close()
            }
            drawPath(silhouette(far, 0.94f), MeshInk.primary.copy(alpha = 0.2f))
            drawPath(silhouette(near, NEAR_SCALE), MeshInk.primary)
            if (!recap.isEmpty) {
                val peak = Offset((marked + 0.5f) / weeks * size.width, room * (1f - near.atWeek(marked) * NEAR_SCALE * rise))
                drawLine(MeshInk.primary, Offset(peak.x, 0f), Offset(peak.x, top + peak.y), 1.5.dp.toPx(), StrokeCap.Round)
                drawCircle(MeshInk.primary, 4.dp.toPx(), Offset(peak.x, 4.dp.toPx()))
            }
        }
        Row(Modifier.fillMaxWidth().background(MeshInk.primary).padding(top = 6.dp, bottom = 14.dp)) {
            MONTH_INITIALS.forEach { Text(it, Modifier.weight(1f), style = hiqeoText(11.0, FontWeight.Bold, 1.3, 0.0), color = Color.White.copy(alpha = 0.78f), textAlign = TextAlign.Center) }
        }
    }
}

private const val NEAR_SCALE = 0.82f

private fun weekAt(x: Float, width: Int, count: Int): Int = (x / width * count).toInt().coerceIn(0, count - 1)

@Composable
private fun ClimbChapter(recap: AnnualRecap) {
    val passed = recap.landmark.passedOn
    val total = "${groupDigits(recap.elevationGainM.roundToInt())} m"
    Chapter(
        "Tanjakanmu ${recap.landmark.label}",
        if (passed != null) "Totalnya $total. Garis ${recap.landmark.landmark.label} kamu lewati pada ${formatDayMonth(passed)}." else "Totalnya $total dari ${groupDigits(recap.landmark.landmark.heightM)} m.",
    ) {
        if (recap.climb.size >= MIN_CLIMB_STEPS) {
            ClimbCurve(recap)
        } else {
            val c = LocalHiqeoColors.current
            val target = recap.landmark.landmark
            val top = max(recap.elevationGainM, target.heightM.toDouble())
            Spacer(Modifier.height(20.dp))
            ComparisonBar("Kamu", total, (recap.elevationGainM / top).toFloat(), c.chart[2])
            Spacer(Modifier.height(14.dp))
            ComparisonBar(target.label, "${groupDigits(target.heightM)} m", (target.heightM / top).toFloat(), c.textSecondary.copy(alpha = 0.45f))
        }
    }
}

/** Di bawah ini kurva setahun nyaris kosong, jadi diganti dua batang pembanding. */
private const val MIN_CLIMB_STEPS = 3

/** Tanjakan kumulatif sepanjang tahun terhadap tinggi gunung; setiap anak tangga adalah satu sesi. */
@Composable
private fun ClimbCurve(recap: AnnualRecap) {
    val c = LocalHiqeoColors.current
    val measurer = rememberTextMeasurer()
    val label = hiqeoText(12.0, FontWeight.SemiBold, 1.3, 0.0).tabular()
    val (onView, progress) = drawnOnView(1_400)
    val target = recap.landmark.landmark
    val lines = if (target == Landmark.Everest) listOf(Landmark.Semeru, target) else listOf(target)
    Canvas(onView.padding(top = 24.dp).fillMaxWidth().height(210.dp).semantics { contentDescription = "Kurva tanjakan ${recap.year}, berakhir di ${groupDigits(recap.elevationGainM.roundToInt())} meter" }) {
        val top = max(recap.elevationGainM, target.heightM.toDouble()) * 1.12
        val length = LocalDate.of(recap.year, 1, 1).lengthOfYear()
        fun x(date: LocalDate) = date.dayOfYear / length.toFloat() * size.width
        fun y(meters: Double) = size.height * (1 - meters / top).toFloat()
        for (mountain in lines) {
            val at = y(mountain.heightM.toDouble())
            drawLine(c.textSecondary.copy(alpha = 0.55f), Offset(0f, at), Offset(size.width, at), 1.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 5.dp.toPx())))
            val text = measurer.measure("${mountain.label} ${groupDigits(mountain.heightM)} m", label)
            drawText(text, c.textSecondary, Offset(0f, at - text.size.height - 3.dp.toPx()))
        }
        val line = Path().apply {
            moveTo(0f, size.height)
            var last = 0.0
            for (step in recap.climb) {
                lineTo(x(step.date), y(last))
                lineTo(x(step.date), y(step.totalM))
                last = step.totalM
            }
            lineTo(x(recap.through), y(last))
        }
        val area = Path().apply {
            addPath(line)
            lineTo(x(recap.through), size.height)
            close()
        }
        clipRect(top = -8.dp.toPx(), right = size.width * progress() + if (progress() >= 1f) 8.dp.toPx() else 0f, bottom = size.height + 8.dp.toPx()) {
            drawPath(area, c.chart[2].copy(alpha = 0.14f))
            drawPath(line, c.chart[2], style = Stroke(2.5.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
            recap.landmark.passedOn?.let {
                val at = Offset(x(it), y(target.heightM.toDouble()))
                drawCircle(c.background, 7.dp.toPx(), at)
                drawCircle(c.chart[2], 5.dp.toPx(), at)
            }
        }
        drawLine(c.hairline, Offset(0f, size.height), Offset(size.width, size.height), 1.dp.toPx())
    }
    Row(Modifier.fillMaxWidth().padding(top = 6.dp), horizontalArrangement = Arrangement.SpaceBetween) {
        Text("Januari", style = label, color = c.textSecondary)
        Text("Desember", style = label, color = c.textSecondary)
    }
}

@Composable
private fun ArchetypeChapter(recap: AnnualRecap) {
    GradientCard(recap.archetype.palette, Modifier.fillMaxWidth(), padding = PaddingValues(horizontal = 22.dp, vertical = 28.dp)) {
        Text(recap.archetype.title, Modifier.semantics { heading() }, style = hiqeoText(34.0, FontWeight.ExtraBold, 1.08, -1.0), color = MeshInk.primary)
        Text(recap.tagline, Modifier.padding(top = 12.dp), style = hiqeoText(15.5, FontWeight.Medium, 1.45, 0.0), color = MeshInk.secondary)
        Spacer(Modifier.height(36.dp))
        // Bukti di balik arketipe, supaya judulnya bisa diperiksa.
        recap.evidences.forEach {
            Box(Modifier.fillMaxWidth().height(1.dp).background(MeshInk.chipBorder))
            Text(it, Modifier.padding(vertical = 11.dp), style = hiqeoText(13.5, FontWeight.SemiBold, 1.4, 0.0).tabular(), color = MeshInk.primary)
        }
    }
}

@Composable
private fun HardestChapter(day: HardestSession) {
    Chapter("${formatDayMonth(day.date)} adalah hari terberatmu", day.place) {
        if (day.route.size >= 2) RouteTrace(day.route)
        Spacer(Modifier.height(20.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            Box(Modifier.weight(1f)) { MetricCell("Jarak", formatKm(day.distanceM)) }
            Box(Modifier.weight(1f)) { MetricCell("Naik", "${groupDigits(day.gainM.roundToInt())} m") }
            Box(Modifier.weight(1f)) { MetricCell("Waktu gerak", formatDurationShort(day.movingSeconds.toLong())) }
        }
    }
}

/** Bentuk rute asli, digambar dari titik mulai ke titik akhir. */
@Composable
private fun RouteTrace(route: List<NormalizedPoint>) {
    val c = LocalHiqeoColors.current
    val (onView, progress) = drawnOnView(1_600)
    Canvas(onView.padding(top = 20.dp).fillMaxWidth().height(230.dp).semantics { contentDescription = "Bentuk rute hari itu" }) {
        val points = KartuData.fitRouteToRect(route, 0f, 0f, size.width, size.height, 10.dp.toPx())
        if (points.size < 2) return@Canvas
        val shown = (points.size * progress()).roundToInt().coerceIn(1, points.size)
        val path = Path().apply {
            moveTo(points[0].x, points[0].y)
            for (i in 1 until shown) lineTo(points[i].x, points[i].y)
        }
        drawPath(path, c.textPrimary, style = Stroke(3.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
        val start = Offset(points[0].x, points[0].y)
        drawCircle(c.background, 5.5.dp.toPx(), start)
        drawCircle(c.textPrimary, 5.5.dp.toPx(), start, style = Stroke(2.5.dp.toPx()))
        drawCircle(c.chart[2], 6.dp.toPx(), Offset(points[shown - 1].x, points[shown - 1].y))
    }
}

@Composable
private fun HighestChapter(highest: HighestPoint, year: Int) {
    val c = LocalHiqeoColors.current
    Column(Modifier.fillMaxWidth()) {
        Row(Modifier.semantics(mergeDescendants = true) { heading() }, verticalAlignment = Alignment.Bottom) {
            DotMatrixText(highest.altitudeM.roundToInt().toString(), Modifier.weight(1f, fill = false).scaleDownToWidth(), dot = 7.dp, gap = 2.1.dp, letterSpacing = 6.4.dp, color = c.textPrimary)
            Text("mdpl", Modifier.padding(start = 10.dp), style = hiqeoText(16.0, FontWeight.Bold, 1.0, 0.0), color = c.textSecondary)
        }
        Text(
            "Titik tertinggimu di $year${highest.place?.let { ", di $it" }.orEmpty()}, ${formatDayMonth(highest.date)}.",
            Modifier.padding(top = 18.dp),
            style = hiqeoText(16.0, FontWeight.Medium, 1.45, 0.0).tabular(),
            color = c.textPrimary,
        )
    }
}

@Composable
private fun RhythmChapter(recap: AnnualRecap) {
    val c = LocalHiqeoColors.current
    val favorite = recap.weekdayCounts.indices.maxBy { recap.weekdayCounts[it] }
    Chapter(
        if (recap.activeMonths == 1) "Kamu bergerak di satu bulan" else "Kamu bergerak di ${recap.activeMonths} bulan",
        if (recap.sessionCount > 1) "Paling sering hari ${AnnualRecap.DAY_NAMES[favorite]}, ${recap.weekdayCounts[favorite]} sesi. Rentang terpanjang ${recap.bestMonthStreak} bulan berturut-turut." else null,
    ) {
        Spacer(Modifier.height(22.dp))
        BarChart(
            recap.months.mapIndexed { i, m -> Bar(MONTH_INITIALS[i], m.sessions.toDouble(), if (m.sessions > 0) m.sessions.toString() else "", c.chart[0]) },
            description = "Sesi per bulan: " + recap.months.withIndex().filter { it.value.sessions > 0 }.joinToString { (i, m) -> "bulan ${i + 1}, ${m.sessions} sesi" },
        )
        Text("Jumlah sesi per bulan", Modifier.padding(top = 10.dp), style = hiqeoText(12.5, height = 1.35, spacing = 0.1), color = c.textSecondary)
    }
}

@Composable
private fun DestinationChapter(places: List<RecapDestination>) {
    val c = LocalHiqeoColors.current
    Chapter(if (places.size == 1) "Satu tempat yang kamu datangi" else "${places.size} tempat yang kamu datangi") {
        Spacer(Modifier.height(18.dp))
        places.take(MAX_PLACES).forEachIndexed { i, place ->
            if (i > 0) OpenCanvasDivider(verticalSpacing = 24.dp)
            Row(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(place.name, style = hiqeoText(16.0, FontWeight.Bold, 1.3, -0.1), color = c.textPrimary)
                    Text("${place.visits} kali${if (place.reachedSummit) ", sampai puncak" else ""}", style = hiqeoText(13.0, height = 1.4, spacing = 0.1).tabular(), color = c.textSecondary)
                }
                place.maxElevationM?.let { Text("${groupDigits(it.roundToInt())} m", Modifier.padding(start = 12.dp), style = hiqeoText(16.0, FontWeight.ExtraBold, 1.3, -0.1).tabular(), color = c.textPrimary) }
            }
        }
        if (places.size > MAX_PLACES) Text("dan ${places.size - MAX_PLACES} tempat lain", Modifier.padding(top = 16.dp), style = hiqeoText(13.0, height = 1.4), color = c.textSecondary)
    }
}

private const val MAX_PLACES = 6

@Composable
private fun PreviousChapter(recap: AnnualRecap, previous: PreviousYear, change: Double) {
    val percent = abs(change).roundToInt()
    Chapter(
        when {
            percent == 0 -> "Jarakmu sama dengan ${recap.year - 1}"
            change > 0 -> "Jarakmu $percent% lebih jauh dari ${recap.year - 1}"
            else -> "Jarakmu $percent% lebih pendek dari ${recap.year - 1}"
        },
        "Dibanding periode yang sama, 1 Jan–${formatDayMonth(previous.until)} ${recap.year - 1}: ${formatKm(previous.distanceM)} dari ${previous.sessions} sesi.",
    )
}

@Composable
private fun TotalsChapter(recap: AnnualRecap) {
    Column(verticalArrangement = Arrangement.spacedBy(22.dp)) {
        TwoColumnRow(right = { MetricCell("Sesi terjauh", formatKm(recap.longestDistanceM)) }) { MetricCell("Waktu gerak", formatDurationShort(recap.movingSeconds.toLong())) }
        TwoColumnRow(right = { MetricCell("Kalori", "${groupDigits(recap.caloriesKcal)} kkal", "Perkiraan") }) { MetricCell("Langkah", groupDigits(recap.steps), "Perkiraan bila tanpa sensor") }
        if (recap.summitCount > 0) MetricCell("Puncak dicapai", "${recap.summitCount} kali")
    }
}

@Composable
private fun PosterChapter(viewModel: RecapViewModel) {
    val context = LocalContext.current
    val choice by viewModel.posterChoice.collectAsStateWithLifecycle()
    val poster by viewModel.poster.collectAsStateWithLifecycle()
    val sharing by viewModel.sharing.collectAsStateWithLifecycle()
    val video by viewModel.video.collectAsStateWithLifecycle()
    Chapter("Bawa pulang tahunmu", "Poster 9:16, pas untuk story.") {
        Spacer(Modifier.height(18.dp))
        SegmentedSelector(RecapPosterVariant.entries, choice.variant, viewModel::setVariant, { it.label })
        PosterPreview(poster, Modifier.padding(vertical = 22.dp).align(Alignment.CenterHorizontally))
        if (choice.variant == RecapPosterVariant.Hardest) {
            HideLocationRow(choice.hideLocation, "Nama tempat dan bentuk rute dihapus dari poster. Riwayat di HP ini tetap utuh.", viewModel::setHideLocation)
            Spacer(Modifier.height(14.dp))
        }
        HiqeoButton(
            if (sharing) "Menyiapkan…" else "Bagikan poster",
            {
                viewModel.share { intent ->
                    try {
                        context.startActivity(intent)
                    } catch (_: ActivityNotFoundException) {
                        viewModel.message.value = "Tidak ada aplikasi untuk membagikan gambar."
                    }
                }
            },
            Modifier.fillMaxWidth(),
            enabled = poster != null && video !is RecapVideoUi.Exporting,
            loading = sharing,
            leading = { Icon(painterResource(R.drawable.ic_lucide_share_2), null, Modifier.size(18.dp)) },
        )
    }
}

@Composable
private fun HideLocationRow(hidden: Boolean, explanation: String, onChange: (Boolean) -> Unit) {
    val c = LocalHiqeoColors.current
    Row(Modifier.fillMaxWidth().toggleable(hidden, role = Role.Switch, onValueChange = onChange).padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f).padding(end = 16.dp)) {
            Text("Sembunyikan lokasi", style = hiqeoText(15.0, FontWeight.Bold, 1.3, 0.0), color = c.textPrimary)
            Text(explanation, style = hiqeoText(13.0, height = 1.4, spacing = 0.1), color = c.textSecondary)
        }
        HiqeoSwitch(hidden, null)
    }
}

@Composable
private fun VideoChapter(hasRoute: Boolean, viewModel: RecapViewModel) {
    val choice by viewModel.posterChoice.collectAsStateWithLifecycle()
    val satellite by viewModel.videoSatellite.collectAsStateWithLifecycle()
    val video by viewModel.video.collectAsStateWithLifecycle()
    VideoChapterContent(hasRoute, choice.hideLocation, satellite, video, viewModel::setHideLocation, { viewModel.videoSatellite.value = it }, viewModel::exportVideo, viewModel::closeVideo)
}

@Composable
internal fun VideoChapterContent(
    hasRoute: Boolean,
    hideLocation: Boolean,
    satellite: Boolean,
    video: RecapVideoUi,
    onHideLocation: (Boolean) -> Unit,
    onSatellite: (Boolean) -> Unit,
    onExport: () -> Unit,
    onCancel: () -> Unit,
) = Chapter("Putar ulang hari terberatmu", "Video 9:16 berdurasi 6 detik tanpa suara. Rutenya digambar dari awal sampai akhir.") {
    val c = LocalHiqeoColors.current
    Spacer(Modifier.height(18.dp))
    if (video is RecapVideoUi.Exporting) {
        ExportProgress(video.progress, onCancel)
        return@Chapter
    }
    if (hasRoute) {
        if (!hideLocation) {
            SegmentedSelector(listOf(false, true), satellite, onSatellite, { if (it) "Satelit" else "Topo" })
            Text("Peta dimuat dari internet, kecuali sudah tersimpan di HP ini.", Modifier.padding(top = 10.dp, bottom = 6.dp), style = hiqeoText(13.0, height = 1.4, spacing = 0.1), color = c.textSecondary)
        }
        HideLocationRow(hideLocation, "Peta, nama tempat, dan ketinggian dihapus dari video. Bentuk rutenya tetap terlihat.", onHideLocation)
        Spacer(Modifier.height(14.dp))
    }
    HiqeoButton("Buat video", onExport, Modifier.fillMaxWidth(), enabled = hasRoute, leading = { Icon(painterResource(R.drawable.ic_lucide_video), null, Modifier.size(18.dp)) })
    if (!hasRoute) Text("Hari terberat tahun ini tidak punya titik GPS, jadi rutenya tidak bisa digambar.", Modifier.padding(top = 10.dp), style = hiqeoText(13.0, height = 1.4, spacing = 0.1), color = c.textSecondary)
}

/** Layar dijaga menyala: ekspor bisa lebih lama dari batas mati layar, dan aplikasi di latar belakang diperlambat sistem. */
@Composable
private fun ExportProgress(progress: Float?, onCancel: () -> Unit) {
    val c = LocalHiqeoColors.current
    val view = LocalView.current
    DisposableEffect(view) {
        view.keepScreenOn = true
        onDispose { view.keepScreenOn = false }
    }
    val label = if (progress == null) "Menyiapkan peta dan gambar…" else "Membuat video, ${(progress * 100).roundToInt()}%"
    Text(label, style = hiqeoText(15.0, FontWeight.Bold, 1.3, 0.0).tabular(), color = c.textPrimary)
    val bar = Modifier.padding(top = 12.dp, bottom = 18.dp).fillMaxWidth().height(6.dp).semantics { contentDescription = "Kemajuan video" }
    if (progress == null) {
        LinearProgressIndicator(bar, color = c.primary, trackColor = c.secondary, strokeCap = StrokeCap.Round)
    } else {
        LinearProgressIndicator({ progress }, bar, color = c.primary, trackColor = c.secondary, strokeCap = StrokeCap.Round, drawStopIndicator = {})
    }
    HiqeoButton("Batalkan", onCancel, Modifier.fillMaxWidth(), HiqeoButtonVariant.Secondary)
}

@Composable
private fun VideoSheet(state: RecapVideoUi.Done, viewModel: RecapViewModel) {
    val context = LocalContext.current
    // API 26-28 tidak bisa menulis ke galeri tanpa izin penyimpanan, jadi pengguna memilih foldernya lewat pemilih sistem.
    val document = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument(KartuSharer.MIME_MP4)) { uri -> uri?.let(viewModel::saveVideoToDocument) }
    val note = if (state.video.mapMissing) "Peta belum bisa dimuat, jadi video ini hanya memakai bentuk rute. Periksa internet, lalu buat lagi." else "9:16, 6 detik, tanpa suara"
    HiqeoSheet("Video rekap siap", note) {
        VideoPreview(state.video.file, Modifier.align(Alignment.CenterHorizontally))
        Spacer(Modifier.height(18.dp))
        HiqeoButton(
            "Bagikan video",
            {
                try {
                    context.startActivity(viewModel.videoShareIntent(state.video))
                } catch (_: ActivityNotFoundException) {
                    viewModel.message.value = "Tidak ada aplikasi untuk membagikan video."
                }
            },
            Modifier.fillMaxWidth(),
            leading = { Icon(painterResource(R.drawable.ic_lucide_share_2), null, Modifier.size(18.dp)) },
        )
        Spacer(Modifier.height(10.dp))
        HiqeoButton(
            if (state.saving) "Menyimpan…" else "Simpan ke galeri",
            {
                if (canSaveToGallery) {
                    viewModel.saveVideoToGallery()
                } else {
                    try {
                        document.launch(viewModel.videoFileName())
                    } catch (_: ActivityNotFoundException) {
                        viewModel.message.value = "HP ini tidak punya pemilih berkas. Pakai Bagikan untuk menyimpan video."
                    }
                }
            },
            Modifier.fillMaxWidth(),
            HiqeoButtonVariant.Secondary,
            loading = state.saving,
            leading = { Icon(painterResource(R.drawable.ic_lucide_download), null, Modifier.size(18.dp)) },
        )
    }
}

@Composable
private fun VideoPreview(file: File, modifier: Modifier) {
    val player = rememberChatPlayer(Uri.fromFile(file).toString(), fallbackSec = null)
    Box(
        modifier.width(200.dp).aspectRatio(POSTER_WIDTH.toFloat() / POSTER_HEIGHT).clip(RoundedCornerShape(20.dp)).background(Color.Black)
            .clickable(onClickLabel = if (player.playing) "Jeda" else "Putar", role = Role.Button, onClick = player::toggle)
            .semantics { contentDescription = "Pratinjau video rekap" },
        Alignment.Center,
    ) {
        ChatPlayerSurface(player, Modifier.fillMaxSize())
        if (!player.playing) {
            Box(Modifier.size(56.dp).background(Color.Black.copy(alpha = 0.55f), CircleShape), Alignment.Center) {
                Icon(painterResource(R.drawable.ic_lucide_play), null, Modifier.size(24.dp), tint = Color.White)
            }
        }
    }
}

@Composable
private fun PosterPreview(poster: Bitmap?, modifier: Modifier) {
    val c = LocalHiqeoColors.current
    val shape = RoundedCornerShape(22.dp)
    Box(modifier.width(236.dp).aspectRatio(POSTER_WIDTH.toFloat() / POSTER_HEIGHT).dropShadow(shape, HiqeoShadow.telemetry(c.isDark)).clip(shape).background(c.secondary)) {
        if (poster != null) Image(poster.asImageBitmap(), "Pratinjau poster rekap", Modifier.fillMaxSize())
    }
}
