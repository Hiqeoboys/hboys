package id.nama.hiqeo.feature.auth

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.SelectableDates
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.R
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoTabHeader
import id.nama.hiqeo.ui.components.MenuRow
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ProfileOnboardingScreen(state: AuthUiState, viewModel: AuthViewModel, onDone: () -> Unit, onBack: () -> Unit) {
    val user = state.user
    var username by rememberSaveable { mutableStateOf(user?.username.orEmpty()) }
    var fullName by rememberSaveable { mutableStateOf(user?.fullName.orEmpty()) }
    var birthDate by rememberSaveable { mutableStateOf(user?.birthDate?.let(::parseDateOrNull)) }
    var pickingDate by rememberSaveable { mutableStateOf(false) }

    SnackbarEffect(state.error)
    // safeDrawingPadding memuat inset IME, jadi tombol simpan ikut naik di atas keyboard.
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        if (state.needsOnboarding) {
            HiqeoTabHeader(stringResource(R.string.onboarding_title))
        } else {
            BackTopBar(stringResource(R.string.onboarding_title), onBack)
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).hiqeoContentWidth().padding(horizontal = 20.dp),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
        ) {
            Text(
                "Username dipakai teman untuk menemukanmu. Nama dan tanggal lahir membantu menghitung kalori.",
                style = MaterialTheme.typography.bodyMedium,
                color = LocalHiqeoColors.current.textSecondary,
            )
            OutlinedTextField(
                value = username,
                onValueChange = { username = it },
                label = { Text(stringResource(R.string.onboarding_username)) },
                prefix = { Text("@") },
                singleLine = true,
                shape = RoundedCornerShape(16.dp),
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.None, autoCorrectEnabled = false, keyboardType = KeyboardType.Ascii, imeAction = ImeAction.Next),
                modifier = Modifier.fillMaxWidth(),
            )
            OutlinedTextField(
                value = fullName,
                onValueChange = { fullName = it },
                label = { Text(stringResource(R.string.onboarding_full_name)) },
                singleLine = true,
                shape = RoundedCornerShape(16.dp),
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Words, imeAction = ImeAction.Done),
                modifier = Modifier.fillMaxWidth(),
            )
            TelemetrySurface(Modifier.fillMaxWidth(), framed = true, padding = PaddingValues(6.dp), radius = 22.dp) {
                MenuRow(
                    R.drawable.ic_lucide_calendar,
                    stringResource(R.string.onboarding_birth_date),
                    { pickingDate = true },
                    subtitle = birthDate?.toString() ?: stringResource(R.string.onboarding_pick_date),
                )
            }
        }
        HiqeoButton(
            stringResource(R.string.onboarding_save),
            { viewModel.completeOnboarding(username, fullName, birthDate, onSaved = onDone) },
            Modifier.hiqeoContentWidth().padding(horizontal = 20.dp, vertical = HiqeoSpacing.md),
            enabled = !state.busy,
            loading = state.busy,
        )
    }

    if (pickingDate) {
        val pickerState = rememberDatePickerState(
            initialSelectedDateMillis = birthDate?.atStartOfDay()?.toInstant(ZoneOffset.UTC)?.toEpochMilli(),
            selectableDates = PastDates,
        )
        DatePickerDialog(
            onDismissRequest = { pickingDate = false },
            confirmButton = {
                TextButton(onClick = {
                    pickerState.selectedDateMillis?.let {
                        birthDate = Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate()
                    }
                    pickingDate = false
                }) { Text(stringResource(R.string.ok)) }
            },
            dismissButton = {
                TextButton(onClick = { pickingDate = false }) { Text(stringResource(R.string.cancel)) }
            },
        ) { DatePicker(state = pickerState) }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
private object PastDates : SelectableDates {
    override fun isSelectableDate(utcTimeMillis: Long): Boolean = utcTimeMillis <= System.currentTimeMillis()
}

private fun parseDateOrNull(raw: String): LocalDate? = try {
    LocalDate.parse(raw.take(10))
} catch (_: java.time.format.DateTimeParseException) {
    null
}
