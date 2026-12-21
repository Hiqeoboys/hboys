package id.nama.hiqeo.feature.tracking.application

/**
 * Sinyal pencapaian per sesi (port `_onLiveClockTick` + `_monotonicMovingStopwatch` Flutter), dihitung dari jam
 * monotonik antar-update runtime, jadi tidak terpengaruh jam dinding yang diubah:
 * - aktif: waktu merekam di luar jeda (Flutter memakainya sebagai "moving" anti-curang),
 * - offline: waktu saat sampel konektivitas terakhir tanpa internet (sampel di update pertama lalu tiap 15 detik),
 * - backtracking: waktu merekam saat mode turun aktif.
 * Sesi yang dipulihkan setelah proses mati kehilangan jam aktifnya, jadi [activeSecondsOrNull] null di kasus itu.
 */
class SessionSignals(private val elapsedMs: () -> Long, private val isOnline: () -> Boolean) {
    private var lastMs: Long? = null
    private var lastSampleMs: Long? = null
    private var offline = false
    private var activeMs = 0L
    private var offlineMs = 0L
    private var backtrackingMs = 0L
    private var reliable = true
    var offlineMapDownloaded = false
        private set

    fun reset(offlineMapDownloaded: Boolean, recovered: Boolean = false) {
        lastMs = null
        lastSampleMs = null
        offline = false
        activeMs = 0
        offlineMs = 0
        backtrackingMs = 0
        reliable = !recovered
        this.offlineMapDownloaded = offlineMapDownloaded
    }

    fun onUpdate(paused: Boolean, descentActive: Boolean) {
        val now = elapsedMs()
        val last = lastMs
        lastMs = now
        if (last != null && !paused) {
            val dt = (now - last).coerceAtLeast(0)
            activeMs += dt
            if (offline) offlineMs += dt
            if (descentActive) backtrackingMs += dt
        }
        val sampled = lastSampleMs
        if (sampled == null || now - sampled >= SAMPLE_INTERVAL_MS) {
            lastSampleMs = now
            offline = !isOnline()
        }
    }

    val activeSecondsOrNull: Int? get() = (activeMs / 1000).toInt().takeIf { reliable && it > 0 }
    val offlineSeconds: Int get() = (offlineMs / 1000).toInt()
    val backtrackingSeconds: Int get() = (backtrackingMs / 1000).toInt()

    private companion object {
        const val SAMPLE_INTERVAL_MS = 15_000L
    }
}
