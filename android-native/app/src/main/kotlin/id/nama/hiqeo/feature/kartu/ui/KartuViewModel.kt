package id.nama.hiqeo.feature.kartu.ui

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import android.os.Build
import androidx.annotation.DrawableRes
import androidx.annotation.RequiresApi
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.core.graphics.scale
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.navigation.toRoute
import dagger.hilt.android.lifecycle.HiltViewModel
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.R
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.plus.PlusRepository
import id.nama.hiqeo.feature.achievements.data.AchievementSyncer
import id.nama.hiqeo.feature.kartu.domain.KartuData
import id.nama.hiqeo.feature.kartu.domain.KartuPreset
import id.nama.hiqeo.feature.kartu.domain.KartuRatio
import id.nama.hiqeo.feature.kartu.domain.KartuStyle
import id.nama.hiqeo.feature.kartu.domain.KartuSubject
import id.nama.hiqeo.feature.kartu.domain.PhotoFrame
import id.nama.hiqeo.feature.kartu.domain.ShareCardAccountTier
import id.nama.hiqeo.feature.kartu.domain.StatsFrame
import id.nama.hiqeo.feature.kartu.domain.resolveShareCardAccountTier
import id.nama.hiqeo.feature.kartu.render.CardLayer
import id.nama.hiqeo.feature.kartu.render.KartuRenderer
import id.nama.hiqeo.feature.kartu.render.decodeBackdropBitmap
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import java.io.IOException
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter
import javax.inject.Inject
import kotlin.math.max
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable

/** Kartu sesi bila [sessionId] terisi, kartu lencana bila [badgeId] terisi, selain itu kartu streak. */
@Serializable data class Kartu(val sessionId: String? = null, val badgeId: String? = null)

enum class KartuTool(val label: String, @param:DrawableRes val icon: Int) {
    Preset("Preset", R.drawable.ic_lucide_layout_grid),
    Ratio("Rasio", R.drawable.ic_lucide_maximize_2),
    Photo("Foto", R.drawable.ic_lucide_image),
    Stats("Statistik", R.drawable.ic_lucide_move),
    Text("Teks", R.drawable.ic_lucide_type),
    Color("Warna", R.drawable.ic_lucide_palette),
}

/** Alat yang berlaku untuk isi kartu ini. */
val KartuSubject.tools: List<KartuTool>
    get() = when (this) {
        is KartuSubject.Hike -> KartuTool.entries
        is KartuSubject.Badge -> KartuTool.entries - KartuTool.Preset
        is KartuSubject.Streak -> KartuTool.entries - KartuTool.Preset - KartuTool.Text
    }

/** Nama lapis yang bisa digeser selain foto. */
val KartuSubject.statsLabel: String
    get() = when (this) {
        is KartuSubject.Badge -> "Lencana"
        is KartuSubject.Hike, is KartuSubject.Streak -> KartuTool.Stats.label
    }

/** Lapis kartu di atas foto beserta [style] dan [photo] yang dipakai menggambarnya, supaya pratinjau tidak mencampur dua keadaan. */
data class KartuLayer(val base: ImageBitmap, val stats: ImageBitmap, val style: KartuStyle, val photo: ImageBitmap?)

enum class KartuExport { Save, Share }

data class KartuUiState(
    val loading: Boolean = true,
    val subject: KartuSubject? = null,
    val style: KartuStyle = KartuStyle(),
    val tier: ShareCardAccountTier = ShareCardAccountTier.Anon,
    val tool: KartuTool = KartuTool.Preset,
    val photo: Bitmap? = null,
    val photoLoading: Boolean = false,
    val layer: KartuLayer? = null,
    val rendering: Boolean = false,
    val thumbs: Map<KartuPreset, ImageBitmap> = emptyMap(),
    val exporting: KartuExport? = null,
    val message: String? = null,
)

/** Semua yang menentukan gambar. Untuk pratinjau posisinya dikosongkan, jadi menggeser foto atau statistik tidak memicu gambar ulang. */
private data class RenderKey(val subject: KartuSubject, val style: KartuStyle, val tier: ShareCardAccountTier, val photo: Bitmap?)

@HiltViewModel
class KartuViewModel @Inject constructor(
    savedState: SavedStateHandle,
    @param:ApplicationContext private val context: Context,
    private val repository: TrackingRepository,
    private val achievements: AchievementSyncer,
    plusRepository: PlusRepository,
    tokenStore: TokenStore,
    private val sharer: KartuSharer,
) : ViewModel() {
    private val route = savedState.toRoute<Kartu>()
    private val mutable = MutableStateFlow(KartuUiState())
    val state: StateFlow<KartuUiState> = mutable.asStateFlow()

    private var photoJob: Job? = null
    private var thumbsKey: RenderKey? = null

    init {
        viewModelScope.launch {
            combine(plusRepository.access, tokenStore.session) { access, session -> resolveShareCardAccountTier(access, isAuthenticated = session != null) }
                .collect { tier -> mutable.update { it.copy(tier = tier) } }
        }
        viewModelScope.launch {
            val subject = loadSubject()
            mutable.update {
                if (subject == null) return@update it.copy(loading = false)
                val ratio = if (subject is KartuSubject.Hike) KartuRatio.Portrait else KartuRatio.Story
                it.copy(loading = false, subject = subject, tool = subject.tools.first(), style = KartuStyle(subject.presets.first(), ratio))
            }
        }
        // collectLatest menunggu gambar sebelumnya selesai dibatalkan, jadi tidak pernah ada dua bitmap besar sekaligus.
        viewModelScope.launch {
            mutable.map { s -> s.subject?.let { RenderKey(it, s.style.copy(frame = PhotoFrame(), stats = StatsFrame()), s.tier, s.photo) } }
                .distinctUntilChanged().filterNotNull().collectLatest { key ->
                    mutable.update { it.copy(rendering = true) }
                    val (base, stats) = withContext(Dispatchers.Default) {
                        CardLayer.entries.map { KartuRenderer.render(context, key.subject, key.style, key.tier, key.photo, only = it).asImageBitmap() }
                    }
                    mutable.update { it.copy(layer = KartuLayer(base, stats, key.style, key.photo?.asImageBitmap()), rendering = false) }
                }
        }
        viewModelScope.launch {
            mutable.map { s -> if (s.tool == KartuTool.Preset) s.subject?.let { RenderKey(it, s.style.withPreset(it.presets.first()), s.tier, s.photo) } else null }
                .distinctUntilChanged().filterNotNull().collectLatest(::renderThumbs)
        }
    }

    private suspend fun loadSubject(): KartuSubject? = when {
        route.sessionId != null -> repository.findSession(route.sessionId)?.let { session ->
            val points = repository.points(session.id)
            KartuSubject.Hike(withContext(Dispatchers.Default) { KartuData.fromSession(session, points) })
        }
        else -> {
            val snapshot = achievements.snapshot.value ?: achievements.recompute()
            if (route.badgeId == null) {
                KartuSubject.Streak(snapshot.streak)
            } else {
                snapshot.badges.firstOrNull { it.definition.id == route.badgeId && it.isUnlocked }?.let { KartuSubject.Badge(it.definition) }
            }
        }
    }

    /** Satu thumbnail kecil per preset, disimpan sampai teks, rasio, atau fotonya berubah. */
    private suspend fun renderThumbs(key: RenderKey) {
        if (key == thumbsKey) return
        // Saat foto atau statistik digeser, atau teks diketik, tunggu sampai berhenti.
        if (thumbsKey != null) delay(THUMB_SETTLE_MS)
        val photo = key.photo?.let { withContext(Dispatchers.Default) { it.shrinkTo(THUMB_PHOTO_PX) } }
        val (width, height) = key.style.ratio.size(photo?.let { it.width.toFloat() / it.height })
        val scale = THUMB_PX.toFloat() / max(width, height)
        for (preset in key.subject.presets) {
            val thumb = withContext(Dispatchers.Default) { KartuRenderer.render(context, key.subject, key.style.withPreset(preset), key.tier, photo, scale).asImageBitmap() }
            mutable.update { it.copy(thumbs = it.thumbs + (preset to thumb)) }
        }
        thumbsKey = key
    }

    fun selectTool(tool: KartuTool) = mutable.update { it.copy(tool = tool) }

    fun edit(change: (KartuStyle) -> KartuStyle) = mutable.update { it.copy(style = change(it.style)) }

    /** Teks, warna, serta posisi foto dan statistik kembali ke bawaan; preset, rasio, dan foto tetap. */
    fun resetStyle() = edit { KartuStyle(it.preset, it.ratio) }

    fun setPhoto(uri: Uri) {
        photoJob?.cancel()
        photoJob = viewModelScope.launch {
            mutable.update { it.copy(photoLoading = true) }
            try {
                val photo = decodeBackdropBitmap(context, uri)
                mutable.update { it.copy(photo = photo, style = it.style.copy(frame = PhotoFrame())) }
            } catch (_: IOException) {
                notify("Foto tidak bisa dibaca. Pilih foto lain.")
            } catch (_: SecurityException) {
                notify("Foto ini tidak bisa dibuka. Pilih lagi dari galeri.")
            } catch (_: IllegalArgumentException) {
                notify("Format foto tidak didukung. Pilih foto lain.")
            } finally {
                mutable.update { it.copy(photoLoading = false) }
            }
        }
    }

    fun clearPhoto() {
        photoJob?.cancel()
        mutable.update { it.copy(photo = null, style = it.style.copy(ratio = it.style.ratio.takeUnless { r -> r == KartuRatio.Original } ?: KartuRatio.Portrait, frame = PhotoFrame())) }
    }

    fun share(onIntentReady: (Intent) -> Unit) = export(KartuExport.Share, "Kartu gagal disiapkan. Periksa sisa penyimpanan lalu coba lagi.") { bitmap, subject ->
        val (name, chooser) = when (subject) {
            is KartuSubject.Hike -> subject.data.sessionId to "Bagikan Kartu Pendakian"
            is KartuSubject.Badge -> "lencana_${subject.badge.id}" to "Bagikan Kartu Lencana"
            is KartuSubject.Streak -> "streak" to "Bagikan Kartu Streak"
        }
        onIntentReady(sharer.createShareIntent(sharer.exportPng(bitmap, name).uri, chooser))
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    fun saveToGallery() = export(KartuExport.Save, SAVE_FAILED) { bitmap, _ ->
        sharer.saveToGallery(bitmap, fileName())
        notify("Kartu tersimpan di galeri, folder Pictures/Hiqeo.")
    }

    fun saveToDocument(target: Uri) = export(KartuExport.Save, SAVE_FAILED) { bitmap, _ ->
        sharer.saveToDocument(bitmap, target)
        notify("Kartu tersimpan.")
    }

    fun fileName(): String = "hiqeo-kartu-${LocalDateTime.now().format(FILE_STAMP)}.png"

    fun notify(message: String) = mutable.update { it.copy(message = message) }

    fun clearMessage() = mutable.update { it.copy(message = null) }

    private fun export(kind: KartuExport, failure: String, write: suspend (Bitmap, KartuSubject) -> Unit) {
        val current = mutable.value
        val subject = current.subject ?: return
        if (current.exporting != null) return
        mutable.update { it.copy(exporting = kind) }
        viewModelScope.launch {
            try {
                val bitmap = withContext(Dispatchers.Default) { KartuRenderer.render(context, subject, current.style, current.tier, current.photo) }
                write(bitmap, subject)
                bitmap.recycle()
            } catch (_: IOException) {
                notify(failure)
            } catch (_: SecurityException) {
                notify(failure)
            } catch (_: IllegalArgumentException) {
                notify(failure)
            } finally {
                mutable.update { it.copy(exporting = null) }
            }
        }
    }

    private companion object {
        const val THUMB_PX = 288
        const val THUMB_PHOTO_PX = 480
        const val THUMB_SETTLE_MS = 250L
        const val SAVE_FAILED = "Kartu gagal disimpan. Periksa sisa penyimpanan lalu coba lagi."
        val FILE_STAMP: DateTimeFormatter = DateTimeFormatter.ofPattern("yyyyMMdd-HHmmss")
    }
}

private fun Bitmap.shrinkTo(longSide: Int): Bitmap {
    val factor = longSide.toFloat() / max(width, height)
    return if (factor >= 1f) this else scale((width * factor).roundToInt().coerceAtLeast(1), (height * factor).roundToInt().coerceAtLeast(1))
}
