package id.nama.hiqeo.feature.tracking.application

import id.nama.hiqeo.BuildConfig
import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.feature.tracking.domain.CheckpointStore
import id.nama.hiqeo.feature.tracking.domain.DEFAULT_WEIGHT_KG
import id.nama.hiqeo.feature.tracking.domain.FinishArrivalGuard
import id.nama.hiqeo.feature.tracking.domain.NextPostProgress
import id.nama.hiqeo.feature.tracking.domain.SHORT_SESSION_DISCARDED_MESSAGE
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import id.nama.hiqeo.feature.tracking.domain.TrackingRuntimeUpdate
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionStatus
import id.nama.hiqeo.feature.tracking.domain.TrackingStatus
import id.nama.hiqeo.feature.tracking.domain.computeNextPostProgress
import id.nama.hiqeo.feature.tracking.domain.estimateKcal
import id.nama.hiqeo.feature.tracking.domain.estimateStepsFromDistance
import id.nama.hiqeo.feature.tracking.domain.evaluateLeaderboardEligibility
import id.nama.hiqeo.feature.tracking.domain.isValidSessionDistance
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import id.nama.hiqeo.feature.trails.domain.TrackRoute
import java.time.Duration
import java.time.Instant
import java.util.Locale
import java.util.UUID
import kotlin.coroutines.cancellation.CancellationException
import kotlin.math.max
import kotlin.math.min
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

// Port inti app/lib/features/tracking/application/tracking_controller.dart untuk satu proses:
// TrackingService memegang runtime dan sensor, controller ini memegang state UI dan finalisasi sesi.

enum class TrackingPhase { Idle, Preparing, Recording, Paused, Stopping, Finished, Error }

enum class TrackingStopOutcome { Saved, DiscardedTooShort, Ignored }

/** Gunung dan jalur yang dipilih di Siap Naik. Kosong untuk jogging. */
data class HikeSelection(val mountainId: String, val mountainName: String, val trailId: String, val trailName: String)

data class TrackingUiState(
    val phase: TrackingPhase = TrackingPhase.Idle,
    val activityType: String = TrackingSession.ACTIVITY_HIKING,
    val selection: HikeSelection? = null,
    val status: TrackingStatus? = null,
    val statusReceivedAt: Instant? = null,
    val route: TrackRoute? = null,
    val track: List<LatLng> = emptyList(),
    val progress: NextPostProgress? = null,
    val steps: Int? = null,
    val summitReached: Boolean = false,
    val error: String? = null,
    val notice: String? = null,
    val lastOutcome: TrackingStopOutcome? = null,
    /** Mode turun aktif (tidak merekam sesi); geser SOS tetap diizinkan. */
    val descentActive: Boolean = false,
) {
    val isActive: Boolean get() = phase == TrackingPhase.Preparing || phase == TrackingPhase.Recording || phase == TrackingPhase.Paused || phase == TrackingPhase.Stopping
    val isJogging: Boolean get() = activityType == TrackingSession.ACTIVITY_JOGGING
}

/** Sisi service yang dipanggil controller (satu proses, tanpa binder). */
interface TrackingSessionHost {
    val stepCount: Int?
    suspend fun pause()
    suspend fun resume()
    suspend fun stop(): TrackingSession?
}

/** Waktu bergerak optimistis: +1/detik sejak update terakhir, maksimal +2, hanya saat bergerak dengan fix < 10 detik. */
fun liveMovingSeconds(status: TrackingStatus?, receivedAt: Instant?, now: Instant): Int {
    status ?: return 0
    val fixAt = status.lastValidFixAtUtc
    val fresh = fixAt != null && Duration.between(fixAt, now) < Duration.ofSeconds(10)
    if (!status.isMoving || status.isPaused || !fresh || receivedAt == null) return status.movingSeconds
    val since = Duration.between(receivedAt, now).seconds.coerceAtLeast(0).toInt()
    return status.movingSeconds + min(since, 2)
}

class TrackingController(
    private val repository: TrackingRepository,
    private val checkpointStore: CheckpointStore,
    private val currentUserId: () -> String?,
    private val startService: () -> Unit,
    private val afterSessionSaved: suspend () -> Unit,
    private val clock: () -> Instant = Instant::now,
    private val signals: SessionSignals = SessionSignals(elapsedMs = { System.nanoTime() / 1_000_000 }, isOnline = { true }),
    // Scope milik controller (umur aplikasi): finalisasi sesi tidak ikut batal saat layar ditutup atau service berhenti.
    private val scope: CoroutineScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate),
) {
    private val mutableState = MutableStateFlow(TrackingUiState())
    val state: StateFlow<TrackingUiState> = mutableState.asStateFlow()

    private var host: TrackingSessionHost? = null
    private var pendingStart: Pair<String, HikeSelection?>? = null
    private var attachWatchdog: Job? = null
    private var summitGuard = FinishArrivalGuard()

    fun currentOwner(): String? = currentUserId()

    /**
     * Dipanggil service saat mulai: parameter sesi baru, atau null untuk memulihkan sesi aktif.
     * Tidak dikosongkan di sini, tetapi saat service attach: instance yang mati sebelum attach tidak menghilangkannya.
     */
    fun pendingStartRequest(): Pair<String, HikeSelection?>? = pendingStart

    /** Mulai rekaman baru. Izin lokasi sudah dicek UI; service menolak bila izin hilang. */
    fun start(activityType: String, selection: HikeSelection?, route: TrackRoute?, offlineMapDownloaded: Boolean = false) {
        if (state.value.isActive) return
        val type = TrackingSession.normalizeActivityType(activityType)
        signals.reset(offlineMapDownloaded = offlineMapDownloaded && type == TrackingSession.ACTIVITY_HIKING)
        pendingStart = type to selection.takeIf { type == TrackingSession.ACTIVITY_HIKING }
        summitGuard = FinishArrivalGuard()
        mutableState.value = TrackingUiState(
            phase = TrackingPhase.Preparing,
            activityType = type,
            selection = pendingStart?.second,
            route = route.takeIf { type == TrackingSession.ACTIVITY_HIKING },
        )
        launchService()
    }

    /**
     * Memulai service lalu menjaga fase Preparing. Perintah start bisa tertelan instance lama yang sedang
     * berhenti, jadi bila belum ada host setelah [SERVICE_ATTACH_TIMEOUT] perintah dikirim ulang sekali;
     * bila tetap tidak ada, fase menjadi Error agar layar tidak tertahan di "Menyiapkan".
     */
    private fun launchService() {
        attachWatchdog?.cancel()
        if (!tryStartService()) return
        attachWatchdog = scope.launch {
            delay(SERVICE_ATTACH_TIMEOUT)
            if (!awaitingHost() || !tryStartService()) return@launch
            delay(SERVICE_ATTACH_TIMEOUT)
            if (awaitingHost()) onServiceFailed(null)
        }
    }

    private fun awaitingHost() = host == null && state.value.phase == TrackingPhase.Preparing

    private fun tryStartService(): Boolean = try {
        startService()
        true
    } catch (_: IllegalStateException) {
        // ForegroundServiceStartNotAllowedException: aplikasi sudah di latar belakang.
        onServiceFailed(null)
        false
    } catch (_: SecurityException) {
        onServiceFailed(null)
        false
    }

    /** Saat aplikasi dibuka: lanjutkan sesi aktif yang tertinggal (proses dibunuh OS). */
    suspend fun recoverIfNeeded(canTrack: Boolean, loadRoute: suspend (String) -> TrackRoute?) {
        if (state.value.isActive || host != null) return
        val active = repository.findActiveSession() ?: return
        val selection = active.trailId?.let { HikeSelection(active.mountainId.orEmpty(), active.mountainName.orEmpty(), it, active.trailName.orEmpty()) }
        val points = repository.points(active.id)
        mutableState.value = TrackingUiState(
            phase = if (canTrack) TrackingPhase.Preparing else TrackingPhase.Idle,
            activityType = active.activityType,
            selection = selection,
            route = if (active.isJogging) null else active.trailId?.let { runCatching { loadRoute(it) }.getOrNull() },
            track = points.map { it.position },
            notice = if (canTrack) "Melanjutkan sesi yang belum selesai..." else "Sesi aktif ditemukan. Aktifkan GPS dan izin lokasi agar rekaman dapat dilanjutkan.",
        )
        summitGuard = FinishArrivalGuard()
        signals.reset(offlineMapDownloaded = active.offlineMapDownloaded, recovered = true)
        if (canTrack) launchService()
    }

    fun attachHost(host: TrackingSessionHost, existingPoints: List<TrackPoint>) {
        this.host = host
        pendingStart = null
        attachWatchdog?.cancel()
        if (existingPoints.isNotEmpty()) mutableState.update { it.copy(track = existingPoints.map(TrackPoint::position)) }
    }

    fun detachHost(host: TrackingSessionHost) {
        if (this.host !== host) return
        this.host = null
        mutableState.update {
            if (it.phase == TrackingPhase.Recording || it.phase == TrackingPhase.Paused || it.phase == TrackingPhase.Preparing) {
                it.copy(phase = TrackingPhase.Idle, notice = "Rekaman terhenti. Buka Lacak untuk melanjutkan sesi.")
            } else {
                it
            }
        }
    }

    fun onServiceFailed(message: String?) {
        pendingStart = null
        attachWatchdog?.cancel()
        mutableState.update {
            it.copy(phase = TrackingPhase.Error, error = message ?: "Rekaman belum bisa dimulai. Pastikan GPS aktif lalu coba lagi.")
        }
    }

    fun onRuntimeError(error: TrackingRuntimeError) {
        mutableState.update { if (error.fatal) it.copy(phase = TrackingPhase.Error, error = error.message) else it.copy(notice = error.message) }
    }

    fun onRuntimeUpdate(update: TrackingRuntimeUpdate) {
        val status = TrackingStatus.fromRuntimeUpdate(update).copy(stepCount = host?.stepCount)
        val now = clock()
        signals.onUpdate(paused = update.isPaused, descentActive = state.value.descentActive && !update.session.isJogging)
        mutableState.update { prev ->
            val point = status.lastPoint
            val grew = point != null && status.pointCount > (prev.status?.pointCount ?: 0) && prev.track.lastOrNull() != point.position
            prev.copy(
                phase = when {
                    prev.phase == TrackingPhase.Stopping -> prev.phase
                    update.isPaused -> TrackingPhase.Paused
                    else -> TrackingPhase.Recording
                },
                activityType = update.session.activityType,
                status = status,
                statusReceivedAt = now,
                steps = status.stepCount,
                track = if (grew) prev.track + point.position else prev.track,
                progress = if (prev.isJogging) null else computeNextPostProgress(prev.route, point?.position, isDescentMode = false),
                error = null,
            )
        }
    }

    /** Auto-complete di puncak; true bila sesi harus diakhiri dengan reachedSummit. */
    fun checkSummitArrival(): Boolean {
        val s = state.value
        if (s.isJogging || s.phase != TrackingPhase.Recording || s.summitReached) return false
        val target = (s.route?.summitPoint ?: s.route?.endPoint)?.position ?: return false
        val decision = summitGuard.evaluate(
            fix = s.status?.lastPoint,
            target = target,
            nowUtc = clock(),
            isPaused = s.status?.isPaused == true,
            allowMocked = BuildConfig.DEBUG,
            traveledDistanceM = s.status?.distanceM,
        )
        return decision.shouldComplete
    }

    fun requestPause() {
        scope.launch { host?.pause() }
    }

    fun requestResume() {
        scope.launch {
            try {
                host?.resume()
            } catch (e: TrackingAccessException) {
                mutableState.update { it.copy(notice = e.message) }
            }
        }
    }

    /** Hasil dikirim lewat [TrackingUiState.lastOutcome]. */
    fun requestStop(reachedSummit: Boolean = false) {
        scope.launch {
            val outcome = stop(reachedSummit)
            mutableState.update { it.copy(lastOutcome = outcome) }
        }
    }

    fun requestDiscard() {
        scope.launch { discardActiveSession() }
    }

    fun clearMessages() = mutableState.update { it.copy(error = null, notice = null) }

    fun setDescentActive(active: Boolean) = mutableState.update { it.copy(descentActive = active) }

    fun reset() {
        if (!state.value.isActive) mutableState.value = TrackingUiState()
    }

    /** Pendakian/jogging selesai: sesi terlalu pendek dibuang, selain itu disimpan lalu disinkron. */
    suspend fun stop(reachedSummit: Boolean = false): TrackingStopOutcome {
        val activeHost = host ?: return TrackingStopOutcome.Ignored
        val before = state.value
        if (before.phase == TrackingPhase.Stopping) return TrackingStopOutcome.Ignored
        mutableState.update { it.copy(phase = TrackingPhase.Stopping) }
        val now = clock()
        val status = before.status
        val activeBefore = repository.findActiveSession()
        val sessionId = status?.sessionId ?: activeBefore?.id
        val engineMoving = status?.movingSeconds ?: 0
        val finalMoving = if (status != null) min(max(engineMoving, liveMovingSeconds(status, before.statusReceivedAt, now)), engineMoving + 2) else 0
        val jogging = before.isJogging
        val distance = max(status?.distanceM ?: 0.0, activeBefore?.distanceM?.takeIf { it.isFinite() } ?: 0.0)
        val sensorSteps = activeHost.stepCount

        if (!isValidSessionDistance(before.activityType, distance)) {
            stopHost(activeHost)
            sessionId?.let { repository.deleteSession(it) }
            checkpointStore.clear(sessionId)
            mutableState.value = TrackingUiState(
                activityType = before.activityType,
                notice = SHORT_SESSION_DISCARDED_MESSAGE,
                lastOutcome = TrackingStopOutcome.DiscardedTooShort,
            )
            return TrackingStopOutcome.DiscardedTooShort
        }
        return try {
            stopHost(activeHost)
            val id = checkNotNull(sessionId)
            val existing = checkNotNull(repository.findSession(id))
            val points = if (jogging) emptyList() else repository.points(id)
            val eligibility = if (jogging) null else evaluateLeaderboardEligibility(before.route, points, existing.distanceM)
            val selection = before.selection
            val moving = max(existing.movingSeconds, finalMoving)
            repository.saveSession(
                existing.copy(
                    status = TrackingSessionStatus.Completed,
                    endedAtUtc = existing.endedAtUtc ?: now,
                    movingSeconds = moving,
                    reachedSummit = !jogging && (reachedSummit || existing.reachedSummit || eligibility?.reachedFinalSummit == true),
                    mountainId = if (jogging) null else selection?.mountainId ?: existing.mountainId,
                    mountainName = if (jogging) null else selection?.mountainName ?: existing.mountainName,
                    trailName = if (jogging) null else selection?.trailName ?: existing.trailName,
                    trailId = if (jogging) null else selection?.trailId ?: existing.trailId,
                    ownerUserId = existing.ownerUserId ?: currentUserId(),
                    localUuid = existing.localUuid?.takeIf { it.isNotBlank() } ?: UUID.randomUUID().toString(),
                    syncStatus = if (existing.syncStatus == TrackingSession.SYNC_SYNCED) TrackingSession.SYNC_SYNCED else TrackingSession.SYNC_PENDING,
                    maxElevationM = if (jogging) null else (points.mapNotNull { it.altitudeM }.filter { it.isFinite() && it > 0 } + listOfNotNull(existing.maxElevationM)).maxOrNull(),
                    caloriesKcal = resolveCalories(status, existing, moving),
                    steps = sensorSteps?.takeIf { it > 0 } ?: existing.steps?.takeIf { it > 0 }
                        ?: estimateStepsFromDistance(existing.distanceM).takeIf { it > 0 },
                    trailDistanceM = if (jogging) null else eligibility?.trailDistanceM ?: existing.trailDistanceM,
                    startDistanceM = if (jogging) null else eligibility?.startDistanceM ?: existing.startDistanceM,
                    summitDistanceM = if (jogging) null else eligibility?.summitDistanceM ?: existing.summitDistanceM,
                    startToleranceM = if (jogging) null else eligibility?.startToleranceM ?: existing.startToleranceM,
                    summitToleranceM = if (jogging) null else eligibility?.summitToleranceM ?: existing.summitToleranceM,
                    leaderboardEligible = eligibility?.isEligible == true,
                    // Digabung OR/max dengan metadata lama oleh mergeMetadata.
                    offlineMapDownloaded = !jogging && (signals.offlineMapDownloaded || existing.offlineMapDownloaded),
                    offlineDurationSeconds = max(signals.offlineSeconds, existing.offlineDurationSeconds),
                    backtrackingSeconds = if (jogging) 0 else max(signals.backtrackingSeconds, existing.backtrackingSeconds),
                    monotonicMovingSeconds = signals.activeSecondsOrNull ?: existing.monotonicMovingSeconds,
                ),
            )
            checkpointStore.clear(id)
            mutableState.update {
                it.copy(
                    phase = TrackingPhase.Finished,
                    summitReached = reachedSummit && !jogging,
                    status = status?.copy(sessionStatus = TrackingSessionStatus.Completed, movingSeconds = moving, isMoving = false, isPaused = false),
                )
            }
            scope.launch { afterSessionSaved() }
            TrackingStopOutcome.Saved
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            mutableState.update { it.copy(phase = TrackingPhase.Error, error = "Rekaman belum bisa dihentikan dengan aman. Coba lagi.") }
            TrackingStopOutcome.Ignored
        }
    }

    // shortcut: berat badan default 65 kg; ambil dari profil tubuh saat Pengaturan di-port (Fase 5).
    private fun resolveCalories(status: TrackingStatus?, existing: TrackingSession, movingSeconds: Int): Double? {
        fun round1(v: Double) = String.format(Locale.ROOT, "%.1f", v).toDouble()
        status?.kcalPerKg?.takeIf { it.isFinite() && it > 0 }?.let { return round1(it * DEFAULT_WEIGHT_KG) }
        existing.caloriesKcal?.takeIf { it.isFinite() && it > 0 }?.let { return round1(it) }
        if (movingSeconds <= 0) return null
        val grade = if (existing.distanceM > 0) (existing.elevationGainM / existing.distanceM * 100).coerceIn(0.0, 25.0) else 0.0
        return estimateKcal(DEFAULT_WEIGHT_KG, Duration.ofSeconds(movingSeconds.toLong()), grade).takeIf { it.isFinite() && it > 0 }?.let(::round1)
    }

    /** Buang sesi aktif tanpa menyimpan (misalnya dari lembar konfirmasi sesi pendek). */
    suspend fun discardActiveSession() {
        val id = state.value.status?.sessionId ?: repository.findActiveSession()?.id
        host?.let { stopHost(it) }
        id?.let { repository.deleteSession(it) }
        checkpointStore.clear(id)
        mutableState.value = TrackingUiState(activityType = state.value.activityType)
    }

    // Host dilepas begitu berhenti: onDestroy instance lama yang datang belakangan tidak boleh menimpa start baru.
    private suspend fun stopHost(stopping: TrackingSessionHost) {
        stopping.stop()
        if (host === stopping) host = null
    }

    companion object {
        val SERVICE_ATTACH_TIMEOUT = 10.seconds
    }
}
