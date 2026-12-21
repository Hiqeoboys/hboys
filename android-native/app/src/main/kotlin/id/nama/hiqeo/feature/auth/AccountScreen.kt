package id.nama.hiqeo.feature.auth

import androidx.activity.compose.LocalActivity
import androidx.annotation.DrawableRes
import androidx.compose.foundation.Image
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import id.nama.hiqeo.BuildConfig
import id.nama.hiqeo.R
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.Avatar
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.HiqeoDialog
import id.nama.hiqeo.ui.components.HiqeoLogo
import id.nama.hiqeo.ui.components.HiqeoSkeleton
import id.nama.hiqeo.ui.components.MenuRow
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors

@Composable
fun AccountScreen(state: AuthUiState, viewModel: AuthViewModel, onEditProfile: () -> Unit, onBack: () -> Unit) {
    val activity = LocalActivity.current
    val context = LocalContext.current
    val colors = LocalHiqeoColors.current
    var confirmDelete by rememberSaveable { mutableStateOf(false) }

    LaunchedEffect(state.signedIn) {
        if (state.signedIn) viewModel.loadIdentities()
    }
    SnackbarEffect(state.error)

    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar(stringResource(R.string.account_title), onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).hiqeoContentWidth().padding(start = 20.dp, end = 20.dp, bottom = HiqeoSpacing.xl),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
        ) {
            if (!state.signedIn) {
                Column(Modifier.fillMaxWidth().padding(vertical = HiqeoSpacing.xl), horizontalAlignment = Alignment.CenterHorizontally) {
                    HiqeoLogo(size = 72.dp, contentDescription = "Hiqeo")
                    Spacer(Modifier.height(HiqeoSpacing.lg))
                    Text("Masuk ke Hiqeo", Modifier.semantics { heading() }, style = MaterialTheme.typography.headlineSmall)
                    Spacer(Modifier.height(HiqeoSpacing.sm))
                    Text(stringResource(R.string.account_guest_note), style = MaterialTheme.typography.bodyMedium, color = colors.textSecondary, textAlign = TextAlign.Center)
                }
                HiqeoButton(
                    stringResource(R.string.account_sign_in_google),
                    { activity?.let(viewModel::signInWithGoogle) },
                    enabled = !state.busy,
                    loading = state.busy,
                    leading = { BrandLogo(R.drawable.ic_brand_google) },
                )
                if (BuildConfig.ENABLE_APPLE_SIGN_IN) {
                    HiqeoButton(
                        stringResource(R.string.account_sign_in_apple),
                        { viewModel.startAppleSignIn(context) },
                        variant = HiqeoButtonVariant.Inverse,
                        enabled = !state.busy,
                        leading = { BrandLogo(R.drawable.ic_brand_apple) },
                    )
                }
            } else {
                val user = state.user
                TelemetrySurface(Modifier.fillMaxWidth(), framed = true, radius = 22.dp) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Avatar(user?.avatarUrl, user?.fullName ?: user?.username.orEmpty(), size = 56.dp)
                        Spacer(Modifier.width(HiqeoSpacing.md))
                        Column(Modifier.weight(1f)) {
                            user?.fullName?.let { Text(it, style = MaterialTheme.typography.titleMedium, maxLines = 1, overflow = TextOverflow.Ellipsis) }
                            user?.username?.let { Text("@$it", style = MaterialTheme.typography.bodyMedium, color = colors.textSecondary) }
                            user?.email?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = colors.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis) }
                        }
                    }
                    if (state.identities.isNotEmpty()) {
                        Spacer(Modifier.height(HiqeoSpacing.md))
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Icon(painterResource(R.drawable.ic_lucide_link), contentDescription = null, Modifier.size(16.dp), tint = colors.textSecondary)
                            Spacer(Modifier.width(6.dp))
                            Text(stringResource(R.string.account_linked, state.identities.joinToString { it.provider }), style = MaterialTheme.typography.labelMedium, color = colors.textSecondary)
                        }
                    }
                }
                TelemetrySurface(Modifier.fillMaxWidth(), framed = true, padding = PaddingValues(6.dp), radius = 22.dp) {
                    if (state.identities.isNotEmpty() && state.identities.none { it.provider == "google" }) {
                        MenuRow(R.drawable.ic_lucide_link, stringResource(R.string.account_link_google), { if (!state.busy) activity?.let(viewModel::linkGoogle) })
                    }
                    MenuRow(R.drawable.ic_lucide_user, stringResource(R.string.account_edit_profile), { if (!state.busy) onEditProfile() })
                }
                HiqeoButton(stringResource(R.string.account_sign_out), { viewModel.signOut(context) }, variant = HiqeoButtonVariant.Secondary, enabled = !state.busy)
                // Hapus akun sebagai tautan teks warning di bawah, seperti account_page.dart.
                Text(
                    stringResource(R.string.account_delete),
                    Modifier
                        .align(Alignment.CenterHorizontally)
                        .clip(CircleShape)
                        .clickable(enabled = !state.busy, role = Role.Button) { confirmDelete = true }
                        .heightIn(min = 48.dp)
                        .padding(horizontal = 16.dp, vertical = 14.dp),
                    style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.Bold),
                    color = colors.warningText,
                )
                if (state.busy) HiqeoSkeleton(rows = 1, rowHeight = 8.dp)
            }
        }
    }

    if (confirmDelete) {
        HiqeoDialog(
            title = stringResource(R.string.account_delete_title),
            message = stringResource(R.string.account_delete_body),
            confirmLabel = stringResource(R.string.account_delete_confirm),
            onConfirm = {
                confirmDelete = false
                viewModel.deleteAccount(context)
            },
            onDismiss = { confirmDelete = false },
            dismissLabel = stringResource(R.string.cancel),
            icon = R.drawable.ic_lucide_triangle_alert,
        )
    }
}

/** Logo brand asli (berwarna), bukan ikon tint. */
@Composable
private fun BrandLogo(@DrawableRes res: Int) {
    Image(painterResource(res), contentDescription = null, Modifier.size(20.dp))
}
