package id.nama.hiqeo.feature.safety.ui

import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.safety.domain.FirstAidGuide
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.AssetImage
import id.nama.hiqeo.ui.components.HiqeoChip
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.MenuRow
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.tabular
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
        if (guide == null) {
            HiqeoSkeleton(Modifier.padding(20.dp), rows = 5)
            return@Column
        }
        LazyColumn(
            Modifier.hiqeoContentWidth(),
            contentPadding = PaddingValues(start = 20.dp, end = 20.dp, bottom = HiqeoSpacing.xl),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
        ) {
            item(key = "chips") {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
                    guide.categories.forEach { c ->
                        HiqeoChip(c, (category ?: guide.categories.first()) == c, { category = c })
                    }
                }
            }
            item(key = "group") {
                // Panduan/Keselamatan: grup berbingkai seperti Flutter.
                TelemetrySurface(Modifier.fillMaxWidth(), framed = true, padding = PaddingValues(6.dp), radius = 22.dp) {
                    guide.topicsIn(category).forEachIndexed { i, topic ->
                        if (i > 0) HorizontalDivider(Modifier.padding(start = 64.dp, end = 12.dp), thickness = 0.75.dp, color = LocalHiqeoColors.current.hairline)
                        MenuRow(R.drawable.ic_lucide_briefcase_medical, topic.title, { onOpen(topic.id) }, subtitle = topic.summary)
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
    val colors = LocalHiqeoColors.current
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar(topic?.title ?: "P3K", onBack)
        topic ?: return@Column
        Column(
            Modifier.verticalScroll(rememberScrollState()).hiqeoContentWidth().padding(start = 20.dp, end = 20.dp, bottom = HiqeoSpacing.xl),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
        ) {
            Text(topic.summary, style = MaterialTheme.typography.bodyLarge, color = colors.textSecondary)
            Section("Tanda bahaya (SOS / evakuasi segera)", topic.dangerSigns, warning = true)
            Text("Langkah pertolongan", style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(top = HiqeoSpacing.sm).semantics { heading() })
            topic.firstAidSteps.forEachIndexed { i, step ->
                TelemetrySurface(Modifier.fillMaxWidth(), framed = true, radius = 20.dp) {
                    topic.stepImages.getOrNull(i)?.let {
                        AssetImage("guides/$it.webp", Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)))
                        Spacer(Modifier.height(HiqeoSpacing.md))
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md)) {
                        Box(Modifier.size(28.dp).background(colors.primary, CircleShape), contentAlignment = Alignment.Center) {
                            Text("${i + 1}", style = MaterialTheme.typography.labelLarge.tabular(), color = colors.onPrimary)
                        }
                        Text(step, Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium)
                    }
                }
            }
            Section("Larangan & mitos berbahaya", topic.prohibitionsAndMyths, warning = true)
        }
    }
}

@Composable
private fun Section(title: String, lines: List<String>, warning: Boolean) {
    Text(title, style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(top = HiqeoSpacing.sm).semantics { heading() })
    lines.forEach { InfoCard(it, warning = warning) }
}
