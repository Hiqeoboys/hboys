package id.nama.hiqeo.feature.kartu.ui

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.navigation.toRoute
import dagger.hilt.android.lifecycle.HiltViewModel
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.plus.PlusRepository
import id.nama.hiqeo.feature.kartu.domain.KartuData
import id.nama.hiqeo.feature.kartu.domain.KartuPreset
import id.nama.hiqeo.feature.kartu.domain.ShareCardAccountTier
import id.nama.hiqeo.feature.kartu.domain.resolveShareCardAccountTier
import id.nama.hiqeo.feature.kartu.render.KartuRenderer
import id.nama.hiqeo.feature.kartu.render.decodeBackdropBitmap
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import java.io.IOException
import javax.inject.Inject
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable

@Serializable data class Kartu(val sessionId: String)

data class KartuUiState(
    val loading: Boolean = true,
    val notFound: Boolean = false,
    val data: KartuData? = null,
    val preset: KartuPreset = KartuPreset.RouteSilhouette,
    val tier: ShareCardAccountTier = ShareCardAccountTier.Anon,
    val hasBackdrop: Boolean = false,
    val preview: Bitmap? = null,
    val sharing: Boolean = false,
    val error: String? = null,
)

@HiltViewModel
class KartuViewModel @Inject constructor(
    savedState: SavedStateHandle,
    @param:ApplicationContext private val context: Context,
    private val repository: TrackingRepository,
    private val plusRepository: PlusRepository,
    private val tokenStore: TokenStore,
    private val sharer: KartuSharer,
) : ViewModel() {
    private val sessionId = savedState.toRoute<Kartu>().sessionId
    private val mutable = MutableStateFlow(KartuUiState())
    val state: StateFlow<KartuUiState> = mutable.asStateFlow()

    private var backdropBitmap: Bitmap? = null
    private var renderJob: Job? = null

    init {
        viewModelScope.launch {
            combine(plusRepository.access, tokenStore.session) { access, authSession ->
                resolveShareCardAccountTier(access, isAuthenticated = authSession != null)
            }.collect { tier ->
                val changed = mutable.value.tier != tier
                mutable.value = mutable.value.copy(tier = tier)
                if (changed && mutable.value.data != null) rerender()
            }
        }
        viewModelScope.launch {
            val session = repository.findSession(sessionId)
            if (session == null) {
                mutable.value = mutable.value.copy(loading = false, notFound = true)
                return@launch
            }
            val points = repository.points(sessionId)
            val data = KartuData.fromSession(session, points)
            mutable.value = mutable.value.copy(loading = false, data = data)
            rerender()
        }
    }

    fun selectPreset(preset: KartuPreset) {
        if (mutable.value.preset == preset) return
        mutable.value = mutable.value.copy(preset = preset, error = null)
        rerender()
    }

    fun setBackdrop(uri: Uri) {
        viewModelScope.launch {
            mutable.value = mutable.value.copy(error = null)
            try {
                val decoded = decodeBackdropBitmap(context, uri)
                backdropBitmap = decoded
                mutable.value = mutable.value.copy(hasBackdrop = true)
                rerender()
            } catch (e: IOException) {
                mutable.value = mutable.value.copy(error = e.message ?: "Foto latar tidak bisa dibaca.")
            } catch (_: SecurityException) {
                mutable.value = mutable.value.copy(error = "Izin membaca foto latar ditolak.")
            } catch (_: IllegalArgumentException) {
                mutable.value = mutable.value.copy(error = "Format foto latar tidak didukung.")
            }
        }
    }

    fun clearBackdrop() {
        backdropBitmap = null
        mutable.value = mutable.value.copy(hasBackdrop = false, error = null)
        rerender()
    }

    fun share(onIntentReady: (Intent) -> Unit) {
        val current = mutable.value
        val bitmap = current.preview ?: return
        if (current.sharing) return
        viewModelScope.launch {
            mutable.value = mutable.value.copy(sharing = true, error = null)
            try {
                val exported = sharer.exportPng(bitmap, sessionId)
                onIntentReady(sharer.createShareIntent(exported.uri))
            } catch (e: IOException) {
                mutable.value = mutable.value.copy(error = e.message ?: "Gagal menyiapkan kartu untuk dibagikan.")
            } catch (_: IllegalArgumentException) {
                mutable.value = mutable.value.copy(error = "Gagal membuat URI berbagi.")
            } finally {
                mutable.value = mutable.value.copy(sharing = false)
            }
        }
    }

    fun reportShareUnavailable() {
        mutable.value = mutable.value.copy(error = "Tidak ada aplikasi untuk membagikan gambar.")
    }

    fun clearError() {
        mutable.value = mutable.value.copy(error = null)
    }

    private fun rerender() {
        val snapshot = mutable.value
        val data = snapshot.data ?: return
        val preset = snapshot.preset
        val tier = snapshot.tier
        val backdrop = backdropBitmap
        renderJob?.cancel()
        renderJob = viewModelScope.launch {
            val rendered = withContext(Dispatchers.Default) {
                KartuRenderer.render(data, preset, tier, backdrop)
            }
            mutable.value = mutable.value.copy(preview = rendered)
        }
    }

    override fun onCleared() {
        backdropBitmap = null
        super.onCleared()
    }
}
