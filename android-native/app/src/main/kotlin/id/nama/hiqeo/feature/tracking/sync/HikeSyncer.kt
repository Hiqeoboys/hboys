package id.nama.hiqeo.feature.tracking.sync

import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.HikeApi
import id.nama.hiqeo.core.network.apiCall
import id.nama.hiqeo.feature.tracking.data.RoomTrackingRepository
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.Json

enum class FlushResult {
    /** Tidak ada lagi sesi pending (atau semua yang gagal permanen sudah ditandai `failed`). */
    Done,

    /** Galat sementara (offline, timeout, 408, 429, 5xx): coba lagi lewat WorkManager. */
    Retry,

    /** Tidak bisa sinkron sampai pengguna masuk lagi atau API diatur: jangan diulang otomatis. */
    Blocked,
}

/**
 * Mengirim sesi selesai yang belum tersinkron ke `POST /v1/hikes/sync`, satu sesi per request.
 * 4xx selain 401/408/429 permanen: sesi ditandai `failed` agar tidak diulang terus. 403 hanya muncul
 * untuk impor Strava (STRAVA_IMPORT_LIMIT_REACHED), jadi juga permanen.
 */
class HikeSyncer(
    private val repository: RoomTrackingRepository,
    private val api: HikeApi,
    private val json: Json,
    private val isSignedIn: () -> Boolean,
    private val catalogName: (mountainId: String?, trailId: String?) -> String?,
    private val onSessionSynced: suspend (id.nama.hiqeo.feature.tracking.domain.TrackingSession) -> Unit = {},
) {
    constructor(
        repository: RoomTrackingRepository,
        api: HikeApi,
        json: Json,
        tokenStore: TokenStore,
        catalogName: (String?, String?) -> String?,
        onSessionSynced: suspend (id.nama.hiqeo.feature.tracking.domain.TrackingSession) -> Unit = {},
    ) : this(repository, api, json, { tokenStore.current() != null }, catalogName, onSessionSynced)

    private val mutex = Mutex()

    suspend fun flushPending(): FlushResult = mutex.withLock {
        if (!isSignedIn()) return FlushResult.Blocked
        for (session in repository.pendingSyncSessions()) {
            val payload = buildHikeSyncPayload(session, repository.points(session.id), resolveMountainName(session, catalogName))
            try {
                apiCall(json) { api.sync(payload) }
                repository.markSessionSynced(session.id, session.effectiveLocalUuid)
                onSessionSynced(session)
            } catch (e: ApiException) {
                when (classify(e)) {
                    FlushResult.Done -> repository.markSessionFailed(session.id, session.effectiveLocalUuid)
                    FlushResult.Retry -> return FlushResult.Retry
                    FlushResult.Blocked -> return FlushResult.Blocked
                }
            }
        }
        FlushResult.Done
    }

    companion object {
        /** Done = gagal permanen untuk sesi ini saja; lanjut ke sesi berikutnya. */
        fun classify(e: ApiException): FlushResult = when {
            e.code == "API_NOT_CONFIGURED" -> FlushResult.Blocked
            e.statusCode == 401 -> FlushResult.Blocked
            e.statusCode == 0 || e.statusCode == 408 || e.statusCode == 429 || e.statusCode >= 500 -> FlushResult.Retry
            e.statusCode in 400..499 -> FlushResult.Done
            else -> FlushResult.Retry
        }
    }
}
