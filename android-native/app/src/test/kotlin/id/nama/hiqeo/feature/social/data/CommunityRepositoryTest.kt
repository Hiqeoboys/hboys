package id.nama.hiqeo.feature.social.data

import id.nama.hiqeo.core.auth.StoredSession
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.media.R2Uploader
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.CommunityApi
import id.nama.hiqeo.core.network.MediaApi
import id.nama.hiqeo.core.network.OfflineGetCache
import id.nama.hiqeo.core.network.buildApiClient
import id.nama.hiqeo.core.network.buildRetrofit
import id.nama.hiqeo.core.network.dto.CommunityMessageDto
import id.nama.hiqeo.core.network.dto.ProfileDto
import id.nama.hiqeo.core.network.dto.SendMessageRequest
import id.nama.hiqeo.core.network.hiqeoJson
import id.nama.hiqeo.core.plus.requiresPlusSocial
import id.nama.hiqeo.data.AccountPrefs
import id.nama.hiqeo.feature.social.domain.ReadMark
import id.nama.hiqeo.testAead
import id.nama.hiqeo.testDataStore
import java.io.File
import java.time.Instant
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import retrofit2.Retrofit

class CommunityRepositoryTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val me = "11111111-1111-1111-1111-111111111111"
    private val server = MockWebServer()
    private lateinit var cacheDir: File
    private lateinit var store: TokenStore
    private lateinit var retrofit: Retrofit
    private lateinit var prefs: AccountPrefs
    private lateinit var repository: CommunityRepository

    @Before
    fun setUp() {
        server.start()
        val base = server.url("/").toString().trimEnd('/')
        store = TokenStore(testDataStore(tmp.newFolder()), testAead(), hiqeoJson)
        store.saveBlocking(StoredSession("a", "r", ProfileDto(id = me)))
        retrofit = buildRetrofit(base, buildApiClient(base, store, hiqeoJson, sleep = {}), hiqeoJson)
        cacheDir = tmp.newFolder()
        prefs = AccountPrefs(testDataStore(tmp.newFolder()))
        repository = newRepository()
    }

    /** Instans baru dengan disk yang sama, setara proses aplikasi dimulai ulang. */
    private fun newRepository() = CommunityRepository(
        retrofit.create(CommunityApi::class.java),
        R2Uploader(retrofit.create(MediaApi::class.java), OkHttpClient(), hiqeoJson),
        OfflineGetCache(cacheDir, hiqeoJson),
        store,
        hiqeoJson,
        prefs,
    )

    @After
    fun tearDown() = server.shutdown()

    private fun sent(id: String) = """{"message":{"id":"$id","community_id":"c-1","sender_id":"$me","message_type":"text","content":"Halo","created_at":"2026-12-01T08:00:00.000Z"}}"""

    @Test
    fun pesanTeksHanyaMengirimFieldYangDiisi() = runBlocking {
        server.enqueue(MockResponse().setResponseCode(201).setBody(sent("m-1")))
        val message = repository.send("c-1", SendMessageRequest("text", content = "Halo"))
        assertEquals("m-1", message.id)
        val request = server.takeRequest()
        assertEquals("/v1/communities/c-1/messages", request.path)
        val body = hiqeoJson.parseToJsonElement(request.body.readUtf8()).jsonObject
        // Skema zod .strict(): null eksplisit untuk field yang tidak dipakai tidak pernah dikirim.
        assertEquals(setOf("message_type", "content"), body.keys)

        server.enqueue(MockResponse().setResponseCode(201).setBody(sent("m-2")))
        repository.send("c-1", SendMessageRequest("text", content = "@rani halo", replyToMessageId = "m-1", mentionedUserIds = listOf("u-rani")))
        val reply = hiqeoJson.parseToJsonElement(server.takeRequest().body.readUtf8()).jsonObject
        assertEquals(setOf("message_type", "content", "reply_to_message_id", "mentioned_user_ids"), reply.keys)
        assertEquals("u-rani", reply.getValue("mentioned_user_ids").jsonArray.single().jsonPrimitive.content)
    }

    @Test
    fun pesanVideoMembawaThumbnailDurasiDanMime() = runBlocking {
        server.enqueue(MockResponse().setResponseCode(201).setBody(sent("m-v")))
        repository.send(
            "c-1",
            SendMessageRequest(
                "video",
                mediaUrl = "https://media.hiqeo.id/community-media/c-1/v.mp4",
                mediaThumbnailUrl = "https://media.hiqeo.id/community-media/c-1/t.webp",
                mediaMime = "video/mp4",
                mediaDurationSec = 42,
            ),
        )
        val body = hiqeoJson.parseToJsonElement(server.takeRequest().body.readUtf8()).jsonObject
        assertEquals(setOf("message_type", "media_url", "media_thumbnail_url", "media_mime", "media_duration_sec"), body.keys)
        assertEquals(42, body.getValue("media_duration_sec").jsonPrimitive.content.toInt())
    }

    @Test
    fun gerbangPlusDanPostTidakDiulangSaat503() = runBlocking {
        server.enqueue(MockResponse().setResponseCode(403).setBody("""{"code":"HIQEO_PLUS_SOCIAL_REQUIRED","message":"Butuh Plus"}"""))
        try {
            repository.send("c-1", SendMessageRequest("text", content = "Halo"))
            fail("harus 403")
        } catch (e: ApiException) {
            assertTrue(e.requiresPlusSocial)
        }
        server.enqueue(MockResponse().setResponseCode(503).setBody("""{"code":"UNAVAILABLE","message":"sibuk"}"""))
        server.enqueue(MockResponse().setResponseCode(201).setBody(sent("m-dup")))
        try {
            repository.send("c-1", SendMessageRequest("text", content = "Halo"))
            fail("harus 503")
        } catch (e: ApiException) {
            assertEquals(503, e.statusCode)
            assertFalse(e.requiresPlusSocial)
        }
        assertEquals(2, server.requestCount)
    }

    @Test
    fun unreadDariDaftarDanLatestUnreadLaluCachePrivatSaatOffline() = runBlocking {
        server.enqueue(
            MockResponse().setBody(
                """{"communities":[
                  {"id":"c-1","name":"Merbabu","member_count":3,"is_member":true,"last_message_id":"m-5","last_message_sender_id":"u-rani",
                   "last_message_sender_name":"Rani","last_message_type":"image","last_message_at":"2026-12-01T08:00:00.000Z",
                   "last_read_at":"2026-12-01 07:00:00.123+00"},
                  {"id":"c-2","name":"Rinjani","is_member":true,"last_message_id":"m-7","last_message_sender_id":"u-budi",
                   "last_message_at":"2026-12-01T08:00:00.000Z","last_read_at":"2026-12-01 09:00:00+00"},
                  {"id":"c-3","name":"Semeru","is_member":false,"last_message_id":"m-9","last_message_sender_id":"u-budi",
                   "last_message_at":"2026-12-01T08:00:00.000Z"}
                ]}""",
            ),
        )
        server.enqueue(MockResponse().setBody("""{"items":[{"room_id":"c-1","message_id":"m-5"},{"room_id":"c-2","message_id":"m-7"}]}"""))
        val list = repository.refresh()
        assertEquals(listOf("c-1", "c-2"), list.mine.map { it.community.id })
        assertEquals(listOf(true, false, false), list.items.map { it.hasUnread })
        assertEquals("Rani: Foto", list.items.first().snippet)
        assertTrue(File(cacheDir, "users/$me/${CommunityRepository.LIST_KEY}.json").isFile)

        server.takeRequest()
        server.takeRequest()
        server.enqueue(MockResponse().setBody("""{"ok":true}"""))
        repository.markRead("c-1", CommunityMessageDto(id = "m-5", communityId = "c-1", senderId = "u-rani", createdAt = "2026-12-01T08:00:00.000Z"))
        val read = server.takeRequest()
        assertEquals("/v1/communities/c-1/read", read.path)
        assertEquals("""{"messageId":"m-5"}""", read.body.readUtf8())
        assertFalse(repository.list.value!!.hasAnyUnread)

        // Offline: daftar dari cache privat akun, latest-unread tidak dipanggil.
        repeat(3) { server.enqueue(MockResponse().setResponseCode(503)) }
        val cached = repository.refresh()
        assertTrue(cached.fromCache)
        assertEquals(3, cached.items.size)
    }

    @Test
    fun penandaBacaBertahanSetelahProsesMatiDanHilangSaatGantiAkun() = runBlocking {
        server.enqueue(
            MockResponse().setBody(
                """{"communities":[{"id":"c-1","name":"Merbabu","is_member":true,"last_message_id":"m-5","last_message_sender_id":"u-rani",
                  "last_message_at":"2026-12-01T08:00:00.000Z","last_read_at":"2026-12-01T07:00:00.000Z"}]}""",
            ),
        )
        server.enqueue(MockResponse().setBody("""{"items":[{"room_id":"c-1","message_id":"m-5","last_read_message_id":"m-4"}]}"""))
        assertTrue(repository.refresh().hasAnyUnread)
        assertEquals(ReadMark(Instant.parse("2026-12-01T07:00:00Z").toEpochMilli(), "m-4"), repository.readCursor("c-1"))
        server.enqueue(MockResponse().setResponseCode(500).setBody("""{"code":"INTERNAL","message":"x"}"""))
        // POST read gagal: penanda lokal tetap tersimpan dan kursor ruang ikut maju.
        repository.markRead("c-1", CommunityMessageDto(id = "m-5", communityId = "c-1", senderId = "u-rani", createdAt = "2026-12-01T08:00:00.000Z"))
        assertEquals("m-5", repository.readCursor("c-1")?.messageId)
        repeat(3) { server.takeRequest() }

        // Proses mati lalu offline: daftar dari cache, titik unread tidak muncul lagi karena penanda dimuat dari disk.
        val restarted = newRepository()
        repeat(3) { server.enqueue(MockResponse().setResponseCode(503)) }
        assertFalse(restarted.refresh().hasAnyUnread)

        // Logout/ganti akun: penanda akun lama dibuang dari memori dan disk.
        restarted.clearForAccountChange()
        prefs.clearChatReadMarks(me)
        assertNull(restarted.list.value)
        repeat(3) { server.enqueue(MockResponse().setResponseCode(503)) }
        assertTrue(restarted.refresh().hasAnyUnread)
    }

    @Test
    fun kunciCachePesanAmanUntukOfflineGetCache() {
        assertEquals("comm_msgs_0f8fad5bd9cb469fa16570867728950e", CommunityRepository.messagesKey("0F8FAD5B-D9CB-469F-A165-70867728950E"))
    }
}
