package id.nama.hiqeo.feature.jejak.ui

import android.content.Context
import android.graphics.BitmapFactory
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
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
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.navigation.toRoute
import coil3.compose.AsyncImage
import dagger.hilt.android.lifecycle.HiltViewModel
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.R
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.format.formatKm
import id.nama.hiqeo.core.media.compressChatPhotoWebp
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.dto.CreateJejakBody
import id.nama.hiqeo.core.network.dto.JejakMediaBody
import id.nama.hiqeo.core.plus.isActivePlus
import id.nama.hiqeo.feature.history.ui.historyMetrics
import id.nama.hiqeo.feature.history.ui.historyTitle
import id.nama.hiqeo.feature.jejak.data.JejakRepository
import id.nama.hiqeo.feature.plus.ui.GATEWAY_PIKO_OFFSET
import id.nama.hiqeo.feature.plus.ui.PlusGatewaySheet
import id.nama.hiqeo.feature.plus.ui.formatPlusDate
import id.nama.hiqeo.feature.profile.domain.isMeaningfulCompletedSession
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.sync.HikeSyncer
import id.nama.hiqeo.ui.BackTopBar
import id.nama.hiqeo.ui.components.GlassSheetHost
import id.nama.hiqeo.ui.components.HiqeoButtonVariant
import id.nama.hiqeo.ui.components.HiqeoChip
import id.nama.hiqeo.ui.components.HiqeoDialog
import id.nama.hiqeo.ui.components.HiqeoOutlinedField
import id.nama.hiqeo.ui.components.HiqeoPillButton
import id.nama.hiqeo.ui.components.HiqeoSheet
import id.nama.hiqeo.ui.components.HiqeoStateView
import id.nama.hiqeo.ui.components.MenuRow
import id.nama.hiqeo.ui.components.hiqeoContentWidth
import id.nama.hiqeo.ui.components.insetBorder
import id.nama.hiqeo.ui.theme.LocalHiqeoColors
import id.nama.hiqeo.ui.theme.hiqeoText
import java.io.IOException
import java.time.Duration
import java.time.Instant
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable

/** [sessionId] null: dibuka tanpa memilih sesi, jadi sesi yang baru selesai ditawarkan. */
@Serializable data class JejakBaru(val sessionId: String? = null)

internal const val MAX_JEJAK_PHOTOS = 5
private const val MAX_CAPTION_WORDS = 300
private const val MAX_CAPTION_CHARS = 4000

/** Server menolak sesi Strava (larangan Strava menampilkan datanya ke orang lain). */
internal fun isShareableToJejak(session: TrackingSession) = isMeaningfulCompletedSession(session) && !session.isStravaImport

internal fun defaultCaption(session: TrackingSession): String {
    if (session.isJogging) return "Jogging ${formatKm(session.distanceM)}"
    val place = session.mountainName?.takeIf { it.isNotBlank() } ?: session.trailName?.takeIf { it.isNotBlank() } ?: return "Pendakian ${formatKm(session.distanceM)}"
    return "Pendakian $place"
}

internal fun wordCount(text: String) = text.split(WHITESPACE).count { it.isNotEmpty() }
private val WHITESPACE = Regex("\\s+")

data class JejakComposerState(
    val sessions: List<TrackingSession> = emptyList(),
    val session: TrackingSession? = null,
    /** URI Photo Picker, urut sesuai tampilannya. */
    val photos: List<String> = emptyList(),
    val friendsOnly: Boolean = false,
    /** Kalimat kemajuan; null bila tidak sedang mengirim. */
    val progress: String? = null,
    val error: String? = null,
    val needsPlus: Boolean = false,
    val posted: Boolean = false,
)

@HiltViewModel
class JejakComposerViewModel @Inject constructor(
    private val savedState: SavedStateHandle,
    @param:ApplicationContext private val context: Context,
    private val repository: JejakRepository,
    private val tracking: TrackingRepository,
    private val syncer: HikeSyncer,
    private val tokenStore: TokenStore,
) : ViewModel() {
    val signedIn: StateFlow<Boolean> = MutableStateFlow(tokenStore.current()?.user != null).also { flow ->
        viewModelScope.launch { tokenStore.session.map { it?.user != null }.collect { flow.value = it } }
    }
    val canAddPhotos: Boolean get() = tokenStore.current()?.user?.let { isActivePlus(it.isPlus, it.plusPlanId, it.plusExpiresAt) } == true

    /** Setelan akun yang mengalahkan pilihan per Jejak; null bila server belum mengirimnya. */
    val accountVisibility: String? get() = tokenStore.current()?.user?.jejakVisibility

    // State Compose, bukan Flow: nilai yang terlambat membuat huruf hilang saat mengetik cepat.
    var caption by mutableStateOf(savedState.get<String>(CAPTION).orEmpty())
        private set

    private val mutable = MutableStateFlow(
        JejakComposerState(photos = savedState.get<ArrayList<String>>(PHOTOS).orEmpty(), friendsOnly = savedState[FRIENDS] ?: false),
    )
    val state: StateFlow<JejakComposerState> = mutable.asStateFlow()

    /** Foto yang sudah terunggah tidak dikirim ulang saat mencoba lagi. */
    private val uploaded = HashMap<String, JejakMediaBody>()

    /** Kalimat dari pengiriman yang jawabannya hilang; diperiksa dulu ke server sebelum mengirim lagi. */
    private var unconfirmed: String? = null

    init {
        viewModelScope.launch {
            val sessions = tracking.watchSessions().first().filter(::isShareableToJejak).sortedByDescending { it.startedAtUtc }
            mutable.update { it.copy(sessions = sessions) }
            val wanted = savedState.get<String>(SESSION) ?: savedState.toRoute<JejakBaru>().sessionId
            if (wanted != null) {
                sessions.firstOrNull { it.id == wanted }?.let(::select)
            } else {
                sessions.firstOrNull()?.takeIf { Duration.between(it.startedAtUtc, Instant.now()) < RECENT }?.let(::select)
            }
        }
    }

    val hasDraft: Boolean get() = mutable.value.photos.isNotEmpty() || caption.isNotBlank() && caption != mutable.value.session?.let(::defaultCaption)

    fun write(text: String) {
        caption = text
        savedState[CAPTION] = text
        if (mutable.value.error != null) mutable.update { it.copy(error = null) }
    }

    /** Judul awal mengikuti sesinya selama belum ditulis ulang oleh pengguna. */
    fun select(session: TrackingSession?) {
        val before = mutable.value.session?.let(::defaultCaption).orEmpty()
        // Teks kosong berarti "tanpa sesi", supaya pilihan itu bertahan setelah aplikasi dipulihkan.
        savedState[SESSION] = session?.id.orEmpty()
        mutable.update { it.copy(session = session, error = null) }
        if (caption.isBlank() || caption == before) write(session?.let(::defaultCaption).orEmpty())
    }

    fun addPhotos(uris: List<String>) {
        val all = (mutable.value.photos + uris).distinct()
        setPhotos(all.take(MAX_JEJAK_PHOTOS))
        if (all.size > MAX_JEJAK_PHOTOS) mutable.update { it.copy(error = "Maksimal $MAX_JEJAK_PHOTOS foto. ${all.size - MAX_JEJAK_PHOTOS} foto terakhir tidak ditambahkan.") }
    }

    fun removePhoto(uri: String) = setPhotos(mutable.value.photos - uri)

    private fun setPhotos(photos: List<String>) {
        savedState[PHOTOS] = ArrayList(photos)
        mutable.update { it.copy(photos = photos, error = null) }
    }

    fun setFriendsOnly(value: Boolean) {
        savedState[FRIENDS] = value
        mutable.update { it.copy(friendsOnly = value) }
    }

    fun needsPlus(value: Boolean) = mutable.update { it.copy(needsPlus = value) }

    fun submit() {
        val draft = mutable.value
        val text = caption.trim()
        if (draft.progress != null || draft.posted || text.isEmpty() || wordCount(text) > MAX_CAPTION_WORDS) return
        mutable.update { it.copy(progress = "Membagikan Jejak…", error = null) }
        viewModelScope.launch {
            val error = try {
                post(draft, text)
                null
            } catch (e: ApiException) {
                if (e.code == "HIQEO_PLUS_REQUIRED") needsPlus(true)
                when {
                    e.code == "HIQEO_PLUS_REQUIRED" -> "Foto di Jejak butuh Hiqeo Plus aktif. Hapus fotonya untuk membagikan tanpa foto."
                    e.code == "INVALID_HIKE_SESSION_OWNERSHIP" -> SESSION_NOT_SAVED
                    e.mayHaveSucceeded -> "Jejak belum terkirim. Periksa sinyal lalu coba lagi; tulisan dan fotomu tetap di sini."
                    else -> jejakFailure(e)
                }
            } catch (e: IOException) {
                e.message ?: UNREADABLE_PHOTO
            } catch (_: SecurityException) {
                UNREADABLE_PHOTO // izin baca dari Photo Picker habis setelah aplikasi dipulihkan
            }
            mutable.update { it.copy(progress = null, error = error, posted = error == null) }
        }
    }

    private suspend fun post(draft: JejakComposerState, text: String) {
        unconfirmed?.let {
            if (repository.wasPosted(it)) return
            unconfirmed = null
        }
        val session = draft.session?.let { ensureSaved(it) }
        val media = draft.photos.mapIndexed { i, uri ->
            mutable.update { it.copy(progress = "Mengunggah foto ${i + 1} dari ${draft.photos.size}…") }
            uploaded[uri] ?: upload(uri).also { uploaded[uri] = it }
        }
        mutable.update { it.copy(progress = "Membagikan Jejak…") }
        try {
            repository.create(
                CreateJejakBody(
                    caption = text,
                    visibility = if (draft.friendsOnly) "friends" else "public",
                    media = media,
                    hikeSessionId = session?.effectiveLocalUuid,
                    mountainId = session?.mountainId?.takeUnless { session.isJogging },
                    mountainName = session?.mountainName?.takeUnless { session.isJogging || it.isBlank() },
                    trailName = session?.trailName?.takeUnless { session.isJogging || it.isBlank() },
                ),
            )
        } catch (e: ApiException) {
            if (e.mayHaveSucceeded) unconfirmed = text
            throw e
        }
    }

    /** Server hanya menerima sesi yang sudah tersimpan di akun, jadi antreannya dikirim dulu. */
    private suspend fun ensureSaved(session: TrackingSession): TrackingSession {
        if (session.syncStatus == TrackingSession.SYNC_SYNCED) return session
        syncer.flushPending()
        return tracking.findSession(session.id)?.takeIf { it.syncStatus == TrackingSession.SYNC_SYNCED } ?: throw ApiException(409, "SESSION_NOT_SAVED", SESSION_NOT_SAVED)
    }

    private suspend fun upload(uri: String): JejakMediaBody {
        val bytes = compressChatPhotoWebp(context, uri.toUri())
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) throw IOException(UNREADABLE_PHOTO)
        return repository.uploadPhoto(bytes, bounds.outWidth, bounds.outHeight)
    }

    private companion object {
        const val CAPTION = "caption"
        const val PHOTOS = "photos"
        const val FRIENDS = "friends"
        const val SESSION = "session"
        const val SESSION_NOT_SAVED = "Sesi ini belum tersimpan di akunmu. Periksa sinyal lalu coba lagi, atau bagikan tanpa sesi."
        const val UNREADABLE_PHOTO = "Salah satu foto tidak bisa dibaca. Hapus lalu pilih lagi."
        val RECENT: Duration = Duration.ofDays(7)
    }
}

/** [onPosted] dipanggil sekali setelah server menerima Jejaknya. */
@Composable
fun JejakComposerScreen(onBack: () -> Unit, onPosted: () -> Unit, onSignIn: () -> Unit, onOpenPlans: () -> Unit, viewModel: JejakComposerViewModel = hiltViewModel()) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val signedIn by viewModel.signedIn.collectAsStateWithLifecycle()
    var picking by rememberSaveable { mutableStateOf(false) }
    var leaving by rememberSaveable { mutableStateOf(false) }
    val busy = state.progress != null
    val words = wordCount(viewModel.caption)
    val leave = {
        when {
            busy -> Unit
            signedIn && viewModel.hasDraft -> leaving = true
            else -> onBack()
        }
    }
    val pickPhotos = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(MAX_JEJAK_PHOTOS)) { uris -> viewModel.addPhotos(uris.map(Uri::toString)) }
    LaunchedEffect(state.posted) { if (state.posted) onPosted() }
    val closeGate = { viewModel.needsPlus(false) }
    GlassSheetHost(
        sheet = when {
            state.needsPlus -> ({
                PlusGatewaySheet(
                    feature = "Foto di Jejak",
                    signedIn = signedIn,
                    onSignIn = { closeGate(); onSignIn() },
                    onOpenPlans = { closeGate(); onOpenPlans() },
                    onDismiss = closeGate,
                    summary = "Tambahkan sampai $MAX_JEJAK_PHOTOS foto di setiap Jejak dengan Hiqeo Plus. Cerita dan sesi tetap bisa dibagikan tanpa Plus.",
                )
            })
            picking -> ({ SessionPicker(state.sessions) { viewModel.select(it); picking = false } })
            else -> null
        },
        title = if (state.needsPlus) "Foto di Jejak" else "Pilih sesi",
        onDismiss = { if (state.needsPlus) closeGate() else picking = false },
        panelPadding = if (state.needsPlus) GATEWAY_PIKO_OFFSET else 0.dp,
    ) {
        BackHandler(enabled = busy || signedIn && viewModel.hasDraft && !state.posted, onBack = leave)
        Column(Modifier.fillMaxSize().safeDrawingPadding()) {
            BackTopBar("Jejak baru", leave, trailing = {
                if (signedIn) HiqeoPillButton("Bagikan", viewModel::submit, variant = HiqeoButtonVariant.Primary, enabled = !busy && viewModel.caption.isNotBlank() && words <= MAX_CAPTION_WORDS)
            })
            if (!signedIn) {
                HiqeoStateView(R.drawable.ic_lucide_footprints, "Masuk untuk membagikan Jejak", "Sesimu tetap tersimpan di HP ini.", Modifier.padding(16.dp), actionLabel = "Masuk", onAction = onSignIn)
                return@Column
            }
            Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).hiqeoContentWidth().padding(start = 16.dp, top = 12.dp, end = 16.dp, bottom = 28.dp)) {
                (state.progress ?: state.error)?.let { text ->
                    Text(
                        text,
                        Modifier.padding(bottom = 14.dp).semantics { liveRegion = LiveRegionMode.Polite },
                        style = hiqeoText(13.5, FontWeight.SemiBold),
                        color = if (busy) LocalHiqeoColors.current.textSecondary else LocalHiqeoColors.current.warningText,
                    )
                }
                HiqeoOutlinedField(
                    viewModel.caption,
                    viewModel::write,
                    "Cerita",
                    MAX_CAPTION_CHARS,
                    lines = 6,
                    enabled = !busy,
                    radius = 16.dp,
                    error = if (words > MAX_CAPTION_WORDS) "$words dari $MAX_CAPTION_WORDS kata. Pendekkan sedikit ceritanya." else null,
                    note = "$words dari $MAX_CAPTION_WORDS kata",
                )
                SectionLabel("Foto")
                Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), Arrangement.spacedBy(10.dp)) {
                    state.photos.forEachIndexed { i, uri -> PhotoTile(uri, i + 1, !busy) { viewModel.removePhoto(uri) } }
                    if (state.photos.size < MAX_JEJAK_PHOTOS) AddPhotoTile(!busy) {
                        if (viewModel.canAddPhotos) pickPhotos.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) else viewModel.needsPlus(true)
                    }
                }
                if (!viewModel.canAddPhotos) Hint("Foto butuh Hiqeo Plus. Cerita dan sesi bisa dibagikan tanpa Plus.")
                SectionLabel("Sesi")
                SessionField(state.session, hasSessions = state.sessions.isNotEmpty(), enabled = !busy, onPick = { picking = true }, onClear = { viewModel.select(null) })
                SectionLabel("Yang bisa melihat")
                Row(Modifier.selectableGroup(), Arrangement.spacedBy(8.dp)) {
                    HiqeoChip("Semua orang", !state.friendsOnly, { if (!busy) viewModel.setFriendsOnly(false) }, large = true)
                    HiqeoChip("Teman", state.friendsOnly, { if (!busy) viewModel.setFriendsOnly(true) }, large = true)
                }
                when {
                    viewModel.accountVisibility == "none" -> Hint("Jejak akunmu sedang disembunyikan di Pengaturan, jadi hanya kamu yang melihatnya.")
                    viewModel.accountVisibility == "friends" && !state.friendsOnly -> Hint("Jejak akunmu dibatasi untuk teman di Pengaturan, jadi hanya teman yang melihatnya.")
                }
            }
        }
    }
    if (leaving) {
        HiqeoDialog(
            "Buang Jejak ini?",
            "Cerita dan foto yang sudah dipilih tidak disimpan.",
            confirmLabel = "Buang",
            onConfirm = {
                leaving = false
                onBack()
            },
            onDismiss = { leaving = false },
            dismissLabel = "Lanjut menulis",
            destructive = true,
        )
    }
}

@Composable
private fun SectionLabel(text: String) = Text(text, Modifier.padding(top = 24.dp, bottom = 10.dp).semantics { heading() }, style = hiqeoText(14.5, FontWeight.ExtraBold), color = LocalHiqeoColors.current.textPrimary)

@Composable
private fun Hint(text: String) = Text(text, Modifier.padding(top = 8.dp), style = hiqeoText(12.5, height = 1.4), color = LocalHiqeoColors.current.textSecondary)

/** Tiga ubin muat di layar 360 dp, supaya "Tambah foto" tidak terpotong. */
private val PHOTO_TILE = 102.dp

/** Angka dan satuannya tidak terpisah baris. */
private fun sessionLine(session: TrackingSession) = "${formatPlusDate(session.startedAtUtc)} · ${historyMetrics(session).joinToString(" · ") { it.replace(' ', '\u00A0') }}"

@Composable
private fun PhotoTile(uri: String, number: Int, enabled: Boolean, onRemove: () -> Unit) {
    val c = LocalHiqeoColors.current
    Box(Modifier.size(PHOTO_TILE).clip(RoundedCornerShape(16.dp)).background(c.secondary)) {
        AsyncImage(uri, "Foto $number", Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
        IconButton(onRemove, Modifier.align(Alignment.TopEnd).size(48.dp), enabled = enabled) {
            Box(Modifier.size(28.dp).background(c.surface, CircleShape), contentAlignment = Alignment.Center) {
                Icon(painterResource(R.drawable.ic_lucide_x), "Hapus foto $number", Modifier.size(16.dp), tint = c.textPrimary)
            }
        }
    }
}

@Composable
private fun AddPhotoTile(enabled: Boolean, onClick: () -> Unit) {
    val c = LocalHiqeoColors.current
    val shape = RoundedCornerShape(16.dp)
    Column(
        Modifier.size(PHOTO_TILE).clip(shape).clickable(enabled = enabled, role = Role.Button, onClick = onClick).insetBorder(1.dp, c.hairline, shape),
        Arrangement.spacedBy(8.dp, Alignment.CenterVertically),
        Alignment.CenterHorizontally,
    ) {
        Icon(painterResource(R.drawable.ic_lucide_image_plus), contentDescription = null, Modifier.size(22.dp), tint = c.textPrimary)
        Text("Tambah foto", style = hiqeoText(12.5, FontWeight.SemiBold), color = c.textPrimary, textAlign = TextAlign.Center)
    }
}

@Composable
private fun SessionField(session: TrackingSession?, hasSessions: Boolean, enabled: Boolean, onPick: () -> Unit, onClear: () -> Unit) {
    val c = LocalHiqeoColors.current
    if (session == null && !hasSessions) return Hint("Belum ada sesi yang bisa dilampirkan. Rekam pendakian atau jogging dulu lewat tab Track. Sesi impor Strava tidak bisa dibagikan ke Jejak.")
    MenuRow(
        if (session?.isJogging == true) R.drawable.ic_lucide_footprints else R.drawable.ic_lucide_mountain,
        session?.let(::historyTitle) ?: "Lampirkan sesi",
        { if (enabled) onPick() },
        subtitle = session?.let(::sessionLine) ?: "Jarak, waktu, dan elevasinya ikut tampil",
        inset = 0.dp,
        trailing = if (session == null) null else ({
            IconButton(onClear, Modifier.size(48.dp), enabled = enabled) { Icon(painterResource(R.drawable.ic_lucide_x), "Lepas sesi", Modifier.size(18.dp), tint = c.textSecondary) }
        }),
    )
    if (session != null) Hint("Peta rutenya tidak ikut dibagikan.")
}

@Composable
private fun SessionPicker(sessions: List<TrackingSession>, onPick: (TrackingSession) -> Unit) = HiqeoSheet("Pilih sesi", "Sesi impor Strava tidak bisa dibagikan ke Jejak.") {
    // shortcut: 30 sesi terbaru tanpa daftar malas, cukup untuk membagikan sesi yang baru; ganti bila sesi lama sering dicari.
    sessions.take(30).forEach { s ->
        MenuRow(
            if (s.isJogging) R.drawable.ic_lucide_footprints else R.drawable.ic_lucide_mountain,
            historyTitle(s),
            { onPick(s) },
            subtitle = sessionLine(s),
        )
    }
    Spacer(Modifier.height(4.dp))
}
