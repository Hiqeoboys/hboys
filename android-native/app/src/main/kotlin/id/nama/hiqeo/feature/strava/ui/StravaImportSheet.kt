package id.nama.hiqeo.feature.strava.ui

import android.content.ActivityNotFoundException
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.browser.customtabs.CustomTabsIntent
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.feature.tracking.domain.formatDistanceValue
import id.nama.hiqeo.feature.tracking.domain.formatElevationValue
import id.nama.hiqeo.feature.tracking.domain.formatTimer
import id.nama.hiqeo.ui.glass.GlassSurface
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors

/**
 * Lembar impor Strava (K6): kuota impor, OAuth lewat Custom Tabs (cek status ulang saat `ON_RESUME`),
 * daftar 20 aktivitas terbaru, dan impor berkas GPX saja. Tanpa disconnect karena backend belum punya endpoint.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun StravaImportSheet(
    onDismiss: () -> Unit,
    onOpenSession: (String) -> Unit,
    onOpenPaywall: () -> Unit,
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

    ModalBottomSheet(onDismissRequest = onDismiss) {
        Column(
            Modifier.fillMaxWidth().padding(horizontal = HiqeoSpacing.lg).padding(bottom = HiqeoSpacing.xl),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
        ) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                Text("Impor dari Strava", style = MaterialTheme.typography.titleLarge)
                TextButton(onClick = viewModel::refresh, enabled = !state.loading && !state.busy) {
                    Text(if (state.loading) "Memuat…" else "Segarkan")
                }
            }

            state.quota?.let { q ->
                val quotaText = if (q.isUnlimited) {
                    "Kuota impor: Tanpa batas (Hiqeo Plus)"
                } else {
                    "Sisa kuota impor: ${q.remaining ?: 0} dari ${q.limit ?: 3}"
                }
                Text(quotaText, style = MaterialTheme.typography.bodyMedium, color = colors.textSecondary)
            }

            (browserError ?: state.errorMessage)?.let {
                Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.error)
            }
            state.infoMessage?.let {
                Text(it, style = MaterialTheme.typography.bodySmall, color = colors.successText)
            }

            state.limitReachedMessage?.let { msg ->
                GlassSurface(Modifier.fillMaxWidth()) {
                    Column(Modifier.padding(HiqeoSpacing.lg), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
                        Text(msg, style = MaterialTheme.typography.bodySmall, color = colors.warningText)
                        Button(onClick = { onDismiss(); onOpenPaywall() }, modifier = Modifier.fillMaxWidth()) {
                            Text("Tingkatkan ke Hiqeo Plus")
                        }
                    }
                }
            }

            OutlinedButton(
                onClick = { pickGpx.launch(arrayOf("application/gpx+xml", "application/xml", "text/xml", "application/octet-stream", "*/*")) },
                enabled = !state.busy,
                modifier = Modifier.fillMaxWidth(),
            ) { Text(if (state.busy && state.importingActivityId == null) "Mengimpor GPX…" else "Impor berkas GPX (.gpx)") }

            when {
                state.oauthNotConfiguredMessage != null -> {
                    Text(state.oauthNotConfiguredMessage!!, style = MaterialTheme.typography.bodySmall, color = colors.textSecondary)
                }
                state.notConnectedMessage != null -> {
                    Text(state.notConnectedMessage!!, style = MaterialTheme.typography.bodySmall, color = colors.textSecondary)
                    Button(onClick = viewModel::connectOAuth, enabled = !state.busy, modifier = Modifier.fillMaxWidth()) {
                        Text("Hubungkan Strava")
                    }
                }
                state.oauthConnected -> {
                    state.athleteName?.takeIf { it.isNotBlank() }?.let {
                        Text("Terhubung sebagai $it", style = MaterialTheme.typography.bodySmall, color = colors.successText)
                    }
                    if (state.activities.isEmpty() && !state.loading) {
                        Text("Belum ada aktivitas Strava terbaru.", style = MaterialTheme.typography.bodySmall, color = colors.textSecondary)
                    } else {
                        LazyColumn(
                            Modifier.fillMaxWidth().heightIn(max = 320.dp),
                            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm),
                        ) {
                            items(state.activities, key = { it.activityId }) { item ->
                                GlassSurface(Modifier.fillMaxWidth()) {
                                    Row(
                                        Modifier.fillMaxWidth().padding(HiqeoSpacing.md),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm),
                                    ) {
                                        Column(Modifier.weight(1f)) {
                                            Text(item.name, style = MaterialTheme.typography.titleSmall)
                                            Text(
                                                "${formatDistanceValue(item.distanceM)} km · ${formatTimer(item.movingSeconds)} · ↑${formatElevationValue(item.elevationGainM)} m",
                                                style = MaterialTheme.typography.bodySmall,
                                                color = colors.textSecondary,
                                            )
                                        }
                                        val thisBusy = state.importingActivityId == item.activityId
                                        OutlinedButton(
                                            onClick = { viewModel.importActivity(item.activityId) },
                                            enabled = !state.busy,
                                        ) { Text(if (thisBusy) "…" else "Impor") }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
