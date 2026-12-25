package id.nama.hiqeo.ui.components

import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.rememberScrollableState
import androidx.compose.foundation.gestures.scrollable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.PagerState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.ScrollAxisRange
import androidx.compose.ui.semantics.scrollBy
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.verticalScrollAxisRange
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.ui.glass.LocalVisualEffectPolicy
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import kotlin.math.roundToInt
import kotlinx.coroutines.launch

/** Seberapa jauh kepala halaman terlipat (px), antara 0 dan tinggi kepala. */
@Stable
class CollapseState internal constructor(initial: Float = 0f) {
    var offset by mutableFloatStateOf(initial)
        private set
    internal var height = 0
        set(value) {
            field = value
            if (offset > value) offset = value.toFloat()
        }

    /** [delta] positif berarti jari turun (kepala terbuka). Mengembalikan bagian yang terpakai. */
    internal fun drag(delta: Float): Float {
        val next = (offset - delta).coerceIn(0f, height.toFloat())
        val used = offset - next
        offset = next
        return used
    }

    /** Lipat penuh; bila kepalanya belum diukur, dibatasi saat pengukuran pertama. */
    fun collapse() {
        offset = if (height > 0) height.toFloat() else Float.MAX_VALUE
    }

    internal companion object {
        val Saver = Saver<CollapseState, Float>({ it.offset }, { CollapseState(it) })
    }
}

@Composable
fun rememberCollapseState(): CollapseState = rememberSaveable(saver = CollapseState.Saver) { CollapseState() }

/**
 * Kepala halaman yang terlipat saat digulir, baris tab yang tetap, dan satu halaman geser per tab. [page] wajib memakai
 * [LazyListState] yang diberikan: geseran di kepala diteruskan ke daftar itu setelah kepalanya habis terlipat.
 */
@Composable
fun CollapsingPager(
    tabs: List<String>,
    pager: PagerState,
    collapse: CollapseState,
    modifier: Modifier = Modifier,
    header: @Composable () -> Unit,
    page: @Composable (index: Int, list: LazyListState) -> Unit,
) {
    val lists = tabs.map { rememberLazyListState() }
    val nested = remember(collapse) {
        object : NestedScrollConnection {
            override fun onPreScroll(available: Offset, source: NestedScrollSource) =
                if (available.y < 0f) Offset(0f, collapse.drag(available.y)) else Offset.Zero

            // Kepala baru terbuka lagi setelah daftarnya kembali ke atas.
            override fun onPostScroll(consumed: Offset, available: Offset, source: NestedScrollSource) =
                if (available.y > 0f) Offset(0f, collapse.drag(available.y)) else Offset.Zero
        }
    }
    val headerDrag = rememberScrollableState { delta ->
        val used = collapse.drag(delta)
        val rest = delta - used
        if (rest < 0f) used - lists[pager.currentPage].dispatchRawDelta(-rest) else used
    }
    Layout(
        content = {
            Box(Modifier.scrollable(headerDrag, Orientation.Vertical)) { header() }
            PagerTabs(tabs, pager)
            HorizontalPager(pager) { index -> page(index, lists[index]) }
        },
        // Halaman lebih tinggi daripada sisa layar selama kepala terbuka, jadi TalkBack perlu bisa melipat kepalanya.
        modifier = modifier.clipToBounds().nestedScroll(nested).semantics {
            verticalScrollAxisRange = ScrollAxisRange({ collapse.offset }, { collapse.height.toFloat() })
            scrollBy { _, y -> collapse.drag(-y) != 0f }
        },
    ) { (top, row, pages), constraints ->
        val loose = Constraints(minWidth = constraints.maxWidth, maxWidth = constraints.maxWidth)
        val head = top.measure(loose)
        val bar = row.measure(loose)
        val body = pages.measure(Constraints.fixed(constraints.maxWidth, (constraints.maxHeight - bar.height).coerceAtLeast(0)))
        collapse.height = head.height
        layout(constraints.maxWidth, constraints.maxHeight) {
            val y = -collapse.offset.roundToInt()
            head.place(0, y)
            bar.place(0, y + head.height)
            body.place(0, y + head.height + bar.height)
        }
    }
}

/** Dua atau lebih tab teks sama lebar; garis penandanya mengikuti geseran halaman. */
@Composable
private fun PagerTabs(tabs: List<String>, pager: PagerState) {
    val c = LocalHiqeoColors.current
    val scope = rememberCoroutineScope()
    val haptic = LocalHapticFeedback.current
    val reduceMotion = LocalVisualEffectPolicy.current.reduceMotion
    Row(
        Modifier
            .hiqeoContentWidth()
            .padding(horizontal = 16.dp)
            .drawBehind {
                val line = 0.75.dp.toPx()
                drawRect(c.hairline, Offset(0f, size.height - line), Size(size.width, line))
                val tab = size.width / tabs.size
                val mark = Size(56.dp.toPx().coerceAtMost(tab), 3.dp.toPx())
                val center = tab * (pager.currentPage + pager.currentPageOffsetFraction + 0.5f)
                drawRoundRect(c.primary, Offset(center - mark.width / 2, size.height - mark.height), mark, CornerRadius(mark.height / 2))
            }
            .selectableGroup(),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        tabs.forEachIndexed { index, label ->
            val selected = index == pager.targetPage
            Box(
                Modifier
                    .weight(1f)
                    .selectable(selected, role = Role.Tab) {
                        if (index == pager.targetPage) return@selectable
                        haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                        scope.launch { if (reduceMotion) pager.scrollToPage(index) else pager.animateScrollToPage(index) }
                    }
                    .heightIn(min = 48.dp),
                contentAlignment = Alignment.Center,
            ) { Text(label, style = hiqeoText(15.0, if (selected) FontWeight.ExtraBold else FontWeight.SemiBold), color = if (selected) c.textPrimary else c.textSecondary) }
        }
    }
}
