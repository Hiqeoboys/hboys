package id.nama.hiqeo.feature.recap.ui

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.core.plus.PlusRepository
import id.nama.hiqeo.feature.history.domain.HikeSample
import id.nama.hiqeo.feature.kartu.ui.KartuSharer
import id.nama.hiqeo.feature.profile.domain.isMeaningfulCompletedSession
import id.nama.hiqeo.feature.recap.domain.AnnualRecap
import id.nama.hiqeo.feature.recap.render.RecapPosterVariant
import id.nama.hiqeo.feature.recap.render.renderRecapPoster
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import java.io.IOException
import java.time.Instant
import java.time.ZoneId
import javax.inject.Inject
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.mapLatest
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

sealed interface RecapUi {
    data object Loading : RecapUi

    data object Locked : RecapUi

    data object Failed : RecapUi

    data class Ready(val years: List<Int>, val recap: AnnualRecap) : RecapUi
}

data class PosterChoice(val variant: RecapPosterVariant = RecapPosterVariant.Ridge, val hideLocation: Boolean = false)

@OptIn(ExperimentalCoroutinesApi::class)
@HiltViewModel
class RecapViewModel @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val tracking: TrackingRepository,
    private val sharer: KartuSharer,
    plus: PlusRepository,
) : ViewModel() {
    private val zone = ZoneId.systemDefault()
    private val retry = MutableStateFlow(0)
    private val year = MutableStateFlow<Int?>(null)
    private val mutablePoster = MutableStateFlow(PosterChoice())
    val posterChoice: StateFlow<PosterChoice> = mutablePoster
    val sharing = MutableStateFlow(false)
    val message = MutableStateFlow<String?>(null)

    private val sessions: Flow<List<TrackingSession>> = tracking.watchSessions().map { it.filter(::isMeaningfulCompletedSession) }.distinctUntilChanged()

    val ui: StateFlow<RecapUi> = combine(plus.access.map { it.hasFullPlanIncludingGrace }.distinctUntilChanged(), retry) { open, _ -> open }
        .flatMapLatest { open -> if (open) recap() else flowOf(RecapUi.Locked) }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), RecapUi.Loading)

    /** Bitmap yang tampil di pratinjau adalah berkas yang dibagikan. */
    val poster: StateFlow<Bitmap?> = combine(ui, mutablePoster) { state, choice -> (state as? RecapUi.Ready)?.recap?.takeUnless { it.isEmpty }?.let { it to choice } }
        .mapLatest { it?.let { (recap, choice) -> renderRecapPoster(context, recap, choice.variant, choice.hideLocation) } }
        .flowOn(Dispatchers.Default)
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), null)

    fun selectYear(value: Int) { year.value = value }
    fun retry() { retry.value++ }
    fun setVariant(variant: RecapPosterVariant) { mutablePoster.value = mutablePoster.value.copy(variant = variant) }
    fun setHideLocation(hide: Boolean) { mutablePoster.value = mutablePoster.value.copy(hideLocation = hide) }

    fun share(onIntentReady: (Intent) -> Unit) {
        val bitmap = poster.value ?: return
        val shownYear = (ui.value as? RecapUi.Ready)?.recap?.year ?: return
        if (sharing.value) return
        sharing.value = true
        viewModelScope.launch {
            try {
                onIntentReady(sharer.createShareIntent(sharer.exportPng(bitmap, "rekap_$shownYear").uri, "Bagikan Rekap $shownYear"))
            } catch (_: IOException) {
                message.value = "Poster gagal disimpan. Periksa sisa penyimpanan lalu coba lagi."
            } finally {
                sharing.value = false
            }
        }
    }

    private fun recap(): Flow<RecapUi> = flow<RecapUi> {
        emit(RecapUi.Loading)
        emitAll(
            combine(sessions, year, ::Pair).mapLatest { (list, chosen) ->
                val now = Instant.now()
                val years = AnnualRecap.availableYears(list, now, zone)
                val shown = chosen?.takeIf { it in years } ?: years.first()
                // Titik GPS hanya untuk tahun yang tampil (ketinggian dan bentuk rute); tahun pembanding cukup ringkasan.
                val samples = list.map { s -> HikeSample(s, if (s.startedAtUtc.atZone(zone).year == shown) tracking.points(s.id) else emptyList()) }
                RecapUi.Ready(years, AnnualRecap.build(samples, shown, now, zone))
            },
        )
    }.catch { emit(RecapUi.Failed) }.flowOn(Dispatchers.Default)
}
