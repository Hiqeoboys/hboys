package id.nama.hiqeo.feature.history.data

import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.HikeApi
import id.nama.hiqeo.core.network.buildApiClient
import id.nama.hiqeo.core.network.buildRetrofit
import id.nama.hiqeo.core.network.hiqeoJson
import id.nama.hiqeo.data.AccountPrefs
import id.nama.hiqeo.data.db.HiqeoDatabase
import id.nama.hiqeo.feature.tracking.data.RoomTrackingRepository
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionStatus
import id.nama.hiqeo.feature.tracking.domain.decodeSimplifiedRoutePolyline
import id.nama.hiqeo.feature.tracking.domain.encodeSimplifiedRoutePolyline
import id.nama.hiqeo.feature.tracking.inMemoryDb
import id.nama.hiqeo.feature.tracking.roomRepo
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import id.nama.hiqeo.testAead
import id.nama.hiqeo.testDataStore
import java.time.Instant
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class HistoryHydratorTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val server = MockWebServer()
    private lateinit var db: HiqeoDatabase
    private lateinit var repo: RoomTrackingRepository
    private lateinit var prefs: AccountPrefs
    private lateinit var hydrator: HistoryHydrator
    private val t0 = Instant.parse("2026-11-01T00:00:00Z")

    @Before
    fun setUp() {
        server.start()
        val base = server.url("/").toString().trimEnd('/')
        val store = TokenStore(testDataStore(tmp.newFolder()), testAead(), hiqeoJson)
        val api = buildRetrofit(base, buildApiClient(base, store, hiqeoJson, sleep = {}), hiqeoJson).create(HikeApi::class.java)
        db = inMemoryDb()
        repo = roomRepo(db) { "u-1" }
        prefs = AccountPrefs(testDataStore(tmp.newFolder()))
        hydrator = HistoryHydrator(api, repo, hiqeoJson, prefs, { "u-1" }, { _, _ -> "Gunung Merbabu" })
    }

    @After
    fun tearDown() {
        server.shutdown()
        db.close()
    }

    // Zig-zag supaya RDP (toleransi 8 m) tidak memangkas titik tengah.
    private val track = (0 until 5).map { i -> TrackPoint(-7.45 + i * 0.001, 110.44 + (i % 2) * 0.001, t0.plusSeconds(i * 60L), 5.0, 1800.0 + i) }

    private fun gz(json: String): String {
        val out = java.io.ByteArrayOutputStream()
        java.util.zip.GZIPOutputStream(out).use { it.write(json.encodeToByteArray()) }
        return java.util.Base64.getEncoder().encodeToString(out.toByteArray())
    }

    private fun row(id: String, extra: String = "") =
        """{"id":"$id","local_uuid":"$id","activity_type":"hiking","source":"hiqeo","mountain_name":"Pendakian","mountain_id":"merbabu",""" +
            """"trail_id":"merbabu_suwanting","distance_m":5400.5,"moving_seconds":6000,"elevation_gain_m":900,"elevation_loss_m":850,""" +
            """"max_elevation_m":3142,"reached_summit":true,"leaderboard_eligible":true,"start_tolerance_m":300,""" +
            """"route_polyline_b64":"${encodeSimplifiedRoutePolyline(track)}","started_at":"2026-11-01T07:00:00.000+07:00",""" +
            """"ended_at":"2026-11-01T02:00:00.000Z"$extra}"""

    @Test
    fun sesiBaruDisimpanDenganTitikDariPolylineDanFlagDiset() = runBlocking {
        assertFalse(prefs.isHistoryHydrated("u-1"))
        server.enqueue(MockResponse().setBody("""{"items":[${row("s-1")}]}"""))

        assertEquals(1, hydrator.hydrate())
        assertEquals("/v1/hikes", server.takeRequest().path)
        val s = repo.findSession("s-1")!!
        assertEquals(t0, s.startedAtUtc)
        assertEquals("Gunung Merbabu", s.mountainName) // "Pendakian" generik diganti nama katalog.
        assertEquals(TrackingSession.SYNC_SYNCED, s.syncStatus)
        assertEquals(TrackingSessionStatus.Completed, s.status)
        assertTrue(s.leaderboardEligible)
        assertEquals(5, repo.points("s-1").size)
        assertTrue(prefs.isHistoryHydrated("u-1"))
    }

    @Test
    fun sesiLokalHanyaDilengkapiDanTidakDigandakan() = runBlocking {
        repo.saveSession(
            TrackingSession(
                id = "lokal-1", startedAtUtc = t0.plusSeconds(3), endedAtUtc = t0.plusSeconds(7200), distanceM = 5400.0, movingSeconds = 6002,
                elevationGainM = 900.0, status = TrackingSessionStatus.Completed, ownerUserId = "u-1", maxElevationM = 3000.0,
            ),
        )
        server.enqueue(MockResponse().setBody("""{"items":[${row("server-1")}]}"""))

        assertEquals(1, hydrator.hydrate())
        val all = repo.watchSessions().first()
        assertEquals(listOf("lokal-1"), all.map { it.id })
        val merged = all.single()
        assertTrue(merged.reachedSummit)
        assertEquals("Gunung Merbabu", merged.mountainName)
        assertEquals(3142.0, merged.maxElevationM!!, 0.0)
        assertEquals(TrackingSession.SYNC_SYNCED, merged.syncStatus)

        server.enqueue(MockResponse().setBody("""{"items":[${row("server-1")}]}"""))
        assertEquals(0, hydrator.hydrate()) // Sudah lengkap: tidak ada tulis ulang.
    }

    @Test
    fun barisRusakAtauTerlaluPendekDilewati() = runBlocking {
        server.enqueue(
            MockResponse().setBody(
                """{"items":[{"id":"tanpa-tanggal","distance_m":5000},""" +
                    """{"id":"pendek","activity_type":"hiking","distance_m":10,"started_at":"2026-11-01T00:00:00Z"},""" +
                    """{"id":"jog","activity_type":"jogging","distance_m":3000,"moving_seconds":900,"mountain_name":"Gunung X",""" +
                    """"max_elevation_m":900,"started_at":"2026-11-02T00:00:00Z"}]}""",
            ),
        )
        assertEquals(1, hydrator.hydrate())
        val jog = repo.findSession("jog")!!
        assertNull(jog.mountainName)
        assertNull(jog.maxElevationM)
        assertNull(repo.findSession("pendek"))
    }

    @Test
    fun offlineMelemparDanFlagTidakDiset() = runBlocking {
        server.enqueue(MockResponse().setResponseCode(503))
        server.enqueue(MockResponse().setResponseCode(503))
        server.enqueue(MockResponse().setResponseCode(503))
        assertThrows(ApiException::class.java) { runBlocking { hydrator.hydrate() } }
        assertFalse(prefs.isHistoryHydrated("u-1"))
        prefs.setHistoryHydrated("u-1")
        prefs.resetHistoryHydrated("u-1")
        assertFalse(prefs.isHistoryHydrated("u-1"))
    }

    @Test
    fun polylineRoundTripMelewatiKoordinatTidakValid() {
        val pts = decodeSimplifiedRoutePolyline(encodeSimplifiedRoutePolyline(track), t0)
        assertEquals(track.map { Math.round(it.lat * 1e5) / 1e5 }, pts.map { it.lat }) // Encoder membulatkan 5 desimal.
        assertEquals(t0.plusSeconds(40), pts.last().timestampUtc)
        assertEquals(1804.0, pts.last().altitudeM!!, 0.0)

        val mixed = decodeSimplifiedRoutePolyline(gz("""[[0,0,null],[-7.45,110.44],[91,110],[-7.46,"x"],[-7.47,110.45,null],[1]]"""), t0)
        assertEquals(listOf(-7.45, -7.47), mixed.map { it.lat })
        assertEquals(t0.plusSeconds(40), mixed.last().timestampUtc) // Indeks asli tetap menentukan waktu.
        assertNull(mixed.last().altitudeM)
        assertTrue(decodeSimplifiedRoutePolyline(gz("""{"bukan":"array"}"""), t0).isEmpty())
        assertTrue(decodeSimplifiedRoutePolyline("bukan-base64!", t0).isEmpty())
        assertTrue(decodeSimplifiedRoutePolyline(null, t0).isEmpty())
    }
}
