package id.nama.hiqeo.feature.achievements.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.feature.achievements.data.AchievementSyncer
import id.nama.hiqeo.feature.achievements.domain.AchievementSnapshot
import id.nama.hiqeo.feature.achievements.domain.EvaluatedBadge
import id.nama.hiqeo.feature.achievements.domain.MAX_PINNED_BADGES
import id.nama.hiqeo.feature.achievements.domain.WeeklyHexState
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.glass.GlassSurface
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

@HiltViewModel
class AchievementsViewModel @Inject constructor(private val syncer: AchievementSyncer) : ViewModel() {
    val snapshot: StateFlow<AchievementSnapshot?> = syncer.snapshot

    private val mutableMessage = MutableStateFlow<String?>(null)
    val message: StateFlow<String?> = mutableMessage.asStateFlow()

    init {
        viewModelScope.launch { syncer.recompute() }
    }

    fun togglePin(badge: EvaluatedBadge) {
        viewModelScope.launch { mutableMessage.value = syncer.togglePin(badge.definition.id) }
    }
}

private fun WeeklyHexState.label() = when (this) {
    WeeklyHexState.Active -> "aktif"
    WeeklyHexState.Shielded -> "dilindungi shield"
    WeeklyHexState.AtRisk -> "rawan putus"
    WeeklyHexState.Pending -> "berjalan"
    WeeklyHexState.Missed -> "kosong"
}

private fun WeeklyHexState.glyph() = when (this) {
    WeeklyHexState.Active -> "⬢"
    WeeklyHexState.Shielded -> "⛨"
    WeeklyHexState.AtRisk -> "◈"
    WeeklyHexState.Pending -> "⬡"
    WeeklyHexState.Missed -> "·"
}

@Composable
fun AchievementsScreen(onBack: () -> Unit, viewModel: AchievementsViewModel = hiltViewModel()) {
    val snap by viewModel.snapshot.collectAsStateWithLifecycle()
    val message by viewModel.message.collectAsStateWithLifecycle()
    val colors = LocalHiqeoColors.current
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar("Pencapaian", onBack)
        val s = snap ?: return@Column
        LazyColumn(contentPadding = PaddingValues(HiqeoSpacing.lg), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md)) {
            item {
                GlassSurface(Modifier.fillMaxWidth()) {
                    Column(Modifier.padding(HiqeoSpacing.lg), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.xs)) {
                        Text("Streak mingguan ${s.streak.weeklyCurrent} · ${s.streak.weeklyStatus.label}", style = MaterialTheme.typography.titleMedium)
                        Text(
                            "Terpanjang ${s.streak.weeklyLongest} minggu" + if (s.streak.hasRecoveryShield) " · Shield siap" else "",
                            style = MaterialTheme.typography.bodySmall,
                            color = colors.textSecondary,
                        )
                        val weeks = s.streak.recentWeeks
                        Text(
                            weeks.joinToString(" ") { it.state.glyph() },
                            style = MaterialTheme.typography.titleLarge,
                            modifier = Modifier.semantics {
                                contentDescription = "8 minggu terakhir: " + weeks.joinToString(", ") { it.state.label() }
                            },
                        )
                        Text("Streak puncak bulanan ${s.streak.monthlyCurrent} · ${s.streak.monthlyStatus.label}", style = MaterialTheme.typography.titleMedium)
                        Text("${s.unlockedCount} dari ${s.badges.size} lencana terbuka", style = MaterialTheme.typography.bodySmall, color = colors.textSecondary)
                        if (s.flaggedSpeedCount > 0) {
                            Text(
                                "${s.flaggedSpeedCount} sesi tidak dihitung karena kecepatannya seperti kendaraan.",
                                style = MaterialTheme.typography.bodySmall,
                                color = colors.textSecondary,
                            )
                        }
                    }
                }
            }
            message?.let { item { Text(it, style = MaterialTheme.typography.bodySmall, color = colors.textSecondary) } }
            s.badges.groupBy { it.definition.pillar }.forEach { (pillar, badges) ->
                item(key = pillar.name) { Text(pillar.label, style = MaterialTheme.typography.titleLarge) }
                items(badges, key = { it.definition.id }) { b -> BadgeRow(b, pinnedCount = s.pinnedBadgeIds.size, onTogglePin = { viewModel.togglePin(b) }) }
            }
        }
    }
}

@Composable
private fun BadgeRow(badge: EvaluatedBadge, pinnedCount: Int, onTogglePin: () -> Unit) {
    val colors = LocalHiqeoColors.current
    GlassSurface(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(HiqeoSpacing.lg), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.xs)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(badge.definition.name, style = MaterialTheme.typography.titleMedium)
                    Text(
                        "${badge.definition.tier.label} · " + if (badge.isUnlocked) "Terbuka" else badge.progressLabel,
                        style = MaterialTheme.typography.bodySmall,
                        color = colors.textSecondary,
                    )
                }
                if (badge.isUnlocked) {
                    TextButton(onClick = onTogglePin, enabled = badge.isPinned || pinnedCount < MAX_PINNED_BADGES) {
                        Text(if (badge.isPinned) "Lepas" else "Sematkan")
                    }
                }
            }
            Text(badge.definition.requirementText, style = MaterialTheme.typography.bodySmall)
            if (!badge.isUnlocked) {
                LinearProgressIndicator(progress = { badge.progressRatio.toFloat() }, modifier = Modifier.fillMaxWidth())
            }
            badge.mountainName?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = colors.textSecondary) }
        }
    }
}
