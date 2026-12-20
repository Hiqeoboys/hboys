package id.nama.hiqeo.feature.tracking.domain

import java.time.Instant
import kotlin.math.max
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.put

// Port 1:1 dari app/lib/features/tracking/application/tracking_session_checkpoint.dart.
// JSON sama dengan kunci SharedPreferences Flutter `hiqeo_tracking_session_checkpoint_v1`.

/** Rentang jeda manual untuk memutus segmen GPS saat pemulihan. */
data class TrackingPauseInterval(val pausedAtMs: Long, val resumedAtMs: Long? = null) {
    val pausedAtUtc: Instant get() = Instant.ofEpochMilli(pausedAtMs)
    val resumedAtUtc: Instant? get() = resumedAtMs?.let(Instant::ofEpochMilli)
}

/**
 * Sumber kebenaran status berjalan/jeda dan durasi aktif sesi.
 * `paused`: `activeDurationMs` membeku. `running`: `activeDurationMs + (now - lastResumedAtMs)`.
 */
data class TrackingSessionCheckpoint(
    val sessionId: String,
    val activityType: String,
    val status: String,
    val startedAtMs: Long,
    val activeDurationMs: Long,
    val lastResumedAtMs: Long?,
    val pausedAtMs: Long?,
    val totalPausedDurationMs: Long,
    val pauseIntervals: List<TrackingPauseInterval> = emptyList(),
    val ownerUserId: String? = null,
) {
    val isPaused: Boolean get() = status == STATUS_PAUSED
    val isRunning: Boolean get() = status == STATUS_RUNNING
    val startedAtUtc: Instant get() = Instant.ofEpochMilli(startedAtMs)
    val lastResumedAtUtc: Instant? get() = lastResumedAtMs?.let(Instant::ofEpochMilli)
    val pausedAtUtc: Instant? get() = pausedAtMs?.let(Instant::ofEpochMilli)

    fun currentActiveDurationMs(nowMs: Long): Long {
        if (isPaused) return activeDurationMs
        val resumed = lastResumedAtMs ?: return activeDurationMs
        return activeDurationMs + max(0, nowMs - resumed)
    }

    fun currentTotalPausedDurationMs(nowMs: Long): Long =
        if (isPaused && pausedAtMs != null) totalPausedDurationMs + max(0, nowMs - pausedAtMs) else totalPausedDurationMs

    fun pauseAt(nowMs: Long): TrackingSessionCheckpoint {
        if (isPaused) return this
        val locked = lastResumedAtMs?.let { max(0, nowMs - it) } ?: 0
        return copy(
            status = STATUS_PAUSED,
            activeDurationMs = activeDurationMs + locked,
            lastResumedAtMs = null,
            pausedAtMs = nowMs,
            pauseIntervals = pauseIntervals + TrackingPauseInterval(nowMs),
        )
    }

    fun resumeAt(nowMs: Long): TrackingSessionCheckpoint {
        if (isRunning) return this
        val pauseDelta = pausedAtMs?.let { max(0, nowMs - it) } ?: 0
        val intervals = pauseIntervals.toMutableList()
        if (intervals.isNotEmpty() && intervals.last().resumedAtMs == null) {
            intervals[intervals.lastIndex] = intervals.last().copy(resumedAtMs = nowMs)
        } else if (pausedAtMs != null) {
            intervals += TrackingPauseInterval(pausedAtMs, nowMs)
        }
        return copy(
            status = STATUS_RUNNING,
            lastResumedAtMs = nowMs,
            pausedAtMs = null,
            totalPausedDurationMs = totalPausedDurationMs + pauseDelta,
            pauseIntervals = intervals,
        )
    }

    fun toJson(): String = buildJsonObject {
        put("sessionId", sessionId)
        put("activityType", activityType)
        put("status", status)
        put("startedAtMs", startedAtMs)
        put("activeDurationMs", activeDurationMs)
        put("lastResumedAtMs", lastResumedAtMs)
        put("pausedAtMs", pausedAtMs)
        put("totalPausedDurationMs", totalPausedDurationMs)
        put(
            "pauseIntervals",
            buildJsonArray {
                pauseIntervals.forEach { iv ->
                    add(buildJsonObject { put("pausedAtMs", iv.pausedAtMs); put("resumedAtMs", iv.resumedAtMs) })
                }
            },
        )
        put("ownerUserId", ownerUserId)
    }.toString()

    companion object {
        const val STATUS_RUNNING = "running"
        const val STATUS_PAUSED = "paused"

        fun start(sessionId: String, activityType: String, startedAtMs: Long, ownerUserId: String? = null) = TrackingSessionCheckpoint(
            sessionId = sessionId,
            activityType = TrackingSession.normalizeActivityType(activityType),
            status = STATUS_RUNNING,
            startedAtMs = startedAtMs,
            activeDurationMs = 0,
            lastResumedAtMs = startedAtMs,
            pausedAtMs = null,
            totalPausedDurationMs = 0,
            ownerUserId = ownerUserId,
        )

        /** null bila JSON rusak atau tanpa sessionId/startedAtMs valid. */
        fun fromJson(raw: String): TrackingSessionCheckpoint? {
            val map = runCatching { Json.parseToJsonElement(raw).jsonObject }.getOrNull() ?: return null
            val sessionId = map.str("sessionId")?.trim()?.takeIf { it.isNotEmpty() } ?: return null
            val startedAtMs = map.num("startedAtMs")?.takeIf { it >= 0 } ?: return null
            val status = if (map.str("status")?.trim() == STATUS_PAUSED) STATUS_PAUSED else STATUS_RUNNING
            val activeDurationMs = max(0, map.num("activeDurationMs") ?: 0)
            val totalPausedDurationMs = max(0, map.num("totalPausedDurationMs") ?: 0)
            val pausedAtMs = if (status == STATUS_PAUSED) map.num("pausedAtMs") ?: (startedAtMs + activeDurationMs) else null
            val lastResumedAtMs = if (status == STATUS_PAUSED) null else map.num("lastResumedAtMs") ?: startedAtMs
            val intervals = (map["pauseIntervals"] as? JsonArray).orEmpty().mapNotNull { item ->
                val obj = item as? JsonObject ?: return@mapNotNull null
                val paused = obj.num("pausedAtMs")?.takeIf { it >= 0 } ?: return@mapNotNull null
                TrackingPauseInterval(paused, obj.num("resumedAtMs")?.takeIf { it >= paused })
            }.toMutableList()
            if (status == STATUS_PAUSED && pausedAtMs != null && (intervals.isEmpty() || intervals.last().resumedAtMs != null)) {
                intervals += TrackingPauseInterval(pausedAtMs)
            }
            return TrackingSessionCheckpoint(
                sessionId = sessionId,
                activityType = TrackingSession.normalizeActivityType(map.str("activityType")),
                status = status,
                startedAtMs = startedAtMs,
                activeDurationMs = activeDurationMs,
                lastResumedAtMs = lastResumedAtMs,
                pausedAtMs = pausedAtMs,
                totalPausedDurationMs = totalPausedDurationMs,
                pauseIntervals = intervals,
                ownerUserId = map.str("ownerUserId")?.trim(),
            )
        }

        private fun JsonObject.prim(key: String): JsonPrimitive? = (this[key] as? JsonPrimitive)?.takeIf { it !is JsonNull }
        private fun JsonObject.str(key: String): String? = prim(key)?.takeIf { it.isString }?.content
        private fun JsonObject.num(key: String): Long? = prim(key)?.takeIf { !it.isString }?.content?.toDoubleOrNull()?.toLong()
    }
}

