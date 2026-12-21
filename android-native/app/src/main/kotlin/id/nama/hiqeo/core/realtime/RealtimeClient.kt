package id.nama.hiqeo.core.realtime

import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.PresenceApi
import id.nama.hiqeo.core.network.apiCall
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener

sealed interface RealtimeState {
    data object Idle : RealtimeState
    data object Connecting : RealtimeState
    data object Open : RealtimeState
    data class Backoff(val delayMs: Long) : RealtimeState

    /** Server menolak sesi (4001/4003). Dicoba lagi hanya lewat [RealtimeClient.start] berikutnya, bukan otomatis. */
    data class Stopped(val reason: String) : RealtimeState
}

enum class RefreshResult { Ok, SessionExpired, Failed }

/** Port backoff Flutter `hiqeo_ws_client.dart`: 1, 2, 4, 8 detik, lalu 15 detik seterusnya. */
fun realtimeBackoffMs(attempt: Int): Long = if (attempt < 4) 1000L shl attempt else 15_000L

/**
 * `POST /v1/presence/heartbeat`: 401 di sini memicu TokenAuthenticator me-refresh token, jadi tidak ada jalur refresh
 * kedua yang bisa memakai refresh token lama (yang akan mencabut semua sesi).
 */
suspend fun refreshViaHeartbeat(api: PresenceApi, json: Json): RefreshResult = try {
    apiCall(json) { api.heartbeat() }
    RefreshResult.Ok
} catch (e: ApiException) {
    if (e.code == "SESSION_EXPIRED" || e.statusCode == 401) RefreshResult.SessionExpired else RefreshResult.Failed
}

/**
 * Satu koneksi WebSocket `/v1/ws` per proses. State hanya diubah di bawah [mutex], dan callback dari instance
 * [WebSocket] lama diabaikan (dibandingkan per referensi), jadi tidak pernah ada dua koneksi hidup.
 *
 * Server hanya memeriksa token saat handshake. Close 4001 `INVALID_TOKEN` memicu satu refresh lewat heartbeat lalu
 * sambung ulang lewat backoff; maksimal [MAX_AUTH_REFRESH] kali berturut-turut, lalu [RealtimeState.Stopped].
 */
class RealtimeClient(
    private val client: OkHttpClient,
    private val url: String,
    private val accessToken: () -> String?,
    private val refreshSession: suspend () -> RefreshResult,
    private val json: Json,
    private val scope: CoroutineScope,
    dispatcher: CoroutineDispatcher = Dispatchers.Default,
    private val sleep: suspend (Long) -> Unit = { delay(it) },
) {
    // Satu jalur eksekusi + Mutex yang adil menjaga urutan callback OkHttp (open, pesan, close).
    private val serial = dispatcher.limitedParallelism(1)
    private val mutex = Mutex()

    private val mutableState = MutableStateFlow<RealtimeState>(RealtimeState.Idle)
    val state: StateFlow<RealtimeState> = mutableState.asStateFlow()

    private val mutableEvents = MutableSharedFlow<RealtimeEvent>(extraBufferCapacity = 64, onBufferOverflow = BufferOverflow.DROP_OLDEST)
    val events: SharedFlow<RealtimeEvent> = mutableEvents.asSharedFlow()

    private val subscriptions = linkedSetOf<String>()
    private var socket: WebSocket? = null
    private var pending: Job? = null
    private var attempt = 0
    private var authFailures = 0

    /** Dipanggil saat login + foreground. Tidak melakukan apa-apa bila koneksi atau jadwal ulang sudah ada. */
    suspend fun start() = mutex.withLock {
        if (socket != null || pending != null) return@withLock
        attempt = 0
        authFailures = 0
        connectLocked()
    }

    /** Latar belakang: `clearSubscriptions = false` supaya ruang yang terbuka disubscribe ulang. Logout: true. */
    suspend fun stop(clearSubscriptions: Boolean = true) = mutex.withLock {
        if (clearSubscriptions) subscriptions.clear()
        pending?.cancel()
        pending = null
        socket?.close(NORMAL_CLOSURE, null)
        socket = null
        mutableState.value = RealtimeState.Idle
    }

    /**
     * Server membatasi 25 ruang dan diam-diam mengabaikan ruang yang belum dikunjungi (`first-entry`). Tanpa suspend
     * supaya bisa dipanggil dari `onCleared`; urutan subscribe/unsubscribe tetap terjaga oleh jalur [serial].
     */
    fun subscribe(communityId: String) {
        scope.launch(serial) {
            mutex.withLock {
                if (subscriptions.add(communityId) && state.value == RealtimeState.Open) socket?.send(frame("subscribe_community", communityId))
            }
        }
    }

    fun unsubscribe(communityId: String) {
        scope.launch(serial) {
            mutex.withLock {
                if (subscriptions.remove(communityId) && state.value == RealtimeState.Open) socket?.send(frame("unsubscribe_community", communityId))
            }
        }
    }

    private fun frame(type: String, communityId: String) = buildJsonObject {
        put("type", JsonPrimitive(type))
        put("communityId", JsonPrimitive(communityId))
    }.toString()

    private fun connectLocked() {
        val token = accessToken()
        if (url.isEmpty() || token.isNullOrEmpty()) {
            mutableState.value = RealtimeState.Idle
            return
        }
        mutableState.value = RealtimeState.Connecting
        // Token lewat header, tidak pernah di query string (tidak tercatat di log proxy).
        val request = Request.Builder().url(url).header("Authorization", "Bearer $token").build()
        socket = client.newWebSocket(request, Listener())
    }

    private fun scheduleLocked(delayMs: Long, block: suspend () -> Unit) {
        pending?.cancel()
        mutableState.value = RealtimeState.Backoff(delayMs)
        // stop() membatalkan job ini; Mutex.withLock yang dibatalkan tidak pernah masuk, jadi tidak ada koneksi baru.
        pending = scope.launch(serial) { block() }
    }

    private fun backoffLocked() {
        val delayMs = realtimeBackoffMs(attempt++)
        scheduleLocked(delayMs) {
            sleep(delayMs)
            mutex.withLock {
                pending = null
                connectLocked()
            }
        }
    }

    private fun closedLocked(code: Int, reason: String) {
        socket = null
        when {
            code == AUTH_CLOSE && reason in TERMINAL_AUTH_REASONS -> stopAuthLocked(reason)
            code == AUTH_CLOSE -> {
                authFailures++
                if (authFailures > MAX_AUTH_REFRESH) {
                    stopAuthLocked(reason)
                } else {
                    scheduleLocked(0) {
                        val result = refreshSession()
                        mutex.withLock {
                            pending = null
                            when (result) {
                                RefreshResult.SessionExpired -> stopAuthLocked("SESSION_EXPIRED")
                                // Token baru (atau galat jaringan) tetap lewat backoff, jadi 4001 beruntun tidak pernah jadi loop cepat.
                                RefreshResult.Ok, RefreshResult.Failed -> backoffLocked()
                            }
                        }
                    }
                }
            }
            code == FORBIDDEN_ORIGIN_CLOSE -> stopAuthLocked(reason)
            else -> {
                authFailures = 0
                backoffLocked()
            }
        }
    }

    private fun stopAuthLocked(reason: String) {
        pending?.cancel()
        pending = null
        mutableState.value = RealtimeState.Stopped(reason.ifEmpty { "UNAUTHORIZED" })
    }

    private fun handle(ws: WebSocket, block: () -> Unit) {
        scope.launch(serial) { mutex.withLock { if (ws === socket) block() } }
    }

    private inner class Listener : WebSocketListener() {
        override fun onOpen(webSocket: WebSocket, response: Response) = handle(webSocket) {
            mutableState.value = RealtimeState.Open
            attempt = 0
            subscriptions.forEach { webSocket.send(frame("subscribe_community", it)) }
            mutableEvents.tryEmit(RealtimeEvent.Reconnected)
        }

        override fun onMessage(webSocket: WebSocket, text: String) = handle(webSocket) {
            authFailures = 0 // Server sudah menerima token koneksi ini.
            parseRealtimeEvent(json, text)?.let(mutableEvents::tryEmit)
        }

        override fun onClosing(webSocket: WebSocket, code: Int, reason: String) {
            webSocket.close(NORMAL_CLOSURE, null)
            handle(webSocket) { closedLocked(code, reason) }
        }

        override fun onClosed(webSocket: WebSocket, code: Int, reason: String) = handle(webSocket) { closedLocked(code, reason) }

        override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) = handle(webSocket) {
            socket = null
            authFailures = 0
            backoffLocked()
        }
    }

    companion object {
        const val NORMAL_CLOSURE = 1000
        const val AUTH_CLOSE = 4001
        const val FORBIDDEN_ORIGIN_CLOSE = 4003
        const val MAX_AUTH_REFRESH = 2
        val TERMINAL_AUTH_REASONS = setOf("SESSION_REVOKED", "ACCOUNT_NOT_FOUND")
    }
}
