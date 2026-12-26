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
import androidx.compose.foundation.layout.PaddingValues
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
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
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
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
import id.nama.hiqeo.feature.social.ui.FriendSearch
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.Avatar
import id.nama.hiqeo.ui.components.GlassSheetPanel
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.HiqeoDialog
import id.nama.hiqeo.ui.components.HiqeoLoading
import id.nama.hiqeo.ui.components.HiqeoOutlinedField
import id.nama.hiqeo.ui.components.HiqeoPillButton
import id.nama.hiqeo.ui.components.HiqeoSearchField
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.OfficialBadge
import id.nama.hiqeo.ui.components.SegmentedSelector
import id.nama.hiqeo.ui.components.SheetHandle
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import id.nama.hiqeo.ui.theme.tabular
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
    /** Sinkronisasi pertama sudah selesai (berhasil atau tidak), jadi daftar kosong memang kosong. */
    val synced: Boolean = false,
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

    /** Null selama belum dibaca dari Room. */
    val contacts: StateFlow<List<EmergencyContactEntity>?> = tokenStore.session
        .map { it?.user?.id ?: LOCAL_EMERGENCY_CONTACT_OWNER }
        .distinctUntilChanged()
        .flatMapLatest { repository.watch(it) }
        .stateIn(viewModelScope, SharingStarted.Eagerly, null)

    val hiqeoContacts: StateFlow<List<LocalHiqeoEmergencyContactEntity>?> = tokenStore.session
        .map { it?.user?.id ?: LOCAL_EMERGENCY_CONTACT_OWNER }
        .distinctUntilChanged()
        .flatMapLatest { repository.watchHiqeo(it) }
        .stateIn(viewModelScope, SharingStarted.Eagerly, null)

    val accountQuery = MutableStateFlow("")

    /** Debounce 500 ms seperti Flutter; galat jaringan dibedakan dari "tidak ada akun yang cocok". */
    val accountResults: StateFlow<FriendSearch> = accountQuery
        .debounce(500)
        .distinctUntilChanged()
        .mapLatest { q ->
            FriendSearch(
                q,
                try {
                    directory.search(q)
                } catch (_: ApiException) {
                    null
                },
            )
        }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), FriendSearch("", emptyList()))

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
            mutable.value = mutable.value.copy(busy = false, message = message, notice = success.takeIf { message == null }, synced = true)
        }
    }

    fun notify(text: String) {
        mutable.value = mutable.value.copy(notice = text, message = null)
    }

    fun clearMessages() {
        mutable.value = mutable.value.copy(notice = null, message = null)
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
fun EmergencyContactsScreen(onBack: () -> Unit, onSignIn: () -> Unit, viewModel: EmergencyContactsViewModel = hiltViewModel()) {
    // safeDrawingPadding sudah memuat inset IME, jadi tombol simpan tetap terlihat saat keyboard terbuka.
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar("Kontak darurat", onBack)
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).hiqeoContentWidth().padding(start = 16.dp, top = 4.dp, end = 16.dp, bottom = 32.dp)) {
            EmergencyContactsBody(viewModel, onSignIn)
        }
    }
}

/**
 * Port `_EmergencyContactsSheetContent`, dipakai di dalam `GlassSheetHost`. [bottomInset] = ruang navbar bila sheet
 * tampil di layar tab (navbar tetap di atas sheet).
 */
@Composable
fun EmergencyContactsSheet(onSignIn: () -> Unit, bottomInset: Dp = 0.dp, viewModel: EmergencyContactsViewModel = hiltViewModel()) {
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
            EmergencyContactsBody(viewModel, onSignIn)
        }
    }
}

@Composable
private fun EmergencyContactsBody(viewModel: EmergencyContactsViewModel, onSignIn: () -> Unit) {
    val c = LocalHiqeoColors.current
    val loadedContacts by viewModel.contacts.collectAsStateWithLifecycle()
    val loadedHiqeo by viewModel.hiqeoContacts.collectAsStateWithLifecycle()
    val state by viewModel.state.collectAsStateWithLifecycle()
    val signedIn by viewModel.signedIn.collectAsStateWithLifecycle()
    var adding by rememberSaveable { mutableStateOf(false) }
    var confirmDelete by rememberSaveable { mutableStateOf<String?>(null) }
    val contacts = loadedContacts.orEmpty()
    val hiqeoContacts = loadedHiqeo.orEmpty()
    val empty = contacts.isEmpty() && hiqeoContacts.isEmpty()
    val used = contacts.size + hiqeoContacts.count { it.consentStatus != "revoked" }
    val canAddMore = used < MAX_EMERGENCY_CONTACTS
    val closeForm = {
        adding = false
        viewModel.accountQuery.value = ""
    }
    SnackbarEffect(state.message ?: state.notice, viewModel::clearMessages)

    Text("Nomor HP langsung aktif untuk SMS dan WhatsApp darurat. Akun Hiqeo aktif setelah disetujui.", style = hiqeoText(13.5), color = c.textSecondary)
    Spacer(Modifier.height(16.dp))
    if (state.incoming.isNotEmpty()) {
        SectionTitle("Permintaan kontak darurat (${state.incoming.size})")
        state.incoming.forEach { IncomingRequestCard(it, enabled = !state.busy, onRespond = viewModel::respond) }
        Spacer(Modifier.height(8.dp))
    }

    when {
        loadedContacts == null || loadedHiqeo == null || (empty && !state.synced) -> HiqeoLoading("Memuat kontak darurat…")
        empty -> if (!adding) {
            HiqeoStateView(
                R.drawable.ic_lucide_phone_call,
                "Belum ada kontak darurat",
                "Tambahkan keluarga atau pendamping, supaya SMS dan WhatsApp darurat langsung terisi saat SOS.",
            )
        }
        else -> {
            SectionTitle("Tersimpan ($used dari $MAX_EMERGENCY_CONTACTS)")
            TelemetrySurface(Modifier.fillMaxWidth(), framed = true, radius = 20.dp, padding = PaddingValues(start = 14.dp, top = 4.dp, end = 6.dp, bottom = 4.dp)) {
                contacts.forEach { ContactRow(it.name, IndonesianPhoneValidator.mask(it.phoneE164), "granted", enabled = !state.busy) { confirmDelete = it.id } }
                hiqeoContacts.forEach { ContactRow(it.displayName, "@${it.contactUsername}", it.consentStatus, enabled = !state.busy) { confirmDelete = it.id } }
            }
        }
    }
    if (!(empty && adding)) Spacer(Modifier.height(16.dp))
    if (adding && canAddMore) {
        AddContactForm(viewModel, signedIn, state.busy, onSignIn, closeForm)
    } else {
        HiqeoButton(
            if (canAddMore) "Tambah kontak darurat" else "Maksimal $MAX_EMERGENCY_CONTACTS kontak darurat",
            { adding = true },
            enabled = canAddMore,
            minHeight = 52.dp,
            leading = if (canAddMore) ({ Icon(painterResource(R.drawable.ic_lucide_user_plus), contentDescription = null, Modifier.size(18.dp)) }) else null,
        )
    }

    val doomedName = contacts.firstOrNull { it.id == confirmDelete }?.let { it.name to IndonesianPhoneValidator.mask(it.phoneE164) }
        ?: hiqeoContacts.firstOrNull { it.id == confirmDelete }?.let { it.displayName to "@${it.contactUsername}" }
    if (doomedName != null) {
        HiqeoDialog(
            title = "Hapus kontak darurat?",
            message = "${doomedName.first} (${doomedName.second}) tidak akan lagi menerima pesan saat kamu mengirim SOS.",
            confirmLabel = "Hapus",
            onConfirm = {
                contacts.firstOrNull { it.id == confirmDelete }?.let(viewModel::delete)
                hiqeoContacts.firstOrNull { it.id == confirmDelete }?.let(viewModel::deleteHiqeo)
                confirmDelete = null
            },
            onDismiss = { confirmDelete = null },
            dismissLabel = stringResource(R.string.cancel),
            icon = R.drawable.ic_lucide_trash_2,
            destructive = true,
        )
    }
}

@Composable
private fun SectionTitle(text: String) {
    Text(text, Modifier.semantics { heading() }, style = hiqeoText(13.0, FontWeight.Bold).tabular(), color = LocalHiqeoColors.current.textSecondary)
    Spacer(Modifier.height(8.dp))
}

/** Pemohon ingin menjadikan pengguna ini kontak daruratnya (teks Flutter terbalik: "ingin jadi kontak daruratmu"). */
@Composable
private fun IncomingRequestCard(request: IncomingContactRequest, enabled: Boolean, onRespond: (IncomingContactRequest, Boolean) -> Unit) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    TelemetrySurface(Modifier.padding(bottom = 8.dp).fillMaxWidth(), framed = true, radius = 18.dp, padding = PaddingValues(14.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            Avatar(null, request.label, 42.dp, fill = c.secondary)
            Column(Modifier.weight(1f)) {
                Text(request.label, style = hiqeoText(14.5, FontWeight.Bold), color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text("@${request.requesterUsername ?: "pendaki"} ingin menjadikanmu kontak darurat", style = hiqeoText(12.5, height = 1.4), color = c.textSecondary)
            }
        }
        Row(Modifier.fillMaxWidth().padding(top = 6.dp), Arrangement.spacedBy(8.dp, Alignment.End)) {
            HiqeoPillButton("Tolak", {
                haptic.performHapticFeedback(HapticFeedbackType.Reject)
                onRespond(request, false)
            }, enabled = enabled)
            HiqeoPillButton("Terima", { onRespond(request, true) }, variant = HiqeoButtonVariant.Primary, enabled = enabled)
        }
    }
}

/** Inisial, nama, nomor tersamar atau @username, pil status, dan tombol hapus 48 dp. */
@Composable
private fun ContactRow(name: String, detail: String, consent: String, enabled: Boolean, onDelete: () -> Unit) {
    val c = LocalHiqeoColors.current
    val haptic = LocalHapticFeedback.current
    Row(Modifier.heightIn(min = 60.dp), verticalAlignment = Alignment.CenterVertically) {
        Avatar(null, name, 40.dp, fill = c.secondary)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(name, style = hiqeoText(14.5, FontWeight.Bold), color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(detail, style = hiqeoText(12.5).tabular(), color = c.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        Spacer(Modifier.width(6.dp))
        val (label, ink, fill) = when (consent) {
            "granted" -> Triple("Aktif", c.successText, c.success.copy(alpha = 0.14f))
            "revoked" -> Triple("Ditolak", c.warningText, c.warning.copy(alpha = 0.12f))
            else -> Triple("Menunggu", c.textSecondary, c.hairline)
        }
        Text(label, Modifier.background(fill, CircleShape).padding(horizontal = 8.dp, vertical = 3.dp), style = hiqeoText(11.5, FontWeight.Bold), color = ink)
        Box(
            Modifier.size(48.dp).clip(CircleShape).clickable(enabled = enabled, role = Role.Button) {
                haptic.performHapticFeedback(HapticFeedbackType.ContextClick)
                onDelete()
            },
            contentAlignment = Alignment.Center,
        ) {
            Icon(painterResource(R.drawable.ic_material_delete_outline), "Hapus $name", Modifier.size(20.dp), tint = c.warningText)
        }
    }
}

/** Form tambah: nomor HP (manual atau dari kontak HP) atau pencarian akun Hiqeo. */
@Composable
private fun AddContactForm(viewModel: EmergencyContactsViewModel, signedIn: Boolean, busy: Boolean, onSignIn: () -> Unit, onClose: () -> Unit) {
    val c = LocalHiqeoColors.current
    val context = LocalContext.current
    var accountMode by rememberSaveable { mutableStateOf(false) }
    var name by rememberSaveable { mutableStateOf("") }
    var phone by rememberSaveable { mutableStateOf("") }
    // Galat baru muncul setelah mencoba menyimpan, bukan sejak digit pertama diketik.
    var submitted by rememberSaveable { mutableStateOf(false) }
    val phoneError = IndonesianPhoneValidator.validateError(phone)
    // URI kontak yang dipilih memberi izin baca sementara, jadi READ_CONTACTS tidak diperlukan.
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
        val picked = result.data?.data?.let { readPickedContact(context, it) } ?: return@rememberLauncherForActivityResult
        name = picked.first.take(NAME_MAX)
        phone = picked.second.take(PHONE_MAX)
        viewModel.notify("Kontak dipilih. Periksa lalu simpan.")
    }
    val save = {
        submitted = true
        if (!busy && name.isNotBlank() && phoneError == null) viewModel.add(name, phone, "whatsapp", onClose)
    }
    TelemetrySurface(Modifier.fillMaxWidth(), framed = true, radius = 22.dp, padding = PaddingValues(14.dp)) {
        SegmentedSelector(listOf(false, true), accountMode, { accountMode = it }, { if (it) "Akun Hiqeo" else "Nomor HP" })
        Spacer(Modifier.height(14.dp))
        if (accountMode) {
            AccountSearch(viewModel, signedIn, busy, onSignIn, onClose)
            return@TelemetrySurface
        }
        HiqeoButton(
            "Pilih dari kontak HP",
            {
                try {
                    picker.launch(Intent(Intent.ACTION_PICK, ContactsContract.CommonDataKinds.Phone.CONTENT_URI))
                } catch (_: ActivityNotFoundException) {
                    viewModel.notify("Pemilih kontak tidak tersedia di perangkat ini. Masukkan nomor secara manual.")
                }
            },
            variant = HiqeoButtonVariant.Secondary,
            enabled = !busy,
            minHeight = 48.dp,
            leading = { Icon(painterResource(R.drawable.ic_lucide_user), contentDescription = null, Modifier.size(18.dp)) },
        )
        Spacer(Modifier.height(20.dp))
        HiqeoOutlinedField(
            name,
            { name = it },
            "Nama kontak",
            NAME_MAX,
            capitalization = KeyboardCapitalization.Words,
            imeAction = ImeAction.Next,
            radius = 16.dp,
            fill = c.surface,
            error = "Isi nama kontak.".takeIf { submitted && name.isBlank() },
        )
        Spacer(Modifier.height(12.dp))
        HiqeoOutlinedField(
            phone,
            { phone = it },
            "Nomor HP (08… atau +62…)",
            PHONE_MAX,
            imeAction = ImeAction.Done,
            radius = 16.dp,
            fill = c.surface,
            error = phoneError.takeIf { submitted },
            keyboardType = KeyboardType.Phone,
            onDone = save,
        )
        Spacer(Modifier.height(14.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            HiqeoButton(stringResource(R.string.cancel), onClose, Modifier.weight(1f), HiqeoButtonVariant.Secondary, enabled = !busy, minHeight = 52.dp)
            HiqeoButton("Simpan", save, Modifier.weight(1f), loading = busy, minHeight = 52.dp)
        }
    }
}

@Composable
private fun AccountSearch(viewModel: EmergencyContactsViewModel, signedIn: Boolean, busy: Boolean, onSignIn: () -> Unit, onClose: () -> Unit) {
    val c = LocalHiqeoColors.current
    val query by viewModel.accountQuery.collectAsStateWithLifecycle()
    val results by viewModel.accountResults.collectAsStateWithLifecycle()
    if (signedIn) {
        HiqeoSearchField(query, { viewModel.accountQuery.value = it.take(21) }, "Cari @username akun Hiqeo")
        val users = results.users
        if (query.isNotBlank()) {
            val note = when {
                results.query != query -> "Mencari…"
                users == null -> "Pencarian belum berhasil. Periksa koneksi internetmu."
                users.isEmpty() -> "Tidak ada akun Hiqeo yang cocok."
                else -> null
            }
            if (note != null) {
                Text(note, Modifier.padding(vertical = 16.dp).semantics { liveRegion = LiveRegionMode.Polite }, style = hiqeoText(13.5), color = c.textSecondary)
            } else {
                users?.forEach { AccountRow(it, enabled = !busy) { viewModel.invite(it, onClose) } }
            }
        }
    } else {
        Text(
            "Masuk akun untuk mengundang pengguna Hiqeo sebagai kontak darurat. Nomor HP tetap bisa ditambahkan tanpa akun.",
            style = hiqeoText(13.5, height = 1.4),
            color = c.textSecondary,
        )
        Spacer(Modifier.height(14.dp))
        HiqeoButton("Masuk", onSignIn, minHeight = 52.dp, leading = { Icon(painterResource(R.drawable.ic_lucide_log_in), contentDescription = null, Modifier.size(18.dp)) })
    }
    Spacer(Modifier.height(10.dp))
    HiqeoButton(stringResource(R.string.cancel), onClose, variant = HiqeoButtonVariant.Secondary, enabled = !busy, minHeight = 52.dp)
}

@Composable
private fun AccountRow(user: UserSummaryDto, enabled: Boolean, onInvite: () -> Unit) {
    val c = LocalHiqeoColors.current
    Row(Modifier.fillMaxWidth().padding(vertical = 8.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Avatar(user.avatarUrl, user.label, 42.dp, plusRim = user.hasPlusRim, planId = user.plusPlanId)
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(user.label, Modifier.weight(1f, fill = false), style = hiqeoText(14.5, FontWeight.Bold), color = c.textPrimary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (user.isOfficial) OfficialBadge(Modifier.padding(start = 5.dp), 15.dp)
            }
            user.username?.takeIf { "@$it" != user.label }?.let { Text("@$it", style = hiqeoText(12.5), color = c.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis) }
        }
        HiqeoPillButton("Undang", onInvite, variant = HiqeoButtonVariant.Primary, enabled = enabled)
    }
}

private const val NAME_MAX = 60
private const val PHONE_MAX = 20

/** Nama dan nomor dari URI `ACTION_PICK`; null bila penyedia kontak tidak mengembalikan baris. */
private fun readPickedContact(context: Context, uri: Uri): Pair<String, String>? = try {
    val columns = arrayOf(ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME, ContactsContract.CommonDataKinds.Phone.NUMBER)
    context.contentResolver.query(uri, columns, null, null, null)?.use { row ->
        if (row.moveToFirst()) row.getString(0).orEmpty() to row.getString(1).orEmpty() else null
    }
} catch (_: SecurityException) {
    null
}
