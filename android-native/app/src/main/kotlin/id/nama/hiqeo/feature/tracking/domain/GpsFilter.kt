package id.nama.hiqeo.feature.tracking.domain

import id.nama.hiqeo.BuildConfig
import id.nama.hiqeo.core.geo.distanceMeters
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import java.time.Duration
import java.time.Instant
import kotlin.math.max

// Port 1:1 dari app/lib/features/tracking/domain/gps_filter.dart.

/** Alasan sebuah fix tidak masuk rekaman. */
enum class FixRejectReason {
    /** Lokasi berasal dari provider mock / fake GPS. */
    Mocked,

    /** Akurasi horizontal lebih buruk dari ambang. */
    Accuracy,

    /** Timestamp sama atau lebih lama dari fix sebelumnya. */
    DuplicateTime,

    /** Kecepatan tersirat melampaui batas wajar (loncatan GPS). */
    Jump,

    /** Perpindahan terlalu kecil atau kecepatan terlalu lambat saat diam (goyangan GPS). */
    Jitter,
}

/**
 * Filter GPS: tolak mock, akurasi > [maxAccuracyM] (atau > [poorSignalAccuracyM] saat pemanasan
 * / setelah penolakan akurasi beruntun), timestamp duplikat, loncatan > [maxSpeedMps], dan
 * goyangan (perpindahan < [minMoveM] atau kecepatan EMA < [movingSpeedMps]).
 */
class GpsFilter(
    val maxAccuracyM: Double = 20.0,
    val poorSignalAccuracyM: Double = 35.0,
    val warmupDuration: Duration = Duration.ofSeconds(20),
    /** Kecepatan tersirat di atas ini dianggap lompatan GPS (pendaki ~1–2 m/s). */
    val maxSpeedMps: Double = 12.0,
    /** Lompatan di bawah jarak ini tidak diperiksa sebagai loncatan. */
    val minJumpMeters: Double = 20.0,
    /** Setelah sekian penolakan loncatan beruntun, titik baru dijadikan acuan baru. */
    val maxConsecutiveJumpRejects: Int = 5,
    val minMoveM: Double = 2.0,
    val movingSpeedMps: Double = 0.45,
    val speedEmaAlpha: Double = 0.45,
    val rejectMocked: Boolean = !BuildConfig.DEBUG,
) {
    private var last: TrackPoint? = null
    private var firstFixAt: Instant? = null
    private var lastSeenAt: Instant? = null
    private var lastStationaryAt: Instant? = null
    private var jumpRejects = 0
    private var accuracyRejects = 0

    val lastAccepted: TrackPoint? get() = last
    var smoothedSpeedMps: Double? = null
        private set

    /** `null` bila diterima, selain itu alasan penolakan. Titik acuan hanya maju untuk fix bergerak yang diterima. */
    fun evaluate(p: TrackPoint): FixRejectReason? {
        if (rejectMocked && p.isMocked) return FixRejectReason.Mocked
        val first = firstFixAt ?: p.timestampUtc.also { firstFixAt = it }
        val inWarmup = Duration.between(first, p.timestampUtc) <= warmupDuration
        val previousSeen = lastSeenAt
        if (previousSeen != null && !p.timestampUtc.isAfter(previousSeen)) return FixRejectReason.DuplicateTime
        lastSeenAt = p.timestampUtc

        val allowPoorFallback = inWarmup || accuracyRejects >= 2
        val accuracyLimit = if (allowPoorFallback) poorSignalAccuracyM else maxAccuracyM
        if (!p.accuracyM.isFinite() || p.accuracyM < 0 || p.accuracyM > accuracyLimit) {
            accuracyRejects++
            return FixRejectReason.Accuracy
        }
        accuracyRejects = 0

        val previous = last
        if (previous != null) {
            val dt = millisBetween(previous.timestampUtc, p.timestampUtc) / 1000.0
            if (dt <= 0) return FixRejectReason.DuplicateTime
            val d = distanceMeters(previous.position, p.position)
            val implicitSpeed = d / dt
            if (d > minJumpMeters && implicitSpeed > maxSpeedMps && jumpRejects < maxConsecutiveJumpRejects) {
                jumpRejects++
                return FixRejectReason.Jump
            }
            // Jeda sejak fix diam terakhir agar pengguna yang mulai berjalan lagi langsung terbaca kecepatannya.
            val stationaryAt = lastStationaryAt
            val moveDt = if (stationaryAt != null && p.timestampUtc.isAfter(stationaryAt)) {
                max(1.0, millisBetween(stationaryAt, p.timestampUtc) / 1000.0)
            } else {
                dt
            }
            val moveImplicitSpeed = max(implicitSpeed, d / moveDt)
            val sensorSpeed = p.speedMps?.takeIf { it.isFinite() && it >= 0 }
            val rawSpeed = when {
                sensorSpeed == null -> moveImplicitSpeed
                // Android sering melaporkan speed 0.0 pada langkah awal; jangan potong kecepatan implisit.
                sensorSpeed == 0.0 -> if (d < minMoveM) 0.0 else moveImplicitSpeed
                else -> 0.5 * sensorSpeed + 0.5 * moveImplicitSpeed
            }
            val prevEma = smoothedSpeedMps
            smoothedSpeedMps = if (prevEma == null || (prevEma < movingSpeedMps && rawSpeed >= movingSpeedMps && d >= minMoveM)) {
                rawSpeed
            } else {
                prevEma + speedEmaAlpha * (rawSpeed - prevEma)
            }
            val ema = smoothedSpeedMps!!
            val slowValidMove = d >= minMoveM * 2.5 && moveImplicitSpeed <= maxSpeedMps
            if (!slowValidMove && (d < minMoveM || ema < movingSpeedMps)) {
                if (d < minMoveM) lastStationaryAt = p.timestampUtc
                if (d < minMoveM && rawSpeed < movingSpeedMps) smoothedSpeedMps = ema * (1.0 - speedEmaAlpha)
                return FixRejectReason.Jitter
            }
        } else {
            p.speedMps?.takeIf { it.isFinite() && it >= 0 }?.let { smoothedSpeedMps = it }
        }
        jumpRejects = 0
        lastStationaryAt = null
        last = p
        return null
    }

    fun accept(p: TrackPoint): TrackPoint? = if (evaluate(p) == null) p else null

    /** Memutus segmen setelah jeda manual agar fix pertama pasca lanjut tidak dianggap loncatan. */
    fun breakSegment() {
        last = null
        lastSeenAt = null
        lastStationaryAt = null
        jumpRejects = 0
        accuracyRejects = 0
        smoothedSpeedMps = null
    }

    fun reset() {
        breakSegment()
        firstFixAt = null
    }
}

/** Selisih milidetik terpotong seperti `Duration.inMilliseconds` Dart. */
internal fun millisBetween(from: Instant, to: Instant): Long = Duration.between(from, to).toMillis()
