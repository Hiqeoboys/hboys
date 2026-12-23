package id.nama.hiqeo.feature.achievements.ui

import android.content.Context
import android.content.Intent
import androidx.annotation.DrawableRes
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.R
import id.nama.hiqeo.core.format.formatDayMonth
import id.nama.hiqeo.feature.achievements.data.AchievementSyncer
import id.nama.hiqeo.feature.achievements.domain.AchievementSnapshot
import id.nama.hiqeo.feature.achievements.domain.BadgePillar
import id.nama.hiqeo.feature.achievements.domain.DualLayerStreakSummary
import id.nama.hiqeo.feature.achievements.domain.EvaluatedBadge
import id.nama.hiqeo.feature.achievements.domain.MAX_PINNED_BADGES
import id.nama.hiqeo.feature.achievements.domain.MonthlyStreakStatus
import id.nama.hiqeo.feature.achievements.domain.WeeklyHexState
import id.nama.hiqeo.feature.achievements.domain.WeeklyRhythmSlot
import id.nama.hiqeo.feature.plus.ui.formatPlusDate
import id.nama.hiqeo.ui.components.DotMatrixText
import id.nama.hiqeo.ui.components.GlassSheetHost
import id.nama.hiqeo.ui.components.GlassSheetPanel
import id.nama.hiqeo.ui.components.GradientCard
import id.nama.hiqeo.ui.components.HiqeoIconButton
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.HiqeoTextButton
import id.nama.hiqeo.ui.components.MeshInk
import id.nama.hiqeo.ui.components.MeshPalette
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.SheetHandle
import id.nama.hiqeo.ui.components.SkeletonBlock
import id.nama.hiqeo.ui.components.SkeletonRow
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.components.insetBorder
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.HiqeoMotion
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.accentTeal
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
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

    fun messageShown() {
        mutableMessage.value = null
    }

    fun togglePin(badge: EvaluatedBadge) {
        viewModelScope.launch { mutableMessage.value = syncer.togglePin(badge.definition.id) }
    }
}

private enum class StatusFilter(val label: String) { All("Semua"), Unlocked("Terbuka"), Locked("Terkunci") }

/** `_weekSlotDescription`. */
internal fun weekDescription(slot: WeeklyRhythmSlot): String {
    val range = "${formatDayMonth(slot.weekStartLocal)} s.d. ${formatDayMonth(slot.weekEndLocal)}"
    return range + " · " + when (slot.state) {
        WeeklyHexState.Active -> "${slot.sessionCount} aktivitas sah" + if (slot.earnedShield) " · Shield didapat" else ""
        WeeklyHexState.Shielded -> "Dilindungi Recovery Shield"
        WeeklyHexState.AtRisk -> "Rawan putus, catat 1 sesi sebelum Minggu malam"
        WeeklyHexState.Pending -> "Minggu berjalan"
        WeeklyHexState.Missed -> "Belum ada aktivitas sah"
    }
}

/**
 * Pengganti Kartu Story Flutter (`StoryCardEditorPage` belum di-port): lembar berbagi sistem dengan teks.
 * shortcut: hanya teks, ganti dengan gambar saat editor Kartu Story di-port.
 */
private fun shareText(context: Context, text: String) {
    context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), "Bagikan"))
}

/** Port `AchievementsPage`: streak dua lapis, lencana pilihan, dan koleksi lencana di Open Canvas. */
@Composable
fun AchievementsScreen(onBack: () -> Unit, viewModel: AchievementsViewModel = hiltViewModel()) {
    val snapshot by viewModel.snapshot.collectAsStateWithLifecycle()
    val message by viewModel.message.collectAsStateWithLifecycle()
    SnackbarEffect(message, viewModel::messageShown)
    AchievementsContent(snapshot, onBack, viewModel::togglePin)
}

@Composable
internal fun AchievementsContent(snapshot: AchievementSnapshot?, onBack: () -> Unit, onTogglePin: (EvaluatedBadge) -> Unit) {
    val c = LocalHiqeoColors.current
    val context = LocalContext.current
    var pillar by rememberSaveable { mutableStateOf<BadgePillar?>(null) }
    var status by rememberSaveable { mutableStateOf(StatusFilter.All) }
    var openBadgeId by rememberSaveable { mutableStateOf<String?>(null) }
    val openBadge = snapshot?.badges?.firstOrNull { it.definition.id == openBadgeId }
    GlassSheetHost(
        sheet = openBadge?.let { badge ->
            {
                BadgeSheet(badge, onTogglePin = { onTogglePin(badge) }) {
                    openBadgeId = null
                    shareText(context, "${badge.definition.name} · ${badge.definition.storyCardCaption}")
                }
            }
        },
        title = openBadge?.definition?.name.orEmpty(),
        onDismiss = { openBadgeId = null },
    ) {
        Column(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Top + WindowInsetsSides.Horizontal))) {
            // Padding Flutter 20/10/20/12 dikurangi 2 dp di sisi tombol karena area sentuhnya 48 dp.
            Row(Modifier.fillMaxWidth().padding(start = 18.dp, top = 8.dp, end = 20.dp, bottom = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                HiqeoIconButton(R.drawable.ic_lucide_chevron_left, stringResource(R.string.back), onBack)
                Spacer(Modifier.width(10.dp))
                Text(
                    "Pencapaian & Streak",
                    Modifier.weight(1f).semantics { heading() },
                    style = hiqeoText(21.0, FontWeight.ExtraBold, spacing = -0.4),
                    color = c.textPrimary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            if (snapshot == null) {
                AchievementsSkeleton()
                return@Column
            }
            val badges = snapshot.badges.filter {
                (pillar == null || it.definition.pillar == pillar) && (status == StatusFilter.All || it.isUnlocked == (status == StatusFilter.Unlocked))
            }
            LazyColumn(
                Modifier.fillMaxSize().hiqeoContentWidth(),
                contentPadding = PaddingValues(start = 20.dp, top = 4.dp, end = 20.dp, bottom = 28.dp + WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()),
            ) {
                item(key = "hero") {
                    StreakHero(snapshot.streak) {
                        shareText(context, "Streak Hiqeo: ${snapshot.streak.weeklyCurrent} minggu beruntun dan ${snapshot.streak.monthlyCurrent} bulan puncak.")
                    }
                }
                item(key = "pinned") {
                    OpenCanvasDivider(verticalSpacing = 26.dp)
                    PinnedBadges(snapshot.pinnedBadges) { openBadgeId = it.definition.id }
                    OpenCanvasDivider(verticalSpacing = 26.dp)
                }
                item(key = "filters") {
                    SectionHeader("Koleksi Lencana", "${snapshot.unlockedCount} / ${snapshot.badges.size}", 13.0, FontWeight.Bold)
                    Spacer(Modifier.height(8.dp))
                    PillarTabs(pillar) { pillar = it }
                    Spacer(Modifier.height(12.dp))
                    StatusBar(badges.size, status) { status = it }
                    Spacer(Modifier.height(10.dp))
                }
                if (badges.isEmpty()) {
                    item(key = "empty") {
                        Column(Modifier.fillMaxWidth().padding(vertical = 32.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                            Text("Tidak ada lencana pada filter ini.", style = hiqeoText(14.5, FontWeight.Bold), color = c.textPrimary)
                            Spacer(Modifier.height(8.dp))
                            HiqeoTextButton("Tampilkan semua lencana", {
                                pillar = null
                                status = StatusFilter.All
                            })
                        }
                    }
                }
                itemsIndexed(badges, key = { _, it -> it.definition.id }) { i, badge ->
                    if (i > 0) HorizontalDivider(thickness = 0.75.dp, color = c.hairline)
                    BadgeRow(badge) { openBadgeId = badge.definition.id }
                }
            }
        }
    }
}

/** Mengikuti susunan halaman: hero streak, tiga lencana pilihan, lalu baris koleksi. */
@Composable
private fun AchievementsSkeleton() {
    HiqeoSkeleton(Modifier.hiqeoContentWidth().padding(start = 20.dp, top = 4.dp, end = 20.dp), spacing = 26.dp) {
        SkeletonBlock(Modifier.fillMaxWidth().height(332.dp), 28.dp)
        Row(Modifier.fillMaxWidth(), Arrangement.SpaceAround) { repeat(MAX_PINNED_BADGES) { SkeletonBlock(Modifier.size(58.dp), 29.dp) } }
        repeat(3) { SkeletonRow(54.dp) }
    }
}

@Composable
private fun SectionHeader(title: String, trailing: String, trailingSize: Double, trailingWeight: FontWeight) {
    val c = LocalHiqeoColors.current
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(title, Modifier.weight(1f).semantics { heading() }, style = hiqeoText(17.0, FontWeight.ExtraBold, spacing = -0.25), color = c.textPrimary)
        Text(trailing, style = hiqeoText(trailingSize, trailingWeight).tabular(), color = c.textSecondary)
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun StreakHero(streak: DualLayerStreakSummary, onShare: () -> Unit) {
    val haptic = LocalHapticFeedback.current
    val weeks = streak.recentWeeks
    var picked by rememberSaveable { mutableIntStateOf(7) }
    GradientCard(MeshPalette.StreakPrismAurora, Modifier.fillMaxWidth(), radius = 28.dp, padding = PaddingValues(18.dp)) {
        FlowRow(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalArrangement = Arrangement.spacedBy(6.dp)) {
            HeroChip { Text(streak.weeklyStatus.label, style = hiqeoText(11.5, FontWeight.ExtraBold), color = MeshInk.primary) }
            if (streak.hasRecoveryShield) {
                HeroChip {
                    Icon(painterResource(R.drawable.ic_lucide_shield), null, Modifier.size(13.dp), tint = MeshInk.primary)
                    Spacer(Modifier.width(5.dp))
                    Text("Recovery Shield", style = hiqeoText(11.5, FontWeight.Bold), color = MeshInk.primary)
                }
            }
        }
        Spacer(Modifier.height(18.dp))
        Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min)) {
            Counter(streak.weeklyCurrent, "Minggu Beruntun", "Terpanjang ${streak.weeklyLongest}", Modifier.weight(1f))
            Box(Modifier.padding(horizontal = 12.dp).width(1.dp).fillMaxHeight().background(MeshInk.primary.copy(alpha = 0.16f)))
            Counter(
                streak.monthlyCurrent,
                "Bulan Puncak",
                if (streak.monthlyStatus == MonthlyStreakStatus.AtRisk) "Rawan putus bulan ini" else "Terpanjang ${streak.monthlyLongest}",
                Modifier.weight(1f),
            )
        }
        if (weeks.isNotEmpty()) {
            val selected = picked.coerceIn(weeks.indices)
            Spacer(Modifier.height(20.dp))
            Row(Modifier.fillMaxWidth()) {
                weeks.forEachIndexed { i, week ->
                    Column(
                        Modifier
                            .weight(1f)
                            .clip(RoundedCornerShape(12.dp))
                            .selectable(i == selected, role = Role.Button) {
                                haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                                picked = i
                            }
                            .clearAndSetSemantics { contentDescription = weekDescription(week) }
                            .padding(vertical = 4.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        WeeklyHexagon(week.state, i == selected, 32.dp)
                        Spacer(Modifier.height(4.dp))
                        Text(
                            if (week.isCurrentWeek) "Kini" else "M-${7 - i}",
                            style = hiqeoText(11.0, if (i == selected) FontWeight.ExtraBold else FontWeight.SemiBold).tabular(),
                            color = if (i == selected) MeshInk.primary else MeshInk.secondary,
                            maxLines = 1,
                        )
                    }
                }
            }
            Spacer(Modifier.height(10.dp))
            Text(weekDescription(weeks[selected]), Modifier.fillMaxWidth(), style = hiqeoText(12.0, FontWeight.SemiBold).tabular(), color = MeshInk.secondary, textAlign = TextAlign.Center)
        }
        Spacer(Modifier.height(18.dp))
        PillButton("Bagikan Streak", R.drawable.ic_lucide_share_2, MeshInk.primary, Color(0xFFF8FAFC), 48.dp, 13.5, 16.dp, 11.dp, onClick = onShare)
    }
}

@Composable
private fun HeroChip(content: @Composable () -> Unit) {
    Row(
        Modifier.background(MeshInk.chipFill, CircleShape).insetBorder(1.dp, MeshInk.chipBorder, CircleShape).padding(horizontal = 10.dp, vertical = 5.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) { content() }
}

@Composable
private fun Counter(value: Int, title: String, subtitle: String, modifier: Modifier) {
    Column(modifier.semantics(mergeDescendants = true) {}, horizontalAlignment = Alignment.CenterHorizontally) {
        Box(Modifier.height(36.dp), contentAlignment = Alignment.Center) {
            DotMatrixText("$value", dot = 3.dp, gap = 1.dp, letterSpacing = 2.5.dp, color = MeshInk.primary, contentDescription = "$value")
        }
        Spacer(Modifier.height(8.dp))
        Text(title, style = hiqeoText(13.0, FontWeight.ExtraBold), color = MeshInk.primary, textAlign = TextAlign.Center, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Spacer(Modifier.height(2.dp))
        Text(subtitle, style = hiqeoText(11.5, FontWeight.SemiBold).tabular(), color = MeshInk.secondary, textAlign = TextAlign.Center, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** Tombol pil berikon di hero dan sheet lencana; [border] null = terisi penuh. */
@Composable
private fun PillButton(
    label: String,
    @DrawableRes icon: Int,
    fill: Color,
    ink: Color,
    minHeight: Dp,
    fontSize: Double,
    iconSize: Dp,
    verticalPadding: Dp,
    border: Color? = null,
    onClick: () -> Unit,
) {
    Row(
        Modifier
            .fillMaxWidth()
            .clip(CircleShape)
            .background(fill)
            .then(if (border != null) Modifier.border(1.dp, border, CircleShape) else Modifier)
            .clickable(role = Role.Button, onClick = onClick)
            .heightIn(min = minHeight)
            .padding(horizontal = 18.dp, vertical = verticalPadding),
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(painterResource(icon), null, Modifier.size(iconSize), tint = ink)
        Spacer(Modifier.width(8.dp))
        Text(label, style = hiqeoText(fontSize, FontWeight.Bold), color = ink)
    }
}

@Composable
private fun BadgeSlot(name: String, style: TextStyle, color: Color, modifier: Modifier, badge: @Composable () -> Unit) {
    Column(modifier.padding(vertical = 6.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        badge()
        Spacer(Modifier.height(8.dp))
        Text(name, style = style, color = color, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
private fun PinnedBadges(pinned: List<EvaluatedBadge>, onOpen: (EvaluatedBadge) -> Unit) {
    val c = LocalHiqeoColors.current
    SectionHeader("Lencana Pilihan", "${pinned.size} / $MAX_PINNED_BADGES di profil", 12.5, FontWeight.SemiBold)
    Spacer(Modifier.height(16.dp))
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        repeat(MAX_PINNED_BADGES) { slot ->
            val badge = pinned.getOrNull(slot)
            if (badge != null) {
                BadgeSlot(
                    badge.definition.name, hiqeoText(12.0, FontWeight.Bold, height = 1.25), c.textPrimary,
                    Modifier.weight(1f).clip(RoundedCornerShape(16.dp)).clickable(onClickLabel = "Buka detail lencana", role = Role.Button) { onOpen(badge) },
                ) { HexagonBadge(badge, 58.dp) }
            } else {
                BadgeSlot("Slot kosong", hiqeoText(11.5, FontWeight.SemiBold), c.textSecondary, Modifier.weight(1f)) { EmptyHexagonSlot(58.dp) }
            }
        }
    }
}

/** Tab kategori bergaris bawah; garis 2 dp di bawah tab terpilih. */
@Composable
private fun PillarTabs(selected: BadgePillar?, onSelect: (BadgePillar?) -> Unit) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    val reduceMotion = LocalVisualEffectPolicy.current.reduceMotion
    Row(
        Modifier
            .fillMaxWidth()
            .drawBehind {
                val width = 0.75.dp.toPx()
                drawLine(c.hairline, Offset(0f, size.height - width / 2), Offset(size.width, size.height - width / 2), width)
            }
            .horizontalScroll(rememberScrollState()),
        horizontalArrangement = Arrangement.spacedBy(18.dp),
    ) {
        (listOf(null) + BadgePillar.entries).forEach { pillar ->
            val active = pillar == selected
            val line by animateColorAsState(if (active) c.textPrimary else c.textPrimary.copy(alpha = 0f), if (reduceMotion) snap() else tween(180, easing = HiqeoMotion.standard), label = "tab")
            Column(
                Modifier
                    .width(IntrinsicSize.Max)
                    .widthIn(min = 48.dp)
                    .heightIn(min = 48.dp)
                    .clip(RoundedCornerShape(topStart = 6.dp, topEnd = 6.dp))
                    .selectable(active, role = Role.Tab) {
                        haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                        onSelect(pillar)
                    },
                verticalArrangement = Arrangement.Bottom,
            ) {
                Text(
                    pillar?.label ?: "Semua",
                    Modifier.fillMaxWidth().padding(horizontal = 2.dp, vertical = 10.dp),
                    style = hiqeoText(13.5, if (active) FontWeight.ExtraBold else FontWeight.Medium),
                    color = if (active) c.textPrimary else c.textSecondary,
                    textAlign = TextAlign.Center,
                    maxLines = 1,
                )
                Box(Modifier.fillMaxWidth().height(2.dp).background(line))
            }
        }
    }
}

@Composable
private fun StatusBar(count: Int, selected: StatusFilter, onSelect: (StatusFilter) -> Unit) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text("$count lencana", style = hiqeoText(12.0, FontWeight.SemiBold).tabular(), color = c.textSecondary, maxLines = 1)
        Spacer(Modifier.width(12.dp))
        Box(Modifier.weight(1f), contentAlignment = Alignment.CenterEnd) {
            Row(
                Modifier
                    .widthIn(max = 236.dp)
                    .fillMaxWidth()
                    .background((if (c.isDark) Color.White else c.textPrimary).copy(alpha = 0.05f), RoundedCornerShape(9.5.dp))
                    .insetBorder(0.75.dp, c.hairline, RoundedCornerShape(9.5.dp))
                    .padding(horizontal = 2.5.dp),
            ) {
                StatusFilter.entries.forEach { filter ->
                    val active = filter == selected
                    val shape = RoundedCornerShape(7.dp)
                    Box(
                        Modifier
                            .weight(1f)
                            .clip(shape)
                            .selectable(active, role = Role.RadioButton) {
                                haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                                onSelect(filter)
                            }
                            .heightIn(min = 48.dp)
                            // Seluruh tinggi bisa diketuk; latar pilihan tetap berjarak 2,5 dp dari tepi.
                            .padding(vertical = 2.5.dp)
                            .then(if (active) Modifier.background(if (c.isDark) Color(0xFF161B27) else Color.White, shape).border(0.75.dp, c.hairline, shape) else Modifier)
                            .padding(horizontal = 4.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            filter.label,
                            style = hiqeoText(11.5, if (active) FontWeight.ExtraBold else FontWeight.Medium),
                            color = if (active) c.textPrimary else c.textSecondary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun ProgressBar(ratio: Double, height: Dp, color: Color, modifier: Modifier = Modifier) {
    Box(modifier.fillMaxWidth().height(height).clip(CircleShape).background(LocalHiqeoColors.current.hairline)) {
        Box(Modifier.fillMaxWidth(ratio.toFloat()).fillMaxHeight().background(color))
    }
}

@Composable
private fun BadgeRow(badge: EvaluatedBadge, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    val tier = badge.definition.tier
    val tierColor = badgeTierColor(tier, c.isDark)
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).clickable(onClickLabel = "Buka detail lencana", role = Role.Button, onClick = onClick).padding(vertical = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        HexagonBadge(badge, 54.dp)
        Spacer(Modifier.width(14.dp))
        Column(Modifier.weight(1f)) {
            Text(tier.label, style = hiqeoText(11.0, FontWeight.ExtraBold, spacing = 0.7), color = tierColor, maxLines = 1)
            Spacer(Modifier.height(2.dp))
            Text(
                badge.definition.name,
                style = hiqeoText(15.5, FontWeight.ExtraBold, height = 1.25),
                color = if (badge.isUnlocked) c.textPrimary else c.textPrimary.copy(alpha = 0.72f),
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
            Spacer(Modifier.height(8.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                ProgressBar(badge.progressRatio, 4.dp, if (badge.isUnlocked) c.accentTeal else tierColor, Modifier.weight(1f))
                Spacer(Modifier.width(10.dp))
                Text(badge.progressLabel, style = hiqeoText(12.0, FontWeight.SemiBold).tabular(), color = if (badge.isUnlocked) c.textPrimary else c.textSecondary)
            }
        }
    }
}

/** Port isi `_showBadgeDetailSheet`, dipakai di dalam `GlassSheetHost`. */
@Composable
private fun BadgeSheet(badge: EvaluatedBadge, onTogglePin: () -> Unit, onShare: () -> Unit) {
    GlassSheetPanel(Modifier.navigationBarsPadding().padding(start = 12.dp, end = 12.dp, bottom = 12.dp)) {
        Column(Modifier.fillMaxWidth().padding(top = 12.dp)) {
            SheetHandle(Modifier.align(Alignment.CenterHorizontally))
            BadgeSheetContent(badge, onTogglePin, onShare)
        }
    }
}

@Composable
private fun ColumnScope.BadgeSheetContent(badge: EvaluatedBadge, onTogglePin: () -> Unit, onShare: () -> Unit) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    val definition = badge.definition
    val tierColor = badgeTierColor(definition.tier, c.isDark)
    val label = hiqeoText(12.0, FontWeight.Bold)
    Column(Modifier.weight(1f, fill = false).fillMaxWidth().verticalScroll(rememberScrollState()).padding(start = 24.dp, top = 22.dp, end = 24.dp, bottom = 20.dp)) {
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
            HexagonBadge(badge, 84.dp)
            Spacer(Modifier.height(16.dp))
            Text(definition.tier.label, style = hiqeoText(12.0, FontWeight.ExtraBold, spacing = 1.0), color = tierColor)
            Spacer(Modifier.height(6.dp))
            Text(definition.name, Modifier.semantics { heading() }, style = hiqeoText(21.0, FontWeight.ExtraBold, height = 1.2, spacing = -0.35), color = c.textPrimary, textAlign = TextAlign.Center)
        }
        OpenCanvasDivider(verticalSpacing = 20.dp)
        Text("Syarat", style = label, color = c.textSecondary)
        Spacer(Modifier.height(6.dp))
        Text(definition.requirementText, style = hiqeoText(14.5, height = 1.45), color = c.textPrimary)
        Spacer(Modifier.height(18.dp))
        Text(if (badge.isUnlocked) "Status" else "Progres saat ini", style = label, color = c.textSecondary)
        Spacer(Modifier.height(6.dp))
        if (badge.isUnlocked) {
            val status = listOfNotNull("Terbuka", badge.unlockedAtUtc?.let(::formatPlusDate), badge.mountainName?.trim()?.ifEmpty { null })
            Text(status.joinToString(" · "), style = hiqeoText(14.0, FontWeight.Bold).tabular(), color = c.textPrimary)
            Spacer(Modifier.height(24.dp))
            PillButton(
                if (badge.isPinned) "Lepas dari Profil" else "Sematkan ke Profil",
                if (badge.isPinned) R.drawable.ic_lucide_pin_off else R.drawable.ic_lucide_pin,
                Color.Transparent, c.textPrimary, 48.dp, 14.0, 17.dp, 12.dp, border = c.hairline,
            ) {
                haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                onTogglePin()
            }
            Spacer(Modifier.height(10.dp))
            PillButton("Bagikan Lencana", R.drawable.ic_lucide_share_2, c.primary, c.onPrimary, 48.dp, 14.0, 17.dp, 12.dp, onClick = onShare)
        } else {
            ProgressBar(badge.progressRatio, 6.dp, tierColor)
            Spacer(Modifier.height(8.dp))
            Text(badge.progressLabel, style = hiqeoText(13.5, FontWeight.Bold).tabular(), color = c.textPrimary)
        }
    }
}
