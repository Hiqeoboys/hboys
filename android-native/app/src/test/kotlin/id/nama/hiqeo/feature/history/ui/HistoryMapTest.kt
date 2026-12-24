package id.nama.hiqeo.feature.history.ui

import android.os.Looper
import androidx.lifecycle.SavedStateHandle
import id.nama.hiqeo.core.auth.StoredSession
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.ProfileApi
import id.nama.hiqeo.core.network.buildApiClient
import id.nama.hiqeo.core.network.buildRetrofit
import id.nama.hiqeo.core.network.dto.ProfileDto
import id.nama.hiqeo.core.network.hiqeoJson
import id.nama.hiqeo.feature.history.domain.RouteReplay
import id.nama.hiqeo.feature.map.ui.MapIssue
import id.nama.hiqeo.feature.profile.data.UserDirectory
import id.nama.hiqeo.feature.tracking.domain.TrackingRepository
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import id.nama.hiqeo.testAead
import id.nama.hiqeo.testDataStore
import java.time.Instant
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flowOf
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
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
import org.robolectric.Shadows.shadowOf

@RunWith(RobolectricTestRunner::class)
class HistoryMapTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val server = MockWebServer()
    private val me = "11111111-1111-1111-1111-111111111111"
    private val other = "22222222-2222-2222-2222-222222222222"
    private val start: Instant = Instant.parse("2026-05-01T00:00:00Z")
    private val hike = TrackingSession("lokal", start, distanceM = 2000.0, movingSeconds = 3600, mountainName = "Merbabu")
    private val points = (0..20).map { TrackPoint(-7.5 + it * 0.001, 110.4, start.plusSeconds(it * 180L), 5.0, 2000.0 + it * 10) }

    @Volatile
    private var response = MockResponse()

    @Before
    fun setUp() {
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse =
                if (request.path!!.endsWith("/hikes/h1/route")) response else MockResponse().setResponseCode(500)
        }
        server.start()
    }

    @After
    fun tearDown() = server.shutdown()

    private fun load(sessionId: String, userId: String? = null, stored: List<TrackPoint> = points): HistoryMapState {
        val base = server.url("/").toString().trimEnd('/')
        val tokens = TokenStore(testDataStore(tmp.newFolder()), testAead(), hiqeoJson)
        tokens.saveBlocking(StoredSession("a", "r", ProfileDto(id = me)))
        val api = buildRetrofit(base, buildApiClient(base, tokens, hiqeoJson, sleep = {}), hiqeoJson).create(ProfileApi::class.java)
        val viewModel = HistoryMapViewModel(SavedStateHandle(mapOf("sessionId" to sessionId, "userId" to userId)), Stored(hike, stored), UserDirectory(api, hiqeoJson), tokens)
        val deadline = System.nanoTime() + 10_000_000_000
        while (viewModel.state.value == HistoryMapState.Loading) {
            assertTrue("Tidak selesai", System.nanoTime() < deadline)
            shadowOf(Looper.getMainLooper()).idle()
            Thread.sleep(5)
        }
        return viewModel.state.value
    }

    private fun routeJson(points: String) = MockResponse().setBody(
        """{"hike":{"id":"h1","mountain_name":null,"trail_name":"Selo","activity_type":"hiking","distance_m":9000,"moving_seconds":7200,"max_elevation_m":3142,"started_at":"2026-05-01T00:00:00.000Z"},"points":$points}""",
    )

    @Test
    fun sesiSendiriDibacaDariHpTanpaDipotong() {
        val ready = load("lokal") as HistoryMapState.Ready
        assertFalse(ready.trimmed)
        assertEquals(21, ready.replay.path.size)
        assertEquals(2200.0, ready.summitM!!, 0.01)
        assertEquals(0, server.requestCount)
        assertEquals(HistoryMapState.Missing, load("hilang"))
        assertEquals(HistoryMapState.Missing, load("lokal", stored = points.take(1)))
    }

    @Test
    fun ruteOrangLainDitandaiTerpotong() {
        response = routeJson("[[-7.50,110.4,1800],[-7.49,110.4,null],[null,110.4,1],[-7.48,110.4,2100]]")
        val ready = load("h1", other) as HistoryMapState.Ready
        assertTrue(ready.trimmed)
        assertEquals("Selo", historyTitle(ready.session))
        assertEquals(3, ready.replay.path.size)
        assertEquals(3142.0, ready.summitM!!, 0.01)
        assertFalse((load("h1", me) as HistoryMapState.Ready).trimmed)
    }

    @Test
    fun ruteTertutupBukanMasalahSinyal() {
        response = MockResponse().setResponseCode(404).setBody("""{"code":"ROUTE_NOT_FOUND"}""")
        assertEquals(HistoryMapState.Missing, load("h1", other))
        response = routeJson("[]")
        assertEquals(HistoryMapState.Missing, load("h1", other))
        response = MockResponse().setResponseCode(500)
        assertEquals(HistoryMapState.Unreachable, load("h1", other))
    }

    @Test
    fun panelTidakMengarangAngka() {
        assertEquals(listOf("2,0 km", "2.200 mdpl", "01:00:00"), historyMapMetrics(hike, 2200.0).map { it.second })
        assertEquals("--", historyMapMetrics(hike, null)[1].second)
        val run = hike.copy(activityType = TrackingSession.ACTIVITY_JOGGING, distanceM = 5000.0, movingSeconds = 1800)
        assertEquals("Pace rata-rata" to "6:00 /km", historyMapMetrics(run, 2200.0)[1])
        assertEquals("--:--", historyMapMetrics(run.copy(distanceM = 0.0), null)[1].second)

        val replay = RouteReplay(hike, points)
        assertEquals("1,0 km · 00:30:00 · 2.100 mdpl", historyMapPosition(replay, 0.5f, trimmed = false))
        // Rute terpotong tidak membawa waktu, dan jaraknya bukan jarak sesi.
        assertEquals("50% rute · 2.100 mdpl", historyMapPosition(replay, 0.5f, trimmed = true))
        assertEquals("Geser untuk menjelajahi rute", historyMapPosition(replay, null, trimmed = true))
    }

    @Test
    fun pesanPetaTidakMenyuruhMengunduh() {
        MapIssue.entries.forEach { assertFalse(historyIssueMessage(it).contains("unduh", ignoreCase = true)) }
    }

    private class Stored(private val session: TrackingSession, private val points: List<TrackPoint>) : TrackingRepository {
        override suspend fun findSession(id: String) = session.takeIf { it.id == id }
        override suspend fun points(sessionId: String) = points
        override suspend fun findActiveSession(): TrackingSession? = null
        override fun watchSessions(): Flow<List<TrackingSession>> = flowOf(listOf(session))
        override suspend fun latestPoint(sessionId: String) = points.lastOrNull()
        override suspend fun saveSession(session: TrackingSession) = Unit
        override suspend fun deleteSession(id: String) = Unit
        override suspend fun addPoint(sessionId: String, point: TrackPoint) = Unit
        override suspend fun clearPoints(sessionId: String) = Unit
    }
}
