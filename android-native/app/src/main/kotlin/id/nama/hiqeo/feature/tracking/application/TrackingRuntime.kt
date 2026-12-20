package id.nama.hiqeo.feature.tracking.application

import id.nama.hiqeo.core.power.PowerProfileManager
import id.nama.hiqeo.core.power.gpsIntervalFor
import id.nama.hiqeo.feature.tracking.domain.TrackingRuntimeUpdate
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import id.nama.hiqeo.ui.glass.PowerProfile
import java.time.Instant
import kotlin.coroutines.cancellation.CancellationException
import kotlin.time.Duration
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

// Port dari app/lib/features/tracking/application/tracking_runtime.dart dengan coroutine sebagai pengganti
// Stream/Timer. Fix diproses berurutan; jeda/stop menunggu fix yang sedang ditulis selesai.

enum class TrackingAccess { Granted, Denied, ServiceDisabled }

class TrackingAccessException(val access: TrackingAccess) : Exception() {
    override val message: String
        get() = when (access) {
            TrackingAccess.Granted -> "Izin lokasi tersedia."
            TrackingAccess.Denied -> "Izin lokasi belum diberikan."
            TrackingAccess.ServiceDisabled -> "Layanan lokasi perangkat dimatikan."
        }
}

interface TrackingLocationSource {
    fun checkAccess(): TrackingAccess
    fun positions(interval: Duration): Flow<TrackPoint>
}

interface BatteryReader {
    fun levelPercent(): Int
    fun isCharging(): Boolean
}

data class TrackingRuntimeError(val message: String, val fatal: Boolean = false)

class TrackingRuntime(
    private val recording: RecordingSession,
    private val location: TrackingLocationSource,
    private val battery: BatteryReader,
    private val scope: CoroutineScope,
    private val onUpdate: (TrackingRuntimeUpdate) -> Unit,
    private val onError: (TrackingRuntimeError) -> Unit,
    private val power: PowerProfileManager = PowerProfileManager(),
    private val clock: () -> Instant = Instant::now,
    private val batteryPollInterval: Duration = 1.minutes,
    private val checkpointInterval: Duration = 15.seconds,
) {
    private val mutex = Mutex()
    private var locationJob: Job? = null
    private var batteryJob: Job? = null
    private var checkpointJob: Job? = null
    private var batteryPercent: Int? = null
    private var started = false
    private var stopped = false

    var isPaused: Boolean = recording.isPaused
        private set
    val profile: PowerProfile get() = power.profile
    val session: TrackingSession get() = recording.session

    private fun ensureLocationAccess() {
        val access = location.checkAccess()
        if (access != TrackingAccess.Granted) throw TrackingAccessException(access)
    }

    suspend fun start() {
        if (started) return
        isPaused = recording.isPaused
        if (!isPaused) ensureLocationAccess()
        refreshBattery()
        started = true
        if (!isPaused) {
            startLocation()
            startCheckpointTimer()
        }
        batteryJob = scope.launch {
            while (isActive) {
                delay(batteryPollInterval)
                refreshBattery()
            }
        }
        emit()
    }

    private fun startCheckpointTimer() {
        checkpointJob?.cancel()
        if (stopped || isPaused) return
        checkpointJob = scope.launch {
            while (isActive) {
                delay(checkpointInterval)
                if (started && !stopped && !isPaused) recording.persistCheckpoint()
            }
        }
    }

    private fun startLocation() {
        locationJob?.cancel()
        val interval = gpsIntervalFor(power.profile)
        locationJob = scope.launch {
            while (isActive) {
                try {
                    location.positions(interval).collect { handleFix(it) }
                    return@launch
                } catch (e: CancellationException) {
                    throw e
                } catch (_: Exception) {
                    onError(TrackingRuntimeError("Sinyal GPS terputus sementara.", fatal = false))
                    delay(3.seconds)
                }
            }
        }
    }

    // NonCancellable: titik yang sudah masuk DB harus diikuti pembaruan total sesi walau jeda/stop datang.
    private suspend fun handleFix(point: TrackPoint) = withContext(NonCancellable) {
        mutex.withLock {
            if (stopped || isPaused) return@withLock
            try {
                recording.onFix(point)
                // Selalu kabari UI, juga untuk fix yang ditolak, agar umur fix terus bergerak.
                emit()
            } catch (_: Exception) {
                onError(TrackingRuntimeError("Titik lokasi belum bisa disimpan di perangkat.", fatal = true))
            }
        }
    }

    private fun refreshBattery() {
        try {
            val level = battery.levelPercent()
            val charging = battery.isCharging()
            batteryPercent = level
            val before = power.profile
            val after = power.update(level, charging)
            if (started && !isPaused && !stopped && after != before) {
                startLocation()
                emit()
            }
        } catch (_: Exception) {
            // Gagal membaca baterai tidak boleh menghentikan rekaman GPS.
        }
    }

    private suspend fun cancelJobs() {
        batteryJob?.cancel()
        checkpointJob?.cancel()
        checkpointJob = null
        locationJob?.cancelAndJoin()
        locationJob = null
    }

    suspend fun pause() {
        if (!started || stopped || isPaused) return
        isPaused = true
        checkpointJob?.cancel()
        checkpointJob = null
        locationJob?.cancelAndJoin()
        locationJob = null
        mutex.withLock { recording.pauseRecording(clock()) }
        emit()
    }

    suspend fun resume() {
        if (!started || stopped || !isPaused) return
        ensureLocationAccess()
        mutex.withLock { recording.resumeRecording(clock()) }
        isPaused = false
        startLocation()
        startCheckpointTimer()
        emit()
    }

    suspend fun stop(): TrackingSession {
        if (stopped) return recording.session
        stopped = true
        cancelJobs()
        val finished = mutex.withLock { recording.finish() }
        emit()
        return finished
    }

    /** Lepas semua listener tanpa menyelesaikan sesi (proses berakhir, sesi dipulihkan nanti). */
    suspend fun suspendRuntime() {
        if (stopped) return
        stopped = true
        cancelJobs()
        mutex.withLock { recording.persistCheckpoint() }
    }

    private fun emit() {
        try {
            onUpdate(
                TrackingRuntimeUpdate(
                    session = recording.session,
                    snapshot = recording.snapshot,
                    pointCount = recording.pointCount,
                    profile = power.profile,
                    batteryPercent = batteryPercent,
                    isPaused = isPaused,
                    checkpoint = recording.checkpoint,
                    activeDurationMs = recording.currentActiveDurationMs(clock()),
                ),
            )
        } catch (_: Exception) {
            // Callback UI tidak boleh menghentikan penulisan titik.
        }
    }
}
