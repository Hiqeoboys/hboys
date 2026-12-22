package id.nama.hiqeo.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.R
import id.nama.hiqeo.ui.components.HiqeoIconButton
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors

/**
 * Port `HiqeoSubpageHeader` untuk rute penuh layar: tombol kembali kaca 44 dp di x = 16 dp, jarak 12 dp, judul 18 sp
 * tebal (maks 2 baris, semantik heading), dan [trailing] opsional. Inset sistem diurus pemanggil. Dengan [subtitle]
 * tampil seperti `PlusTopBar`: judul dan subjudul masing-masing satu baris.
 */
@Composable
fun BackTopBar(title: String, onBack: () -> Unit, modifier: Modifier = Modifier, subtitle: String? = null, trailing: (@Composable () -> Unit)? = null) {
    // Area sentuh tombol 48 dp memusatkan lingkaran 44 dp: padding kiri dan tegak dikurangi 2 dp agar lingkaran tetap di x = 16, y = 8.
    Row(modifier.fillMaxWidth().padding(start = HiqeoSpacing.lg - 2.dp, end = HiqeoSpacing.lg, top = 6.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        HiqeoIconButton(R.drawable.ic_lucide_chevron_left, stringResource(R.string.back), onBack)
        Spacer(Modifier.width(HiqeoSpacing.md - 2.dp))
        Column(Modifier.weight(1f)) {
            Text(title, Modifier.semantics { heading() }, style = MaterialTheme.typography.titleLarge, maxLines = if (subtitle == null) 2 else 1, overflow = TextOverflow.Ellipsis)
            if (subtitle != null) {
                Text(subtitle, style = MaterialTheme.typography.bodySmall, color = LocalHiqeoColors.current.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
        if (trailing != null) {
            Spacer(Modifier.width(HiqeoSpacing.sm))
            trailing()
        }
    }
}
