package id.nama.hiqeo.feature.kartu.ui

import android.content.ActivityNotFoundException
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.feature.kartu.domain.KartuPreset
import id.nama.hiqeo.feature.kartu.render.KARTU_HEIGHT
import id.nama.hiqeo.feature.kartu.render.KARTU_WIDTH
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors

@Composable
fun KartuScreen(
    onBack: () -> Unit,
    viewModel: KartuViewModel = hiltViewModel(),
) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val colors = LocalHiqeoColors.current
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri != null) viewModel.setBackdrop(uri)
    }

    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar("Kartu Pendakian", onBack)
        when {
            state.loading -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                CircularProgressIndicator()
            }
            state.notFound -> Box(Modifier.fillMaxSize().padding(HiqeoSpacing.lg), contentAlignment = Alignment.Center) {
                Text("Sesi tidak ditemukan.", style = MaterialTheme.typography.bodyMedium)
            }
            else -> Column(
                Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(HiqeoSpacing.lg),
                verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
            ) {
                Box(
                    Modifier.fillMaxWidth().aspectRatio(KARTU_WIDTH.toFloat() / KARTU_HEIGHT.toFloat()),
                    contentAlignment = Alignment.Center,
                ) {
                    val preview = state.preview
                    if (preview != null) {
                        Image(
                            bitmap = preview.asImageBitmap(),
                            contentDescription = "Pratinjau Kartu Pendakian",
                            contentScale = ContentScale.Fit,
                            modifier = Modifier.fillMaxSize(),
                        )
                    } else {
                        CircularProgressIndicator()
                    }
                }

                Text("Preset", style = MaterialTheme.typography.titleSmall)
                LazyRow(
                    horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm),
                    contentPadding = PaddingValues(vertical = HiqeoSpacing.xs),
                ) {
                    items(KartuPreset.entries, key = { it.name }) { preset ->
                        FilterChip(
                            selected = state.preset == preset,
                            onClick = { viewModel.selectPreset(preset) },
                            label = { Text(preset.title) },
                        )
                    }
                }

                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
                    OutlinedButton(
                        onClick = { picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) },
                        modifier = Modifier.weight(1f),
                    ) {
                        Text(if (state.hasBackdrop) "Ganti Foto Latar" else "Pilih Foto Latar")
                    }
                    if (state.hasBackdrop) {
                        OutlinedButton(onClick = viewModel::clearBackdrop) {
                            Text("Hapus Foto")
                        }
                    }
                }

                state.error?.let {
                    Text(it, style = MaterialTheme.typography.bodySmall, color = colors.warningText)
                }

                Button(
                    onClick = {
                        viewModel.share { intent ->
                            try {
                                context.startActivity(intent)
                            } catch (_: ActivityNotFoundException) {
                                viewModel.reportShareUnavailable()
                            }
                        }
                    },
                    enabled = state.preview != null && !state.sharing,
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Text(if (state.sharing) "Menyiapkan…" else "Bagikan Kartu")
                }
            }
        }
    }
}
