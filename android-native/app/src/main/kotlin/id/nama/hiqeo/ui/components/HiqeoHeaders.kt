package id.nama.hiqeo.ui.components

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.wrapContentWidth
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshDefaults
import androidx.compose.material3.pulltorefresh.pullToRefresh
import androidx.compose.material3.pulltorefresh.rememberPullToRefreshState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.ui.nav.NavBarReservedHeight
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.HiqeoTabTitle
import id.nama.hiqeo.ui.theme.LocalHiqeoColors

/** Port `HiqeoTabHeader`: judul tab 30 sp, padding 20/14, tinggi baris minimal 42 dp. Judul tidak dipotong. */
@Composable
fun HiqeoTabHeader(title: String, modifier: Modifier = Modifier, horizontalPadding: Dp = 20.dp, trailing: (@Composable () -> Unit)? = null) {
    Row(modifier.fillMaxWidth().padding(horizontal = horizontalPadding, vertical = 14.dp).heightIn(min = 42.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(title, Modifier.weight(1f).semantics { heading() }, style = HiqeoTabTitle)
        if (trailing != null) {
            Spacer(Modifier.width(12.dp))
            trailing()
        }
    }
}

/** K18: isi layar maksimal 640 dp dan berada di tengah pada lanskap/tablet. Navbar tidak memakai ini. */
fun Modifier.hiqeoContentWidth(): Modifier =
    fillMaxWidth().wrapContentWidth(Alignment.CenterHorizontally).widthIn(max = 640.dp).fillMaxWidth()

/**
 * Kerangka tab utama: [HiqeoTabHeader] (bila [title] diisi) lalu isi daftar, dengan inset sistem, tepi 20 dp, ruang navbar di bawah,
 * lebar isi K18, dan tarik-untuk-segarkan bila [onRefresh] diisi.
 */
@Composable
fun HiqeoTabColumn(
    title: String?,
    modifier: Modifier = Modifier,
    trailing: (@Composable () -> Unit)? = null,
    refreshing: Boolean = false,
    onRefresh: (() -> Unit)? = null,
    state: LazyListState = rememberLazyListState(),
    itemSpacing: Dp = HiqeoSpacing.md,
    content: LazyListScope.() -> Unit,
) {
    val insets = WindowInsets.safeDrawing.asPaddingValues()
    val dir = LocalLayoutDirection.current
    val list = @Composable {
        LazyColumn(
            Modifier.fillMaxSize().hiqeoContentWidth(),
            state = state,
            contentPadding = PaddingValues(
                start = insets.calculateStartPadding(dir) + 20.dp,
                end = insets.calculateEndPadding(dir) + 20.dp,
                top = insets.calculateTopPadding(),
                bottom = insets.calculateBottomPadding() + NavBarReservedHeight,
            ),
            verticalArrangement = Arrangement.spacedBy(itemSpacing),
        ) {
            if (title != null) item(key = "tab_header") { HiqeoTabHeader(title, horizontalPadding = 0.dp, trailing = trailing) }
            content()
        }
    }
    if (onRefresh == null) {
        Box(modifier.fillMaxSize()) { list() }
    } else {
        HiqeoPullToRefresh(refreshing, onRefresh, modifier.fillMaxSize(), insets.calculateTopPadding()) { list() }
    }
}

/**
 * Tarik-untuk-segarkan dengan warna Hiqeo; [indicatorTop] = ruang di atas indikator (inset status bar). [enabled] false
 * mematikan tarikannya tanpa membongkar isinya, untuk layar yang tidak punya data server (tamu).
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HiqeoPullToRefresh(refreshing: Boolean, onRefresh: () -> Unit, modifier: Modifier = Modifier, indicatorTop: Dp = 0.dp, enabled: Boolean = true, content: @Composable () -> Unit) {
    val pull = rememberPullToRefreshState()
    Box(modifier.pullToRefresh(refreshing, pull, enabled, onRefresh = onRefresh)) {
        content()
        PullToRefreshDefaults.Indicator(
            state = pull,
            isRefreshing = refreshing,
            modifier = Modifier.align(Alignment.TopCenter).padding(top = indicatorTop),
            containerColor = LocalHiqeoColors.current.surface,
            color = LocalHiqeoColors.current.primary,
        )
    }
}
