package id.nama.hiqeo.feature.social.ui

import android.content.Context
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.navigation.toRoute
import dagger.hilt.android.lifecycle.HiltViewModel
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.media.compressAvatarWebp
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.dto.CommunityDto
import id.nama.hiqeo.core.network.dto.CommunityMemberDto
import id.nama.hiqeo.feature.social.data.CommunityRepository
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.Avatar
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
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        BackTopBar("Info komunitas", onBack)
        LazyColumn(contentPadding = PaddingValues(HiqeoSpacing.lg), verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.md)) {
            item {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md)) {
                    Avatar(community?.avatarUrl, community?.name ?: "Komunitas", 64.dp)
                    Column(Modifier.weight(1f)) {
                        Text(community?.name ?: "Komunitas", style = MaterialTheme.typography.titleLarge)
                        Text("${community?.memberCount ?: state.members.size} anggota", color = colors.textSecondary)
                    }
                }
                community?.description?.takeIf { it.isNotBlank() }?.let { Text(it, Modifier.fillMaxWidth()) }
                state.message?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = colors.textSecondary) }
            }
            item {
                Row(horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
                    when {
                        viewModel.isOwner -> {
                            OutlinedButton(onClick = { editing = true }, enabled = !state.busy) { Text("Ubah") }
                            OutlinedButton(onClick = { confirm = "delete" }, enabled = !state.busy) { Text("Hapus komunitas") }
                        }
                        community?.isMember == true -> OutlinedButton(onClick = { confirm = "leave" }, enabled = !state.busy) { Text("Keluar") }
                        else -> Button(onClick = viewModel::join, enabled = !state.busy) { Text("Gabung") }
                    }
                }
            }
            item { Text("Anggota", style = MaterialTheme.typography.titleMedium) }
            items(state.members, key = { it.userId }) { member ->
                Row(
                    Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(HiqeoSpacing.md),
                ) {
                    Avatar(member.avatarUrl, member.label, 40.dp, plusRim = member.hasPlusRim)
                    Column(Modifier.weight(1f)) {
                        Text(member.label)
                        member.username?.let { Text("@$it", style = MaterialTheme.typography.bodySmall, color = colors.textSecondary) }
                    }
                    if (member.role == "owner") Text("Pemilik", style = MaterialTheme.typography.labelSmall, color = colors.primary)
                    TextButton(onClick = { onOpenProfile(member.userId) }) { Text("Profil") }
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
        AlertDialog(
            onDismissRequest = { confirm = null },
            title = { Text(if (action == "delete") "Hapus komunitas?" else "Keluar dari komunitas?") },
            text = {
                Text(
                    if (action == "delete") "Komunitas dan seluruh pesannya dihapus permanen untuk semua anggota. Tindakan ini tidak bisa dibatalkan."
                    else "Kamu berhenti menerima pesan dari komunitas ini.",
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    confirm = null
                    if (action == "delete") viewModel.delete() else viewModel.leave()
                }) { Text(if (action == "delete") "Hapus" else "Keluar") }
            },
            dismissButton = { TextButton(onClick = { confirm = null }) { Text("Batal") } },
        )
    }
}

@Composable
private fun EditCommunityDialog(community: CommunityDto, onDismiss: () -> Unit, onSave: (String, String, Uri?) -> Unit) {
    var name by rememberSaveable { mutableStateOf(community.name) }
    var description by rememberSaveable { mutableStateOf(community.description.orEmpty()) }
    var avatar by rememberSaveable { mutableStateOf<Uri?>(null) }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri -> uri?.let { avatar = it } }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Ubah komunitas") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(HiqeoSpacing.sm)) {
                OutlinedTextField(name, { name = it.take(80) }, label = { Text("Nama") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                OutlinedTextField(description, { description = it.take(400) }, label = { Text("Deskripsi") }, modifier = Modifier.fillMaxWidth())
                OutlinedButton(onClick = { picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }) {
                    Text(if (avatar == null) "Ganti foto" else "Foto baru dipilih")
                }
            }
        },
        confirmButton = { TextButton(onClick = { onSave(name, description, avatar) }, enabled = name.isNotBlank()) { Text("Simpan") } },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Batal") } },
    )
}
