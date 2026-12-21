package id.nama.hiqeo.feature.social.data

import id.nama.hiqeo.core.auth.StoredSession
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.FriendApi
import id.nama.hiqeo.core.network.OfflineGetCache
import id.nama.hiqeo.core.network.ReportApi
import id.nama.hiqeo.core.network.buildApiClient
import id.nama.hiqeo.core.network.buildRetrofit
import id.nama.hiqeo.core.network.dto.ProfileDto
import id.nama.hiqeo.core.network.hiqeoJson
import id.nama.hiqeo.testAead
import id.nama.hiqeo.testDataStore
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class SocialRepositoryTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val server = MockWebServer()
    private lateinit var social: SocialRepository

    @Before
    fun setUp() {
        server.start()
        val base = server.url("/").toString().trimEnd('/')
        val store = TokenStore(testDataStore(tmp.newFolder()), testAead(), hiqeoJson)
        store.saveBlocking(StoredSession("a", "r", ProfileDto(id = "11111111-1111-1111-1111-111111111111")))
        val retrofit = buildRetrofit(base, buildApiClient(base, store, hiqeoJson, sleep = {}), hiqeoJson)
        social = SocialRepository(
            retrofit.create(FriendApi::class.java),
            retrofit.create(ReportApi::class.java),
            OfflineGetCache(tmp.newFolder(), hiqeoJson),
            store,
            hiqeoJson,
        )
    }

    @After
    fun tearDown() = server.shutdown()

    @Test
    fun laporanAkunMengirimMetadataFlutterDanMemotongDetail() = runBlocking {
        server.enqueue(MockResponse().setResponseCode(201).setBody("""{"ok":true,"id":"r1"}"""))
        social.report(ReportTarget.UserAccount, "u-2", "  Lainnya  ", details = "x".repeat(600), reportedUserId = "u-2")
        val body = hiqeoJson.parseToJsonElement(server.takeRequest().body.readUtf8()).jsonObject
        assertEquals(setOf("report_type", "target_id", "reason", "metadata"), body.keys)
        assertEquals("user_account", body["report_type"]!!.jsonPrimitive.content)
        assertEquals("Lainnya", body["reason"]!!.jsonPrimitive.content)
        val metadata = body["metadata"]!!.jsonObject
        assertEquals(setOf("reported_user_id", "details"), metadata.keys)
        assertEquals(500, metadata["details"]!!.jsonPrimitive.content.length)
    }

    @Test
    fun daftarTemanDariCacheAkunSaatOffline() = runBlocking {
        server.enqueue(
            MockResponse().setBody(
                """{"friendships":[{"id":"f1","requester_id":"11111111-1111-1111-1111-111111111111","addressee_id":"u-2",
                   "status":"accepted","other_id":"u-2","username":"rinjani"}]}""",
            ),
        )
        assertEquals("@rinjani", social.friendships().single().label)
        server.enqueue(MockResponse().setResponseCode(503))
        server.enqueue(MockResponse().setResponseCode(503))
        server.enqueue(MockResponse().setResponseCode(503))
        assertEquals("f1", social.friendships().single().id) // GET diulang 3x lalu jatuh ke cache.
    }

    @Test
    fun permintaanGandaDikenali() = runBlocking {
        server.enqueue(MockResponse().setBody("""{"friendship":{"id":"f1"},"duplicate":true}"""))
        assertTrue(social.requestFriend("u-2"))
        assertEquals("""{"targetUserId":"u-2"}""", server.takeRequest().body.readUtf8())
        server.enqueue(MockResponse().setResponseCode(201).setBody("""{"friendship":{"id":"f2"}}"""))
        assertEquals(false, social.requestFriend("u-3"))
    }
}
