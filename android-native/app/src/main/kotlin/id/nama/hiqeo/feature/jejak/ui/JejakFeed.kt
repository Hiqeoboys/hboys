package id.nama.hiqeo.feature.jejak.ui

import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import id.nama.hiqeo.R
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.feature.history.ui.historyTitle
import id.nama.hiqeo.feature.jejak.data.JejakRepository
import id.nama.hiqeo.feature.plus.ui.formatPlusDate
import id.nama.hiqeo.feature.social.data.BlockRepository
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.MenuRow
import id.nama.hiqeo.ui.components.OpenCanvasDivider
import javax.inject.Inject
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

/** Linimasa di tab Sosial. */
@OptIn(ExperimentalCoroutinesApi::class)
@HiltViewModel
class JejakFeedViewModel @Inject constructor(tokenStore: TokenStore, repository: JejakRepository, blocks: BlockRepository, tracking: TrackingRepository) : ViewModel() {
    val userId: StateFlow<String?> = tokenStore.session.map { it?.user?.id }.stateIn(viewModelScope, SharingStarted.Eagerly, tokenStore.current()?.user?.id)
    val jejak = JejakList(viewModelScope, repository, blocks) { repository.feed(it) }

    /** Sesi terakhir yang boleh dibagikan. Sesi disaring menurut akun aktif, jadi dibaca ulang saat akun berganti. */
    val latest: StateFlow<TrackingSession?> = userId.flatMapLatest { tracking.watchSessions() }
        .map { sessions -> sessions.filter(::isShareableToJejak).maxByOrNull { it.startedAtUtc } }
        .flowOn(Dispatchers.Default)
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), null)

    init {
        viewModelScope.launch { userId.drop(1).distinctUntilChanged().collect { jejak.reset(signedIn = it != null) } }
    }
}

/** [onShare] menerima id sesi yang ditawarkan, atau null bila belum ada sesi. */
fun LazyListScope.jejakFeedItems(
    state: JejakListState,
    list: JejakList,
    latest: TrackingSession?,
    myId: String?,
    prompts: JejakPrompts,
    links: JejakLinks,
    onSignIn: () -> Unit,
    onShare: (String?) -> Unit,
) {
    if (myId == null) {
        item(key = "jejak_guest") {
            HiqeoStateView(R.drawable.ic_lucide_footprints, "Lihat Jejak pendaki lain", "Masuk akun untuk melihat, menyukai, dan membagikan Jejak.", actionLabel = "Masuk", onAction = onSignIn)
        }
        return
    }
    // Saat linimasanya kosong, tombol di keadaan kosong sudah menjadi pintu yang sama.
    if (state.posts?.isEmpty() != true) item(key = "jejak_share") {
        MenuRow(
            R.drawable.ic_material_edit,
            "Bagikan Jejak",
            { onShare(latest?.id) },
            subtitle = latest?.let { "${historyTitle(it)}, ${formatPlusDate(it.startedAtUtc)}" } ?: "Tulis cerita perjalananmu",
            inset = 0.dp,
        )
        OpenCanvasDivider(Modifier.padding(top = 6.dp), verticalSpacing = 0.dp)
    }
    jejakItems(state, list, prompts, myId, links) {
        HiqeoStateView(R.drawable.ic_lucide_footprints, "Belum ada Jejak", "Jejak pendaki lain muncul di sini. Bagikan yang pertama.", actionLabel = "Bagikan Jejak", onAction = { onShare(latest?.id) })
    }
}
