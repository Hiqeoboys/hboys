package id.nama.hiqeo.core.realtime

import id.nama.hiqeo.core.network.hiqeoJson
import java.util.Collections
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.take
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import okhttp3.OkHttpClient
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** WebSocket `/v1/ws` melawan MockWebServer sungguhan; `sleep` diganti perekam supaya backoff tidak menunggu. */
class RealtimeClientTest {
    private val server = MockWebServer()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val sleeps: MutableList<Long> = Collections.synchronizedList(mutableListOf())
    private val serverFrames: MutableList<String> = Collections.synchronizedList(mutableListOf())
    private val refreshes = AtomicInteger()

    /** Perilaku server per handshake; default: terima dan diam. */
    @Volatile
    private var onServerOpen: (WebSocket) -> Unit = {}

    @Volatile
    private var upgrade = true

    @Volatile
    private var serverSocket: WebSocket? = null

    private fun client(
        refresh: RefreshResult = RefreshResult.Ok,
        sleep: suspend (Long) -> Unit = { sleeps += it },
    ): RealtimeClient {
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                if (!upgrade) return MockResponse().setResponseCode(500)
                return MockResponse().withWebSocketUpgrade(object : WebSocketListener() {
                    override fun onOpen(webSocket: WebSocket, response: Response) {
                        serverSocket = webSocket
                        onServerOpen(webSocket)
                    }

                    override fun onMessage(webSocket: WebSocket, text: String) {
                        serverFrames += text
                    }

                    // Balas close klien supaya koneksi selesai dan MockWebServer bisa dimatikan.
                    override fun onClosing(webSocket: WebSocket, code: Int, reason: String) {
                        webSocket.close(1000, null)
                    }
                })
            }
        }
        server.start()
        return RealtimeClient(
            client = OkHttpClient(),
            url = server.url("/v1/ws").toString(),
            accessToken = { "tok-1" },
            refreshSession = { refreshes.incrementAndGet(); refresh },
            json = hiqeoJson,
            scope = scope,
            sleep = sleep,
        )
    }

    private fun waitUntil(condition: () -> Boolean) = runBlocking {
        withTimeout(5_000) { while (!condition()) delay(10) }
    }

    @After
    fun tearDown() {
        scope.cancel()
        server.shutdown()
    }

    @Test
    fun tokenLewatHeaderDanRuangDisubscribeUlangSetelahSambungUlang() = runBlocking {
        val realtime = client()
        realtime.subscribe("c-1")
        realtime.start()
        waitUntil { serverFrames.size == 1 }
        val first = server.takeRequest()
        assertEquals("Bearer tok-1", first.getHeader("Authorization"))
        assertEquals("/v1/ws", first.path)
        assertEquals("""{"type":"subscribe_community","communityId":"c-1"}""", serverFrames[0])

        serverSocket!!.close(1001, "restart")
        waitUntil { serverFrames.size == 2 }
        assertEquals(serverFrames[0], serverFrames[1])
        assertEquals(listOf(1000L), sleeps.toList())
        assertEquals(RealtimeState.Open, realtime.state.value)
        realtime.stop()
    }

    @Test
    fun backoff1248LaluTetap15Detik() = runBlocking {
        upgrade = false
        val realtime = client()
        realtime.start()
        waitUntil { sleeps.size >= 6 }
        realtime.stop()
        assertEquals(listOf(1000L, 2000L, 4000L, 8000L, 15_000L, 15_000L), sleeps.take(6))
        assertEquals(RealtimeState.Idle, realtime.state.value)
    }

    @Test
    fun stopSaatBackoffTidakMembukaKoneksiBaru() = runBlocking {
        upgrade = false
        val gate = CompletableDeferred<Unit>()
        val realtime = client(sleep = { gate.await() })
        realtime.start()
        waitUntil { realtime.state.value is RealtimeState.Backoff }
        realtime.stop()
        gate.complete(Unit)
        delay(300)
        assertEquals(1, server.requestCount)
        assertEquals(RealtimeState.Idle, realtime.state.value)
    }

    @Test
    fun startBersamaanHanyaSatuKoneksi() = runBlocking {
        val realtime = client()
        (1..5).map { async(Dispatchers.Default) { realtime.start() } }.awaitAll()
        waitUntil { realtime.state.value == RealtimeState.Open }
        realtime.start()
        delay(200)
        assertEquals(1, server.requestCount)
        realtime.stop()
    }

    @Test
    fun invalidTokenRefreshLewatHeartbeatMaksimalDuaKaliLaluStopped() = runBlocking {
        onServerOpen = { it.close(4001, "INVALID_TOKEN") }
        val realtime = client(refresh = RefreshResult.Ok)
        realtime.start()
        waitUntil { realtime.state.value is RealtimeState.Stopped }
        delay(200)
        assertEquals(RealtimeState.Stopped("INVALID_TOKEN"), realtime.state.value)
        assertEquals(2, refreshes.get())
        assertEquals(3, server.requestCount)
        // Setiap refresh tetap lewat backoff: tidak ada sambung ulang instan.
        assertEquals(listOf(1000L, 1000L), sleeps.toList())
    }

    @Test
    fun sesiDicabutLangsungStoppedTanpaRefresh() = runBlocking {
        onServerOpen = { it.close(4001, "SESSION_REVOKED") }
        val realtime = client()
        realtime.start()
        waitUntil { realtime.state.value is RealtimeState.Stopped }
        delay(200)
        assertEquals(RealtimeState.Stopped("SESSION_REVOKED"), realtime.state.value)
        assertEquals(0, refreshes.get())
        assertEquals(1, server.requestCount)
    }

    @Test
    fun refreshGagalKarenaSesiHabisMenghentikanKoneksi() = runBlocking {
        onServerOpen = { it.close(4001, "INVALID_TOKEN") }
        val realtime = client(refresh = RefreshResult.SessionExpired)
        realtime.start()
        waitUntil { realtime.state.value is RealtimeState.Stopped }
        assertEquals(RealtimeState.Stopped("SESSION_EXPIRED"), realtime.state.value)
        assertEquals(1, server.requestCount)
    }

    @Test
    fun frameRusakDanPongDiabaikan() = runBlocking {
        onServerOpen = { ws ->
            ws.send("bukan json")
            ws.send("""{"type":"pong"}""")
            ws.send("""{"event":"community_message_deleted","communityId":"c-1","messageId":"m-9"}""")
        }
        val realtime = client()
        val events = async { realtime.events.take(2).toList() }
        delay(50)
        realtime.start()
        val received = withTimeout(5_000) { events.await() }
        assertEquals(listOf(RealtimeEvent.Reconnected, RealtimeEvent.CommunityMessageDeleted("c-1", "m-9")), received)
        realtime.stop()
    }

    @Test
    fun tanpaTokenTidakMembukaKoneksi() = runBlocking {
        server.start()
        val realtime = RealtimeClient(OkHttpClient(), server.url("/v1/ws").toString(), { null }, { RefreshResult.Ok }, hiqeoJson, scope)
        realtime.start()
        assertEquals(RealtimeState.Idle, realtime.state.first())
        assertTrue(server.requestCount == 0)
    }
}
