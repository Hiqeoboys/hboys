package id.nama.hiqeo.feature.auth

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.error
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import id.nama.hiqeo.R
import id.nama.hiqeo.core.network.internetAvailability
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoDialog
import id.nama.hiqeo.ui.components.HiqeoOutlinedField
import id.nama.hiqeo.ui.components.HiqeoTextButton
import id.nama.hiqeo.ui.components.Piko
import id.nama.hiqeo.ui.components.PikoExpression
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.components.pressFeedback
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.emerald
import kotlinx.coroutines.delay

/** Prioritas ekspresi Piko di Lengkapi Profil. */
internal fun onboardingPiko(done: Boolean, saving: Boolean, pickingDate: Boolean, rejected: Boolean, typing: Boolean): PikoExpression = when {
    done -> PikoExpression.Heart
    saving -> PikoExpression.Load
    pickingDate -> PikoExpression.Shy
    rejected -> PikoExpression.Cross
    typing -> PikoExpression.Read
    else -> PikoExpression.Idle
}

/**
 * Port `AccountSetupPage`: Piko duduk di tepi kartu dan bereaksi pada isian. Akun tanpa username tidak bisa meninggalkan
 * layar ini diam-diam; Back menawarkan lanjut mengisi atau keluar ke mode tamu.
 */
@Composable
fun ProfileOnboardingScreen(state: AuthUiState, viewModel: AuthViewModel, onDone: () -> Unit, onBack: () -> Unit, checker: UsernameCheckViewModel = hiltViewModel()) {
    val c = LocalHiqeoColors.current
    val type = MaterialTheme.typography
    val context = LocalContext.current
    val haptic = LocalHapticFeedback.current
    val focus = LocalFocusManager.current
    val user = state.user
    var username by rememberSaveable { mutableStateOf(user?.username.orEmpty()) }
    var fullName by rememberSaveable { mutableStateOf(user?.fullName.orEmpty()) }
    var birthDate by rememberSaveable { mutableStateOf(user?.birthDate?.let(::parseDateOrNull)) }
    var submitted by rememberSaveable { mutableStateOf(false) }
    var done by rememberSaveable { mutableStateOf(false) }
    var pickingDate by rememberSaveable { mutableStateOf(false) }
    var confirmLeave by rememberSaveable { mutableStateOf(false) }
    var leaving by rememberSaveable { mutableStateOf(false) }
    var usernameFocused by remember { mutableStateOf(false) }
    var nameFocused by remember { mutableStateOf(false) }
    var rejected by remember { mutableStateOf(false) }
    var rejections by remember { mutableIntStateOf(0) }
    val usernameFocus = remember { FocusRequester() }
    val nameFocus = remember { FocusRequester() }
    val check by checker.check.collectAsStateWithLifecycle()
    val online by remember(context) { context.internetAvailability() }.collectAsStateWithLifecycle(true)

    fun reject() {
        rejected = true
        rejections++
        haptic.performHapticFeedback(HapticFeedbackType.Reject)
    }
    fun edited() {
        rejected = false
        if (state.error != null) viewModel.clearError()
    }

    LaunchedEffect(username) { checker.onInput(username) }
    LaunchedEffect(online) { if (online && check is UsernameCheck.Failed) checker.retry() }
    LaunchedEffect(check, state.error) { if (check is UsernameCheck.Taken || state.error != null) reject() }
    LaunchedEffect(done) {
        if (done) {
            delay(WELCOME_MS)
            onDone()
        }
    }
    LaunchedEffect(leaving, state.signedIn) { if (leaving && !state.signedIn) onBack() }
    BackHandler(enabled = state.needsOnboarding || state.busy || done) { if (!state.busy && !done) confirmLeave = true }

    val errors = onboardingErrors(username, fullName, birthDate, user?.email, check)
    val serverError = state.error
    val usernameRejected = serverError.takeIf { state.errorCode?.startsWith("USERNAME_") == true }
    fun submit() {
        submitted = true
        val date = birthDate
        if (errors.any || date == null) {
            reject()
            if (errors.username != null) usernameFocus.requestFocus() else if (errors.name != null) nameFocus.requestFocus() else focus.clearFocus()
            return
        }
        focus.clearFocus()
        viewModel.completeOnboarding(UsernamePolicy.validate(username, user?.email).normalized, fullName.trim(), date) { done = true }
    }

    BoxWithConstraints(Modifier.fillMaxSize().safeDrawingPadding(), contentAlignment = Alignment.TopCenter) {
        // Di tengah layar; tetap bergulir saat papan ketik terbuka, layar pendek, atau teks besar.
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).heightIn(min = maxHeight).padding(start = 20.dp, top = 16.dp, end = 20.dp, bottom = 28.dp),
            verticalArrangement = Arrangement.Center,
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Text(
                if (done) "Selamat datang, ${fullName.trim().substringBefore(' ')}!" else "Kenalan dulu",
                Modifier.semantics {
                    heading()
                    liveRegion = LiveRegionMode.Polite
                },
                style = type.headlineMedium.copy(fontWeight = FontWeight.ExtraBold),
                color = c.textPrimary,
                textAlign = TextAlign.Center,
            )
            Spacer(Modifier.height(6.dp))
            Text(
                if (done) "Akunmu siap dipakai menjelajah." else "Atur akun Hiqeo agar siap dipakai menjelajah.",
                style = type.bodyMedium,
                color = c.textSecondary,
                textAlign = TextAlign.Center,
            )
            Spacer(Modifier.height(16.dp))
            Box(Modifier.widthIn(max = 440.dp), contentAlignment = Alignment.TopCenter) {
                TelemetrySurface(Modifier.padding(top = 108.dp).fillMaxWidth(), framed = true, radius = 28.dp, padding = PaddingValues(start = 18.dp, top = 28.dp, end = 18.dp, bottom = 20.dp)) {
                    val feedback = usernameFeedback(check, submitted)
                    HiqeoOutlinedField(
                        username,
                        {
                            username = it
                            edited()
                        },
                        "Username",
                        UsernamePolicy.MAX_LENGTH,
                        Modifier.focusRequester(usernameFocus).onFocusChanged { usernameFocused = it.hasFocus },
                        enabled = !state.busy && !done,
                        capitalization = KeyboardCapitalization.None,
                        imeAction = ImeAction.Next,
                        radius = FIELD_RADIUS,
                        fill = c.surface,
                        error = usernameRejected ?: feedback.error,
                        note = feedback.note,
                        icon = R.drawable.ic_lucide_at_sign,
                        trailing = if (usernameRejected == null) usernameStatus(check, checker::retry) else null,
                        keyboardType = KeyboardType.Ascii,
                    )
                    Spacer(Modifier.height(14.dp))
                    HiqeoOutlinedField(
                        fullName,
                        {
                            fullName = it
                            edited()
                        },
                        "Nama lengkap",
                        maxLength = 40,
                        Modifier.focusRequester(nameFocus).onFocusChanged { nameFocused = it.hasFocus },
                        enabled = !state.busy && !done,
                        capitalization = KeyboardCapitalization.Words,
                        imeAction = ImeAction.Done,
                        radius = FIELD_RADIUS,
                        fill = c.surface,
                        error = errors.name.takeIf { submitted || fullName.isNotEmpty() },
                        icon = R.drawable.ic_lucide_user,
                        onDone = {
                            focus.clearFocus()
                            if (birthDate == null) pickingDate = true
                        },
                    )
                    Spacer(Modifier.height(14.dp))
                    BirthDateField(formatBirthDate(birthDate?.toString()), errors.birthDate.takeIf { submitted }, enabled = !state.busy && !done) {
                        focus.clearFocus()
                        pickingDate = true
                    }
                    if (serverError != null && usernameRejected == null) {
                        Spacer(Modifier.height(14.dp))
                        Text(serverError, Modifier.fillMaxWidth().semantics { liveRegion = LiveRegionMode.Polite }, style = type.bodySmall, color = c.warningText, textAlign = TextAlign.Center)
                    }
                    Spacer(Modifier.height(22.dp))
                    HiqeoButton(if (state.busy) "Menyimpan…" else "Mulai jelajah", ::submit, enabled = !done, loading = state.busy, minHeight = 54.dp)
                }
                Piko(
                    width = 170.dp,
                    height = 126.dp,
                    expression = onboardingPiko(done, state.busy, pickingDate, rejected, typing = usernameFocused || nameFocused),
                    // Mata menyusuri kolom mengikuti panjang ketikan.
                    gaze = Offset(-0.6f + ((if (nameFocused) fullName else username).length / 18f).coerceAtMost(1f) * 1.45f, 1f),
                    beat = rejections,
                )
            }
            if (state.needsOnboarding) {
                Spacer(Modifier.height(8.dp))
                HiqeoTextButton("Keluar dari akun", { confirmLeave = true }, enabled = !state.busy && !done, color = c.textSecondary)
            }
        }
    }

    if (pickingDate) {
        BirthDateDialog(birthDate, busy = false, onDismiss = { pickingDate = false }) {
            birthDate = it
            pickingDate = false
            edited()
        }
    }
    if (confirmLeave) {
        HiqeoDialog(
            title = "Username belum dibuat",
            message = "Chat, pertemanan, dan peringkat butuh username. Kalau keluar sekarang, kamu kembali ke mode tamu; riwayat dan kontak darurat di HP ini tetap ada.",
            confirmLabel = "Lanjut mengisi",
            onConfirm = { confirmLeave = false },
            onDismiss = { confirmLeave = false },
            dismissLabel = "Keluar dari akun",
            onSecondary = {
                confirmLeave = false
                leaving = true
                viewModel.signOut(context)
            },
            icon = R.drawable.ic_lucide_at_sign,
        )
    }
}

/** Tanda di ujung kolom username; null saat tidak ada yang perlu ditandai. */
private fun usernameStatus(check: UsernameCheck, onRetry: () -> Unit): (@Composable () -> Unit)? = when (check) {
    UsernameCheck.Checking -> {
        { CircularProgressIndicator(Modifier.size(16.dp), color = LocalHiqeoColors.current.textSecondary, strokeWidth = 2.dp) }
    }
    is UsernameCheck.Available -> {
        { Icon(painterResource(R.drawable.ic_lucide_circle_check), contentDescription = null, Modifier.size(18.dp), tint = LocalHiqeoColors.current.emerald) }
    }
    is UsernameCheck.Failed -> {
        {
            IconButton(onRetry) {
                Icon(painterResource(R.drawable.ic_lucide_refresh_cw), contentDescription = "Periksa ulang username", Modifier.size(18.dp), tint = LocalHiqeoColors.current.textPrimary)
            }
        }
    }
    else -> null
}

/** Kolom yang membuka kalender: tampilannya sama dengan isian lain, tetapi bagi TalkBack sebuah tombol. */
@Composable
private fun BirthDateField(value: String?, error: String?, enabled: Boolean, onClick: () -> Unit) {
    val interaction = remember { MutableInteractionSource() }
    Box(
        Modifier
            .pressFeedback(interaction)
            .clickable(interaction, indication = null, enabled = enabled, onClickLabel = "Pilih tanggal lahir", role = Role.Button, onClick = onClick)
            .semantics {
                contentDescription = "Tanggal lahir, ${value ?: "belum dipilih"}"
                if (error != null) error(error)
            },
    ) {
        HiqeoOutlinedField(
            value.orEmpty(),
            {},
            "Tanggal lahir",
            maxLength = Int.MAX_VALUE,
            Modifier.clearAndSetSemantics {},
            enabled = false,
            radius = FIELD_RADIUS,
            fill = LocalHiqeoColors.current.surface,
            error = error,
            note = "Tidak ditampilkan ke pendaki lain.",
            icon = R.drawable.ic_lucide_calendar,
            trailing = { Icon(painterResource(R.drawable.ic_lucide_chevron_down), contentDescription = null, Modifier.size(18.dp), tint = LocalHiqeoColors.current.textSecondary) },
        )
    }
}

private val FIELD_RADIUS = 16.dp

/** Cukup untuk satu lompatan Piko dan membaca sapaan. */
private const val WELCOME_MS = 900L
