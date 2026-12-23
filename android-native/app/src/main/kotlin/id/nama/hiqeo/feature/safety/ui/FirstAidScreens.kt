package id.nama.hiqeo.feature.safety.ui

import android.content.Context
import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.guides.ui.DeckStep
import id.nama.hiqeo.feature.guides.ui.GuideSectionTitle
import id.nama.hiqeo.feature.guides.ui.GuideTopicSection
import id.nama.hiqeo.feature.guides.ui.IllustratedStepDeck
import id.nama.hiqeo.feature.safety.domain.FirstAidGuide
import id.nama.hiqeo.feature.safety.domain.FirstAidTopic
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.HiqeoChip
import id.nama.hiqeo.ui.components.HiqeoSearchField
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.SkeletonBlock
import id.nama.hiqeo.ui.components.SkeletonLines
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.accentTeal
import id.nama.hiqeo.ui.theme.hiqeoText
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Data P3K dibaca sekali per proses dari aset (±60 KB JSON). */
private object FirstAidData {
    @Volatile private var cached: FirstAidGuide? = null

    suspend fun load(context: Context): FirstAidGuide = cached ?: withContext(Dispatchers.IO) {
        FirstAidGuide.parse(context.assets.open(FirstAidGuide.ASSET).use { it.readBytes().decodeToString() }).also { cached = it }
    }
}

/** Pencarian Flutter: judul, ringkasan, kategori, tanda bahaya, langkah, dan larangan. */
internal fun FirstAidGuide.search(category: String?, query: String): List<FirstAidTopic> {
    val q = query.trim()
    return topicsIn(category).filter { topic ->
        q.isEmpty() || (listOf(topic.title, topic.summary, topic.category) + topic.dangerSigns + topic.firstAidSteps + topic.prohibitionsAndMyths).any { it.contains(q, ignoreCase = true) }
    }
}

/** Port `FirstAidGuidePage`: cari, saring per kategori, dan buka topik di tempat dengan langkah bergambar. */
@Composable
fun FirstAidScreen(onBack: () -> Unit, onOpenSos: () -> Unit) {
    val context = LocalContext.current
    val guide by produceState<FirstAidGuide?>(null) { value = FirstAidData.load(context.applicationContext) }
    FirstAidContent(guide, onBack, onOpenSos)
}

@Composable
internal fun FirstAidContent(guide: FirstAidGuide?, onBack: () -> Unit, onOpenSos: () -> Unit, initiallyExpanded: String? = null) {
    val c = LocalHiqeoColors.current
    var query by rememberSaveable { mutableStateOf("") }
    var category by rememberSaveable { mutableStateOf<String?>(null) }
    var expandedId by rememberSaveable { mutableStateOf(initiallyExpanded) }
    Column(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Top + WindowInsetsSides.Horizontal))) {
        BackTopBar(
            "Panduan Keselamatan",
            onBack,
            trailing = {
                Box(
                    Modifier
                        .clip(CircleShape)
                        .background(c.warning.copy(alpha = 0.12f))
                        .clickable(onClickLabel = "Buka halaman SOS", role = Role.Button, onClick = onOpenSos)
                        .sizeIn(minWidth = 56.dp, minHeight = 48.dp)
                        .padding(horizontal = 14.dp, vertical = 6.dp),
                    contentAlignment = Alignment.Center,
                ) { Text("SOS", style = hiqeoText(14.0, FontWeight.ExtraBold, spacing = 0.5), color = c.warningText) }
            },
        )
        if (guide == null) {
            HiqeoSkeleton(Modifier.hiqeoContentWidth().padding(horizontal = 20.dp, vertical = 4.dp), spacing = 30.dp) {
                SkeletonBlock(Modifier.fillMaxWidth().height(48.dp), 24.dp)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { repeat(3) { SkeletonBlock(Modifier.weight(1f).height(36.dp)) } }
                repeat(6) { SkeletonLines() }
            }
            return@Column
        }
        HiqeoSearchField(
            query,
            { query = it.take(80) },
            "Cari gejala, tindakan P3K, atau survival...",
            Modifier.hiqeoContentWidth().padding(start = 20.dp, top = 4.dp, end = 20.dp, bottom = 6.dp),
            compact = true,
        )
        Row(
            Modifier.fillMaxWidth().height(48.dp).horizontalScroll(rememberScrollState()).padding(horizontal = 20.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            guide.categories.forEach { name ->
                HiqeoChip(name, name == (category ?: guide.categories.first()), {
                    category = name
                    expandedId = null
                })
            }
        }
        Spacer(Modifier.height(6.dp))
        HorizontalDivider(thickness = 0.75.dp, color = c.hairline)
        val topics = remember(guide, category, query) { guide.search(category, query) }
        if (topics.isEmpty()) {
            Box(Modifier.fillMaxSize().padding(20.dp), contentAlignment = Alignment.Center) {
                HiqeoStateView(
                    R.drawable.ic_lucide_search,
                    "Panduan tidak ditemukan",
                    "Tidak ada panduan keselamatan atau survival yang cocok dengan pencarian ini.",
                    actionLabel = "Hapus pencarian",
                    onAction = {
                        query = ""
                        category = null
                        expandedId = null
                    },
                )
            }
            return@Column
        }
        val toggle = { id: String -> expandedId = id.takeIf { expandedId != id } }
        LazyColumn(
            Modifier.fillMaxSize().hiqeoContentWidth(),
            contentPadding = PaddingValues(start = 20.dp, top = 16.dp, end = 20.dp, bottom = 32.dp + WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()),
        ) {
            if (query.isBlank() && (category == null || category == guide.categories.first())) {
                val (survival, medical) = topics.partition { it.isSurvivalChapter }
                item(key = "p3k") { ChapterHeading(R.drawable.ic_lucide_cross, "Keselamatan & P3K Lapangan", "10 topik kegawatdaruratan medis gunung dengan sketsa tindakan.") }
                topicItems(medical, expandedId, toggle)
                item(key = "survival") {
                    OpenCanvasDivider(verticalSpacing = 28.dp)
                    ChapterHeading(R.drawable.ic_lucide_compass, "Protokol Tersesat & Bertahan Hidup Multi-Hari", "Wilderness Survival: STOP, Rule of 3, bivak darurat, air, api, & pangan.")
                }
                topicItems(survival, expandedId, toggle)
            } else {
                topicItems(topics, expandedId, toggle)
            }
        }
    }
}

private fun LazyListScope.topicItems(topics: List<FirstAidTopic>, expandedId: String?, onToggle: (String) -> Unit) {
    itemsIndexed(topics, key = { _, it -> it.id }) { i, topic ->
        if (i > 0) HorizontalDivider(thickness = 0.75.dp, color = LocalHiqeoColors.current.hairline)
        GuideTopicSection(topic.title, topic.summary, expandedId == topic.id, { onToggle(topic.id) }, overline = topic.category) { TopicBody(topic) }
    }
}

@Composable
private fun ChapterHeading(@DrawableRes icon: Int, title: String, subtitle: String) {
    val c = LocalHiqeoColors.current
    Row(Modifier.padding(bottom = 6.dp)) {
        Icon(painterResource(icon), null, Modifier.padding(top = 2.dp).size(18.dp), tint = c.textPrimary)
        Spacer(Modifier.width(10.dp))
        Column(Modifier.weight(1f)) {
            Text(title, Modifier.semantics { heading() }, style = hiqeoText(16.0, FontWeight.ExtraBold, spacing = -0.2), color = c.textPrimary)
            Spacer(Modifier.height(2.dp))
            Text(subtitle, style = hiqeoText(12.4, height = 1.4), color = c.textSecondary)
        }
    }
}

@Composable
private fun TopicBody(topic: FirstAidTopic) {
    val c = LocalHiqeoColors.current
    val images = topic.stepImages.filterNotNull()
    if (images.size == topic.firstAidSteps.size) {
        IllustratedStepDeck(
            remember(topic) { topic.firstAidSteps.mapIndexed { i, step -> DeckStep("Langkah ${i + 1}", step, "guides/${images[i]}.webp") } },
            if (topic.isSurvivalChapter) "Protokol Bertahan Hidup" else "Langkah Pertolongan Pertama",
            if (topic.isSurvivalChapter) R.drawable.ic_lucide_compass else R.drawable.ic_lucide_heart_pulse,
            c.accentTeal,
        )
    } else {
        NoteList("Langkah Pertolongan Pertama", R.drawable.ic_lucide_heart_pulse, R.drawable.ic_lucide_check, topic.firstAidSteps, c.textPrimary)
    }
    OpenCanvasDivider(verticalSpacing = 20.dp)
    NoteList("Tanda Bahaya (SOS / Evakuasi Segera)", R.drawable.ic_lucide_triangle_alert, R.drawable.ic_lucide_triangle_alert, topic.dangerSigns, c.warningText)
    OpenCanvasDivider(verticalSpacing = 20.dp)
    NoteList("Larangan & Mitos Berbahaya", R.drawable.ic_lucide_circle_x, R.drawable.ic_lucide_x, topic.prohibitionsAndMyths, c.warningText)
}

@Composable
private fun NoteList(title: String, @DrawableRes icon: Int, @DrawableRes itemIcon: Int, items: List<String>, accent: Color) {
    GuideSectionTitle(title, icon, accent)
    Spacer(Modifier.height(10.dp))
    Column(verticalArrangement = Arrangement.spacedBy(9.dp)) {
        items.forEach {
            Row {
                Icon(painterResource(itemIcon), null, Modifier.padding(top = 3.dp).size(14.dp), tint = accent)
                Spacer(Modifier.width(9.dp))
                Text(it, Modifier.weight(1f), style = hiqeoText(13.5, height = 1.48), color = LocalHiqeoColors.current.textPrimary)
            }
        }
    }
}
