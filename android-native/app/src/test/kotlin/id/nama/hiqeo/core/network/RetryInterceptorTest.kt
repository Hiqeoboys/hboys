package id.nama.hiqeo.core.network

import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.testAead
import id.nama.hiqeo.testDataStore
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class RetryInterceptorTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val server = MockWebServer()
    private val sleeps = mutableListOf<Long>()
    private lateinit var store: TokenStore
    private lateinit var client: OkHttpClient

    @Before
    fun setUp() {
        server.start()
        store = TokenStore(testDataStore(tmp.newFolder()), testAead(), hiqeoJson)
        client = buildApiClient(server.url("/").toString().trimEnd('/'), store, hiqeoJson, sleep = { sleeps += it })
    }

    @After
    fun tearDown() = server.shutdown()

    @Test
    fun getRetriesRetryableStatusWithBackoff() {
        enqueue(503, 503, 200)
        call("GET").use { assertEquals(200, it.code) }
        assertEquals(3, server.requestCount)
        assertEquals(listOf(250L, 1000L), sleeps)
    }

    @Test
    fun getStopsAfterThreeAttempts() {
        enqueue(503, 503, 503, 200)
        call("GET").use { assertEquals(503, it.code) }
        assertEquals(3, server.requestCount)
    }

    @Test
    fun putRetries429() {
        enqueue(429, 200)
        call("PUT").use { assertEquals(200, it.code) }
        assertEquals(2, server.requestCount)
    }

    @Test
    fun putWithNoRetryHeaderIsNeverRetriedAndHeaderIsStripped() {
        enqueue(503, 200)
        client.newCall(
            Request.Builder()
                .url(server.url("/v1/backups/sessions/s1"))
                .header(NO_RETRY_HEADER, "1")
                .put("{}".toRequestBody())
                .build(),
        ).execute().use { assertEquals(503, it.code) }
        assertEquals(1, server.requestCount)
        assertEquals(null, server.takeRequest().getHeader(NO_RETRY_HEADER))
        assertEquals(emptyList<Long>(), sleeps)
    }

    @Test
    fun postPatchDeleteAreNeverRetried() {
        for (method in listOf("POST", "PATCH", "DELETE")) {
            enqueue(503)
            call(method).use { assertEquals(503, it.code) }
        }
        assertEquals(3, server.requestCount)
        assertEquals(emptyList<Long>(), sleeps)
    }

    @Test
    fun nonRetryableStatusReturnsImmediately() {
        enqueue(500, 200)
        call("GET").use { assertEquals(500, it.code) }
        assertEquals(1, server.requestCount)
    }

    @Test
    fun missingBaseUrlFailsWithApiNotConfigured() {
        val offline = buildApiClient("", store, hiqeoJson, sleep = {})
        val error = assertThrows(ApiException::class.java) {
            offline.newCall(Request.Builder().url(server.url("/v1/profiles/me")).build()).execute()
        }
        assertEquals("API_NOT_CONFIGURED", error.code)
        assertEquals(0, server.requestCount)
    }

    private fun enqueue(vararg codes: Int) = codes.forEach { server.enqueue(MockResponse().setResponseCode(it)) }

    private fun call(method: String) = client.newCall(
        Request.Builder()
            .url(server.url("/v1/test"))
            .method(method, if (method == "GET") null else "{}".toRequestBody())
            .build(),
    ).execute()
}
