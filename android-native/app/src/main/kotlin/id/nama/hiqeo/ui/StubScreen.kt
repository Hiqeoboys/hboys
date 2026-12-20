package id.nama.hiqeo.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import id.nama.hiqeo.R
import id.nama.hiqeo.ui.glass.GlassSurface
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors

/** Bilah atas sederhana untuk rute penuh layar. */
@Composable
fun BackTopBar(title: String, onBack: () -> Unit, modifier: Modifier = Modifier) {
    Row(modifier.fillMaxWidth().padding(horizontal = HiqeoSpacing.sm), verticalAlignment = Alignment.CenterVertically) {
        IconButton(onClick = onBack) {
            Icon(painterResource(R.drawable.ic_lucide_arrow_left), contentDescription = stringResource(R.string.back))
        }
        Text(title, style = MaterialTheme.typography.titleLarge, maxLines = 1)
    }
}

/** Rute penuh layar yang belum di-port: hanya judul dan fase pengerjaannya. */
@Composable
fun StubScreen(title: String, phase: Int, onBack: () -> Unit) {
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar(title, onBack)
        GlassSurface(Modifier.fillMaxWidth().padding(HiqeoSpacing.lg)) {
            Column(Modifier.padding(HiqeoSpacing.xl)) {
                Text(stringResource(R.string.stub_title), style = MaterialTheme.typography.titleMedium)
                Spacer(Modifier.height(HiqeoSpacing.sm))
                Text(stringResource(R.string.stub_body, phase), style = MaterialTheme.typography.bodyMedium, color = LocalHiqeoColors.current.textSecondary)
            }
        }
    }
}
