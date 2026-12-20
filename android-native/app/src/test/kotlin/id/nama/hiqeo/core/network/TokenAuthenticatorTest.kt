package id.nama.hiqeo.core.network

import id.nama.hiqeo.core.auth.StoredSession
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.testAead
import id.nama.hiqeo.testDataStore
import java.util.Collections
import java.util.concurrent.CountDownLatch
import java.util.concurrent.atomic.AtomicInteger
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class TokenAuthenticatorTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val server = MockWebServer()
    private lateinit var store: TokenStore
    private lateinit var client: OkHttpClient
    private val refreshCalls = AtomicInteger()
    private val meCalls = AtomicInteger()
    private val refreshRequests = Collections.synchronizedList(mutableListOf<RecordedRequest>())
    private val otherRequests = Collections.synchronizedList(mutableListOf<RecordedRequest>())

    @Before
    fun setUp() {
        server.start()
        store = TokenStore(testDataStore(tmp.newFolder()), testAead(), hiqeoJson)
        client = buildApiClient(server.url("/").toString().trimEnd('/'), store, hiqeoJson, sleep = {})
    }

    @After
    fun tearDown() = server.shutdown()

    @Test
    fun concurrent401sShareOneRefresh() {
        store.saveBlocking(OLD)
        serve(
            refresh = {
                Thread.sleep(200)
                pair(NEW_ACCESS, NEW_REFRESH)
            },
            me = { if (it.bearer() == NEW_ACCESS) ok() else unauthorized() },
        )

        val start = CountDownLatch(1)
        val codes = Collections.synchronizedList(mutableListOf<Int>())
        val threads = List(4) {
            Thread {
                start.await()
                get().use { codes += it.code }
            }.apply { start() }
        }
        start.countDown()
        threads.forEach { it.join() }

        assertEquals(List(4) { 200 }, codes)
        assertEquals(1, refreshCalls.get())
        assertEquals(NEW_ACCESS, store.current()?.accessToken)
        assertEquals(NEW_REFRESH, store.current()?.refreshToken)
        val refresh = refreshRequests.single()
        assertEquals("""{"refreshToken":"$OLD_REFRESH"}""", refresh.body.readUtf8())
        assertNull("refresh lewat klien tanpa AuthInterceptor", refresh.getHeader("Authorization"))
    }

    @Test
    fun staleTokenIsRetriedWithLatestTokenWithoutRefresh() {
        store.saveBlocking(OLD)
        serve(
            refresh = { pair(NEW_ACCESS, NEW_REFRESH) },
            me = {
                if (it.bearer() == NEW_ACCESS) {
                    ok()
                } else {
                    // Thread lain menyelesaikan refresh sementara request ini masih di jalan.
                    store.saveBlocking(StoredSession(NEW_ACCESS, NEW_REFRESH))
                    unauthorized()
                }
            },
        )

        get().use { assertEquals(200, it.code) }
        assertEquals(0, refreshCalls.get())
    }

    @Test
    fun revokedRefreshClearsSession() {
        store.saveBlocking(OLD)
        serve(
            refresh = { MockResponse().setResponseCode(401).setBody("""{"code":"REFRESH_TOKEN_REVOKED"}""") },
            me = { unauthorized() },
        )

        get().use { assertEquals(401, it.code) }
        assertEquals(1, refreshCalls.get())
        assertNull(store.current())
    }

    @Test
    fun serverErrorDuringRefreshKeepsSession() {
        store.saveBlocking(OLD)
        serve(refresh = { MockResponse().setResponseCode(500) }, me = { unauthorized() })

        get().use { assertEquals(401, it.code) }
        assertEquals(OLD, store.current())
    }

    @Test
    fun atMostOneRefreshPerRequest() {
        store.saveBlocking(OLD)
        serve(refresh = { pair(NEW_ACCESS, NEW_REFRESH) }, me = { unauthorized() })

        get().use { assertEquals(401, it.code) }
        assertEquals(1, refreshCalls.get())
        assertEquals(2, meCalls.get())
    }

    @Test
    fun requestWithoutTokenNeverRefreshes() {
        serve(refresh = { pair(NEW_ACCESS, NEW_REFRESH) }, me = { unauthorized() })

        get().use { assertEquals(401, it.code) }
        assertEquals(0, refreshCalls.get())
        assertEquals(1, meCalls.get())
    }

    @Test
    fun publicEndpointCarriesNoTokenAndNeverRefreshes() {
        store.saveBlocking(OLD)
        serve(refresh = { pair(NEW_ACCESS, NEW_REFRESH) }, me = { unauthorized() })

        val request = Request.Builder()
            .url(server.url("/v1/auth/google"))
            .header(NO_AUTH_HEADER, "1")
            .build()
        client.newCall(request).execute().use { assertEquals(401, it.code) }

        val sent = otherRequests.single()
        assertNull(sent.getHeader("Authorization"))
        assertNull(sent.getHeader(NO_AUTH_HEADER))
        assertEquals(0, refreshCalls.get())
    }

    private fun serve(refresh: () -> MockResponse, me: (RecordedRequest) -> MockResponse) {
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse = when (request.path) {
                "/v1/auth/refresh" -> {
                    refreshCalls.incrementAndGet()
                    refreshRequests += request
                    refresh()
                }
                "/v1/profiles/me" -> {
                    meCalls.incrementAndGet()
                    me(request)
                }
                else -> {
                    otherRequests += request
                    MockResponse().setResponseCode(401).setBody("""{"code":"GOOGLE_AUTH_FAILED"}""")
                }
            }
        }
    }

    private fun get() = client.newCall(Request.Builder().url(server.url("/v1/profiles/me")).build()).execute()

    private fun RecordedRequest.bearer() = getHeader("Authorization")?.removePrefix("Bearer ")

    private fun ok() = MockResponse().setBody("""{"profile":null}""")

    private fun unauthorized() = MockResponse().setResponseCode(401).setBody("""{"code":"UNAUTHORIZED"}""")

    private fun pair(access: String, refresh: String) = MockResponse().setBody(
        """{"accessToken":"$access","refreshToken":"$refresh","expiresIn":900,"tokenType":"Bearer","user":null}""",
    )

    private companion object {
        const val OLD_ACCESS = "access-old"
        const val OLD_REFRESH = "refresh-old-0123456789"
        const val NEW_ACCESS = "access-new"
        const val NEW_REFRESH = "refresh-new-0123456789"
        val OLD = StoredSession(OLD_ACCESS, OLD_REFRESH)
    }
}
