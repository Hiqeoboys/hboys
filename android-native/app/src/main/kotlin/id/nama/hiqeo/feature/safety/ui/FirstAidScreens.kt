package id.nama.hiqeo.feature.safety.ui

import android.content.Context
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import id.nama.hiqeo.feature.safety.domain.FirstAidGuide
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.AssetImage
import id.nama.hiqeo.ui.glass.GlassSurface
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Data P3K dibaca sekali per proses dari aset (±60 KB JSON). */
private object FirstAidData {
    @Volatile private var cached: FirstAidGuide? = null

    suspend fun load(context: Context): FirstAidGuide = cached ?: withContext(Dispatchers.IO) {
        FirstAidGuide.parse(context.assets.open(FirstAidGuide.ASSET).use { it.readBytes().decodeToString() }).also { cached = it }
    }
}

@Composable
private fun rememberFirstAidGuide(): FirstAidGuide? {
    val context = LocalContext.current
    return produceState<FirstAidGuide?>(null) { value = FirstAidData.load(context.applicationContext) }.value
}

@Composable
fun FirstAidListScreen(onBack: () -> Unit, onOpen: (String) -> Unit) {
    val guide = rememberFirstAidGuide()
    var category by rememberSaveable { mutableStateOf<String?>(null) }
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar("Panduan P3K & Survival", onBack)
        guide ?: return@Column
        LazyColumn(
            contentPadding = PaddingValues(HiqeoSpacing.lg),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
        ) {
            item {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
                    guide.categories.forEach { c ->
                        val selected = (category ?: guide.categories.first()) == c
                        FilterChip(selected = selected, onClick = { category = c }, label = { Text(c) })
                    }
                }
            }
            items(guide.topicsIn(category), key = { it.id }) { topic ->
                GlassSurface(Modifier.fillMaxWidth().clickable { onOpen(topic.id) }) {
                    Column(Modifier.padding(HiqeoSpacing.lg)) {
                        Text(topic.title, style = MaterialTheme.typography.titleMedium)
                        Text(topic.summary, style = MaterialTheme.typography.bodySmall, color = LocalHiqeoColors.current.textSecondary)
                    }
                }
            }
        }
    }
}

@Composable
fun FirstAidDetailScreen(topicId: String, onBack: () -> Unit) {
    val guide = rememberFirstAidGuide()
    val topic = guide?.topics?.firstOrNull { it.id == topicId }
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar(topic?.title ?: "P3K", onBack)
        topic ?: return@Column
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(horizontal = HiqeoSpacing.lg),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
        ) {
            Text(topic.summary, style = MaterialTheme.typography.bodyMedium)
            Section("Tanda bahaya (SOS / evakuasi segera)", topic.dangerSigns, warning = true)
            Text("Langkah pertolongan", style = MaterialTheme.typography.titleMedium, modifier = Modifier.semantics { heading() })
            topic.firstAidSteps.forEachIndexed { i, step ->
                GlassSurface(Modifier.fillMaxWidth()) {
                    Column(Modifier.padding(HiqeoSpacing.lg), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
                        topic.stepImages.getOrNull(i)?.let { AssetImage("guides/$it.webp", Modifier.fillMaxWidth()) }
                        Text("${i + 1}. $step", style = MaterialTheme.typography.bodyMedium)
                    }
                }
            }
            Section("Larangan & mitos berbahaya", topic.prohibitionsAndMyths, warning = true)
        }
    }
}

@Composable
private fun Section(title: String, lines: List<String>, warning: Boolean) {
    Text(title, style = MaterialTheme.typography.titleMedium, modifier = Modifier.semantics { heading() })
    lines.forEach { InfoCard(it, warning = warning) }
}
