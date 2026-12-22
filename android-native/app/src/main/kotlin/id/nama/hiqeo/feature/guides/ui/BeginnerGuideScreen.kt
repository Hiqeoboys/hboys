package id.nama.hiqeo.feature.guides.ui

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.ui.components.insetBorder
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.guides.domain.BEGINNER_CHAPTERS
import id.nama.hiqeo.feature.guides.domain.BEGINNER_GUIDE_TOPICS
import id.nama.hiqeo.feature.guides.domain.BeginnerGuideChapter
import id.nama.hiqeo.feature.guides.domain.BeginnerGuideTopic
import id.nama.hiqeo.feature.guides.domain.TentSizeCategory
import id.nama.hiqeo.feature.guides.domain.TentType
import id.nama.hiqeo.feature.guides.domain.buildTentPitchingSteps
import id.nama.hiqeo.feature.guides.domain.tentSetupSummary
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.HiqeoChip
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText

/** Port `BeginnerGuidePage`: saring per bab, topik Open Canvas yang dibuka di tempat, deck bergambar, dan pemilih tenda. */
@Composable
fun BeginnerGuideScreen(initialTopicId: String?, onBack: () -> Unit, onOpenSiapNaik: () -> Unit, onOpenFirstAid: () -> Unit) {
    val c = LocalHiqeoColors.current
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

    Column(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Top + WindowInsetsSides.Horizontal))) {
        BackTopBar("Panduan Pemula", onBack)
        Row(
            Modifier.fillMaxWidth().height(46.dp).horizontalScroll(rememberScrollState()).padding(horizontal = 20.dp).selectableGroup(),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            HiqeoChip("Semua (${BEGINNER_GUIDE_TOPICS.size} Topik)", chapterId == null, { chapterId = null })
            BEGINNER_CHAPTERS.forEach { ch -> HiqeoChip(ch.filterLabel, chapterId == ch.id, { chapterId = ch.id }) }
        }
        Spacer(Modifier.height(6.dp))
        HorizontalDivider(thickness = 0.75.dp, color = c.hairline)
        LazyColumn(
            Modifier.fillMaxSize().hiqeoContentWidth(),
            state = listState,
            contentPadding = PaddingValues(start = 20.dp, top = 16.dp, end = 20.dp, bottom = 32.dp + WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()),
        ) {
            BEGINNER_CHAPTERS.filter { chapterId == null || it.id == chapterId }.forEachIndexed { index, chapter ->
                item(key = chapter.id) { ChapterHeading(chapter, Modifier.padding(top = if (index > 0) 24.dp else 0.dp, bottom = 6.dp)) }
                itemsIndexed(BEGINNER_GUIDE_TOPICS.filter { it.chapterId == chapter.id }, key = { _, it -> it.id }) { i, topic ->
                    if (i > 0) HorizontalDivider(thickness = 0.75.dp, color = c.hairline)
                    val steps = remember(topic, tentType, tentSize) { (if (topic.isInteractiveTent) buildTentPitchingSteps(tentType, tentSize) else topic.steps).map { it.toDeckStep() } }
                    GuideTopicSection(
                        topic.title, topic.summary, expandedId == topic.id, { expandedId = topic.id.takeIf { expandedId != topic.id } },
                        note = "${steps.size} langkah",
                    ) {
                        if (topic.isInteractiveTent) {
                            TentSelector(tentType, tentSize, { tentType = it }, { tentSize = it })
                            HorizontalDivider(Modifier.padding(vertical = 14.dp), thickness = 0.75.dp, color = c.hairline)
                        }
                        // Jenis tenda lain memulai deck dari langkah 1; ganti ukuran tetap di langkah yang sama.
                        key(if (topic.isInteractiveTent) tentType else null) {
                            IllustratedStepDeck(steps, "Langkah Teknis Bergambar", R.drawable.ic_lucide_compass, c.primary)
                        }
                    }
                }
            }
            item(key = "shortcuts") {
                OpenCanvasDivider(verticalSpacing = 28.dp)
                Text("LANGKAH BERIKUTNYA SEBELUM BERANGKAT", style = hiqeoText(11.0, FontWeight.Bold, height = 1.3, spacing = 1.1), color = c.textSecondary)
                Spacer(Modifier.height(6.dp))
                ShortcutRow(R.drawable.ic_lucide_list_checks, "Siapkan Pendakian", "Cek daftar perlengkapan, gunung tujuan, dan kesiapan rombongan.", onOpenSiapNaik)
                HorizontalDivider(thickness = 0.75.dp, color = c.hairline)
                ShortcutRow(R.drawable.ic_lucide_shield_alert, "Panduan Keselamatan & Survival", "Pelajari P3K gunung, hipotermia, petir, dan protokol tersesat.", onOpenFirstAid)
            }
        }
    }
}

/** Indeks item LazyColumn topik [topic] saat filter "Semua": per bab satu judul, lalu topik-topiknya. */
private fun initialTopicIndex(topic: BeginnerGuideTopic): Int {
    val before = BEGINNER_CHAPTERS.takeWhile { it.id != topic.chapterId }.sumOf { ch -> 1 + BEGINNER_GUIDE_TOPICS.count { it.chapterId == ch.id } }
    return before + 1 + BEGINNER_GUIDE_TOPICS.filter { it.chapterId == topic.chapterId }.indexOf(topic)
}

@Composable
private fun ChapterHeading(chapter: BeginnerGuideChapter, modifier: Modifier) {
    val c = LocalHiqeoColors.current
    Column(modifier) {
        Text(chapter.title, Modifier.semantics { heading() }, style = hiqeoText(16.5, FontWeight.ExtraBold, spacing = -0.2), color = c.textPrimary)
        Spacer(Modifier.height(3.dp))
        Text(chapter.subtitle, style = hiqeoText(12.5, height = 1.4), color = c.textSecondary)
    }
}

@Composable
private fun TentSelector(type: TentType, size: TentSizeCategory, onType: (TentType) -> Unit, onSize: (TentSizeCategory) -> Unit) {
    val c = LocalHiqeoColors.current
    val summary = remember(type, size) { tentSetupSummary(type, size) }
    val title = hiqeoText(12.0, FontWeight.ExtraBold)
    val gap = Arrangement.spacedBy(8.dp)
    Text("Pilih Jenis Tenda", style = title, color = c.textPrimary)
    Spacer(Modifier.height(6.dp))
    FlowRow(Modifier.selectableGroup(), horizontalArrangement = gap, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        TentType.entries.forEach { ChoicePill(it.label, it == type) { onType(it) } }
    }
    Spacer(Modifier.height(12.dp))
    Text("Ukuran / Kapasitas Tenda", style = title, color = c.textPrimary)
    Spacer(Modifier.height(6.dp))
    FlowRow(Modifier.selectableGroup(), horizontalArrangement = gap, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        TentSizeCategory.entries.forEach { ChoicePill(it.label, it == size) { onSize(it) } }
    }
    Spacer(Modifier.height(12.dp))
    FlowRow(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        SpecItem(R.drawable.ic_lucide_users, summary.crewLabel, c.textSecondary)
        SpecItem(R.drawable.ic_lucide_map_pin, "Min. ${summary.stakesLabel}", c.textSecondary)
        SpecItem(R.drawable.ic_lucide_ruler, summary.guylineLabel, c.textSecondary)
        summary.ridgePoleNote?.let { SpecItem(R.drawable.ic_lucide_compass, it, c.textPrimary) }
    }
}

@Composable
private fun ChoicePill(label: String, selected: Boolean, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    val shape = RoundedCornerShape(12.dp)
    Box(
        Modifier
            .clip(shape)
            .background(if (selected) c.primary else Color.Transparent)
            .selectable(selected, role = Role.RadioButton) {
                haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                onClick()
            }
            .heightIn(min = 44.dp)
            .insetBorder(0.9.dp, if (selected) c.primary else c.hairline, shape)
            .padding(horizontal = 12.dp, vertical = 8.dp),
        contentAlignment = Alignment.Center,
    ) { Text(label, style = hiqeoText(12.0, FontWeight.Bold), color = if (selected) c.onPrimary else c.textPrimary) }
}

@Composable
private fun SpecItem(@DrawableRes icon: Int, label: String, color: Color) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Icon(painterResource(icon), null, Modifier.size(14.dp), tint = color)
        Spacer(Modifier.width(5.dp))
        Text(label, style = hiqeoText(12.0, FontWeight.SemiBold), color = color)
    }
}

@Composable
private fun ShortcutRow(@DrawableRes icon: Int, title: String, subtitle: String, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).clickable(role = Role.Button, onClick = onClick).padding(vertical = 14.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(painterResource(icon), null, Modifier.size(20.dp), tint = c.textPrimary)
        Spacer(Modifier.width(14.dp))
        Column(Modifier.weight(1f)) {
            Text(title, style = hiqeoText(14.5, FontWeight.ExtraBold), color = c.textPrimary)
            Spacer(Modifier.height(2.dp))
            Text(subtitle, style = hiqeoText(12.2, height = 1.38), color = c.textSecondary)
        }
        Spacer(Modifier.width(8.dp))
        Icon(painterResource(R.drawable.ic_lucide_chevron_right), null, Modifier.size(18.dp), tint = c.textSecondary)
    }
}
