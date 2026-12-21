package id.nama.hiqeo.feature.safety.ui

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.R
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.dto.UserSummaryDto
import id.nama.hiqeo.core.realtime.RealtimeClient
import id.nama.hiqeo.core.realtime.RealtimeEvent
import id.nama.hiqeo.data.db.EmergencyContactEntity
import id.nama.hiqeo.data.db.LocalHiqeoEmergencyContactEntity
import id.nama.hiqeo.feature.profile.data.UserDirectory
import id.nama.hiqeo.feature.safety.data.EmergencyContactRepository
import id.nama.hiqeo.feature.safety.data.IncomingContactRequest
import id.nama.hiqeo.feature.safety.domain.IndonesianPhoneValidator
import id.nama.hiqeo.feature.safety.domain.LOCAL_EMERGENCY_CONTACT_OWNER
import id.nama.hiqeo.feature.safety.domain.MAX_EMERGENCY_CONTACTS
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoButtonPair
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.HiqeoChip
import id.nama.hiqeo.ui.components.HiqeoDialog
import id.nama.hiqeo.ui.components.HiqeoIconButton
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import javax.inject.Inject
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.FlowPreview
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.debounce
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.mapLatest
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

data class ContactsUiState(
    val incoming: List<IncomingContactRequest> = emptyList(),
    val busy: Boolean = false,
    val message: String? = null,
)

@OptIn(ExperimentalCoroutinesApi::class, FlowPreview::class)
@HiltViewModel
class EmergencyContactsViewModel @Inject constructor(
    private val repository: EmergencyContactRepository,
    private val tokenStore: TokenStore,
    private val directory: UserDirectory,
    realtime: RealtimeClient,
) : ViewModel() {
    val signedIn: StateFlow<Boolean> = tokenStore.session.map { it != null }.stateIn(viewModelScope, SharingStarted.Eagerly, false)

    val contacts: StateFlow<List<EmergencyContactEntity>> = tokenStore.session
        .map { it?.user?.id ?: LOCAL_EMERGENCY_CONTACT_OWNER }
        .distinctUntilChanged()
        .flatMapLatest { repository.watch(it) }
        .stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())

    val hiqeoContacts: StateFlow<List<LocalHiqeoEmergencyContactEntity>> = tokenStore.session
        .map { it?.user?.id ?: LOCAL_EMERGENCY_CONTACT_OWNER }
        .distinctUntilChanged()
        .flatMapLatest { repository.watchHiqeo(it) }
        .stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())

    val accountQuery = MutableStateFlow("")

    /** Debounce 500 ms seperti Flutter; galat jaringan berarti daftar kosong, bukan crash. */
    val accountResults: StateFlow<List<UserSummaryDto>> = accountQuery
        .debounce(500)
        .distinctUntilChanged()
        .mapLatest { q -> runCatching { directory.search(q) }.getOrDefault(emptyList()) }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), emptyList())

    private val mutable = MutableStateFlow(ContactsUiState())
    val state: StateFlow<ContactsUiState> = mutable.asStateFlow()

    init {
        refresh()
        // Event WS `emergency_contact`: status undangan akun Hiqeo berubah di HP lain.
        viewModelScope.launch { realtime.events.filter { it is RealtimeEvent.EmergencyContact }.collect { refresh() } }
    }

    private fun perform(block: suspend () -> String?) {
        if (mutable.value.busy) return
        mutable.value = mutable.value.copy(busy = true, message = null)
        viewModelScope.launch {
            val message = try {
                block()
            } catch (e: ApiException) {
                if (e.statusCode == 0 || e.statusCode == 504) "Offline: daftar lokal dipakai dan disinkron nanti." else e.message
            }
            mutable.value = mutable.value.copy(busy = false, message = message)
        }
    }

    fun refresh() = perform {
        mutable.value = mutable.value.copy(incoming = repository.sync())
        null
    }

    fun add(name: String, phone: String, channel: String, onDone: () -> Unit) = perform {
        repository.add(name, phone, channel).also { if (it == null) onDone() }
    }

    fun delete(contact: EmergencyContactEntity) = perform { repository.delete(contact) }

    fun invite(user: UserSummaryDto) = perform {
        repository.addHiqeoAccount(user).also { if (it == null) accountQuery.value = "" }
    }

    fun deleteHiqeo(contact: LocalHiqeoEmergencyContactEntity) = perform { repository.deleteHiqeo(contact) }

    fun respond(request: IncomingContactRequest, accept: Boolean) = perform {
        repository.respond(request.id, accept)
        mutable.value = mutable.value.copy(incoming = repository.sync())
        if (accept) "Kamu sekarang kontak darurat ${request.label}." else null
    }
}

@Composable
fun EmergencyContactsScreen(onBack: () -> Unit, viewModel: EmergencyContactsViewModel = hiltViewModel()) {
    val contacts by viewModel.contacts.collectAsStateWithLifecycle()
    val state by viewModel.state.collectAsStateWithLifecycle()
    val signedIn by viewModel.signedIn.collectAsStateWithLifecycle()
    val hiqeoContacts by viewModel.hiqeoContacts.collectAsStateWithLifecycle()
    var confirmDelete by rememberSaveable { mutableStateOf<String?>(null) }
    val activeCount = contacts.size + hiqeoContacts.count { it.consentStatus != "revoked" }

    SnackbarEffect(state.message)
    // safeDrawingPadding sudah memuat inset IME, jadi tombol simpan tetap terlihat saat keyboard terbuka.
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar("Kontak Darurat", onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).hiqeoContentWidth().padding(start = 20.dp, end = 20.dp, bottom = HiqeoSpacing.xl),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
        ) {
            InfoCard(
                if (signedIn) "Kontak telepon menerima SMS/WhatsApp darurat berisi koordinat saat kamu mengirim SOS."
                else "Mode tamu: kontak hanya tersimpan di HP ini. Masuk akun agar tersinkron.",
            )
            contacts.forEach { c ->
                TelemetrySurface(Modifier.fillMaxWidth(), framed = true, radius = 20.dp, padding = PaddingValues(start = 14.dp, end = 4.dp, top = 8.dp, bottom = 8.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        ContactIcon(R.drawable.ic_lucide_phone)
                        Column(Modifier.weight(1f)) {
                            Text(c.name, style = MaterialTheme.typography.titleMedium)
                            Text(
                                "${IndonesianPhoneValidator.mask(c.phoneE164)} · ${if (c.channel == "sms") "SMS" else "WhatsApp"}" +
                                    if (c.id.startsWith(EmergencyContactRepository.LOCAL_PREFIX) && signedIn) " · belum tersinkron" else "",
                                style = MaterialTheme.typography.bodySmall,
                                color = LocalHiqeoColors.current.textSecondary,
                            )
                        }
                        if (!state.busy) HiqeoIconButton(R.drawable.ic_lucide_trash_2, "Hapus ${c.name}", { confirmDelete = c.id })
                    }
                }
            }
            hiqeoContacts.forEach { c ->
                TelemetrySurface(Modifier.fillMaxWidth(), framed = true, radius = 20.dp, padding = PaddingValues(start = 14.dp, end = 4.dp, top = 8.dp, bottom = 8.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        ContactIcon(R.drawable.ic_lucide_user)
                        Column(Modifier.weight(1f)) {
                            Text(c.displayName, style = MaterialTheme.typography.titleMedium)
                            Text(
                                "@${c.contactUsername} · " + when (c.consentStatus) {
                                    "granted" -> "Akun Hiqeo, menerima push SOS"
                                    "revoked" -> "Undangan ditolak"
                                    else -> "Menunggu persetujuan"
                                },
                                style = MaterialTheme.typography.bodySmall,
                                color = LocalHiqeoColors.current.textSecondary,
                            )
                        }
                        if (!state.busy) HiqeoIconButton(R.drawable.ic_lucide_trash_2, "Hapus ${c.displayName}", { confirmDelete = c.id })
                    }
                }
            }
            if (activeCount < MAX_EMERGENCY_CONTACTS) {
                AddContactForm(busy = state.busy, onAdd = viewModel::add)
                if (signedIn) InviteAccountForm(viewModel, busy = state.busy)
            } else {
                InfoCard("Maksimal $MAX_EMERGENCY_CONTACTS kontak darurat.")
            }
            if (signedIn) {
                Text("Permintaan masuk", Modifier.padding(top = HiqeoSpacing.sm).semantics { heading() }, style = MaterialTheme.typography.titleMedium)
                if (state.incoming.isEmpty()) InfoCard("Tidak ada permintaan menjadi kontak darurat.")
                state.incoming.forEach { req ->
                    TelemetrySurface(Modifier.fillMaxWidth(), framed = true, radius = 20.dp) {
                        Text("${req.label} ingin menjadikanmu kontak darurat.", style = MaterialTheme.typography.bodyMedium)
                        Spacer(Modifier.height(HiqeoSpacing.md))
                        HiqeoButtonPair("Tolak", { viewModel.respond(req, false) }, "Terima", { viewModel.respond(req, true) })
                    }
                }
                HiqeoButton(
                    "Muat ulang",
                    viewModel::refresh,
                    variant = HiqeoButtonVariant.Secondary,
                    loading = state.busy,
                    leading = { Icon(painterResource(R.drawable.ic_lucide_refresh_cw), contentDescription = null, Modifier.size(18.dp)) },
                )
            }
        }
    }

    contacts.firstOrNull { it.id == confirmDelete }?.let { contact ->
        HiqeoDialog(
            title = "Hapus ${contact.name}?",
            message = "Kontak ini tidak lagi menerima pesan SOS darurat.",
            confirmLabel = "Hapus",
            onConfirm = {
                confirmDelete = null
                viewModel.delete(contact)
            },
            onDismiss = { confirmDelete = null },
            dismissLabel = stringResource(R.string.cancel),
            icon = R.drawable.ic_lucide_trash_2,
        )
    }
    hiqeoContacts.firstOrNull { it.id == confirmDelete }?.let { contact ->
        HiqeoDialog(
            title = "Hapus ${contact.displayName}?",
            message = "Akun ini tidak lagi menerima push SOS darimu.",
            confirmLabel = "Hapus",
            onConfirm = {
                confirmDelete = null
                viewModel.deleteHiqeo(contact)
            },
            onDismiss = { confirmDelete = null },
            dismissLabel = stringResource(R.string.cancel),
            icon = R.drawable.ic_lucide_trash_2,
        )
    }
}

@Composable
private fun InviteAccountForm(viewModel: EmergencyContactsViewModel, busy: Boolean) {
    val query by viewModel.accountQuery.collectAsStateWithLifecycle()
    val results by viewModel.accountResults.collectAsStateWithLifecycle()
    TelemetrySurface(Modifier.fillMaxWidth(), framed = true, radius = 22.dp) {
        Column(verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
            Text("Undang akun Hiqeo", Modifier.semantics { heading() }, style = MaterialTheme.typography.titleMedium)
            Text(
                "Akun yang menerima undangan mendapat push saat kamu mengirim SOS.",
                style = MaterialTheme.typography.bodySmall,
                color = LocalHiqeoColors.current.textSecondary,
            )
            OutlinedTextField(
                query,
                { viewModel.accountQuery.value = it.take(33) },
                label = { Text("Cari username") },
                placeholder = { Text("@username") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth(),
            )
            if (query.isNotBlank()) {
                results.forEach { user ->
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text(user.label, style = MaterialTheme.typography.bodyMedium)
                            Text("@${user.username.orEmpty()}", style = MaterialTheme.typography.bodySmall, color = LocalHiqeoColors.current.textSecondary)
                        }
                        if (!busy) HiqeoChip("Undang", selected = false, onClick = { viewModel.invite(user) })
                    }
                }
            }
        }
    }
}

@Composable
private fun AddContactForm(busy: Boolean, onAdd: (String, String, String, () -> Unit) -> Unit) {
    var name by rememberSaveable { mutableStateOf("") }
    var phone by rememberSaveable { mutableStateOf("") }
    var channel by rememberSaveable { mutableStateOf("whatsapp") }
    val phoneError = phone.takeIf { it.isNotBlank() }?.let(IndonesianPhoneValidator::validateError)
    TelemetrySurface(Modifier.fillMaxWidth(), framed = true, radius = 22.dp) {
        Column(verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
            Text("Tambah kontak", Modifier.semantics { heading() }, style = MaterialTheme.typography.titleMedium)
            OutlinedTextField(name, { name = it.take(80) }, label = { Text("Nama") }, singleLine = true, modifier = Modifier.fillMaxWidth())
            OutlinedTextField(
                phone,
                { phone = it },
                label = { Text("Nomor telepon") },
                placeholder = { Text("08123456789") },
                isError = phoneError != null,
                supportingText = phoneError?.let { { Text(it) } },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone),
                modifier = Modifier.fillMaxWidth(),
            )
            Text("Kirim lewat", style = MaterialTheme.typography.labelMedium, color = LocalHiqeoColors.current.textSecondary)
            Row(Modifier.selectableGroup(), horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
                HiqeoChip("WhatsApp", channel == "whatsapp", { channel = "whatsapp" })
                HiqeoChip("SMS", channel == "sms", { channel = "sms" })
            }
            HiqeoButton(
                "Simpan kontak",
                {
                    onAdd(name, phone, channel) {
                        name = ""
                        phone = ""
                    }
                },
                enabled = name.isNotBlank() && phone.isNotBlank() && phoneError == null,
                loading = busy,
            )
        }
    }
}

@Composable
private fun ContactIcon(@DrawableRes icon: Int) {
    val colors = LocalHiqeoColors.current
    Box(Modifier.padding(end = 12.dp).size(40.dp).background(colors.secondary, RoundedCornerShape(12.dp)), contentAlignment = Alignment.Center) {
        Icon(painterResource(icon), contentDescription = null, Modifier.size(20.dp), tint = colors.textPrimary)
    }
}
