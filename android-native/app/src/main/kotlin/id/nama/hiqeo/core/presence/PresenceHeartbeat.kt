package id.nama.hiqeo.core.presence

import java.io.IOException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex

/**
 * Port `AppPresenceService`: `POST /v1/presence/heartbeat` saat [start] lalu tiap 150 detik selama aplikasi di
 * foreground, dengan jeda minimal 30 detik antar ping kecuali `force`. Galat jaringan diabaikan.
 */
class PresenceHeartbeat(
    private val ping: suspend () -> Unit,
    private val scope: CoroutineScope,
    private val intervalMs: Long = 150_000,
    private val minGapMs: Long = 30_000,
    private val now: () -> Long = { System.nanoTime() / 1_000_000 },
) {
    private val inFlight = Mutex()
    private var timer: Job? = null

    @Volatile
    private var lastPingMs: Long? = null

    val isStarted: Boolean get() = timer?.isActive == true

    @Synchronized
    fun start() {
        if (timer?.isActive == true) return
        timer = scope.launch {
            while (isActive) {
                pingNow()
                delay(intervalMs)
            }
        }
    }

    @Synchronized
    fun stop() {
        timer?.cancel()
        timer = null
    }

    /** false bila dilewati (masih dalam jeda, ping lain berjalan) atau gagal. */
    suspend fun pingNow(force: Boolean = false): Boolean {
        if (!inFlight.tryLock()) return false
        try {
            val last = lastPingMs
            if (!force && last != null && now() - last < minGapMs) return false
            try {
                ping()
            } catch (_: IOException) {
                return false // ApiException turunan IOException: offline atau server sibuk, ping berikutnya mencoba lagi.
            }
            lastPingMs = now()
            return true
        } finally {
            inFlight.unlock()
        }
    }
}
