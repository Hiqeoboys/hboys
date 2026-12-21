package id.nama.hiqeo.feature.social.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.feature.social.data.REPORT_REASONS
import id.nama.hiqeo.ui.components.HiqeoButtonPair
import id.nama.hiqeo.ui.components.HiqeoSheet
import id.nama.hiqeo.ui.theme.HiqeoSpacing

/** Pilih alasan bawaan + detail opsional (maks 500), lalu [onSubmit]. Ditampilkan sebagai sheet Hiqeo. */
@Composable
fun ReportDialog(title: String, onDismiss: () -> Unit, onSubmit: (reason: String, details: String?) -> Unit) {
    var reason by rememberSaveable { mutableStateOf(REPORT_REASONS.first()) }
    var details by rememberSaveable { mutableStateOf("") }
    HiqeoSheet(title, onDismiss, subtitle = "Laporan ditinjau tim Hiqeo. Pelapor tidak ditampilkan.") {
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(start = 20.dp, end = 20.dp, top = HiqeoSpacing.md, bottom = HiqeoSpacing.lg),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.xs),
        ) {
            Column(Modifier.selectableGroup()) {
                REPORT_REASONS.forEach { option ->
                    Row(
                        Modifier.fillMaxWidth().heightIn(min = 48.dp).selectable(selected = reason == option, onClick = { reason = option }, role = Role.RadioButton),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        RadioButton(selected = reason == option, onClick = null)
                        Spacer(Modifier.width(HiqeoSpacing.sm))
                        Text(option, style = MaterialTheme.typography.bodyMedium)
                    }
                }
            }
            OutlinedTextField(
                value = details,
                onValueChange = { details = it.take(500) },
                label = { Text("Detail (opsional)") },
                supportingText = { Text("${details.length}/500") },
                shape = RoundedCornerShape(16.dp),
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
                modifier = Modifier.fillMaxWidth(),
            )
            Spacer(Modifier.height(HiqeoSpacing.sm))
            HiqeoButtonPair("Batal", onDismiss, "Kirim laporan", { onSubmit(reason, details.ifBlank { null }) })
        }
    }
}
