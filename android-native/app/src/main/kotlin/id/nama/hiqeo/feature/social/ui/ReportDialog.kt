package id.nama.hiqeo.feature.social.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.toggleable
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.social.data.REPORT_REASONS
import id.nama.hiqeo.ui.components.HiqeoDialog
import id.nama.hiqeo.ui.components.HiqeoOutlinedField
import id.nama.hiqeo.ui.components.HiqeoSwitch
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import kotlinx.coroutines.launch

/**
 * Port `CommunityReportDialog`: alasan bawaan + detail opsional (maks 500). [onSubmit] mengembalikan true bila laporan
 * terkirim (dialog ditutup); false menampilkan galat dan isiannya tetap ada. [blockName] menawarkan blokir untuk pengguna
 * itu sekaligus; mati dari awal, karena akibatnya lebih jauh daripada laporan.
 */
@Composable
fun ReportDialog(title: String, subtitle: String, onDismiss: () -> Unit, blockName: String? = null, onSubmit: suspend (reason: String, details: String?, alsoBlock: Boolean) -> Boolean) {
    val c = LocalHiqeoColors.current
    val scope = rememberCoroutineScope()
    var reason by rememberSaveable { mutableStateOf(REPORT_REASONS.first()) }
    var details by rememberSaveable { mutableStateOf("") }
    var alsoBlock by rememberSaveable { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    HiqeoDialog(
        title = title,
        message = subtitle,
        confirmLabel = if (busy) "Mengirim…" else "Kirim laporan",
        onConfirm = {
            busy = true
            failed = false
            scope.launch {
                if (onSubmit(reason, details.ifBlank { null }, alsoBlock)) onDismiss() else failed = true
                busy = false
            }
        },
        onDismiss = onDismiss,
        busy = busy,
    ) {
        Column(Modifier.selectableGroup()) {
            REPORT_REASONS.forEach { option ->
                val selected = option == reason
                Row(
                    Modifier
                        .fillMaxWidth()
                        .heightIn(min = 48.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .selectable(selected, enabled = !busy, role = Role.RadioButton) { reason = option },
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
        if (blockName != null) {
            Row(
                Modifier
                    .padding(top = 8.dp)
                    .fillMaxWidth()
                    .heightIn(min = 48.dp)
                    .clip(RoundedCornerShape(10.dp))
                    .toggleable(alsoBlock, enabled = !busy, role = Role.Switch) { alsoBlock = it },
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text("Blokir juga $blockName", Modifier.weight(1f), style = hiqeoText(13.5, FontWeight.SemiBold))
                Spacer(Modifier.width(10.dp))
                HiqeoSwitch(alsoBlock, onCheckedChange = null, enabled = !busy)
            }
        }
        if (failed) DialogError("Laporan belum terkirim. Periksa sinyal lalu coba lagi.")
    }
}

/** Konfirmasi blokir; menyebut akibatnya, termasuk yang sengaja tidak ikut berhenti. */
@Composable
fun BlockDialog(name: String, onDismiss: () -> Unit, onConfirm: () -> Unit) = HiqeoDialog(
    "Blokir $name?",
    "Kalian tidak bisa saling melihat profil, Jejak, dan komentar, dan pertemanan kalian berakhir. Pesannya di komunitas tidak tampil lagi untukmu. SOS dan kontak darurat tetap berjalan.",
    confirmLabel = "Blokir",
    onConfirm = {
        onDismiss()
        onConfirm()
    },
    onDismiss = onDismiss,
    destructive = true,
)
