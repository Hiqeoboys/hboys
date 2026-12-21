package id.nama.hiqeo.feature.social.ui

import android.content.Context
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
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
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.navigation.toRoute
import dagger.hilt.android.lifecycle.HiltViewModel
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.R
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.media.compressAvatarWebp
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.dto.CommunityDto
import id.nama.hiqeo.core.network.dto.CommunityMemberDto
import id.nama.hiqeo.feature.social.data.CommunityRepository
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.Avatar
import id.nama.hiqeo.ui.components.HiqeoButton
import id.nama.hiqeo.ui.components.HiqeoButtonPair
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.HiqeoDialog
import id.nama.hiqeo.ui.components.HiqeoSheet
import id.nama.hiqeo.ui.components.MenuRow
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import id.nama.hiqeo.ui.components.SnackbarEffect
import id.nama.hiqeo.ui.components.TelemetrySurface
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.theme.HiqeoSpacing
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import java.io.IOException
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable

@Serializable
data class KomunitasInfo(val communityId: String)

data class CommunityInfoState(
    val community: CommunityDto? = null,
    val members: List<CommunityMemberDto> = emptyList(),
    val busy: Boolean = false,
    val message: String? = null,
    val gone: Boolean = false,
)

@HiltViewModel
class CommunityInfoViewModel @Inject constructor(
    savedState: SavedStateHandle,
    @param:ApplicationContext private val context: Context,
    private val repository: CommunityRepository,
    private val tokenStore: TokenStore,
) : ViewModel() {
    private val communityId = savedState.toRoute<KomunitasInfo>().communityId
    private val mutable = MutableStateFlow(CommunityInfoState(community = repository.cached(communityId)))
    val state: StateFlow<CommunityInfoState> = mutable.asStateFlow()

    val isOwner: Boolean get() = mutable.value.community?.let { it.myRole == "owner" || it.ownerId == tokenStore.current()?.user?.id } == true

    init {
        perform {
            mutable.update { it.copy(members = repository.members(communityId)) }
            null
        }
    }

    private fun perform(block: suspend () -> String?) {
        if (mutable.value.busy) return
        mutable.update { it.copy(busy = true, message = null) }
        viewModelScope.launch {
            val message = try {
                block()
            } catch (e: ApiException) {
                if (e.statusCode == 0) "Tidak ada koneksi internet." else e.message
            } catch (e: IOException) {
                e.message ?: "Foto tidak bisa diproses."
            }
            mutable.update { it.copy(busy = false, message = message, community = repository.cached(communityId) ?: it.community) }
        }
    }

    fun join() = perform {
        repository.join(communityId)
        mutable.update { it.copy(members = repository.members(communityId)) }
        null
    }

    fun leave() = perform {
        repository.leave(communityId)
        mutable.update { it.copy(gone = true) }
        null
    }

    fun save(name: String, description: String, avatar: Uri?) = perform {
        val current = mutable.value.community
        repository.update(
            communityId,
            name = name.takeIf { it.isNotBlank() && it.trim() != current?.name },
            description = description.takeIf { it.trim() != current?.description.orEmpty() },
            avatarWebp = avatar?.let { compressAvatarWebp(context, it) },
        )
        "Komunitas diperbarui."
    }

    fun delete() = perform {
        repository.delete(communityId)
        mutable.update { it.copy(gone = true) }
        null
    }
}

@Composable
fun CommunityInfoScreen(onBack: () -> Unit, onGone: () -> Unit, onOpenProfile: (String) -> Unit, viewModel: CommunityInfoViewModel = hiltViewModel()) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val colors = LocalHiqeoColors.current
    var editing by rememberSaveable { mutableStateOf(false) }
    var confirm by rememberSaveable { mutableStateOf<String?>(null) }
    LaunchedEffect(state.gone) { if (state.gone) onGone() }
    val community = state.community
    SnackbarEffect(state.message)
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar("Info komunitas", onBack)
        LazyColumn(
            Modifier.hiqeoContentWidth(),
            contentPadding = PaddingValues(start = 20.dp, end = 20.dp, bottom = HiqeoSpacing.xl),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
        ) {
            item(key = "head") {
                Column(Modifier.fillMaxWidth().padding(vertical = HiqeoSpacing.sm), horizontalAlignment = Alignment.CenterHorizontally) {
                    Avatar(community?.avatarUrl, community?.name ?: "Komunitas", 84.dp)
                    Spacer(Modifier.height(HiqeoSpacing.md))
                    Text(community?.name ?: "Komunitas", Modifier.semantics { heading() }, style = MaterialTheme.typography.titleLarge, textAlign = TextAlign.Center)
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(painterResource(R.drawable.ic_lucide_users), contentDescription = null, Modifier.size(15.dp), tint = colors.textSecondary)
                        Spacer(Modifier.width(6.dp))
                        Text("${community?.memberCount ?: state.members.size} anggota", style = MaterialTheme.typography.bodyMedium, color = colors.textSecondary)
                    }
                    community?.description?.takeIf { it.isNotBlank() }?.let {
                        Spacer(Modifier.height(HiqeoSpacing.sm))
                        Text(it, style = MaterialTheme.typography.bodyMedium, textAlign = TextAlign.Center)
                    }
                }
            }
            item(key = "actions") {
                when {
                    viewModel.isOwner -> HiqeoButtonPair("Hapus", { confirm = "delete" }, "Ubah", { editing = true })
                    community?.isMember == true -> HiqeoButton("Keluar dari komunitas", { confirm = "leave" }, variant = HiqeoButtonVariant.Secondary, enabled = !state.busy)
                    else -> HiqeoButton("Gabung", viewModel::join, loading = state.busy)
                }
            }
            item(key = "members") { Text("Anggota", Modifier.padding(top = HiqeoSpacing.sm).semantics { heading() }, style = MaterialTheme.typography.titleMedium) }
            itemsIndexed(state.members, key = { _, it -> it.userId }) { i, member ->
                if (i > 0) OpenCanvasDivider()
                Row(
                    Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(16.dp))
                        .clickable(onClickLabel = "Buka profil ${member.label}", role = Role.Button) { onOpenProfile(member.userId) }
                        .padding(vertical = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
                ) {
                    Avatar(member.avatarUrl, member.label, 44.dp, plusRim = member.hasPlusRim)
                    Column(Modifier.weight(1f)) {
                        Text(member.label, style = MaterialTheme.typography.titleSmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        member.username?.let { Text("@$it", style = MaterialTheme.typography.bodySmall, color = colors.textSecondary) }
                    }
                    if (member.role == "owner") {
                        Text(
                            "Pemilik",
                            Modifier.clip(CircleShape).background(colors.primary.copy(alpha = 0.12f)).padding(horizontal = 10.dp, vertical = 4.dp),
                            style = MaterialTheme.typography.labelSmall,
                            color = colors.primary,
                        )
                    }
                    Icon(painterResource(R.drawable.ic_lucide_chevron_right), contentDescription = null, Modifier.size(18.dp), tint = colors.textSecondary)
                }
            }
        }
    }
    if (editing && community != null) {
        EditCommunityDialog(community, onDismiss = { editing = false }) { name, description, avatar ->
            viewModel.save(name, description, avatar)
            editing = false
        }
    }
    confirm?.let { action ->
        HiqeoDialog(
            title = if (action == "delete") "Hapus komunitas?" else "Keluar dari komunitas?",
            message = if (action == "delete") "Komunitas dan seluruh pesannya dihapus permanen untuk semua anggota. Tindakan ini tidak bisa dibatalkan."
            else "Kamu berhenti menerima pesan dari komunitas ini.",
            confirmLabel = if (action == "delete") "Hapus" else "Keluar",
            onConfirm = {
                confirm = null
                if (action == "delete") viewModel.delete() else viewModel.leave()
            },
            onDismiss = { confirm = null },
            icon = if (action == "delete") R.drawable.ic_lucide_trash_2 else R.drawable.ic_lucide_users,
            confirmEnabled = !state.busy,
        )
    }
}

/** Ubah nama/deskripsi/foto komunitas lewat sheet; kolom menggulir sehingga tombol simpan tetap terlihat di atas keyboard. */
@Composable
private fun EditCommunityDialog(community: CommunityDto, onDismiss: () -> Unit, onSave: (String, String, Uri?) -> Unit) {
    var name by rememberSaveable { mutableStateOf(community.name) }
    var description by rememberSaveable { mutableStateOf(community.description.orEmpty()) }
    var avatar by rememberSaveable { mutableStateOf<Uri?>(null) }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri -> uri?.let { avatar = it } }
    HiqeoSheet("Ubah komunitas", onDismiss) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(start = 20.dp, end = 20.dp, top = HiqeoSpacing.md, bottom = HiqeoSpacing.lg),
            verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm),
        ) {
            OutlinedTextField(
                name,
                { name = it.take(80) },
                label = { Text("Nama") },
                singleLine = true,
                shape = RoundedCornerShape(16.dp),
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Words, imeAction = ImeAction.Next),
                modifier = Modifier.fillMaxWidth(),
            )
            OutlinedTextField(
                description,
                { description = it.take(400) },
                label = { Text("Deskripsi") },
                supportingText = { Text("${description.length}/400") },
                shape = RoundedCornerShape(16.dp),
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
                modifier = Modifier.fillMaxWidth(),
            )
            TelemetrySurface(Modifier.fillMaxWidth(), framed = true, padding = PaddingValues(6.dp), radius = 22.dp) {
                MenuRow(
                    R.drawable.ic_lucide_image_plus,
                    if (avatar == null) "Ganti foto" else "Foto baru dipilih",
                    { picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) },
                )
            }
            Spacer(Modifier.height(HiqeoSpacing.sm))
            HiqeoButton("Simpan", { onSave(name, description, avatar) }, enabled = name.isNotBlank())
        }
    }
}
