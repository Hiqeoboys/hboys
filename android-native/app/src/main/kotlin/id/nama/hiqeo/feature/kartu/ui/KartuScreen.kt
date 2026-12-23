package id.nama.hiqeo.feature.kartu.ui

import android.content.ActivityNotFoundException
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.kartu.domain.KartuPreset
import id.nama.hiqeo.feature.kartu.render.KARTU_HEIGHT
import id.nama.hiqeo.feature.kartu.render.KARTU_WIDTH
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoChip
import id.nama.hiqeo.ui.components.HiqeoIconButton
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.MenuRow
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.theme.HiqeoShadow
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import kotlinx.coroutines.launch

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

    SnackbarEffect(state.error, viewModel::clearError)
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar("Kartu Pendakian", onBack)
        when {
            state.loading -> HiqeoSkeleton(Modifier.padding(16.dp), rows = 1, rowHeight = 360.dp)
            state.notFound -> HiqeoStateView(R.drawable.ic_lucide_image, "Sesi tidak ditemukan", "Kartu dibuat dari sesi riwayat yang tersimpan di HP ini.", Modifier.padding(16.dp))
            else -> {
                Column(
                    Modifier.weight(1f).verticalScroll(rememberScrollState()).hiqeoContentWidth().padding(horizontal = 16.dp),
                    verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
                ) {
                    Box(
                        Modifier
                            .fillMaxWidth()
                            .aspectRatio(KARTU_WIDTH.toFloat() / KARTU_HEIGHT.toFloat())
                            .dropShadow(RoundedCornerShape(22.dp), HiqeoShadow.telemetry(colors.isDark))
                            .clip(RoundedCornerShape(22.dp))
                            .background(colors.secondary),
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
                            Icon(painterResource(R.drawable.ic_lucide_image), contentDescription = "Menyiapkan pratinjau", Modifier.size(32.dp), tint = colors.textSecondary)
                        }
                    }

                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(painterResource(R.drawable.ic_lucide_palette), contentDescription = null, Modifier.size(18.dp), tint = colors.textSecondary)
                        Spacer(Modifier.width(8.dp))
                        Text("Gaya kartu", Modifier.semantics { heading() }, style = MaterialTheme.typography.titleSmall)
                    }
                    LazyRow(
                        Modifier.selectableGroup(),
                        horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm),
                    ) {
                        items(KartuPreset.entries, key = { it.name }) { preset ->
                            HiqeoChip(preset.title, state.preset == preset, { viewModel.selectPreset(preset) })
                        }
                    }

                    TelemetrySurface(Modifier.fillMaxWidth(), framed = true, padding = PaddingValues(6.dp), radius = 22.dp) {
                        MenuRow(
                            if (state.hasBackdrop) R.drawable.ic_lucide_image else R.drawable.ic_lucide_image_plus,
                            if (state.hasBackdrop) "Ganti foto latar" else "Pilih foto latar",
                            { picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) },
                            subtitle = "Opsional, dari galeri",
                            trailing = if (state.hasBackdrop) ({ HiqeoIconButton(R.drawable.ic_lucide_trash_2, "Hapus foto latar", viewModel::clearBackdrop) }) else null,
                        )
                    }
                }
                HiqeoButton(
                    if (state.sharing) "Menyiapkan…" else "Bagikan Kartu",
                    {
                        viewModel.share { intent ->
                            try {
                                context.startActivity(intent)
                            } catch (_: ActivityNotFoundException) {
                                viewModel.reportShareUnavailable()
                            }
                        }
                    },
                    Modifier.hiqeoContentWidth().padding(horizontal = 16.dp, vertical = HiqeoSpacing.md),
                    enabled = state.preview != null,
                    loading = state.sharing,
                    leading = { Icon(painterResource(R.drawable.ic_lucide_share_2), contentDescription = null, Modifier.size(18.dp)) },
                )
            }
        }
    }
}
