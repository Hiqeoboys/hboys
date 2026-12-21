package id.nama.hiqeo.feature.guides.ui

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.guides.domain.BEGINNER_CHAPTERS
import id.nama.hiqeo.feature.guides.domain.BEGINNER_GUIDE_TOPICS
import id.nama.hiqeo.feature.guides.domain.BeginnerGuideChapter
import id.nama.hiqeo.feature.guides.domain.BeginnerGuideTopic
import id.nama.hiqeo.feature.guides.domain.FieldSketchOverlay
import id.nama.hiqeo.feature.guides.domain.GuideStep
import id.nama.hiqeo.feature.guides.domain.TentSizeCategory
import id.nama.hiqeo.feature.guides.domain.TentType
import id.nama.hiqeo.feature.guides.domain.buildTentPitchingSteps
import id.nama.hiqeo.feature.guides.domain.tentSetupSummary
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.AssetImage
import id.nama.hiqeo.ui.components.HiqeoChip
import id.nama.hiqeo.ui.components.HiqeoIconButton
import id.nama.hiqeo.ui.components.MenuRow
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.HiqeoRadius
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import kotlinx.coroutines.launch

// Palet sketsa lapangan Flutter (FieldSketchPalette): gambar selalu berlatar gelap, apa pun tema aplikasinya.
private val SketchCanvas = Color(0xFF242B40)
private val SketchInk = Color(0xFFF2EFE9)
private val SketchSage = Color(0xFF6FCF97)
private const val SKETCH_ASPECT = 1440f / 966f

/** Port BeginnerGuidePage: chip bab, kartu topik yang bisa dibuka, deck langkah bergambar, dan pemilih tenda. */
@Composable
fun BeginnerGuideScreen(initialTopicId: String?, onBack: () -> Unit, onOpenSiapNaik: () -> Unit, onOpenFirstAid: () -> Unit) {
    val initial = BEGINNER_GUIDE_TOPICS.firstOrNull { it.id == initialTopicId }
    var chapterId by rememberSaveable { mutableStateOf<String?>(null) }
    var expandedId by rememberSaveable { mutableStateOf(initial?.id) }
    var tentType by rememberSaveable { mutableStateOf(TentType.DomeCross) }
    var tentSize by rememberSaveable { mutableStateOf(TentSizeCategory.SoloDuo1to2) }
    var scrolledToInitial by rememberSaveable { mutableStateOf(false) }
    val listState = rememberLazyListState()

    LaunchedEffect(Unit) {
        if (initial == null || scrolledToInitial) return@LaunchedEffect
        scrolledToInitial = true
        listState.scrollToItem(initialTopicIndex(initial))
    }

    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar("Panduan Pemula", onBack)
        LazyColumn(
            Modifier.hiqeoContentWidth(),
            state = listState,
            contentPadding = PaddingValues(start = 20.dp, end = 20.dp, bottom = HiqeoSpacing.xl),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
        ) {
            item(key = "chips") {
                FlowRow(Modifier.selectableGroup(), horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
                    HiqeoChip("Semua", chapterId == null, { chapterId = null })
                    BEGINNER_CHAPTERS.forEach { ch -> HiqeoChip(ch.filterLabel, chapterId == ch.id, { chapterId = ch.id }) }
                }
            }
            BEGINNER_CHAPTERS.filter { chapterId == null || it.id == chapterId }.forEach { chapter ->
                item(key = chapter.id) { ChapterHeading(chapter) }
                items(BEGINNER_GUIDE_TOPICS.filter { it.chapterId == chapter.id }, key = { it.id }) { topic ->
                    TopicCard(
                        topic = topic,
                        expanded = expandedId == topic.id,
                        onToggle = { expandedId = if (expandedId == topic.id) null else topic.id },
                        tentType = tentType,
                        tentSize = tentSize,
                        onTentType = { tentType = it },
                        onTentSize = { tentSize = it },
                    )
                }
            }
            item(key = "shortcuts") {
                TelemetrySurface(Modifier.fillMaxWidth().padding(top = HiqeoSpacing.sm), framed = true, padding = PaddingValues(6.dp), radius = 22.dp) {
                    MenuRow(R.drawable.ic_lucide_backpack, "Siapkan Pendakian", onOpenSiapNaik, subtitle = "Cek daftar perlengkapan, gunung tujuan, dan kesiapan rombongan.")
                    MenuRow(R.drawable.ic_lucide_life_buoy, "Panduan Keselamatan & Survival", onOpenFirstAid, subtitle = "Pelajari P3K gunung, hipotermia, petir, dan protokol tersesat.")
                }
            }
        }
    }
}

/** Indeks item LazyColumn topik [topic] saat filter "Semua": chip, lalu per bab satu judul + kartu topiknya. */
private fun initialTopicIndex(topic: BeginnerGuideTopic): Int {
    val before = BEGINNER_CHAPTERS.takeWhile { it.id != topic.chapterId }.sumOf { ch -> 1 + BEGINNER_GUIDE_TOPICS.count { it.chapterId == ch.id } }
    return 1 + before + 1 + BEGINNER_GUIDE_TOPICS.filter { it.chapterId == topic.chapterId }.indexOf(topic)
}

@Composable
private fun ChapterHeading(chapter: BeginnerGuideChapter) {
    Column(Modifier.padding(top = HiqeoSpacing.sm)) {
        Text(chapter.title, style = MaterialTheme.typography.titleMedium, modifier = Modifier.semantics { heading() })
        Text(chapter.subtitle, style = MaterialTheme.typography.bodySmall, color = LocalHiqeoColors.current.textSecondary)
    }
}

@Composable
private fun TopicCard(
    topic: BeginnerGuideTopic,
    expanded: Boolean,
    onToggle: () -> Unit,
    tentType: TentType,
    tentSize: TentSizeCategory,
    onTentType: (TentType) -> Unit,
    onTentSize: (TentSizeCategory) -> Unit,
) {
    val colors = LocalHiqeoColors.current
    TelemetrySurface(Modifier.fillMaxWidth(), framed = true, radius = 22.dp, padding = PaddingValues(0.dp)) {
        Column {
            Row(
                Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(22.dp))
                    .clickable(role = Role.Button, onClickLabel = if (expanded) "Tutup topik" else "Buka topik", onClick = onToggle)
                    .semantics { stateDescription = if (expanded) "Terbuka" else "Tertutup" }
                    .padding(HiqeoSpacing.lg),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(Modifier.weight(1f)) {
                    Text(topic.title, style = MaterialTheme.typography.titleSmall)
                    Text(topic.summary, style = MaterialTheme.typography.bodySmall, color = colors.textSecondary)
                }
                Icon(
                    painterResource(if (expanded) R.drawable.ic_lucide_chevron_up else R.drawable.ic_lucide_chevron_down),
                    contentDescription = null,
                    Modifier.padding(start = HiqeoSpacing.sm).size(20.dp),
                    tint = colors.textSecondary,
                )
            }
            if (expanded) {
                Column(
                    Modifier.padding(start = HiqeoSpacing.lg, end = HiqeoSpacing.lg, bottom = HiqeoSpacing.lg),
                    verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
                ) {
                    if (topic.isInteractiveTent) {
                        TentSelector(tentType, tentSize, onTentType, onTentSize)
                        // Deck dibuat ulang (kembali ke langkah 1) setiap jenis atau ukuran berganti.
                        key(tentType, tentSize) {
                            StepDeck(remember(tentType, tentSize) { buildTentPitchingSteps(tentType, tentSize) })
                        }
                    } else {
                        StepDeck(topic.steps)
                    }
                }
            }
        }
    }
}

@Composable
private fun TentSelector(type: TentType, size: TentSizeCategory, onType: (TentType) -> Unit, onSize: (TentSizeCategory) -> Unit) {
    val summary = remember(type, size) { tentSetupSummary(type, size) }
    Column(verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
        Text("Pilih Jenis Tenda", style = MaterialTheme.typography.labelLarge)
        FlowRow(Modifier.selectableGroup(), horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
            TentType.entries.forEach { HiqeoChip(it.label, it == type, { onType(it) }) }
        }
        Text("Ukuran Tenda", style = MaterialTheme.typography.labelLarge)
        FlowRow(Modifier.selectableGroup(), horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
            TentSizeCategory.entries.forEach { HiqeoChip(it.label, it == size, { onSize(it) }) }
        }
        listOfNotNull("Kru: ${summary.crewLabel}", "Pasak: minimal ${summary.stakesLabel}", summary.guylineLabel, summary.ridgePoleNote).forEach {
            Text(it, style = MaterialTheme.typography.bodySmall)
        }
    }
}

@Composable
private fun StepDeck(steps: List<GuideStep>) {
    val pager = rememberPagerState { steps.size }
    val scope = rememberCoroutineScope()
    val reduceMotion = LocalVisualEffectPolicy.current.reduceMotion
    fun go(page: Int) {
        scope.launch { if (reduceMotion) pager.scrollToPage(page) else pager.animateScrollToPage(page) }
    }
    Column(verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
        HorizontalPager(pager, pageSpacing = HiqeoSpacing.md, verticalAlignment = Alignment.Top) { page -> StepPage(steps[page]) }
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            // Tombol disembunyikan di ujung deck (HiqeoIconButton tanpa status nonaktif); ruangnya tetap dipertahankan.
            Box(Modifier.size(48.dp)) { if (pager.currentPage > 0) HiqeoIconButton(R.drawable.ic_lucide_chevron_left, "Langkah sebelumnya", { go(pager.currentPage - 1) }) }
            Text(
                "Langkah ${pager.currentPage + 1} dari ${steps.size}",
                Modifier.weight(1f).semantics { liveRegion = LiveRegionMode.Polite },
                style = MaterialTheme.typography.labelMedium,
                textAlign = TextAlign.Center,
            )
            Box(Modifier.size(48.dp)) { if (pager.currentPage < steps.lastIndex) HiqeoIconButton(R.drawable.ic_lucide_chevron_right, "Langkah berikutnya", { go(pager.currentPage + 1) }) }
        }
    }
}

@Composable
private fun StepPage(step: GuideStep) {
    val colors = LocalHiqeoColors.current
    Column(verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
        Box(Modifier.fillMaxWidth().aspectRatio(SKETCH_ASPECT).clip(RoundedCornerShape(HiqeoRadius.card)).background(SketchCanvas)) {
            AssetImage(step.sketchId.assetPath, Modifier.fillMaxSize(), contentScale = ContentScale.Fit)
            step.overlay?.let { OverlayPills(it, Modifier.align(Alignment.TopStart).padding(HiqeoSpacing.sm)) }
        }
        Text(step.title, style = MaterialTheme.typography.titleSmall)
        Text(step.instruction, style = MaterialTheme.typography.bodyMedium)
        step.tip?.let { Callout(R.drawable.ic_lucide_sparkles, "Tip: $it", colors.successText) }
        step.warning?.let { Callout(R.drawable.ic_lucide_triangle_alert, "Peringatan: $it", colors.warningText) }
    }
}

/** Pil anotasi tenda (ukuran, kru, pasak, ridge pole) di atas sketsa yang sama untuk semua ukuran. */
@Composable
private fun OverlayPills(overlay: FieldSketchOverlay, modifier: Modifier) {
    FlowRow(modifier, horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Pill(overlay.sizeTag, accent = true)
        Pill(overlay.personBadge)
        Pill(overlay.stakesBadge)
        if (overlay.showVestibuleRidgePole) Pill("+ Ridge Pole", accent = true)
    }
}

@Composable
private fun Pill(text: String, accent: Boolean = false) {
    val tint = if (accent) SketchSage else SketchInk
    val shape = RoundedCornerShape(10.dp)
    Text(
        text,
        color = tint,
        fontSize = 11.sp,
        fontWeight = FontWeight.Bold,
        modifier = Modifier
            .background(SketchCanvas.copy(alpha = 0.84f), shape)
            .border(1.dp, tint.copy(alpha = 0.42f), shape)
            .padding(horizontal = 8.dp, vertical = 3.dp),
    )
}

@Composable
private fun Callout(@DrawableRes icon: Int, text: String, tint: Color) {
    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(tint.copy(alpha = 0.10f)).padding(10.dp), verticalAlignment = Alignment.Top) {
        Icon(painterResource(icon), contentDescription = null, Modifier.size(16.dp), tint = tint)
        Spacer(Modifier.width(8.dp))
        Text(text, style = MaterialTheme.typography.bodySmall, color = tint)
    }
}
