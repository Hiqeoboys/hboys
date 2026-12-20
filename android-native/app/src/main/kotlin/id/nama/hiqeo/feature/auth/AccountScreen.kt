package id.nama.hiqeo.feature.auth

import androidx.activity.compose.LocalActivity
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.BuildConfig
import id.nama.hiqeo.R

@Composable
fun AccountScreen(state: AuthUiState, viewModel: AuthViewModel, onEditProfile: () -> Unit) {
    val activity = LocalActivity.current
    val context = LocalContext.current
    var confirmDelete by rememberSaveable { mutableStateOf(false) }

    LaunchedEffect(state.signedIn) {
        if (state.signedIn) viewModel.loadIdentities()
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .safeDrawingPadding()
            .verticalScroll(rememberScrollState())
            .padding(24.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text(stringResource(R.string.account_title), style = MaterialTheme.typography.headlineSmall)

        if (!state.signedIn) {
            Text(stringResource(R.string.account_guest_note))
            Button(
                onClick = { activity?.let(viewModel::signInWithGoogle) },
                enabled = !state.busy,
                modifier = Modifier.fillMaxWidth(),
            ) { Text(stringResource(R.string.account_sign_in_google)) }
            if (BuildConfig.ENABLE_APPLE_SIGN_IN) {
                OutlinedButton(
                    onClick = { viewModel.startAppleSignIn(context) },
                    enabled = !state.busy,
                    modifier = Modifier.fillMaxWidth(),
                ) { Text(stringResource(R.string.account_sign_in_apple)) }
            }
        } else {
            val user = state.user
            user?.fullName?.let { Text(it, style = MaterialTheme.typography.titleMedium) }
            user?.username?.let { Text("@$it") }
            user?.email?.let { Text(it, color = MaterialTheme.colorScheme.onSurfaceVariant) }
            if (state.identities.isNotEmpty()) {
                Text(stringResource(R.string.account_linked, state.identities.joinToString { it.provider }))
            }
            if (state.identities.isNotEmpty() && state.identities.none { it.provider == "google" }) {
                OutlinedButton(
                    onClick = { activity?.let(viewModel::linkGoogle) },
                    enabled = !state.busy,
                    modifier = Modifier.fillMaxWidth(),
                ) { Text(stringResource(R.string.account_link_google)) }
            }
            OutlinedButton(onClick = onEditProfile, enabled = !state.busy, modifier = Modifier.fillMaxWidth()) {
                Text(stringResource(R.string.account_edit_profile))
            }
            OutlinedButton(
                onClick = { viewModel.signOut(context) },
                enabled = !state.busy,
                modifier = Modifier.fillMaxWidth(),
            ) { Text(stringResource(R.string.account_sign_out)) }
            TextButton(
                onClick = { confirmDelete = true },
                enabled = !state.busy,
                colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.error),
            ) { Text(stringResource(R.string.account_delete)) }
        }

        if (state.busy) CircularProgressIndicator()
        state.error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
    }

    if (confirmDelete) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text(stringResource(R.string.account_delete_title)) },
            text = { Text(stringResource(R.string.account_delete_body)) },
            confirmButton = {
                TextButton(
                    onClick = {
                        confirmDelete = false
                        viewModel.deleteAccount(context)
                    },
                    colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.error),
                ) { Text(stringResource(R.string.account_delete_confirm)) }
            },
            dismissButton = {
                TextButton(onClick = { confirmDelete = false }) { Text(stringResource(R.string.cancel)) }
            },
        )
    }
}
