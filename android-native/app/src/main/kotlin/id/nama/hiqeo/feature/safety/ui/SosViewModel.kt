package id.nama.hiqeo.feature.safety.ui

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.BatteryManager
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.data.db.EmergencyContactEntity
import id.nama.hiqeo.data.db.SafetyDao
import id.nama.hiqeo.data.db.SosEventEntity
import id.nama.hiqeo.feature.safety.application.SosAlarm
import id.nama.hiqeo.feature.safety.application.SosLocationProvider
import id.nama.hiqeo.feature.safety.data.EmergencyContactRepository
import id.nama.hiqeo.feature.safety.data.SosSendResult
import id.nama.hiqeo.feature.safety.data.SosSyncEvent
import id.nama.hiqeo.feature.safety.data.SosSyncer
import id.nama.hiqeo.feature.safety.data.buildSosActivatePayload
import id.nama.hiqeo.feature.safety.domain.LOCAL_EMERGENCY_CONTACT_OWNER
import id.nama.hiqeo.feature.safety.domain.SosCategory
import id.nama.hiqeo.feature.safety.domain.SosFix
import id.nama.hiqeo.feature.safety.domain.SosOutcome
import id.nama.hiqeo.feature.safety.domain.SosTriggerController
import id.nama.hiqeo.feature.safety.domain.SosTriggerState
import id.nama.hiqeo.feature.safety.domain.formatSosEmergencyMessage
import id.nama.hiqeo.feature.safety.domain.withServerResult
import id.nama.hiqeo.feature.tracking.application.TrackingController
import java.time.Instant
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import java.util.UUID
import javax.inject.Inject
import kotlin.math.ceil
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

enum class SosPhase { Idle, Countdown, Sending, Active, Cancelling }

/** Arti tombol Back (sistem maupun bilah atas) di layar SOS. */
enum class SosBackAction {
    Leave,

    /** Minta konfirmasi dulu: keluar berarti SOS tidak terkirim atau dimatikan. */
    Confirm,

    /** SOS sedang dimatikan; keluar otomatis begitu selesai. */
    LeaveWhenDone,
}

fun sosBackAction(phase: SosPhase): SosBackAction = when (phase) {
    SosPhase.Idle -> SosBackAction.Leave
    SosPhase.Countdown, SosPhase.Sending, SosPhase.Active -> SosBackAction.Confirm
    SosPhase.Cancelling -> SosBackAction.LeaveWhenDone
}

/** Aplikasi luar yang harus dibuka UI (butuh Activity). [auto] = WhatsApp otomatis mode solo. */
sealed interface ExternalRequest {
    data class Whatsapp(val phone: String, val message: String, val auto: Boolean) : ExternalRequest
    data class Sms(val phones: List<String>, val message: String) : ExternalRequest
}

data class SosUiState(
    val hikeActive: Boolean = false,
    val signedIn: Boolean = false,
    val phase: SosPhase = SosPhase.Idle,
    val countdownSeconds: Int = 0,
    val category: SosCategory = SosCategory.Other,
    val sosId: String? = null,
    /** Sebelum SOS: posisi terkini untuk ditampilkan. Sesudahnya: posisi yang dikirim. */
    val fix: SosFix? = null,
    val locating: Boolean = false,
    val batteryPercent: Int? = null,
    val message: String? = null,
    val outcome: SosOutcome? = null,
    val alarmOn: Boolean = false,
    val notice: String? = null,
    val request: ExternalRequest? = null,
)

@OptIn(ExperimentalCoroutinesApi::class)
@HiltViewModel
class SosViewModel @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val tracking: TrackingController,
    private val tokenStore: TokenStore,
    private val dao: SafetyDao,
    private val syncer: SosSyncer,
    private val contactsRepository: EmergencyContactRepository,
    private val location: SosLocationProvider,
) : ViewModel() {
    private val alarm = SosAlarm(context)
    private val trigger = SosTriggerController()
    private var countdownJob: Job? = null
    private var dispatchJob: Job? = null

    /** SOS yang WhatsApp-nya sudah dibuka otomatis. ViewModel bertahan saat rotasi, jadi tidak dibuka dua kali. */
    private var whatsappAutoLaunchedFor: String? = null

    private val mutable = MutableStateFlow(SosUiState())
    val state: StateFlow<SosUiState> = combine(mutable, tracking.state, tokenStore.session) { s, t, session ->
        s.copy(hikeActive = (t.isActive && !t.isJogging) || t.descentActive, signedIn = session != null)
    }.stateIn(viewModelScope, SharingStarted.Eagerly, SosUiState())

    val contacts: StateFlow<List<EmergencyContactEntity>> = tokenStore.session
        .map { it?.user?.id ?: LOCAL_EMERGENCY_CONTACT_OWNER }
        .distinctUntilChanged()
        .flatMapLatest { contactsRepository.watch(it) }
        .stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())

    init {
        viewModelScope.launch { restoreActiveSos() }
        viewModelScope.launch {
            syncer.events.collect { event ->
                if (event.sosId != mutable.value.sosId) return@collect
                mutable.update { s ->
                    val outcome = s.outcome ?: return@update s
                    when (event) {
                        is SosSyncEvent.Activated -> s.copy(outcome = outcome.withServerResult(event.response.nearbyCount, event.response.emergencyContactsNotified))
                        is SosSyncEvent.Rejected -> s.copy(outcome = outcome.copy(queued = false, rejectedMessage = event.message))
                        is SosSyncEvent.Cancelled -> s
                    }
                }
            }
        }
    }

    /** SOS aktif dari pembukaan sebelumnya (≤ 12 jam) tetap bisa dibatalkan. Alarm tidak dinyalakan ulang otomatis. */
    private suspend fun restoreActiveSos() = withContext(Dispatchers.IO) {
        val session = tokenStore.current()
        val owner = session?.user?.id ?: LOCAL_EMERGENCY_CONTACT_OWNER
        val event = dao.latestActiveSos(owner, Instant.now().minus(SosSyncer.MAX_QUEUE_AGE)) ?: return@withContext
        if (mutable.value.phase != SosPhase.Idle) return@withContext
        val fix = SosFix(event.lat, event.lon, event.accuracyM?.toDouble())
        val category = SosCategory.fromCode(event.categoryCode)
        mutable.update {
            it.copy(
                phase = SosPhase.Active,
                sosId = event.id,
                fix = fix,
                batteryPercent = event.batteryPercent,
                category = category,
                message = formatSosEmergencyMessage(senderName(), fix, null, event.batteryPercent, category),
                outcome = SosOutcome(signedIn = session != null, queued = dao.queueItem(event.id) != null),
            )
        }
    }

    /** Pratinjau posisi dan baterai sebelum SOS. [announce] = diminta pengguna, jadi kegagalannya diberitahukan. */
    fun locate(announce: Boolean = false) {
        if (mutable.value.sosId != null || mutable.value.locating) return
        mutable.update { it.copy(locating = true, batteryPercent = batteryPercent()) }
        viewModelScope.launch {
            val fix = location.currentFix()
            mutable.update {
                when {
                    it.sosId != null -> it.copy(locating = false)
                    fix == null && announce -> it.copy(fix = null, locating = false, notice = "Lokasi belum didapat. Pastikan GPS dan izin lokasi aktif.")
                    else -> it.copy(fix = fix, locating = false)
                }
            }
        }
    }

    /** Geser sama dengan tahan 3 detik selesai (seperti Flutter); hitung mundur 5 detik masih bisa dibatalkan. */
    fun startCountdown() {
        val s = state.value
        if (!s.hikeActive || s.phase != SosPhase.Idle) return
        val now = Instant.now()
        trigger.reset()
        trigger.holdStarted(now.minus(trigger.holdDuration))
        trigger.tick(now)
        mutable.update { it.copy(phase = SosPhase.Countdown, countdownSeconds = trigger.countdownDuration.seconds.toInt(), category = SosCategory.Other, outcome = null, notice = null) }
        countdownJob = viewModelScope.launch {
            while (trigger.tick(Instant.now()) == SosTriggerState.Countdown) {
                val left = trigger.countdownRemaining(Instant.now()) ?: break
                mutable.update { it.copy(countdownSeconds = ceil(left.toMillis() / 1000.0).toInt()) }
                delay(100)
            }
            if (trigger.state == SosTriggerState.Triggered) dispatch(UUID.randomUUID().toString())
        }
    }

    /**
     * Satu pintu untuk berhenti. Tahap dibaca saat dipanggil: ketukan yang tiba tepat setelah hitung mundur habis harus
     * mematikan SOS yang sudah mulai dikirim, bukan hanya mengembalikan layar ke siaga.
     */
    fun stopSos() = if (mutable.value.phase == SosPhase.Countdown) cancelCountdown() else cancelSos()

    private fun cancelCountdown() {
        trigger.cancel()
        countdownJob?.cancel()
        trigger.reset()
        mutable.update { it.copy(phase = SosPhase.Idle, notice = "SOS dibatalkan. Tidak ada yang terkirim.") }
    }

    fun selectCategory(category: SosCategory) = mutable.update { if (it.phase == SosPhase.Countdown) it.copy(category = category) else it }

    /** Tanpa fix GPS SOS belum tersimpan; pengguna bisa mencoba lagi dengan id yang sama. */
    fun retrySend() {
        val id = mutable.value.sosId ?: return
        if (mutable.value.phase == SosPhase.Active && mutable.value.outcome == null) dispatch(id)
    }

    private fun dispatch(sosId: String) {
        mutable.update { it.copy(phase = SosPhase.Sending, sosId = sosId, notice = null) }
        if (!alarm.isRunning) alarm.start(viewModelScope)
        mutable.update { it.copy(alarmOn = alarm.isRunning) }
        // NonCancellable: SOS tetap tersimpan dan terkirim/terantre walau layar ditutup di tengah jalan.
        dispatchJob = viewModelScope.launch { withContext(NonCancellable + Dispatchers.IO) { send(sosId) } }
    }

    private suspend fun send(sosId: String) {
        val fix = location.currentFix()
        // Dimatikan saat GPS masih dicari: jangan sampai pendaki sekitar menerima SOS yang sudah dibatalkan.
        if (mutable.value.phase == SosPhase.Cancelling) return
        val session = tokenStore.current()
        val category = mutable.value.category
        val mountain = tracking.state.value.selection?.mountainName
        val battery = batteryPercent()
        val message = formatSosEmergencyMessage(senderName(), fix, mountain, battery, category)
        if (fix == null) {
            mutable.update { it.copy(phase = if (it.phase == SosPhase.Sending) SosPhase.Active else it.phase, fix = null, batteryPercent = battery, message = message) }
            return
        }
        val now = Instant.now()
        if (dao.sosEvent(sosId) == null) {
            dao.insertSosEvent(
                SosEventEntity(
                    id = sosId,
                    authorId = session?.user?.id ?: LOCAL_EMERGENCY_CONTACT_OWNER,
                    categoryCode = category.code,
                    lat = fix.lat,
                    lon = fix.lon,
                    accuracyM = fix.accuracyM?.roundToInt(),
                    batteryPercent = battery,
                    createdAtUtc = now,
                    receivedAtUtc = now,
                ),
            )
        }
        mutable.update { it.copy(fix = fix, batteryPercent = battery, message = message, outcome = SosOutcome(signedIn = session != null)) }
        val payload = buildSosActivatePayload(sosId, category, fix, battery, mountain, message, now, LocalTime.now().format(HHMM))
        val result = syncer.activate(sosId, payload)
        mutable.update { s ->
            val base = s.outcome ?: SosOutcome(signedIn = session != null)
            val outcome = when (result) {
                is SosSendResult.Accepted -> base.withServerResult(result.response.nearbyCount, result.response.emergencyContactsNotified)
                SosSendResult.Queued -> base.copy(queued = true)
                is SosSendResult.Rejected -> base.copy(rejectedMessage = result.message)
                SosSendResult.LocalOnly -> base
            }
            s.copy(phase = if (s.phase == SosPhase.Sending) SosPhase.Active else s.phase, outcome = outcome)
        }
        maybeAutoWhatsapp(sosId, message)
    }

    /** Mode solo: WhatsApp ke kontak pertama dibuka sekali per SOS, hanya bila online dan kontak ada. */
    private suspend fun maybeAutoWhatsapp(sosId: String, message: String) {
        if (whatsappAutoLaunchedFor == sosId || mutable.value.phase != SosPhase.Active || !isOnline()) return
        val phone = contactsRepository.contacts().firstOrNull()?.phoneE164 ?: return
        whatsappAutoLaunchedFor = sosId
        mutable.update { it.copy(request = ExternalRequest.Whatsapp(phone, message, auto = true)) }
    }

    fun sendWhatsapp(phone: String) = viewModelScope.launch { mutable.update { it.copy(request = ExternalRequest.Whatsapp(phone, shareMessage(), auto = false)) } }

    fun sendSms() = viewModelScope.launch {
        val phones = contacts.value.map { it.phoneE164 }
        mutable.update { it.copy(request = ExternalRequest.Sms(phones, shareMessage())) }
    }

    /** Dipanggil UI setelah mencoba membuka aplikasi luar. */
    fun onRequestHandled(opened: Boolean) = mutable.update { s ->
        val failedNotice = when (s.request) {
            is ExternalRequest.Whatsapp -> "WhatsApp tidak bisa dibuka. Kirim pesan darurat lewat SMS."
            is ExternalRequest.Sms -> "Aplikasi SMS tidak ditemukan. Telepon 112/115 atau salin koordinat."
            null -> null
        }
        s.copy(
            request = null,
            outcome = if (opened) s.outcome?.copy(messagingOpened = true) else s.outcome,
            notice = if (opened) s.notice else failedNotice,
        )
    }

    private suspend fun shareMessage(): String = mutable.value.message ?: withContext(Dispatchers.IO) {
        formatSosEmergencyMessage(senderName(), location.currentFix(), tracking.state.value.selection?.mountainName, null, SosCategory.Other)
    }

    fun toggleAlarm() {
        if (alarm.isRunning) alarm.stop() else alarm.start(viewModelScope)
        mutable.update { it.copy(alarmOn = alarm.isRunning) }
    }

    /** Batal menunggu kirim yang sedang berjalan, supaya aktivasi tidak pernah menyusul setelah batal. */
    private fun cancelSos() {
        val id = mutable.value.sosId ?: return
        if (mutable.value.phase == SosPhase.Cancelling) return
        alarm.stop()
        mutable.update { it.copy(phase = SosPhase.Cancelling, alarmOn = false, request = null) }
        val pending = dispatchJob
        viewModelScope.launch {
            withContext(NonCancellable + Dispatchers.IO) {
                pending?.join()
                syncer.cancel(id)
            }
            trigger.reset()
            mutable.update { SosUiState(fix = it.fix, batteryPercent = it.batteryPercent, notice = "SOS dimatikan.") }
        }
    }

    fun notify(text: String) = mutable.update { it.copy(notice = text) }

    fun clearNotice() = mutable.update { it.copy(notice = null) }

    private fun batteryPercent(): Int? =
        context.getSystemService(BatteryManager::class.java)?.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)?.takeIf { it in 0..100 }

    private fun senderName(): String {
        val user = tokenStore.current()?.user
        return user?.fullName?.takeIf { it.isNotBlank() } ?: user?.username ?: "Pendaki Hiqeo"
    }

    private fun isOnline(): Boolean {
        val manager = context.getSystemService(ConnectivityManager::class.java) ?: return false
        return manager.getNetworkCapabilities(manager.activeNetwork)?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true
    }

    override fun onCleared() {
        // Senter dan sirene tidak boleh tertinggal menyala setelah layar SOS ditutup.
        alarm.stop()
    }

    private companion object {
        val HHMM: DateTimeFormatter = DateTimeFormatter.ofPattern("HH:mm")
    }
}
