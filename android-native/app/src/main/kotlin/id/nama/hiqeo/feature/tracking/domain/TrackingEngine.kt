package id.nama.hiqeo.feature.tracking.domain

import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.core.geo.distanceMeters
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import java.time.Duration
import java.time.Instant
import kotlin.math.max

// Port 1:1 dari app/lib/features/tracking/domain/tracking_engine.dart.

data class TrackingSnapshot(
    val distanceM: Double,
    val movingTime: Duration,
    val elapsed: Duration,
    val gainM: Double,
    val lossM: Double,
    val isMoving: Boolean,
    val lastPoint: TrackPoint,
    /** Detik per km dari jendela geser 10–15 detik (EMA). */
    val paceSecPerKm: Double? = null,
    /** Pace rata-rata total, null < 30 m. */
    val averagePaceSecPerKm: Double? = null,
    /** Meter per jam (positif = naik); null bila jendela belum tercapai, 0 saat diam/datar. */
    val verticalSpeedMph: Double? = null,
    /** Energi terkumpul per kg berat badan (ACSM). */
    val kcalPerKg: Double = 0.0,
)

/** Menggabungkan filter GPS, jarak, elevasi, pace, kecepatan vertikal, kalori, dan auto-pause. */
class TrackingEngine(
    private val filter: GpsFilter = GpsFilter(),
    private val distance: DistanceCalculator = DistanceCalculator(),
    useBarometer: Boolean = false,
    private val elevation: ElevationProcessor = ElevationProcessor(useBarometer = useBarometer),
    private val autoPause: AutoPauseDetector = AutoPauseDetector(),
) {
    private val altitude = AltitudeSmoother()
    private val pace = PaceEstimator()
    private val vertical = VerticalSpeedEstimator()
    private val grade = GradeEstimator()
    private val kcal = KcalAccumulator()
    val diagnostics = TrackingDiagnostics()

    private var startedAt: Instant? = null
    private var activeDurationMs = 0L
    private var lastResumedAtMs: Long? = null
    private var pausedAtMs: Long? = null
    private var totalPausedDurationMs = 0L
    private var rejectFixesBeforeUtc: Instant? = null
    private var prev: TrackPoint? = null
    private var lastElevationAnchor: LatLng? = null
    private var hasElevationBaseline = false

    /** Potret dari fix valid terakhir (null bila belum ada). */
    var latestSnapshot: TrackingSnapshot? = null
        private set

    val isManuallyPaused: Boolean get() = pausedAtMs != null
    val pausedDuration: Duration get() = Duration.ofMillis(totalPausedDurationMs)
    val lockedActiveDurationMs: Long get() = activeDurationMs

    private fun breakAllSegments() {
        autoPause.onManualPause()
        distance.breakSegment()
        elevation.breakSegment()
        filter.breakSegment()
        kcal.breakSegment()
        altitude.breakSegment()
        pace.breakSegment()
        vertical.breakSegment()
        grade.breakSegment()
        lastElevationAnchor = null
        prev = null
    }

    private fun frozenSnapshot(prevSnapshot: TrackingSnapshot) = TrackingSnapshot(
        distanceM = distance.totalMeters,
        movingTime = autoPause.movingTime,
        elapsed = Duration.ofMillis(activeDurationMs),
        gainM = elevation.gainMeters,
        lossM = elevation.lossMeters,
        isMoving = false,
        lastPoint = prevSnapshot.lastPoint,
        paceSecPerKm = null,
        averagePaceSecPerKm = prevSnapshot.averagePaceSecPerKm,
        verticalSpeedMph = 0.0,
        kcalPerKg = kcal.kcalPerKg,
    )

    /** Menyinkronkan jam internal dari checkpoint (start/pause/resume/recovery). */
    fun initializeClock(
        startedAtUtc: Instant,
        activeDurationMs: Long = 0,
        lastResumedAtUtc: Instant? = null,
        pausedAtUtc: Instant? = null,
        totalPausedDurationMs: Long = 0,
        rejectFixesBeforeUtc: Instant? = null,
    ) {
        startedAt = startedAtUtc
        this.activeDurationMs = max(0, activeDurationMs)
        this.totalPausedDurationMs = max(0, totalPausedDurationMs)
        this.rejectFixesBeforeUtc = rejectFixesBeforeUtc
        if (pausedAtUtc != null) {
            pausedAtMs = pausedAtUtc.toEpochMilli()
            lastResumedAtMs = null
            breakAllSegments()
            latestSnapshot?.let { latestSnapshot = frozenSnapshot(it) }
        } else {
            pausedAtMs = null
            lastResumedAtMs = (lastResumedAtUtc ?: startedAtUtc).toEpochMilli()
        }
    }

    /** Durasi aktif (membeku saat jeda). */
    fun activeDurationMsAt(nowUtc: Instant): Long {
        if (pausedAtMs != null) return activeDurationMs
        val resumed = lastResumedAtMs ?: return 0
        val delta = nowUtc.toEpochMilli() - resumed
        return activeDurationMs + if (delta > 0) delta else 0
    }

    fun activeElapsedAt(nowUtc: Instant): Duration = Duration.ofMillis(activeDurationMsAt(nowUtc))

    /** Jeda manual: memutus seluruh estimator gerak/jarak/elevasi. */
    fun pause(nowUtc: Instant) {
        if (pausedAtMs != null) return
        val nowMs = nowUtc.toEpochMilli()
        lastResumedAtMs?.let { resumed -> (nowMs - resumed).takeIf { it > 0 }?.let { activeDurationMs += it } }
        pausedAtMs = nowMs
        lastResumedAtMs = null
        breakAllSegments()
        latestSnapshot?.let { latestSnapshot = frozenSnapshot(it) }
    }

    /** Lanjut setelah jeda manual: tambah durasi jeda dan mulai segmen baru. */
    fun resume(nowUtc: Instant) {
        val paused = pausedAtMs ?: return
        val nowMs = nowUtc.toEpochMilli()
        (nowMs - paused).takeIf { it > 0 }?.let { totalPausedDurationMs += it }
        pausedAtMs = null
        lastResumedAtMs = nowMs
        rejectFixesBeforeUtc = nowUtc
        breakAllSegments()
    }

    private fun averagePace() = PaceEstimator.computeAveragePaceSecPerKm(distance.totalMeters, autoPause.movingTime.seconds.toInt())

    private fun withAltitude(raw: TrackPoint, alt: Double?) = if (alt != null) raw.copy(altitudeM = alt) else raw

    /** Fix yang tidak lolos movement gate (jitter/diam) membekukan jarak, waktu bergerak, dan elevasi. */
    fun onFix(raw: TrackPoint): TrackingSnapshot? {
        if (pausedAtMs != null) return null
        rejectFixesBeforeUtc?.let { if (raw.timestampUtc.isBefore(it)) return null }
        val reason = filter.evaluate(raw)
        diagnostics.record(raw, reason)
        if (reason != null && reason != FixRejectReason.Jitter) return null
        val t = raw.timestampUtc
        if (startedAt == null) {
            startedAt = t
            if (lastResumedAtMs == null) lastResumedAtMs = t.toEpochMilli()
        }

        if (reason != null) {
            val rawSpeed = raw.speedMps?.takeIf { it.isFinite() } ?: impliedSpeed(raw)
            val filterSpeed = filter.smoothedSpeedMps ?: rawSpeed
            val distFromAccepted = filter.lastAccepted?.let { distanceMeters(it.position, raw.position) } ?: 0.0
            val waitingStepWhileMoving = autoPause.isMoving && rawSpeed >= filter.movingSpeedMps &&
                filterSpeed >= filter.movingSpeedMps && distFromAccepted >= 1.0
            if (waitingStepWhileMoving) {
                // Langkah di antara fix saat berjalan stabil: pertahankan movingTime & pace, kunci jarak & elevasi.
                autoPause.update(t, filterSpeed)
                prev = raw
                latestSnapshot = TrackingSnapshot(
                    distanceM = distance.totalMeters,
                    movingTime = autoPause.movingTime,
                    elapsed = activeElapsedAt(t),
                    gainM = elevation.gainMeters,
                    lossM = elevation.lossMeters,
                    isMoving = autoPause.isMoving,
                    lastPoint = withAltitude(raw, altitude.value),
                    paceSecPerKm = pace.paceSecPerKm,
                    averagePaceSecPerKm = averagePace(),
                    verticalSpeedMph = vertical.metersPerHour,
                    kcalPerKg = kcal.kcalPerKg,
                )
                return null
            }
            // Diam / jitter nyata: menggoyang HP saat berhenti selalu 0 m.
            autoPause.onStationaryFix(t)
            pace.add(t, distance.totalMeters, isMoving = false)
            vertical.markStationary()
            prev = raw
            latestSnapshot = TrackingSnapshot(
                distanceM = distance.totalMeters,
                movingTime = autoPause.movingTime,
                elapsed = activeElapsedAt(t),
                gainM = elevation.gainMeters,
                lossM = elevation.lossMeters,
                isMoving = false,
                lastPoint = withAltitude(raw, altitude.value),
                paceSecPerKm = null,
                averagePaceSecPerKm = averagePace(),
                verticalSpeedMph = 0.0,
                kcalPerKg = kcal.kcalPerKg,
            )
            return null
        }

        val rawSpeed = raw.speedMps?.takeIf { it.isFinite() } ?: impliedSpeed(raw)
        val effectiveSpeed = filter.smoothedSpeedMps?.takeIf { it > 0 } ?: rawSpeed
        distance.add(raw)
        val totalDistance = distance.totalMeters
        autoPause.update(t, effectiveSpeed)
        prev = raw
        val moving = autoPause.isMoving
        pace.add(t, totalDistance, instantSpeedMps = raw.speedMps, isMoving = moving)
        val paceSpeed = pace.speedMps ?: effectiveSpeed

        var smoothAlt = altitude.value
        val alt = raw.altitudeM
        val horizontalOk = raw.accuracyM.isFinite() && raw.accuracyM >= 0 && raw.accuracyM <= altitude.maxHorizontalAccuracyM
        val verticalOk = raw.altitudeAccuracyM.let { it == null || (it.isFinite() && it <= altitude.maxAccuracyM) }
        val horizFromEleAnchor = lastElevationAnchor?.let { distanceMeters(it, raw.position) } ?: 0.0
        val elevationUnlocked = !hasElevationBaseline || (moving && effectiveSpeed >= 0.4 && horizFromEleAnchor >= 4.0)
        if (elevationUnlocked && alt != null && alt.isFinite() && horizontalOk && verticalOk) {
            smoothAlt = altitude.addIfValid(alt, raw.altitudeAccuracyM, raw.accuracyM)
            if (smoothAlt != null) {
                lastElevationAnchor = raw.position
                hasElevationBaseline = true
                elevation.add(smoothAlt, totalDistance)
                vertical.add(t, smoothAlt, totalDistance, paceSpeed)
                grade.add(t, totalDistance, smoothAlt)
            }
        } else if (!moving) {
            vertical.markStationary()
        }
        kcal.add(t, if (moving) pace.speedMps ?: effectiveSpeed else 0.0, grade.grade)

        val snapshot = TrackingSnapshot(
            distanceM = totalDistance,
            movingTime = autoPause.movingTime,
            elapsed = activeElapsedAt(t),
            gainM = elevation.gainMeters,
            lossM = elevation.lossMeters,
            isMoving = moving,
            lastPoint = withAltitude(raw, smoothAlt),
            paceSecPerKm = pace.paceSecPerKm,
            averagePaceSecPerKm = averagePace(),
            verticalSpeedMph = vertical.metersPerHour,
            kcalPerKg = kcal.kcalPerKg,
        )
        latestSnapshot = snapshot
        return snapshot
    }

    private fun impliedSpeed(p: TrackPoint): Double {
        val previous = prev ?: return 0.0
        val dt = millisBetween(previous.timestampUtc, p.timestampUtc) / 1000.0
        if (dt <= 0) return 0.0
        return distanceMeters(previous.position, p.position) / dt
    }
}
