package id.nama.hiqeo.feature.social.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.social.data.REPORT_REASONS
import id.nama.hiqeo.ui.components.HiqeoAlertDialog
import id.nama.hiqeo.ui.components.HiqeoOutlinedField
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import kotlinx.coroutines.launch

/**
 * Port `CommunityReportDialog`: alasan bawaan + detail opsional (maks 500). [onSubmit] mengembalikan true bila laporan
 * terkirim (dialog ditutup); false menampilkan galat dan isiannya tetap ada.
 */
@Composable
fun ReportDialog(title: String, subtitle: String, onDismiss: () -> Unit, onSubmit: suspend (reason: String, details: String?) -> Boolean) {
    val c = LocalHiqeoColors.current
    val scope = rememberCoroutineScope()
    var reason by rememberSaveable { mutableStateOf(REPORT_REASONS.first()) }
    var details by rememberSaveable { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    HiqeoAlertDialog(
        title = title,
        confirmLabel = if (busy) "Mengirim…" else "Kirim laporan",
        onConfirm = {
            busy = true
            failed = false
            scope.launch {
                if (onSubmit(reason, details.ifBlank { null })) onDismiss() else failed = true
                busy = false
            }
        },
        onDismiss = onDismiss,
        busy = busy,
    ) {
        Text(subtitle, style = hiqeoText(13.5))
        Spacer(Modifier.height(12.dp))
        Column(Modifier.selectableGroup()) {
            REPORT_REASONS.forEach { option ->
                val selected = option == reason
                Row(
                    Modifier
                        .fillMaxWidth()
                        .heightIn(min = 32.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .selectable(selected, enabled = !busy, role = Role.RadioButton) { reason = option }
                        .padding(vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Icon(
                        painterResource(if (selected) R.drawable.ic_material_radio_button_checked else R.drawable.ic_material_radio_button_off),
                        contentDescription = null,
                        Modifier.size(20.dp),
                        tint = if (selected) c.primary else c.textSecondary,
                    )
                    Spacer(Modifier.width(10.dp))
                    Text(option, Modifier.weight(1f), style = hiqeoText(13.5))
                }
            }
        }
        Spacer(Modifier.height(8.dp))
        HiqeoOutlinedField(details, { details = it }, "Detail tambahan (opsional)", 500, lines = 2, enabled = !busy)
        if (failed) DialogError("Laporan belum terkirim. Periksa sinyal lalu coba lagi.")
    }
}
