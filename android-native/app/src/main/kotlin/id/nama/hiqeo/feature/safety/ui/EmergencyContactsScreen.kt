package id.nama.hiqeo.feature.safety.ui

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.ContactsContract
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.ui.components.insetBorder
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
import id.nama.hiqeo.ui.components.GlassSheetPanel
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoDialog
import id.nama.hiqeo.ui.components.SheetHandle
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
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
    /** Galat aksi terakhir (warna peringatan). */
    val message: String? = null,
    /** Kabar sukses aksi terakhir. */
    val notice: String? = null,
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

    /** [block] mengembalikan pesan galat, atau null bila berhasil dan [success] boleh ditampilkan. */
    private fun perform(success: String? = null, block: suspend () -> String?) {
        if (mutable.value.busy) return
        mutable.value = mutable.value.copy(busy = true, message = null, notice = null)
        viewModelScope.launch {
            val message = try {
                block()
            } catch (e: ApiException) {
                if (e.statusCode == 0 || e.statusCode == 504) "Offline: daftar lokal dipakai dan disinkron nanti." else e.message
            }
            mutable.value = mutable.value.copy(busy = false, message = message, notice = success.takeIf { message == null })
        }
    }

    fun refresh() = perform {
        mutable.value = mutable.value.copy(incoming = repository.sync())
        null
    }

    fun add(name: String, phone: String, channel: String, onDone: () -> Unit) = perform("Kontak darurat langsung aktif untuk WhatsApp & SMS SOS.") {
        repository.add(name, phone, channel).also { if (it == null) onDone() }
    }

    fun delete(contact: EmergencyContactEntity) = perform("Kontak darurat dihapus.") { repository.delete(contact) }

    fun invite(user: UserSummaryDto, onDone: () -> Unit) = perform("Permintaan persetujuan dikirim ke @${user.username.orEmpty()} (menunggu).") {
        repository.addHiqeoAccount(user).also {
            if (it == null) {
                accountQuery.value = ""
                onDone()
            }
        }
    }

    fun deleteHiqeo(contact: LocalHiqeoEmergencyContactEntity) = perform("Kontak darurat dihapus.") { repository.deleteHiqeo(contact) }

    fun respond(request: IncomingContactRequest, accept: Boolean) = perform(if (accept) "Kamu sekarang kontak darurat ${request.label}." else null) {
        repository.respond(request.id, accept)
        mutable.value = mutable.value.copy(incoming = repository.sync())
        null
    }
}

/** Rute layar penuh (Profil, SOS, notifikasi): isi yang sama dengan [EmergencyContactsSheet]. */
@Composable
fun EmergencyContactsScreen(onBack: () -> Unit, viewModel: EmergencyContactsViewModel = hiltViewModel()) {
    // safeDrawingPadding sudah memuat inset IME, jadi tombol simpan tetap terlihat saat keyboard terbuka.
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar("Kontak darurat", onBack)
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).hiqeoContentWidth().padding(start = 20.dp, end = 20.dp, bottom = 32.dp)) {
            EmergencyContactsBody(viewModel)
        }
    }
}

/**
 * Port `_EmergencyContactsSheetContent`, dipakai di dalam `GlassSheetHost`. [bottomInset] = ruang navbar bila sheet
 * tampil di layar tab (navbar tetap di atas sheet).
 */
@Composable
fun EmergencyContactsSheet(bottomInset: Dp = 0.dp, viewModel: EmergencyContactsViewModel = hiltViewModel()) {
    GlassSheetPanel {
        Column(
            Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(start = 20.dp, top = 12.dp, end = 20.dp, bottom = 32.dp + bottomInset)
                .navigationBarsPadding(),
        ) {
            SheetHandle(Modifier.align(Alignment.CenterHorizontally))
            Spacer(Modifier.height(16.dp))
            Text("Kontak darurat", Modifier.semantics { heading() }, style = hiqeoText(20.0, FontWeight.Bold), color = LocalHiqeoColors.current.textPrimary)
            Spacer(Modifier.height(4.dp))
            EmergencyContactsBody(viewModel)
        }
    }
}

@Composable
private fun EmergencyContactsBody(viewModel: EmergencyContactsViewModel) {
    val c = LocalHiqeoColors.current
    val contacts by viewModel.contacts.collectAsStateWithLifecycle()
    val hiqeoContacts by viewModel.hiqeoContacts.collectAsStateWithLifecycle()
    val state by viewModel.state.collectAsStateWithLifecycle()
    val signedIn by viewModel.signedIn.collectAsStateWithLifecycle()
    var adding by rememberSaveable { mutableStateOf(false) }
    var confirmDelete by rememberSaveable { mutableStateOf<String?>(null) }
    var localNotice by remember { mutableStateOf<String?>(null) }
    val canAddMore = contacts.size + hiqeoContacts.count { it.consentStatus != "revoked" } < MAX_EMERGENCY_CONTACTS
    LaunchedEffect(state.notice, state.message) { if (state.notice != null || state.message != null) localNotice = null }

    Text("Nomor HP langsung aktif. Akun Hiqeo aktif setelah disetujui.", style = hiqeoText(13.5), color = c.textSecondary)
    Spacer(Modifier.height(16.dp))
    if (state.incoming.isNotEmpty()) {
        Text("Permintaan kontak darurat (${state.incoming.size})", style = hiqeoText(13.0, FontWeight.Bold), color = c.primary)
        Spacer(Modifier.height(8.dp))
        state.incoming.forEach { IncomingRequestCard(it, enabled = !state.busy, onRespond = viewModel::respond) }
        Spacer(Modifier.height(12.dp))
    }
    (localNotice ?: state.notice)?.let { StatusLine(it, c.primary) }
    state.message?.let { StatusLine(it, c.warningText) }

    if (contacts.isEmpty() && hiqeoContacts.isEmpty()) {
        if (!adding) Text("Belum ada kontak darurat.", Modifier.padding(vertical = 12.dp), style = hiqeoText(14.0), color = c.textSecondary)
    } else {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            contacts.forEach { ContactRow(it.name, IndonesianPhoneValidator.mask(it.phoneE164), "granted") { confirmDelete = it.id } }
            hiqeoContacts.forEach { ContactRow(it.displayName, "@${it.contactUsername}", it.consentStatus) { confirmDelete = it.id } }
        }
        Spacer(Modifier.height(16.dp))
    }
    if (adding && canAddMore) {
        AddContactForm(viewModel, signedIn, state.busy, onNotice = { localNotice = it }, onClose = { adding = false })
        Spacer(Modifier.height(16.dp))
    }
    Text(
        "Kontak nomor HP langsung aktif untuk WhatsApp & SMS darurat saat SOS. Akun Hiqeo menerima permintaan persetujuan lewat notifikasi.",
        style = hiqeoText(12.5, height = 1.4),
        color = c.textSecondary,
    )
    Spacer(Modifier.height(16.dp))
    if (!adding || !canAddMore) {
        HiqeoButton(
            if (canAddMore) "Tambah kontak darurat" else "Maksimal $MAX_EMERGENCY_CONTACTS kontak darurat",
            {
                adding = true
                localNotice = null
            },
            enabled = canAddMore,
            minHeight = 52.dp,
        )
    }

    val doomedName = contacts.firstOrNull { it.id == confirmDelete }?.let { it.name to IndonesianPhoneValidator.mask(it.phoneE164) }
        ?: hiqeoContacts.firstOrNull { it.id == confirmDelete }?.let { it.displayName to "@${it.contactUsername}" }
    if (doomedName != null) {
        HiqeoDialog(
            title = "Hapus kontak darurat?",
            message = "Hapus ${doomedName.first} (${doomedName.second}) dari daftar kontak darurat di HP ini?",
            confirmLabel = "Hapus",
            onConfirm = {
                contacts.firstOrNull { it.id == confirmDelete }?.let(viewModel::delete)
                hiqeoContacts.firstOrNull { it.id == confirmDelete }?.let(viewModel::deleteHiqeo)
                confirmDelete = null
            },
            onDismiss = { confirmDelete = null },
            dismissLabel = stringResource(R.string.cancel),
        )
    }
}

@Composable
private fun StatusLine(text: String, color: Color) {
    Text(text, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, style = hiqeoText(12.5, FontWeight.Bold), color = color)
    Spacer(Modifier.height(10.dp))
}

@Composable
private fun IncomingRequestCard(request: IncomingContactRequest, enabled: Boolean, onRespond: (IncomingContactRequest, Boolean) -> Unit) {
    val c = LocalHiqeoColors.current
    val shape = RoundedCornerShape(16.dp)
    Column(Modifier.padding(bottom = 8.dp).fillMaxWidth().background(c.surface, shape).insetBorder(1.dp, c.hairline, shape).padding(12.dp)) {
        Text(request.label, style = hiqeoText(14.0, FontWeight.Bold), color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Spacer(Modifier.height(2.dp))
        Text("@${request.requesterUsername ?: "pendaki"} ingin jadi kontak daruratmu", style = hiqeoText(12.0), color = c.textSecondary)
        Spacer(Modifier.height(8.dp))
        Row(Modifier.align(Alignment.End), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            TextButton({ onRespond(request, false) }, enabled = enabled, colors = ButtonDefaults.textButtonColors(contentColor = c.textPrimary)) { Text("Tolak") }
            Button({ onRespond(request, true) }, enabled = enabled) { Text("Terima") }
        }
    }
}

/** Port `_ContactRowItem`: inisial, nama, nomor tersamar atau @username, pil status, dan tombol hapus 44 dp. */
@Composable
private fun ContactRow(name: String, detail: String, consent: String, onDelete: () -> Unit) {
    val c = LocalHiqeoColors.current
    Row(verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(38.dp).background(c.secondary, CircleShape), contentAlignment = Alignment.Center) {
            Text(name.trim().take(1).uppercase().ifEmpty { "?" }, style = hiqeoText(15.0, FontWeight.Bold), color = c.textPrimary)
        }
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(name, style = hiqeoText(14.5, FontWeight.Bold), color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Spacer(Modifier.height(2.dp))
            Text(detail, style = hiqeoText(12.5), color = c.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        Spacer(Modifier.width(6.dp))
        Text(
            when (consent) {
                "granted" -> "Aktif"
                "revoked" -> "Ditolak"
                else -> "Menunggu"
            },
            Modifier.background(c.hairline, CircleShape).padding(horizontal = 8.dp, vertical = 3.dp),
            style = hiqeoText(11.0, FontWeight.Bold),
            color = if (consent == "granted") c.textPrimary else c.textSecondary,
        )
        Spacer(Modifier.width(8.dp))
        Box(Modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button, onClick = onDelete), contentAlignment = Alignment.Center) {
            Box(Modifier.size(40.dp).background(c.warning.copy(alpha = 0.12f), CircleShape), contentAlignment = Alignment.Center) {
                Icon(painterResource(R.drawable.ic_material_delete_outline), "Hapus $name", Modifier.size(20.dp), tint = c.warningText)
            }
        }
    }
}

/** Form tambah: nomor HP (manual atau dari kontak HP) atau pencarian akun Hiqeo. Komponen stok M3 seperti di Flutter. */
@Composable
private fun AddContactForm(viewModel: EmergencyContactsViewModel, signedIn: Boolean, busy: Boolean, onNotice: (String) -> Unit, onClose: () -> Unit) {
    val c = LocalHiqeoColors.current
    val context = LocalContext.current
    val shape = RoundedCornerShape(20.dp)
    var accountMode by rememberSaveable { mutableStateOf(false) }
    var name by rememberSaveable { mutableStateOf("") }
    var phone by rememberSaveable { mutableStateOf("") }
    val phoneError = phone.takeIf { it.isNotBlank() }?.let(IndonesianPhoneValidator::validateError)
    // URI kontak yang dipilih memberi izin baca sementara, jadi READ_CONTACTS tidak diperlukan.
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
        val picked = result.data?.data?.let { readPickedContact(context, it) } ?: return@rememberLauncherForActivityResult
        name = picked.first.take(60)
        phone = picked.second.take(20)
        onNotice("Kontak dipilih. Periksa lalu simpan.")
    }
    Column(Modifier.fillMaxWidth().background(c.surface, shape).insetBorder(1.dp, c.hairline, shape).padding(14.dp)) {
        Row(Modifier.selectableGroup(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            ModeChip("Nomor HP", !accountMode, Modifier.weight(1f)) { accountMode = false }
            ModeChip("Akun Hiqeo", accountMode, Modifier.weight(1f)) { accountMode = true }
        }
        Spacer(Modifier.height(12.dp))
        if (accountMode) {
            AccountSearch(viewModel, signedIn, busy, onClose)
            return@Column
        }
        OutlinedButton(
            {
                try {
                    picker.launch(Intent(Intent.ACTION_PICK, ContactsContract.CommonDataKinds.Phone.CONTENT_URI))
                } catch (_: ActivityNotFoundException) {
                    onNotice("Pemilih kontak tidak tersedia di perangkat ini. Masukkan nomor secara manual.")
                }
            },
            Modifier.fillMaxWidth(),
            enabled = !busy,
        ) {
            Icon(painterResource(R.drawable.ic_lucide_user), null, Modifier.size(18.dp), tint = c.primary)
            Spacer(Modifier.width(8.dp))
            Text("Pilih dari kontak HP", color = c.primary)
        }
        Spacer(Modifier.height(12.dp))
        OutlinedTextField(
            name,
            { name = it.take(60) },
            Modifier.fillMaxWidth(),
            label = { Text("Nama kontak") },
            placeholder = { Text("Contoh: Ibu atau Pendamping") },
            singleLine = true,
            keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Words, imeAction = ImeAction.Next),
        )
        Spacer(Modifier.height(10.dp))
        OutlinedTextField(
            phone,
            { phone = it.take(20) },
            Modifier.fillMaxWidth(),
            label = { Text("Nomor telepon Indonesia") },
            placeholder = { Text("081234567890 atau +6281234567890") },
            isError = phoneError != null,
            supportingText = phoneError?.let { { Text(it) } },
            singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone, imeAction = ImeAction.Done),
        )
        Spacer(Modifier.height(12.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedButton(onClose, Modifier.weight(1f), enabled = !busy) { Text(stringResource(R.string.cancel)) }
            Button({ viewModel.add(name, phone, "whatsapp", onClose) }, Modifier.weight(1f), enabled = !busy && name.isNotBlank() && phone.isNotBlank() && phoneError == null) {
                Text(if (busy) "Menyimpan…" else "Simpan kontak")
            }
        }
    }
}

@Composable
private fun ModeChip(label: String, selected: Boolean, modifier: Modifier, onClick: () -> Unit) {
    FilterChip(
        selected,
        onClick,
        { Text(label, Modifier.fillMaxWidth(), textAlign = TextAlign.Center) },
        modifier,
        leadingIcon = if (selected) ({ Icon(painterResource(R.drawable.ic_lucide_check), null, Modifier.size(18.dp)) }) else null,
    )
}

@Composable
private fun AccountSearch(viewModel: EmergencyContactsViewModel, signedIn: Boolean, busy: Boolean, onClose: () -> Unit) {
    val c = LocalHiqeoColors.current
    val query by viewModel.accountQuery.collectAsStateWithLifecycle()
    val results by viewModel.accountResults.collectAsStateWithLifecycle()
    OutlinedTextField(
        query,
        { viewModel.accountQuery.value = it.take(21) },
        Modifier.fillMaxWidth(),
        enabled = signedIn,
        label = { Text("Cari @username akun Hiqeo") },
        placeholder = { Text("Contoh: @rani") },
        leadingIcon = { Icon(painterResource(R.drawable.ic_lucide_search), null, Modifier.size(20.dp)) },
        supportingText = if (signedIn) null else ({ Text("Masuk akun untuk mengundang akun Hiqeo.") }),
        singleLine = true,
    )
    Spacer(Modifier.height(10.dp))
    if (query.isNotBlank()) {
        results.forEach { user ->
            Row(Modifier.heightIn(min = 56.dp), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(user.label, style = hiqeoText(13.0), color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text("@${user.username.orEmpty()}", style = hiqeoText(12.0), color = c.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                Spacer(Modifier.width(8.dp))
                Button({ viewModel.invite(user, onClose) }, enabled = !busy) { Text("Minta") }
            }
        }
        if (results.isEmpty()) Text("Tidak ada akun Hiqeo yang cocok.", style = hiqeoText(12.5), color = c.textSecondary)
    }
    Spacer(Modifier.height(8.dp))
    OutlinedButton(onClose, Modifier.fillMaxWidth(), enabled = !busy) { Text(stringResource(R.string.cancel)) }
}

/** Nama dan nomor dari URI `ACTION_PICK`; null bila penyedia kontak tidak mengembalikan baris. */
private fun readPickedContact(context: Context, uri: Uri): Pair<String, String>? = try {
    val columns = arrayOf(ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME, ContactsContract.CommonDataKinds.Phone.NUMBER)
    context.contentResolver.query(uri, columns, null, null, null)?.use { row ->
        if (row.moveToFirst()) row.getString(0).orEmpty() to row.getString(1).orEmpty() else null
    }
} catch (_: SecurityException) {
    null
}
