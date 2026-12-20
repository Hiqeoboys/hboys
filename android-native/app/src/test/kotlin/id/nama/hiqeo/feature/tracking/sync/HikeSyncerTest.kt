package id.nama.hiqeo.feature.tracking.sync

import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.HikeApi
import id.nama.hiqeo.core.network.buildApiClient
import id.nama.hiqeo.core.network.buildRetrofit
import id.nama.hiqeo.core.network.hiqeoJson
import id.nama.hiqeo.data.db.HiqeoDatabase
import id.nama.hiqeo.feature.tracking.TRACK_T0
import id.nama.hiqeo.feature.tracking.data.RoomTrackingRepository
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionStatus
import id.nama.hiqeo.feature.tracking.inMemoryDb
import id.nama.hiqeo.feature.tracking.pointAt
import id.nama.hiqeo.feature.tracking.roomRepo
import id.nama.hiqeo.testAead
import id.nama.hiqeo.testDataStore
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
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
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class HikeSyncerTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val server = MockWebServer()
    private lateinit var db: HiqeoDatabase
    private lateinit var repo: RoomTrackingRepository
    private lateinit var syncer: HikeSyncer
    private lateinit var api: HikeApi

    @Before
    fun setUp() {
        server.start()
        val base = server.url("/").toString().trimEnd('/')
        val store = TokenStore(testDataStore(tmp.newFolder()), testAead(), hiqeoJson)
        api = buildRetrofit(base, buildApiClient(base, store, hiqeoJson, sleep = {}), hiqeoJson).create(HikeApi::class.java)
        db = inMemoryDb()
        repo = roomRepo(db)
        syncer = HikeSyncer(repo, api, hiqeoJson, isSignedIn = { true }, catalogName = { _, _ -> "Gunung Merbabu" })
    }

    @After
    fun tearDown() {
        server.shutdown()
        db.close()
    }

    private suspend fun completed(id: String, startOffsetS: Long) {
        repo.saveSession(
            TrackingSession(
                id = id,
                startedAtUtc = TRACK_T0.plusSeconds(startOffsetS),
                endedAtUtc = TRACK_T0.plusSeconds(startOffsetS + 7200),
                distanceM = 5400.0,
                movingSeconds = 6000,
                elevationGainM = 900.0,
                status = TrackingSessionStatus.Completed,
                mountainId = "merbabu",
                trailId = "merbabu_suwanting",
                trailName = "Via Suwanting",
                localUuid = "uuid-$id",
                leaderboardEligible = true,
                startToleranceM = 648.0,
                summitToleranceM = 350.0,
            ),
        )
        for (s in 0L..60L step 5) repo.addPoint(id, pointAt(s))
    }

    @Test
    fun payloadTanpaFieldTerlarangDanSesiDitandaiSynced() = runBlocking {
        completed("a", 0)
        server.enqueue(MockResponse().setBody("""{"ok":true}"""))
        assertEquals(FlushResult.Done, syncer.flushPending())

        val request = server.takeRequest()
        assertEquals("POST", request.method)
        assertEquals("/v1/hikes/sync", request.path)
        val body = Json.parseToJsonElement(request.body.readUtf8()).jsonObject
        assertTrue(body.keys.toString(), HIKE_SYNC_ALLOWED_KEYS.containsAll(body.keys))
        assertFalse("leaderboard_eligible" in body)
        assertFalse("start_tolerance_m" in body)
        assertFalse("summit_tolerance_m" in body)
        assertEquals("uuid-a", body["local_uuid"].toString().trim('"'))
        assertEquals(TrackingSession.SYNC_SYNCED, repo.findSession("a")!!.syncStatus)
        assertTrue(repo.pendingSyncSessions().isEmpty())
    }

    @Test
    fun galat400PermanenLanjutSesiBerikutnya() = runBlocking {
        completed("a", 0)
        completed("b", 86_400)
        server.enqueue(MockResponse().setResponseCode(400).setBody("""{"code":"HIKE_SESSION_SPEED_UNREALISTIC","message":"x"}"""))
        server.enqueue(MockResponse().setBody("""{"ok":true}"""))
        assertEquals(FlushResult.Done, syncer.flushPending())
        assertEquals(2, server.requestCount)
        val statuses = listOf("a", "b").map { repo.findSession(it)!!.syncStatus }.toSet()
        assertEquals(setOf(TrackingSession.SYNC_FAILED, TrackingSession.SYNC_SYNCED), statuses)
    }

    @Test
    fun galat503DanOfflineDiulangLewatWorker() = runBlocking {
        completed("a", 0)
        server.enqueue(MockResponse().setResponseCode(503).setBody("""{"code":"UNAVAILABLE","message":"x"}"""))
        assertEquals(FlushResult.Retry, syncer.flushPending())
        // POST tidak pernah diulang otomatis oleh RetryInterceptor.
        assertEquals(1, server.requestCount)
        assertEquals(TrackingSession.SYNC_PENDING, repo.findSession("a")!!.syncStatus)
    }

    @Test
    fun belumLoginTidakMengirim() = runBlocking {
        completed("a", 0)
        val signedOut = HikeSyncer(repo, api, hiqeoJson, { false }, { _, _ -> null })
        assertEquals(FlushResult.Blocked, signedOut.flushPending())
        assertEquals(0, server.requestCount)
    }

    @Test
    fun klasifikasiGalat() {
        fun c(status: Int, code: String = "X") = HikeSyncer.classify(ApiException(status, code, "m"))
        assertEquals(FlushResult.Blocked, c(0, "API_NOT_CONFIGURED"))
        assertEquals(FlushResult.Blocked, c(401, "SESSION_EXPIRED"))
        assertEquals(FlushResult.Retry, c(0, "NETWORK_UNREACHABLE"))
        assertEquals(FlushResult.Retry, c(408))
        assertEquals(FlushResult.Retry, c(429, "HIKE_SESSION_DAILY_LIMIT"))
        assertEquals(FlushResult.Retry, c(504, "REQUEST_TIMEOUT"))
        assertEquals(FlushResult.Done, c(400, "INVALID_HIKE_PAYLOAD"))
        // 403 hanya untuk impor Strava (STRAVA_IMPORT_LIMIT_REACHED): permanen.
        assertEquals(FlushResult.Done, c(403, "STRAVA_IMPORT_LIMIT_REACHED"))
    }
}
