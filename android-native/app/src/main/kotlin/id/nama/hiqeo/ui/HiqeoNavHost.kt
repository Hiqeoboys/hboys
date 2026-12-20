package id.nama.hiqeo.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.auth.AccountScreen
import id.nama.hiqeo.feature.auth.AuthUiState
import id.nama.hiqeo.feature.auth.AuthViewModel
import id.nama.hiqeo.feature.auth.ProfileOnboardingScreen
import kotlinx.serialization.Serializable

// Rute sementara Fase 1. Shell 5 tab menggantikan Beranda di Fase 2.
@Serializable
object Beranda

@Serializable
object Akun

@Serializable
object LengkapiProfil

@Composable
fun HiqeoNavHost(authViewModel: AuthViewModel) {
    val navController = rememberNavController()
    val state by authViewModel.state.collectAsStateWithLifecycle()

    LaunchedEffect(state.needsOnboarding) {
        if (state.needsOnboarding) navController.navigate(LengkapiProfil) { launchSingleTop = true }
    }

    NavHost(navController, startDestination = Beranda) {
        composable<Beranda> { BerandaPlaceholder(state, onOpenAccount = { navController.navigate(Akun) }) }
        composable<Akun> {
            AccountScreen(state, authViewModel, onEditProfile = { navController.navigate(LengkapiProfil) })
        }
        composable<LengkapiProfil> {
            ProfileOnboardingScreen(state, authViewModel, onDone = { navController.popBackStack() })
        }
    }
}

@Composable
private fun BerandaPlaceholder(state: AuthUiState, onOpenAccount: () -> Unit) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .safeDrawingPadding()
            .padding(24.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text(stringResource(R.string.app_name), style = MaterialTheme.typography.headlineMedium)
        val username = state.user?.username
        Text(
            if (state.signedIn && username != null) stringResource(R.string.home_signed_in, username)
            else stringResource(R.string.home_guest),
        )
        Button(onClick = onOpenAccount) { Text(stringResource(R.string.home_open_account)) }
    }
}
