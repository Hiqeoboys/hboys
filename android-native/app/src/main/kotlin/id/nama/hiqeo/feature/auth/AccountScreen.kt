package id.nama.hiqeo.feature.auth

import android.content.ActivityNotFoundException
import androidx.activity.compose.LocalActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.annotation.DrawableRes
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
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
import androidx.compose.foundation.shape.RoundedCornerShape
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.BuildConfig
import id.nama.hiqeo.R
import id.nama.hiqeo.core.network.dto.IdentityDto
import id.nama.hiqeo.core.network.dto.ProfilePatch
import id.nama.hiqeo.core.plus.PlusAccess
import id.nama.hiqeo.core.plus.isLifetimePlan
import id.nama.hiqeo.feature.plus.ui.formatPlusDate
import id.nama.hiqeo.feature.plus.ui.planKind
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.Avatar
import id.nama.hiqeo.ui.components.GlassSheetHost
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.HiqeoDialog
import id.nama.hiqeo.ui.components.HiqeoLoading
import id.nama.hiqeo.ui.components.HiqeoLogo
import id.nama.hiqeo.ui.components.HiqeoOutlinedField
import id.nama.hiqeo.ui.components.HiqeoPillButton
import id.nama.hiqeo.ui.components.HiqeoTextButton
import id.nama.hiqeo.ui.components.OfficialBadge
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.avatarFrameOverflow
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.theme.LocalHiqeoColors

private enum class AccountSheet(val title: String) { Avatar("Ganti foto profil"), Name("Ganti nama akun"), Username("Ganti username") }

private enum class AccountDialog { BirthDate, Switch, SignOut, Delete }

private const val DELETE_WORD = "HAPUS"

/** Port `AccountPage`: tiap data punya tombol gantinya sendiri dan disimpan satu per satu. */
@Composable
fun AccountScreen(state: AuthUiState, viewModel: AuthViewModel, onOpenPlus: () -> Unit, onBack: () -> Unit, account: AccountViewModel = hiltViewModel()) {
    val activity = LocalActivity.current
    val context = LocalContext.current
    val access by account.access.collectAsStateWithLifecycle()
    val uploading by account.busy.collectAsStateWithLifecycle()
    val avatarMessage by account.message.collectAsStateWithLifecycle()
    var sheet by rememberSaveable { mutableStateOf<AccountSheet?>(null) }
    var dialog by rememberSaveable { mutableStateOf<AccountDialog?>(null) }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri -> uri?.let { account.changeAvatar(it) } }
    val camera = rememberLauncherForActivityResult(ActivityResultContracts.TakePicture(), account::onCaptured)
    val closeSheet = { sheet = null }
    val closeDialog = { dialog = null }

    LaunchedEffect(state.signedIn) {
        if (state.signedIn) viewModel.loadIdentities()
    }
    SnackbarEffect(avatarMessage, account::messageShown)

    GlassSheetHost(
        sheet = when (sheet.takeIf { state.signedIn }) {
            null -> null
            AccountSheet.Avatar -> {
                {
                    AvatarSourceSheet(
                        onCamera = {
                            closeSheet()
                            try {
                                camera.launch(account.newCaptureUri())
                            } catch (_: ActivityNotFoundException) {
                                account.cameraUnavailable()
                            }
                        },
                        onGallery = {
                            closeSheet()
                            picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
                        },
                    )
                }
            }
            AccountSheet.Name -> {
                { NameSheet(state.user, state.busy) { viewModel.updateProfile(ProfilePatch().fullName(it), closeSheet) } }
            }
            AccountSheet.Username -> {
                { UsernameSheet(state.user, state.busy) { viewModel.changeUsername(it, closeSheet) } }
            }
        },
        title = sheet?.title.orEmpty(),
        onDismiss = closeSheet,
    ) {
        Column(Modifier.fillMaxSize().safeDrawingPadding()) {
            BackTopBar(stringResource(R.string.account_title), onBack)
            Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).hiqeoContentWidth().padding(start = 16.dp, top = 8.dp, end = 16.dp, bottom = 28.dp)) {
                if (!state.signedIn) {
                    SignedOut { SignInButtons(state, viewModel) }
                } else {
                    AccountDetails(state, access, uploading, onSheet = { sheet = it }, onBirthDate = { dialog = AccountDialog.BirthDate }, onOpenPlus = onOpenPlus) {
                        activity?.let(viewModel::linkGoogle)
                    }
                    Spacer(Modifier.height(24.dp))
                    HiqeoButton("Ganti akun", { dialog = AccountDialog.Switch }, variant = HiqeoButtonVariant.Secondary, enabled = !state.busy)
                    Spacer(Modifier.height(8.dp))
                    HiqeoButton(stringResource(R.string.account_sign_out), { dialog = AccountDialog.SignOut }, variant = HiqeoButtonVariant.Secondary, enabled = !state.busy)
                    HiqeoTextButton(
                        stringResource(R.string.account_delete),
                        { dialog = AccountDialog.Delete },
                        Modifier.align(Alignment.CenterHorizontally).padding(top = 20.dp),
                        enabled = !state.busy,
                        color = LocalHiqeoColors.current.warningText,
                        style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.Bold),
                    )
                }
            }
        }
    }

    when (dialog.takeIf { state.signedIn }) {
        null -> Unit
        AccountDialog.BirthDate -> BirthDateDialog(state.user?.birthDate?.let(::parseDateOrNull), state.busy, closeDialog) {
            viewModel.updateProfile(ProfilePatch().birthDate(it), closeDialog)
        }
        AccountDialog.Switch -> HiqeoDialog(
            "Ganti akun?",
            "Pilih akun Google lain. Kamu baru keluar dari akun ini setelah akun baru berhasil masuk. Riwayat pendakian dan kontak darurat yang tersimpan di HP ini tidak akan dihapus.",
            "Ganti akun",
            {
                closeDialog()
                activity?.let(viewModel::switchAccount)
            },
            closeDialog,
        )
        AccountDialog.SignOut -> HiqeoDialog(
            "Keluar dari akun?",
            "Kamu akan kembali ke mode tamu. Riwayat pendakian dan kontak darurat yang tersimpan di HP ini tidak akan dihapus.",
            stringResource(R.string.account_sign_out),
            {
                closeDialog()
                viewModel.signOut(context)
            },
            closeDialog,
        )
        AccountDialog.Delete -> DeleteAccountDialog(closeDialog) {
            closeDialog()
            viewModel.deleteAccount(context)
        }
    }
}

@Composable
private fun ColumnScope.AccountDetails(
    state: AuthUiState,
    access: PlusAccess,
    uploading: Boolean,
    onSheet: (AccountSheet) -> Unit,
    onBirthDate: () -> Unit,
    onOpenPlus: () -> Unit,
    onLinkGoogle: () -> Unit,
) {
    val c = LocalHiqeoColors.current
    val type = MaterialTheme.typography
    val user = state.user
    if (user == null) {
        HiqeoLoading("Memuat akun…")
        return
    }
    val username = user.username
    val name = user.fullName?.takeIf { it.isNotBlank() }
    val frame = avatarFrameOverflow(AVATAR, access.hasFullSocialAccess, access.planId)

    // Ruang bingkai ikut dihitung, jadi naga Ultima tidak menimpa judul seperti di Flutter.
    Row(Modifier.fillMaxWidth().padding(vertical = frame), verticalAlignment = Alignment.CenterVertically) {
        Avatar(user.avatarUrl, name ?: username.orEmpty(), AVATAR, Modifier.padding(horizontal = frame), plusRim = access.hasFullSocialAccess, planId = access.planId, fill = c.primary, ink = c.onPrimary)
        Spacer(Modifier.width(14.dp))
        Column(Modifier.weight(1f)) {
            Text("Foto profil", style = type.titleMedium, color = c.textPrimary)
            Text(if (uploading) "Mengunggah foto…" else "Dari kamera atau galeri", Modifier.padding(top = 2.dp), style = type.bodySmall, color = c.textSecondary)
        }
        Spacer(Modifier.width(8.dp))
        PillAction("Ubah", "Ubah foto profil", enabled = !uploading) { onSheet(AccountSheet.Avatar) }
    }
    AccountField("Nama akun", if (name == null) "Atur" else "Ganti", "Tampil di Beranda, Profil, dan ruang obrolan.", enabled = !state.busy, onAction = { onSheet(AccountSheet.Name) }) {
        ValueText(name ?: "Belum diatur")
        if (user.showsOfficialBadge) OfficialBadge(Modifier.padding(start = 6.dp), 20.dp)
    }
    val lockedDays = UsernamePolicy.cooldownDaysLeft(username, user.usernameChangedAt)
    val outdated = username != null && !UsernamePolicy.validate(username, user.email).isValid
    AccountField(
        "Username",
        if (username == null) "Buat" else "Ganti",
        when {
            outdated -> "Username lamamu belum sesuai aturan baru. Kamu bisa langsung menggantinya sekarang."
            lockedDays > 0 -> usernameCooldownNote(lockedDays)
            else -> "Bisa diganti sekali tiap 7 hari."
        },
        enabled = !state.busy,
        warning = outdated || lockedDays > 0,
        onAction = { onSheet(AccountSheet.Username) },
    ) { ValueText(username?.let { "@$it" } ?: "Belum ada username") }
    val birthDate = formatBirthDate(user.birthDate)
    AccountField("Tanggal lahir", if (birthDate == null) "Atur" else "Ganti", "Tidak ditampilkan ke pendaki lain.", enabled = !state.busy, onAction = onBirthDate) {
        ValueText(birthDate ?: "Belum diatur")
    }
    OpenCanvasDivider(verticalSpacing = 32.dp)
    PlusStatusRow(access, onOpenPlus)
    OpenCanvasDivider(verticalSpacing = 32.dp)
    Text("Akun yang digunakan", style = type.bodySmall, color = c.textSecondary)
    val identities = state.identities.ifEmpty { listOf(IdentityDto(id = "", provider = "", email = user.email)) }
    identities.forEach { identity -> ProviderRow(identity.provider, identity.email ?: user.email) }
    if (state.identities.isNotEmpty() && state.identities.none { it.provider == "google" }) {
        HiqeoTextButton(stringResource(R.string.account_link_google), onLinkGoogle, enabled = !state.busy, contentPadding = PaddingValues(vertical = 8.dp))
    }
}

@Composable
private fun RowScope.ValueText(text: String) =
    Text(text, Modifier.weight(1f, fill = false), style = MaterialTheme.typography.headlineSmall.copy(fontWeight = FontWeight.ExtraBold), color = LocalHiqeoColors.current.textPrimary, maxLines = 2, overflow = TextOverflow.Ellipsis)

/** Satu data akun: label, nilai besar dengan pil aksi di kanan, dan keterangan. */
@Composable
private fun AccountField(label: String, action: String, note: String, enabled: Boolean, onAction: () -> Unit, warning: Boolean = false, value: @Composable RowScope.() -> Unit) {
    val c = LocalHiqeoColors.current
    val small = MaterialTheme.typography.bodySmall
    OpenCanvasDivider(verticalSpacing = 32.dp)
    Text(label, style = small, color = c.textSecondary)
    Row(Modifier.fillMaxWidth().padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically, content = value)
        Spacer(Modifier.width(12.dp))
        PillAction(action, "$action ${label.lowercase()}", enabled, onAction)
    }
    Text(note, style = small, color = if (warning) c.warningText else c.textSecondary)
}

@Composable
private fun PillAction(label: String, description: String, enabled: Boolean, onClick: () -> Unit) =
    HiqeoPillButton(label, onClick, Modifier.semantics { contentDescription = description }, enabled = enabled)

/** Nama paket di layar Akun; tenggang dan aktif memakai nama yang sama, kedaluwarsa kembali ke gratis. */
internal fun plusStatusTitle(access: PlusAccess): String = when {
    !access.hasPlus -> "Paket Gratis"
    isLifetimePlan(access.planId) -> "Hiqeo Ultima"
    else -> planKind(access.planId)?.title ?: "Hiqeo Plus"
}

@Composable
private fun PlusStatusRow(access: PlusAccess, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    val type = MaterialTheme.typography
    val detail = when {
        !access.hasPlus -> "Ketuk untuk lihat paket Hiqeo Plus"
        access.lifetime -> "Akses penuh seumur hidup"
        access.isGrace -> "Masa tenggang aktif"
        else -> access.expiresAt?.let { "Aktif sampai ${formatPlusDate(it)}" } ?: "Langganan aktif"
    }
    LeadingRow(Modifier.clip(RoundedCornerShape(14.dp)).clickable(role = Role.Button, onClick = onClick), c.primary.copy(alpha = 0.12f), {
        Icon(painterResource(R.drawable.ic_lucide_crown), contentDescription = null, Modifier.size(20.dp), tint = c.primary)
    }) {
        Column(Modifier.weight(1f)) {
            Text("Status Hiqeo Plus", style = type.bodySmall, color = c.textSecondary)
            Text(plusStatusTitle(access), style = type.titleSmall.copy(fontWeight = FontWeight.Bold), color = c.textPrimary)
            Text(detail, style = type.bodySmall, color = c.textSecondary)
        }
        Icon(painterResource(R.drawable.ic_lucide_chevron_right), contentDescription = null, Modifier.size(18.dp), tint = c.textSecondary)
    }
}

@Composable
private fun ProviderRow(provider: String, email: String?) {
    val c = LocalHiqeoColors.current
    val type = MaterialTheme.typography
    LeadingRow(Modifier.padding(top = 8.dp), c.secondary, {
        when (provider) {
            "google" -> BrandLogo(R.drawable.ic_brand_google)
            "apple" -> BrandLogo(R.drawable.ic_brand_apple)
            else -> Icon(painterResource(R.drawable.ic_lucide_user), contentDescription = null, Modifier.size(20.dp), tint = c.textPrimary)
        }
    }) {
        Column(Modifier.weight(1f)) {
            Text(email ?: "Email tidak dibagikan", style = type.titleSmall.copy(fontWeight = FontWeight.Bold), color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (provider.isNotEmpty()) Text("Masuk dengan ${provider.replaceFirstChar(Char::uppercase)}", Modifier.padding(top = 2.dp), style = type.bodySmall, color = c.textSecondary)
        }
    }
}

/** Baris dengan lingkaran 44 dp di kiri. */
@Composable
private fun LeadingRow(modifier: Modifier, fill: Color, icon: @Composable () -> Unit, content: @Composable RowScope.() -> Unit) {
    Row(modifier.fillMaxWidth().heightIn(min = 56.dp).padding(vertical = 4.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Box(Modifier.size(44.dp).background(fill, CircleShape), contentAlignment = Alignment.Center) { icon() }
        content()
    }
}

/** Penghapusan permanen harus diketik; jalan pintas "tunggu 5 detik" milik Flutter tidak dibawa. */
@Composable
private fun DeleteAccountDialog(onDismiss: () -> Unit, onDelete: () -> Unit) {
    var typed by rememberSaveable { mutableStateOf("") }
    HiqeoDialog(
        stringResource(R.string.account_delete_title),
        stringResource(R.string.account_delete_body),
        stringResource(R.string.account_delete_confirm),
        onDelete,
        onDismiss,
        icon = R.drawable.ic_lucide_trash_2,
        destructive = true,
        confirmEnabled = typed.trim() == DELETE_WORD,
    ) {
        HiqeoOutlinedField(typed, { typed = it }, "Ketik $DELETE_WORD untuk melanjutkan", DELETE_WORD.length, capitalization = KeyboardCapitalization.Characters, imeAction = ImeAction.Done, radius = 16.dp)
    }
}

@Composable
private fun SignedOut(buttons: @Composable () -> Unit) {
    val type = MaterialTheme.typography
    val c = LocalHiqeoColors.current
    Column(Modifier.fillMaxWidth().padding(vertical = 40.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        HiqeoLogo(size = 72.dp, contentDescription = "Hiqeo")
        Spacer(Modifier.height(20.dp))
        Text("Masuk ke akun Hiqeo", Modifier.semantics { heading() }, style = type.headlineSmall, color = c.textPrimary, textAlign = TextAlign.Center)
        Spacer(Modifier.height(8.dp))
        Text(stringResource(R.string.account_guest_note), style = type.bodyMedium, color = c.textSecondary, textAlign = TextAlign.Center)
    }
    buttons()
}

/** Tombol masuk Google (dan Apple bila aktif), dipakai layar Akun dan Profil tamu. Galatnya tampil lewat snackbar `HiqeoNavHost`. */
@Composable
internal fun SignInButtons(state: AuthUiState, viewModel: AuthViewModel) {
    val activity = LocalActivity.current
    val context = LocalContext.current
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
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
                { viewModel.signInWithBrowser(context, "apple") },
                variant = HiqeoButtonVariant.Inverse,
                enabled = !state.busy,
                leading = { BrandLogo(R.drawable.ic_brand_apple) },
            )
        }
        if (state.offerBrowser) {
            HiqeoButton(
                stringResource(R.string.account_sign_in_browser),
                { viewModel.signInWithBrowser(context, "google") },
                variant = HiqeoButtonVariant.Secondary,
                enabled = !state.busy,
            )
        }
    }
}

/** Logo brand asli (berwarna), bukan ikon tint. */
@Composable
private fun BrandLogo(@DrawableRes res: Int) {
    Image(painterResource(res), contentDescription = null, Modifier.size(20.dp))
}

private val AVATAR = 64.dp
