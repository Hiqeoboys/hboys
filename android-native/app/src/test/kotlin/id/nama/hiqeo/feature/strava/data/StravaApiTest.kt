package id.nama.hiqeo.feature.strava.data

import id.nama.hiqeo.core.auth.StoredSession
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.StravaApi
import id.nama.hiqeo.core.network.buildApiClient
import id.nama.hiqeo.core.network.buildRetrofit
import id.nama.hiqeo.core.network.dto.ProfileDto
import id.nama.hiqeo.core.network.hiqeoJson
import id.nama.hiqeo.testAead
import id.nama.hiqeo.testDataStore
import kotlinx.coroutines.runBlocking
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class StravaApiTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val server = MockWebServer()
    private lateinit var store: TokenStore
    private lateinit var repo: StravaRepository
    private var hydrateCalls = 0

    @Before
    fun setUp() {
        server.start()
        val base = server.url("/").toString().trimEnd('/')
        store = TokenStore(testDataStore(tmp.newFolder()), testAead(), hiqeoJson)
        runBlocking { store.save(StoredSession("hiqeo-access", "hiqeo-refresh", ProfileDto(id = "u-1"))) }
        val api = buildRetrofit(base, buildApiClient(base, store, hiqeoJson, sleep = {}), hiqeoJson).create(StravaApi::class.java)
        hydrateCalls = 0
        repo = StravaRepository(api, hiqeoJson) { hydrateCalls++; 1 }
    }

    @After
    fun tearDown() = server.shutdown()

    @Test
    fun statusMemparsingKuotaDanOAuth() = runBlocking {
        server.enqueue(
            MockResponse().setBody(
                """{"isUnlimited":false,"usedCount":1,"limit":3,"remaining":2,"oauthConfigured":true,"oauthConnected":true,"athleteName":"Budi"}""",
            ),
        )
        val status = repo.status()
        assertEquals("/v1/strava/status", server.takeRequest().path)
        assertFalse(status.isUnlimited)
        assertEquals(2, status.remaining)
        assertTrue(status.oauthConnected)
        assertEquals("Budi", status.athleteName)
    }

    @Test
    fun limit403MembawaSnapshotKuotaDanDuplikat200MenarikHidrasi() = runBlocking {
        server.enqueue(
            MockResponse().setResponseCode(403).setBody(
                """{"code":"STRAVA_IMPORT_LIMIT_REACHED","message":"Kuota habis","isUnlimited":false,"usedCount":3,"limit":3,"remaining":0}""",
            ),
        )
        val limit = repo.importActivity("12345")
        assertTrue(limit is StravaImportResult.LimitReached)
        val lr = limit as StravaImportResult.LimitReached
        assertEquals(3, lr.quota.usedCount)
        assertEquals(0, lr.quota.remaining)
        assertEquals(0, hydrateCalls)

        server.enqueue(
            MockResponse().setResponseCode(200).setBody(
                """{"ok":true,"id":"strava_api_12345","duplicate":true,"isUnlimited":false,"usedCount":2,"limit":3,"remaining":1}""",
            ),
        )
        val dup = repo.importActivity("12345")
        assertTrue(dup is StravaImportResult.Imported)
        val imp = dup as StravaImportResult.Imported
        assertTrue(imp.duplicate)
        assertEquals("strava_api_12345", imp.sessionId)
        assertEquals(1, imp.quota.remaining)
        assertEquals(1, hydrateCalls)
    }

    @Test
    fun status503Dan401StravaDipetakanTanpaRefreshJwtDanPostTidakDiulang() = runBlocking {
        // 503 STRAVA_OAUTH_NOT_CONFIGURED pada oauth/start tidak diulang (NO_RETRY).
        server.enqueue(
            MockResponse().setResponseCode(503).setBody("""{"code":"STRAVA_OAUTH_NOT_CONFIGURED","message":"OAuth belum siap"}"""),
        )
        val start = repo.startOAuth()
        assertTrue(start is StravaOAuthStartResult.NotConfigured)
        assertEquals(1, server.requestCount)

        // 401 STRAVA_NOT_CONNECTED pada activities tidak memicu refresh JWT Hiqeo maupun menghapus sesi.
        server.enqueue(
            MockResponse().setResponseCode(401).setBody("""{"code":"STRAVA_NOT_CONNECTED","message":"Strava belum terhubung"}"""),
        )
        val acts = repo.activities()
        assertTrue(acts is StravaActivitiesResult.NotConnected)
        assertEquals(2, server.requestCount)
        assertEquals("hiqeo-access", store.current()?.accessToken)

        // POST import gagal 503 tidak pernah diulang otomatis.
        server.enqueue(MockResponse().setResponseCode(503).setBody("""{"code":"STRAVA_UPSTREAM_ERROR","message":"Upstream down"}"""))
        server.enqueue(MockResponse().setBody("""{"ok":true,"id":"should-not-hit"}"""))
        val failed = repo.importActivity("999")
        assertTrue(failed is StravaImportResult.Error)
        assertEquals(3, server.requestCount)
    }
}
