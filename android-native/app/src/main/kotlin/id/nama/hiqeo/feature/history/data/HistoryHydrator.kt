package id.nama.hiqeo.feature.history.data

import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.HikeApi
import id.nama.hiqeo.core.network.apiCall
import id.nama.hiqeo.data.AccountPrefs
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionStatus
import id.nama.hiqeo.feature.tracking.domain.decodeSimplifiedRoutePolyline
import id.nama.hiqeo.feature.tracking.domain.isSessionValidForPersistence
import id.nama.hiqeo.feature.tracking.domain.isValidSessionDistance
import java.time.Instant
import java.time.OffsetDateTime
import kotlin.math.abs
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonArray

/**
 * Port `HikeSyncOutboxWorker.pullFromCloud` Flutter: tarik `GET /v1/hikes` lalu gabungkan ke Room. Sesi baru disimpan
 * beserta titik dari `route_polyline_b64`; sesi yang sudah ada hanya dilengkapi (nama gunung, puncak, elevasi maks).
 * Setelah berhasil, `history_hydrated_<userId>` diset supaya sync pencapaian (full replace) tidak menghapus lencana lama.
 */
class HistoryHydrator(
    private val api: HikeApi,
    private val repository: TrackingRepository,
    private val json: Json,
    private val prefs: AccountPrefs,
    private val currentUserId: () -> String?,
    private val mountainDisplayName: (mountainId: String?, trailId: String?) -> String?,
) {
    private val mutex = Mutex()

    /** Jumlah sesi yang ditambah atau diperbarui. Melempar [ApiException] bila offline atau server menolak. */
    suspend fun hydrate(): Int = mutex.withLock {
        val userId = currentUserId() ?: return 0
        val items = apiCall(json) { api.list() }["items"]?.jsonArray.orEmpty().mapNotNull { it as? JsonObject }
        // Akun bisa keluar selama request berjalan; jangan tulis baris akun lama ke pemilik baru.
        if (currentUserId() != userId) return 0
        val local = repository.watchSessions().first()
        var changed = 0
        for (raw in items) {
            val remote = sessionFromRemoteRow(raw, userId) ?: continue
            if (!isSessionValidForPersistence(remote)) continue
            val existing = findMatching(local, remote, matchMovingSeconds = true)
            if (existing == null) {
                repository.saveSession(remote)
                // shortcut: fallback `route_points` Flutter dilewati karena GET /v1/hikes tidak memilih kolom itu; tambah bila backend mengirimnya.
                decodeSimplifiedRoutePolyline(raw.string("route_polyline_b64"), remote.startedAtUtc).forEach { repository.addPoint(remote.id, it) }
                changed++
                continue
            }
            val merged = existing.copy(
                reachedSummit = !existing.isJogging && (existing.reachedSummit || remote.reachedSummit),
                mountainId = existing.mountainId?.takeIf { it.isNotBlank() } ?: remote.mountainId,
                mountainName = existing.mountainName?.takeIf { it.isNotBlank() } ?: remote.mountainName,
                trailName = existing.trailName?.takeIf { it.isNotBlank() } ?: remote.trailName,
                maxElevationM = maxPositive(existing.maxElevationM, remote.maxElevationM),
                caloriesKcal = existing.caloriesKcal ?: remote.caloriesKcal,
                steps = existing.steps ?: remote.steps,
                ownerUserId = userId,
                localUuid = existing.effectiveLocalUuid,
                syncStatus = TrackingSession.SYNC_SYNCED,
            )
            if (merged != existing) {
                repository.saveSession(merged)
                changed++
            }
        }
        prefs.setHistoryHydrated(userId)
        changed
    }

    internal fun sessionFromRemoteRow(raw: JsonObject, ownerUserId: String): TrackingSession? {
        val localUuid = raw.string("local_uuid")?.trim()
        val id = raw.string("id")?.trim()?.takeIf { it.isNotEmpty() } ?: localUuid?.takeIf { it.isNotEmpty() } ?: return null
        val startedAt = raw.instant("started_at") ?: return null
        val activity = TrackingSession.normalizeActivityType(raw.string("activity_type"))
        val jogging = activity == TrackingSession.ACTIVITY_JOGGING
        val source = TrackingSession.normalizeSource(raw.string("source"))
        val mountainId = if (jogging) null else raw.string("mountain_id")
        val rawTrailId = raw.string("trail_id")
        var mountainName = if (jogging) null else raw.string("mountain_name")
        if (!jogging && mountainName?.trim()?.lowercase().let { it.isNullOrEmpty() || it == "pendakian" || it == "pendakian gunung" }) {
            mountainName = mountainDisplayName(mountainId, rawTrailId) ?: mountainName
        }
        val distance = raw.double("distance_m") ?: 0.0
        fun hikeOnly(key: String) = if (jogging) null else raw.double(key)
        return TrackingSession(
            id = id,
            startedAtUtc = startedAt,
            endedAtUtc = raw.instant("ended_at") ?: startedAt,
            trailId = rawTrailId,
            distanceM = distance,
            movingSeconds = raw.double("moving_seconds")?.toInt() ?: 0,
            elevationGainM = raw.double("elevation_gain_m") ?: 0.0,
            elevationLossM = raw.double("elevation_loss_m") ?: 0.0,
            status = TrackingSessionStatus.Completed,
            reachedSummit = !jogging && raw.bool("reached_summit") == true,
            mountainId = mountainId,
            mountainName = mountainName,
            trailName = if (jogging && source != TrackingSession.SOURCE_STRAVA) null else raw.string("trail_name"),
            activityType = activity,
            source = source,
            ownerUserId = ownerUserId,
            localUuid = localUuid?.takeIf { it.isNotEmpty() } ?: id,
            syncStatus = TrackingSession.SYNC_SYNCED,
            maxElevationM = hikeOnly("max_elevation_m")?.takeIf { it.isFinite() && it > 0 },
            caloriesKcal = (raw.double("calories") ?: raw.double("calories_kcal"))?.takeIf { it.isFinite() && it >= 0 },
            steps = raw.double("steps")?.toInt()?.takeIf { it >= 0 },
            trailDistanceM = hikeOnly("trail_distance_m"),
            startDistanceM = hikeOnly("start_distance_m"),
            summitDistanceM = hikeOnly("summit_distance_m"),
            startToleranceM = hikeOnly("start_tolerance_m"),
            summitToleranceM = hikeOnly("summit_tolerance_m"),
            leaderboardEligible = !jogging && source != TrackingSession.SOURCE_STRAVA && raw.bool("leaderboard_eligible") == true &&
                isValidSessionDistance(activity, distance),
        )
    }

    private fun maxPositive(a: Double?, b: Double?): Double? {
        val x = a?.takeIf { it.isFinite() && it > 0 }
        val y = b?.takeIf { it.isFinite() && it > 0 }
        return if (x == null) y else if (y == null) x else maxOf(x, y)
    }

    private fun JsonObject.primitive(key: String) = this[key] as? JsonPrimitive

    private fun JsonObject.string(key: String): String? = primitive(key)?.takeIf { it.isString }?.content

    private fun JsonObject.double(key: String): Double? = primitive(key)?.doubleOrNull

    private fun JsonObject.bool(key: String): Boolean? = primitive(key)?.booleanOrNull

    /** Postgres mengirim `2026-11-01T07:00:00.000Z` atau dengan offset `+07:00`. */
    private fun JsonObject.instant(key: String): Instant? =
        string(key)?.let { runCatching { OffsetDateTime.parse(it).toInstant() }.getOrNull() }

    companion object {
        /**
         * Pencocok sesi lokal vs remote (dipakai bersama oleh [HistoryHydrator] dan [CloudBackupSyncer]):
         * cocok bila `id`/`local_uuid` sama, atau waktu mulai berselisih ≤ 5 detik (dan durasi bergerak ±5 detik bila diminta).
         */
        fun findMatching(
            local: List<TrackingSession>,
            candidate: TrackingSession,
            matchMovingSeconds: Boolean = true,
        ): TrackingSession? {
            val idMatch = local.firstOrNull {
                it.id == candidate.id || it.effectiveLocalUuid == candidate.id ||
                    it.id == candidate.effectiveLocalUuid || it.effectiveLocalUuid == candidate.effectiveLocalUuid
            }
            if (idMatch != null) return idMatch
            return local.firstOrNull {
                abs(it.startedAtUtc.epochSecond - candidate.startedAtUtc.epochSecond) <= 5 &&
                    (!matchMovingSeconds || abs(it.movingSeconds - candidate.movingSeconds) <= 5)
            }
        }
    }
}
