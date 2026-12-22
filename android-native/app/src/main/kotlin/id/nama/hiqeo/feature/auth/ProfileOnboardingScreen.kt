package id.nama.hiqeo.feature.auth

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.R
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoOutlinedField
import id.nama.hiqeo.ui.components.HiqeoTabHeader
import id.nama.hiqeo.ui.components.MenuRow
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors

@Composable
fun ProfileOnboardingScreen(state: AuthUiState, viewModel: AuthViewModel, onDone: () -> Unit, onBack: () -> Unit) {
    val user = state.user
    var username by rememberSaveable { mutableStateOf(user?.username.orEmpty()) }
    var fullName by rememberSaveable { mutableStateOf(user?.fullName.orEmpty()) }
    var birthDate by rememberSaveable { mutableStateOf(user?.birthDate?.let(::parseDateOrNull)) }
    var pickingDate by rememberSaveable { mutableStateOf(false) }

    SnackbarEffect(state.error, viewModel::clearError)
    // safeDrawingPadding memuat inset IME, jadi tombol simpan ikut naik di atas keyboard.
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        if (state.needsOnboarding) {
            HiqeoTabHeader(stringResource(R.string.onboarding_title))
        } else {
            BackTopBar(stringResource(R.string.onboarding_title), onBack)
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).hiqeoContentWidth().padding(horizontal = 16.dp),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
        ) {
            Text(
                "Username dipakai teman untuk menemukanmu. Nama dan tanggal lahir membantu menghitung kalori.",
                style = MaterialTheme.typography.bodyMedium,
                color = LocalHiqeoColors.current.textSecondary,
            )
            Column { UsernameField(username, { username = it }, UsernamePolicy.validate(username, user?.email), imeAction = ImeAction.Next) }
            HiqeoOutlinedField(
                fullName,
                { fullName = it },
                stringResource(R.string.onboarding_full_name),
                maxLength = 40,
                capitalization = KeyboardCapitalization.Words,
                imeAction = ImeAction.Done,
                radius = 16.dp,
                fill = LocalHiqeoColors.current.surface,
            )
            TelemetrySurface(Modifier.fillMaxWidth(), framed = true, padding = PaddingValues(6.dp), radius = 22.dp) {
                MenuRow(
                    R.drawable.ic_lucide_calendar,
                    stringResource(R.string.onboarding_birth_date),
                    { pickingDate = true },
                    subtitle = formatBirthDate(birthDate?.toString()) ?: stringResource(R.string.onboarding_pick_date),
                )
            }
        }
        HiqeoButton(
            stringResource(R.string.onboarding_save),
            { viewModel.completeOnboarding(username, fullName, birthDate, onSaved = onDone) },
            Modifier.hiqeoContentWidth().padding(horizontal = 16.dp, vertical = HiqeoSpacing.md),
            enabled = !state.busy,
            loading = state.busy,
        )
    }

    if (pickingDate) {
        BirthDateDialog(birthDate, busy = false, onDismiss = { pickingDate = false }) {
            birthDate = it
            pickingDate = false
        }
    }
}
