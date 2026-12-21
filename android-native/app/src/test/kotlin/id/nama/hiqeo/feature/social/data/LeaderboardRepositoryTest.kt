package id.nama.hiqeo.feature.social.data

import id.nama.hiqeo.core.auth.StoredSession
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.LeaderboardApi
import id.nama.hiqeo.core.network.OfflineGetCache
import id.nama.hiqeo.core.network.buildApiClient
import id.nama.hiqeo.core.network.buildRetrofit
import id.nama.hiqeo.core.network.dto.ProfileDto
import id.nama.hiqeo.core.network.hiqeoJson
import id.nama.hiqeo.feature.social.ui.leaderboardMetric
import id.nama.hiqeo.testAead
import id.nama.hiqeo.testDataStore
import kotlinx.coroutines.runBlocking
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class LeaderboardRepositoryTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val me = "11111111-1111-1111-1111-111111111111"
    private val server = MockWebServer()
    private lateinit var tokens: TokenStore
    private lateinit var repository: LeaderboardRepository

    private val body = """{"entries":[
        {"rank_pos":1,"user_id":"u-1","username":"rani","display_name":"Rani","avatar_url":null,"mountains_count":7,
         "total_distance_m":152340.5,"max_elevation_m":3726.0,"is_official":false,"has_plus_rim":true,"plus_plan_id":"annual"},
        {"rank_pos":2,"user_id":"u-2","username":"","display_name":"Pendaki Hiqeo","avatar_url":null,"mountains_count":1,
         "total_distance_m":8000,"max_elevation_m":0,"is_official":false,"has_plus_rim":false,"plus_plan_id":null}
    ],"category":"distance","period":"yearly","cached":false}"""

    @Before
    fun setUp() {
        server.start()
        val base = server.url("/").toString().trimEnd('/')
        tokens = TokenStore(testDataStore(tmp.newFolder()), testAead(), hiqeoJson)
        tokens.saveBlocking(StoredSession("a", "r", ProfileDto(id = me)))
        val retrofit = buildRetrofit(base, buildApiClient(base, tokens, hiqeoJson, sleep = {}), hiqeoJson)
        repository = LeaderboardRepository(retrofit.create(LeaderboardApi::class.java), OfflineGetCache(tmp.newFolder(), hiqeoJson), tokens, hiqeoJson)
    }

    @After
    fun tearDown() = server.shutdown()

    @Test
    fun periodeDikunciTahunanDanBarisDibaca() = runBlocking {
        server.enqueue(MockResponse().setBody(body))
        val page = repository.load(LeaderboardCategory.Distance)
        val request = server.takeRequest()
        assertEquals("/v1/leaderboard?category=distance&period=yearly", request.path)
        assertEquals("Bearer a", request.getHeader("Authorization"))
        assertFalse(page.fromCache)
        assertEquals(listOf(1, 2), page.entries.map { it.rank })
        assertTrue(page.entries[0].hasPlusRim)
        assertEquals("152 km", leaderboardMetric(page.entries[0], LeaderboardCategory.Distance))
        assertEquals("3726 mdpl", leaderboardMetric(page.entries[0], LeaderboardCategory.Elevation))
        assertEquals("7 gunung", leaderboardMetric(page.entries[0], LeaderboardCategory.Mountains))
    }

    @Test
    fun offlineMemakaiCachePrivatAkun() = runBlocking {
        server.enqueue(MockResponse().setBody(body))
        repository.load(LeaderboardCategory.Distance)
        repeat(3) { server.enqueue(MockResponse().setResponseCode(503)) }
        val page = repository.load(LeaderboardCategory.Distance)
        assertTrue(page.fromCache)
        assertEquals(2, page.entries.size)
    }

    @Test
    fun tanpaLoginTidakMemanggilServer() = runBlocking {
        tokens.clear()
        try {
            repository.load(LeaderboardCategory.Mountains)
            fail("harus melempar")
        } catch (e: ApiException) {
            assertEquals("SESSION_EXPIRED", e.code)
        }
        assertEquals(0, server.requestCount)
    }
}
