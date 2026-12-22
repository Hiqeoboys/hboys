package id.nama.hiqeo.feature.safety.data

import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.SafetyApi
import id.nama.hiqeo.core.network.SosActivateResponse
import id.nama.hiqeo.core.network.apiCall
import id.nama.hiqeo.data.db.SafetyDao
import id.nama.hiqeo.data.db.SosSyncQueueEntity
import id.nama.hiqeo.data.db.SosSyncQueueEntity.Companion.ACTION_ACTIVATE
import id.nama.hiqeo.data.db.SosSyncQueueEntity.Companion.ACTION_CANCEL
import id.nama.hiqeo.feature.safety.domain.SOS_MESSAGE_MAX
import id.nama.hiqeo.feature.safety.domain.SosCategory
import id.nama.hiqeo.feature.safety.domain.SosFix
import id.nama.hiqeo.feature.safety.domain.sosRetryDelaySeconds
import id.nama.hiqeo.feature.tracking.sync.FlushResult
import id.nama.hiqeo.feature.tracking.sync.HikeSyncer
import java.time.Duration
import java.time.Instant
import kotlin.math.roundToInt
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** Kunci yang diterima skema zod `.strict()` `/v1/sos/activate`. Flutter juga mengirim `author_id`/`status` dan ditolak. */
val SOS_ACTIVATE_ALLOWED_KEYS = setOf(
    "id", "category", "lat", "lon", "accuracy_m", "altitude_m", "battery_pct", "sos_mode", "area_label",
    "local_time_hhmm", "mountain_name", "message", "created_at", "signature",
)

/** Mode native selalu `solo_hike`: geser SOS hanya aktif saat sesi mendaki/turun (paritas Flutter). */
const val SOS_MODE_SOLO_HIKE = "solo_hike"

fun buildSosActivatePayload(
    id: String,
    category: SosCategory,
    fix: SosFix,
    batteryPercent: Int?,
    mountainName: String?,
    message: String,
    createdAt: Instant,
    localTimeHhmm: String,
): JsonObject = buildJsonObject {
    put("id", id)
    put("category", category.code)
    put("lat", fix.lat)
    put("lon", fix.lon)
    fix.accuracyM?.takeIf { it.isFinite() && it >= 0 }?.let { put("accuracy_m", it.roundToInt()) }
    fix.altitudeM?.takeIf { it.isFinite() }?.let { put("altitude_m", it) }
    batteryPercent?.takeIf { it in 0..100 }?.let { put("battery_pct", it) }
    put("sos_mode", SOS_MODE_SOLO_HIKE)
    put("local_time_hhmm", localTimeHhmm.take(16))
    mountainName?.trim()?.takeIf { it.isNotEmpty() }?.let { put("mountain_name", it.take(160)) }
    put("message", message.take(SOS_MESSAGE_MAX))
    put("created_at", createdAt.toString())
}

sealed interface SosSendResult {
    data class Accepted(val response: SosActivateResponse) : SosSendResult

    /** Gagal sementara (offline, timeout, 429, 5xx) atau sesi habis: tersimpan di antrean. */
    data object Queued : SosSendResult

    /** Ditolak permanen (400/403); tidak diulang. */
    data class Rejected(val message: String) : SosSendResult

    /** Tamu: tidak ada server, hanya log lokal. */
    data object LocalOnly : SosSendResult
}

sealed interface SosSyncEvent {
    val sosId: String

    data class Activated(override val sosId: String, val response: SosActivateResponse) : SosSyncEvent
    data class Rejected(override val sosId: String, val message: String) : SosSyncEvent
    data class Cancelled(override val sosId: String) : SosSyncEvent
}

/**
 * Kirim SOS ke server: selalu dicoba langsung dulu, baru masuk `sos_sync_queue` + [SosSyncWorker].
 * Satu mutex untuk kirim langsung, batal, dan flush, supaya batal tidak pernah balapan dengan aktivasi yang sedang dikirim.
 */
class SosSyncer(
    private val dao: SafetyDao,
    private val api: SafetyApi,
    private val json: Json,
    private val isSignedIn: () -> Boolean,
    private val scheduleRetry: (delaySeconds: Long) -> Unit,
    private val clock: () -> Instant = Instant::now,
) {
    private val mutex = Mutex()
    private val mutableEvents = MutableSharedFlow<SosSyncEvent>(extraBufferCapacity = 16)
    val events: SharedFlow<SosSyncEvent> = mutableEvents.asSharedFlow()

    suspend fun activate(sosId: String, payload: JsonObject): SosSendResult = mutex.withLock {
        if (!isSignedIn()) return SosSendResult.LocalOnly
        val failure = try {
            val response = withTimeoutOrNull(ACTIVATE_TIMEOUT) { apiCall(json) { api.activate(payload) } }
            if (response != null) return SosSendResult.Accepted(response)
            null
        } catch (e: ApiException) {
            e
        }
        if (failure != null && HikeSyncer.classify(failure) == FlushResult.Done) return SosSendResult.Rejected(failure.message.orEmpty())
        queue(SosSyncQueueEntity(sosId, ACTION_ACTIVATE, payload.toString(), clock(), attempts = 1), failure)
        SosSendResult.Queued
    }

    /**
     * Aktivasi yang masih antre dihapus, tetapi batal tetap dikirim: server bisa sudah menerima SOS walau jawabannya tidak
     * sampai, dan tanpa batal pendaki sekitar terus melihat SOS aktif. Server yang tidak mengenal SOS ini menjawab 404.
     */
    suspend fun cancel(sosId: String) {
        // Tanpa fix GPS barisnya belum ada: tidak pernah dikirim, dan mengantrekannya melanggar foreign key.
        if (dao.sosEvent(sosId) == null) return
        dao.markSosCancelled(sosId, clock())
        mutex.withLock {
            val pending = dao.queueItem(sosId)
            if (pending?.action == ACTION_ACTIVATE) dao.deleteQueue(sosId)
            if (!isSignedIn()) return
            val failure = try {
                withTimeoutOrNull(CANCEL_TIMEOUT) { sendCancel(sosId) } ?: throw ApiException(504, "REQUEST_TIMEOUT", "Koneksi ke server habis waktu.")
                null
            } catch (e: ApiException) {
                e
            }
            when {
                failure == null -> {
                    dao.deleteQueue(sosId)
                    mutableEvents.tryEmit(SosSyncEvent.Cancelled(sosId))
                }
                // 400/403: server tidak akan pernah menerima batal ini, jadi tidak diantre.
                HikeSyncer.classify(failure) != FlushResult.Done ->
                    queue(SosSyncQueueEntity(sosId, ACTION_CANCEL, "{}", clock(), attempts = (pending?.attempts ?: 0) + 1), failure)
            }
        }
    }

    suspend fun flush(): FlushResult = mutex.withLock {
        if (!isSignedIn()) return FlushResult.Blocked
        val now = clock()
        for (item in dao.queue()) {
            if (Duration.between(item.queuedAtUtc, now) > MAX_QUEUE_AGE) {
                dao.deleteQueue(item.sosId)
                continue
            }
            try {
                if (item.action == ACTION_ACTIVATE) {
                    val response = apiCall(json) { api.activate(json.decodeFromString<JsonObject>(item.payloadJson)) }
                    dao.deleteQueue(item.sosId)
                    mutableEvents.tryEmit(SosSyncEvent.Activated(item.sosId, response))
                } else {
                    sendCancel(item.sosId)
                    dao.deleteQueue(item.sosId)
                    mutableEvents.tryEmit(SosSyncEvent.Cancelled(item.sosId))
                }
            } catch (e: ApiException) {
                when (val result = HikeSyncer.classify(e)) {
                    FlushResult.Done -> {
                        dao.deleteQueue(item.sosId)
                        mutableEvents.tryEmit(SosSyncEvent.Rejected(item.sosId, e.message.orEmpty()))
                    }
                    FlushResult.Retry -> {
                        dao.upsertQueue(item.copy(attempts = item.attempts + 1))
                        return result
                    }
                    FlushResult.Blocked -> return result
                }
            }
        }
        FlushResult.Done
    }

    /** Jeda percobaan berikutnya dari jumlah gagal terbanyak di antrean. */
    suspend fun retryDelaySeconds(): Long = sosRetryDelaySeconds(dao.queue().maxOfOrNull { it.attempts } ?: 0)

    private suspend fun queue(item: SosSyncQueueEntity, failure: ApiException?) {
        dao.upsertQueue(item)
        // Sesi habis/API belum diatur: tunggu login (HiqeoApp menjadwalkan ulang), jangan diulang otomatis.
        if (failure == null || HikeSyncer.classify(failure) == FlushResult.Retry) scheduleRetry(retryDelaySeconds())
    }

    /** 404 SOS_NOT_FOUND berarti server tidak punya SOS aktif ini: anggap selesai. */
    private suspend fun sendCancel(sosId: String) {
        try {
            apiCall(json) { api.cancel(sosId) }
        } catch (e: ApiException) {
            if (e.statusCode != 404) throw e
        }
    }

    companion object {
        val ACTIVATE_TIMEOUT = 8.seconds
        val CANCEL_TIMEOUT = 6.seconds
        val MAX_QUEUE_AGE: Duration = Duration.ofHours(12)
    }
}
