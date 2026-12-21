package id.nama.hiqeo.feature.achievements.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.achievements.data.AchievementSyncer
import id.nama.hiqeo.feature.achievements.domain.AchievementSnapshot
import id.nama.hiqeo.feature.achievements.domain.EvaluatedBadge
import id.nama.hiqeo.feature.achievements.domain.MAX_PINNED_BADGES
import id.nama.hiqeo.feature.achievements.domain.WeeklyHexState
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.DotMatrixText
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.components.hiqeoContentWidth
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

@Composable
fun AchievementsScreen(onBack: () -> Unit, viewModel: AchievementsViewModel = hiltViewModel()) {
    val snap by viewModel.snapshot.collectAsStateWithLifecycle()
    val message by viewModel.message.collectAsStateWithLifecycle()
    val colors = LocalHiqeoColors.current
    SnackbarEffect(message)
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar("Pencapaian", onBack)
        val s = snap
        if (s == null) {
            HiqeoSkeleton(Modifier.padding(20.dp), rows = 4)
            return@Column
        }
        LazyColumn(
            Modifier.hiqeoContentWidth(),
            contentPadding = PaddingValues(start = 20.dp, end = 20.dp, bottom = HiqeoSpacing.xl),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
        ) {
            item(key = "hero") {
                GradientCard(MeshPalette.StreakPrismAurora, Modifier.fillMaxWidth(), radius = 26.dp) {
                    Text("STREAK MINGGUAN", style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.ExtraBold, letterSpacing = 1.2.sp), color = MeshInk.secondary)
                    Spacer(Modifier.height(12.dp))
                    Row(verticalAlignment = Alignment.Bottom) {
                        DotMatrixText("${s.streak.weeklyCurrent}", dot = 4.dp, gap = 1.2.dp, letterSpacing = 3.dp, color = MeshInk.primary, contentDescription = "Streak ${s.streak.weeklyCurrent} minggu")
                        Spacer(Modifier.width(10.dp))
                        Text("minggu · ${s.streak.weeklyStatus.label}", style = MaterialTheme.typography.titleSmall, color = MeshInk.primary)
                    }
                    Spacer(Modifier.height(14.dp))
                    WeekStrip(s.streak.recentWeeks.map { it.state })
                    Spacer(Modifier.height(14.dp))
                    Text(
                        "Terpanjang ${s.streak.weeklyLongest} minggu" + if (s.streak.hasRecoveryShield) " · Shield siap" else "",
                        style = MaterialTheme.typography.bodySmall,
                        color = MeshInk.secondary,
                    )
                    Text("Streak puncak bulanan ${s.streak.monthlyCurrent} · ${s.streak.monthlyStatus.label}", style = MaterialTheme.typography.bodySmall, color = MeshInk.secondary)
                }
            }
            item(key = "summary") {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(painterResource(R.drawable.ic_lucide_award), contentDescription = null, Modifier.size(18.dp), tint = colors.textSecondary)
                    Spacer(Modifier.width(8.dp))
                    Text("${s.unlockedCount} dari ${s.badges.size} lencana terbuka", style = MaterialTheme.typography.bodyMedium, color = colors.textSecondary)
                }
                if (s.flaggedSpeedCount > 0) {
                    Text(
                        "${s.flaggedSpeedCount} sesi tidak dihitung karena kecepatannya seperti kendaraan.",
                        Modifier.padding(top = 4.dp),
                        style = MaterialTheme.typography.bodySmall,
                        color = colors.warningText,
                    )
                }
            }
            s.badges.groupBy { it.definition.pillar }.forEach { (pillar, badges) ->
                item(key = pillar.name) { Text(pillar.label, Modifier.padding(top = HiqeoSpacing.sm).semantics { heading() }, style = MaterialTheme.typography.titleLarge) }
                items(badges.chunked(2), key = { it.first().definition.id }) { pair ->
                    Row(Modifier.height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md)) {
                        pair.forEach { b ->
                            BadgeTile(b, pinnedCount = s.pinnedBadgeIds.size, onTogglePin = { viewModel.togglePin(b) }, modifier = Modifier.weight(1f).fillMaxHeight())
                        }
                        if (pair.size == 1) Spacer(Modifier.weight(1f))
                    }
                }
            }
        }
    }
}

/** 8 minggu terakhir sebagai titik berwarna (pengganti glyph teks). */
@Composable
private fun WeekStrip(weeks: List<WeeklyHexState>) {
    Row(
        Modifier.semantics { contentDescription = "8 minggu terakhir: " + weeks.joinToString(", ") { it.label() } },
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        weeks.forEach { state ->
            val fill = when (state) {
                WeeklyHexState.Active -> MeshInk.primary
                WeeklyHexState.Shielded -> MeshInk.primary.copy(alpha = 0.6f)
                WeeklyHexState.AtRisk -> MeshInk.primary.copy(alpha = 0.35f)
                WeeklyHexState.Pending, WeeklyHexState.Missed -> Color.Transparent
            }
            Box(
                Modifier
                    .size(20.dp)
                    .clip(CircleShape)
                    .background(fill)
                    .border(1.5.dp, MeshInk.primary.copy(alpha = if (state == WeeklyHexState.Missed) 0.3f else 0.8f), CircleShape),
                contentAlignment = Alignment.Center,
            ) {
                if (state == WeeklyHexState.Shielded) Icon(painterResource(R.drawable.ic_lucide_shield), contentDescription = null, Modifier.size(11.dp), tint = Color.White)
            }
        }
    }
}

@Composable
private fun BadgeTile(badge: EvaluatedBadge, pinnedCount: Int, onTogglePin: () -> Unit, modifier: Modifier) {
    val colors = LocalHiqeoColors.current
    val canPin = badge.isUnlocked && (badge.isPinned || pinnedCount < MAX_PINNED_BADGES)
    TelemetrySurface(
        modifier,
        framed = true,
        radius = 20.dp,
        padding = PaddingValues(14.dp),
        onClick = if (canPin) onTogglePin else null,
        onClickLabel = if (badge.isPinned) "Lepas sematan" else "Sematkan di profil",
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(
                Modifier.size(40.dp).background(if (badge.isUnlocked) colors.primary else colors.secondary, RoundedCornerShape(12.dp)),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    painterResource(if (badge.isUnlocked) R.drawable.ic_lucide_trophy else R.drawable.ic_lucide_lock),
                    contentDescription = null,
                    Modifier.size(20.dp),
                    tint = if (badge.isUnlocked) colors.onPrimary else colors.textSecondary,
                )
            }
            Spacer(Modifier.weight(1f))
            if (badge.isPinned) Icon(painterResource(R.drawable.ic_lucide_pin), contentDescription = "Disematkan", Modifier.size(16.dp), tint = colors.primary)
        }
        Spacer(Modifier.height(10.dp))
        Text(badge.definition.name, style = MaterialTheme.typography.titleSmall, maxLines = 2, overflow = TextOverflow.Ellipsis)
        Text(
            "${badge.definition.tier.label} · " + if (badge.isUnlocked) "Terbuka" else badge.progressLabel,
            style = MaterialTheme.typography.labelMedium,
            color = colors.textSecondary,
        )
        Spacer(Modifier.height(6.dp))
        Text(badge.definition.requirementText, style = MaterialTheme.typography.bodySmall, color = colors.textSecondary, maxLines = 3, overflow = TextOverflow.Ellipsis)
        badge.mountainName?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = colors.textSecondary) }
        if (!badge.isUnlocked) {
            Spacer(Modifier.weight(1f))
            Spacer(Modifier.height(10.dp))
            LinearProgressIndicator(
                progress = { badge.progressRatio.toFloat() },
                modifier = Modifier.fillMaxWidth().height(6.dp).clip(CircleShape),
                color = colors.primary,
                trackColor = colors.secondary,
                drawStopIndicator = {},
            )
        }
    }
}
