package id.nama.hiqeo.feature.strava.ui

import android.content.ActivityNotFoundException
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.annotation.DrawableRes
import androidx.browser.customtabs.CustomTabsIntent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.history.ui.stravaInk
import id.nama.hiqeo.feature.tracking.domain.formatDistanceValue
import id.nama.hiqeo.feature.tracking.domain.formatElevationValue
import id.nama.hiqeo.feature.tracking.domain.formatTimer
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoPillButton
import id.nama.hiqeo.ui.components.HiqeoSheet
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.HiqeoTextButton
import id.nama.hiqeo.ui.components.MenuRow
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.SkeletonRow
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.tabular
import kotlinx.coroutines.launch

internal const val STRAVA_SHEET_TITLE = "Impor Riwayat Strava"

/**
 * Isi `GlassSheetHost` untuk impor Strava (K6): kuota impor, OAuth lewat Custom Tabs (cek status ulang saat `ON_RESUME`),
 * daftar 20 aktivitas terbaru, dan impor berkas GPX saja. Tanpa disconnect karena backend belum punya endpoint.
 */
@Composable
fun StravaImportSheet(
    onDismiss: () -> Unit,
    onOpenSession: (String) -> Unit,
    onOpenPaywall: () -> Unit,
    bottomInset: Dp = 0.dp,
    viewModel: StravaViewModel = hiltViewModel(),
) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val colors = LocalHiqeoColors.current
    var browserError by remember { mutableStateOf<String?>(null) }

    val pickGpx = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) viewModel.importGpxUri(uri)
    }

    // Periksa ulang GET /v1/strava/status setiap kali layar aktif kembali (termasuk sesudah Custom Tabs OAuth).
    LifecycleResumeEffect(Unit) {
        viewModel.refresh()
        onPauseOrDispose {}
    }

    LaunchedEffect(state.pendingAuthorizeUrl) {
        val url = state.pendingAuthorizeUrl ?: return@LaunchedEffect
        viewModel.consumeAuthorizeUrl()
        try {
            CustomTabsIntent.Builder().build().launchUrl(context, url.toUri())
            browserError = null
        } catch (_: ActivityNotFoundException) {
            browserError = "Tidak ada browser untuk membuka otorisasi Strava."
        }
    }

    LaunchedEffect(state.importedSessionId) {
        val id = state.importedSessionId ?: return@LaunchedEffect
        viewModel.consumeImportedSession()
        onDismiss()
        onOpenSession(id)
    }

    HiqeoSheet(STRAVA_SHEET_TITLE, subtitle = state.quota?.let { q ->
        if (q.isUnlimited) "Kuota impor tanpa batas (Hiqeo Plus)" else "Sisa kuota impor: ${q.remaining ?: 0} dari ${q.limit ?: 3}"
    } ?: "Simpan ke Riwayat dan buat Kartu Pendakian", bottomInset) {
        Column(
            Modifier.fillMaxWidth(),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
        ) {
            (browserError ?: state.errorMessage)?.let {
                StatusLine(R.drawable.ic_lucide_circle_alert, it, MaterialTheme.colorScheme.error, action = "Coba lagi", enabled = !state.loading && !state.busy, onAction = viewModel::refresh)
            }
            state.infoMessage?.let { StatusLine(R.drawable.ic_lucide_circle_check, it, colors.successText) }

            state.limitReachedMessage?.let { msg ->
                TelemetrySurface(Modifier.fillMaxWidth(), framed = true, radius = 20.dp) {
                    StatusLine(R.drawable.ic_lucide_lock, msg, colors.warningText)
                    Spacer(Modifier.height(HiqeoSpacing.sm))
                    HiqeoButton(
                        "Tingkatkan ke Hiqeo Plus",
                        { onDismiss(); onOpenPaywall() },
                        leading = { Icon(painterResource(R.drawable.ic_lucide_crown), contentDescription = null, Modifier.size(18.dp)) },
                    )
                }
            }

            TelemetrySurface(Modifier.fillMaxWidth(), framed = true, padding = PaddingValues(6.dp), radius = 22.dp) {
                MenuRow(
                    R.drawable.ic_lucide_upload,
                    if (state.busy && state.importingActivityId == null) "Mengimpor GPX…" else "Impor berkas GPX (.gpx)",
                    { if (!state.busy) pickGpx.launch(arrayOf("application/gpx+xml", "application/xml", "text/xml", "application/octet-stream", "*/*")) },
                    subtitle = "Maks 20 MB, dari penyimpanan HP",
                )
            }

            when {
                // Status Strava belum diketahui; galatnya sudah tampil di baris atas.
                state.quota == null -> if (state.loading || state.errorMessage == null) HiqeoSkeleton { repeat(3) { SkeletonRow(38.dp) } }
                state.oauthNotConfiguredMessage != null -> {
                    HiqeoStateView(R.drawable.ic_material_cloud_off, "Strava belum tersedia", state.oauthNotConfiguredMessage!!)
                }
                state.notConnectedMessage != null -> {
                    HiqeoStateView(R.drawable.ic_lucide_link, "Strava belum terhubung", state.notConnectedMessage!!)
                    HiqeoButton(
                        "Hubungkan Strava",
                        viewModel::connectOAuth,
                        enabled = !state.busy,
                        leading = { Icon(painterResource(R.drawable.ic_lucide_link), contentDescription = null, Modifier.size(18.dp)) },
                    )
                }
                state.oauthConnected -> {
                    StatusLine(
                        R.drawable.ic_lucide_circle_check,
                        state.athleteName?.takeIf { it.isNotBlank() }?.let { "Terhubung sebagai $it" } ?: "Strava terhubung",
                        colors.successText,
                        action = "Segarkan",
                        enabled = !state.loading && !state.busy,
                        onAction = viewModel::refresh,
                    )
                    if (state.loading && state.activities.isEmpty()) {
                        HiqeoSkeleton { repeat(3) { SkeletonRow(38.dp) } }
                    } else if (state.activities.isEmpty()) {
                        HiqeoStateView(R.drawable.ic_lucide_activity, "Belum ada aktivitas", "Belum ada aktivitas Strava terbaru.")
                    } else {
                        // Maks 20 baris, jadi ikut bergulir bersama isi sheet lain.
                        Column {
                            state.activities.forEachIndexed { i, item ->
                                if (i > 0) OpenCanvasDivider()
                                Row(
                                    Modifier.fillMaxWidth().padding(vertical = 8.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
                                ) {
                                    Box(Modifier.size(38.dp).background(colors.stravaInk.copy(alpha = 0.14f), RoundedCornerShape(12.dp)), contentAlignment = Alignment.Center) {
                                        Icon(painterResource(R.drawable.ic_lucide_activity), contentDescription = null, Modifier.size(19.dp), tint = colors.stravaInk)
                                    }
                                    Column(Modifier.weight(1f)) {
                                        Text(item.name, style = MaterialTheme.typography.titleSmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                        Text(
                                            "${formatDistanceValue(item.distanceM)} km · ${formatTimer(item.movingSeconds)} · ↑${formatElevationValue(item.elevationGainM)} m",
                                            style = MaterialTheme.typography.bodySmall.tabular(),
                                            color = colors.textSecondary,
                                        )
                                    }
                                    val thisBusy = state.importingActivityId == item.activityId
                                    HiqeoPillButton(
                                        if (thisBusy) "Mengimpor…" else "Impor",
                                        { viewModel.importActivity(item.activityId) },
                                        Modifier.semantics { contentDescription = if (thisBusy) "Mengimpor ${item.name}" else "Impor ${item.name}" },
                                        enabled = !state.busy,
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun StatusLine(@DrawableRes icon: Int, text: String, tint: Color, action: String? = null, enabled: Boolean = true, onAction: () -> Unit = {}) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Row(Modifier.weight(1f).semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite }) {
            Icon(painterResource(icon), contentDescription = null, Modifier.size(16.dp), tint = tint)
            Spacer(Modifier.width(8.dp))
            Text(text, style = MaterialTheme.typography.bodySmall, color = tint)
        }
        if (action != null) HiqeoTextButton(action, onAction, enabled = enabled)
    }
}
