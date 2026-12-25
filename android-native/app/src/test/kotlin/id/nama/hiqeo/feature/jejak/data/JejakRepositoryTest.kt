package id.nama.hiqeo.feature.jejak.data

import id.nama.hiqeo.core.auth.StoredSession
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.media.R2Uploader
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.FriendApi
import id.nama.hiqeo.core.network.JejakApi
import id.nama.hiqeo.core.network.MediaApi
import id.nama.hiqeo.core.network.OfflineGetCache
import id.nama.hiqeo.core.network.buildApiClient
import id.nama.hiqeo.core.network.buildRetrofit
import id.nama.hiqeo.core.network.dto.CreateJejakBody
import id.nama.hiqeo.core.network.dto.JejakCommentDto
import id.nama.hiqeo.core.network.dto.JejakPostDto
import id.nama.hiqeo.core.network.dto.ProfileDto
import id.nama.hiqeo.core.network.hiqeoJson
import id.nama.hiqeo.core.network.withoutSilentRetry
import id.nama.hiqeo.feature.social.data.BlockRepository
import id.nama.hiqeo.feature.social.data.isRouteMissing
import id.nama.hiqeo.testAead
import id.nama.hiqeo.testDataStore
import java.time.Instant
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.SocketPolicy
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class JejakRepositoryTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val me = "11111111-1111-1111-1111-111111111111"
    private val server = MockWebServer()
    private val r2 = MockWebServer()
    private lateinit var tokens: TokenStore
    private lateinit var repository: JejakRepository
    private lateinit var blocks: BlockRepository

    @Before
    fun setUp() {
        server.start()
        r2.start()
        val base = server.url("/").toString().trimEnd('/')
        tokens = TokenStore(testDataStore(tmp.newFolder()), testAead(), hiqeoJson)
        tokens.saveBlocking(StoredSession("a", "r", ProfileDto(id = me)))
        val retrofit = buildRetrofit(base, buildApiClient(base, tokens, hiqeoJson, sleep = {}), hiqeoJson)
        val bare = OkHttpClient.Builder().addInterceptor { chain -> chain.proceed(chain.request().newBuilder().url(r2.url(chain.request().url.encodedPath)).build()) }.build()
        val cache = OfflineGetCache(tmp.newFolder(), hiqeoJson)
        repository = JejakRepository(retrofit.withoutSilentRetry().create(JejakApi::class.java), R2Uploader(retrofit.create(MediaApi::class.java), bare, hiqeoJson), cache, tokens, hiqeoJson)
        blocks = BlockRepository(retrofit.create(FriendApi::class.java), cache, tokens, hiqeoJson)
    }

    @After
    fun tearDown() {
        server.shutdown()
        r2.shutdown()
    }

    private fun failure(block: suspend () -> Unit): ApiException = runBlocking {
        try {
            block()
        } catch (e: ApiException) {
            return@runBlocking e
        }
        throw AssertionError("harus melempar")
    }

    /** Jalankan [block] sambil mencatat perubahan yang disiarkan. */
    private fun changesDuring(block: suspend () -> Unit): List<JejakChange> = runBlocking {
        val seen = mutableListOf<JejakChange>()
        val collector = CoroutineScope(Dispatchers.Unconfined).launch(start = CoroutineStart.UNDISPATCHED) { repository.changes.collect { seen += it } }
        block()
        collector.cancel()
        seen
    }

    @Test
    fun jejakSendiriDibacaBesertaSesiDanCacheTanpaKursor() = runBlocking {
        server.enqueue(MockResponse().setBody(PAGE))
        val page = repository.mine()
        assertEquals("/v1/profiles/$me/jejak?limit=20", server.takeRequest().path)
        assertEquals("abc", page.nextCursor)
        val post = page.posts.single()
        assertEquals("@raka", post.author.label)
        assertEquals(8240.5, post.session!!.distanceM!!, 0.0)
        assertNull(post.session!!.maxElevationM)
        assertEquals(1080, post.media.single().width)

        repeat(3) { server.enqueue(MockResponse().setResponseCode(503)) }
        val cached = repository.mine()
        assertTrue(cached.fromCache)
        assertNull(cached.nextCursor)
        assertEquals(page.posts, cached.posts)
    }

    @Test
    fun serverLamaDibedakanDariProfilYangTidakAda() {
        server.enqueue(MockResponse().setResponseCode(404).setBody("""{"message":"Route GET:/v1/profiles/x/jejak not found","error":"Not Found","statusCode":404}"""))
        assertTrue(failure { repository.mine() }.isRouteMissing)
        server.enqueue(MockResponse().setResponseCode(404).setBody("""{"code":"PROFILE_NOT_FOUND"}"""))
        assertFalse(failure { repository.ofUser("u-2") }.isRouteMissing)
    }

    @Test
    fun jejakTertutupBukanDaftarKosong() = runBlocking {
        server.enqueue(MockResponse().setBody("""{"can_view_jejak":false,"items":[],"nextCursor":null}"""))
        assertFalse(repository.ofUser("u-2").canView)
    }

    @Test
    fun sukaKembaliBilaServerMenolakDanHilangBilaJejaknyaDihapus() {
        server.enqueue(MockResponse().setResponseCode(500))
        assertEquals(
            listOf(JejakChange.Liked("p", true), JejakChange.Liked("p", false)),
            changesDuring { failure { repository.setLiked("p", true) } },
        )
        server.enqueue(MockResponse().setResponseCode(404).setBody("""{"code":"POST_NOT_FOUND"}"""))
        assertEquals(JejakChange.Removed("p"), changesDuring { failure { repository.setLiked("p", true) } }.last())
    }

    @Test
    fun perubahanTidakDihitungDuaKali() {
        val posts = listOf(JejakPostDto(id = "p", authorId = "u", likesCount = 3), JejakPostDto(id = "q", authorId = "u"))
        val liked = posts.applying(JejakChange.Liked("p", true)).applying(JejakChange.Liked("p", true))
        assertEquals(listOf(4, 0), liked.map { it.likesCount })
        assertEquals(3, liked.applying(JejakChange.Liked("p", false)).first().likesCount)
        assertEquals(0, posts.applying(JejakChange.Commented("q", -1)).last().commentsCount)
        assertEquals(listOf("q"), posts.applying(JejakChange.Removed("p")).map { it.id })
    }

    @Test
    fun fotoDiunggahTanpaTokenLaluIkutDikirim() = runBlocking {
        server.enqueue(MockResponse().setBody("""{"uploadUrl":"https://acc.r2.cloudflarestorage.com/jejak-media/u/a.webp","publicUrl":"https://cdn.hiqeo.app/jejak-media/u/a.webp","objectKey":"jejak-media/u/a.webp","headers":{"Content-Type":"image/webp"}}"""))
        r2.enqueue(MockResponse())
        server.enqueue(MockResponse().setResponseCode(201).setBody("""{"post":{"id":"p"}}"""))
        val photo = repository.uploadPhoto(ByteArray(12), 1080, 1350)
        repository.create(CreateJejakBody("Pagi di Prau", "friends", listOf(photo), hikeSessionId = "s-1"))
        assertEquals("""{"kind":"jejak-media","contentType":"image/webp","bytes":12}""", server.takeRequest().body.readUtf8())
        assertNull(r2.takeRequest().getHeader("Authorization"))
        // Body server `.strict()`: yang kosong tidak dikirim, yang wajib tidak boleh hilang.
        assertEquals(
            """{"caption":"Pagi di Prau","visibility":"friends","media":[{"objectKey":"jejak-media/u/a.webp","publicUrl":"https://cdn.hiqeo.app/jejak-media/u/a.webp","mediaType":"image","contentType":"image/webp","byteSize":12,"width":1080,"height":1350}],"hikeSessionId":"s-1"}""",
            server.takeRequest().body.readUtf8(),
        )
    }

    @Test
    fun jawabanHilangTidakMengirimDuaKaliDanBisaDiperiksa() {
        server.enqueue(MockResponse().setSocketPolicy(SocketPolicy.DISCONNECT_AFTER_REQUEST))
        assertEquals(0, failure { repository.create(CreateJejakBody("Pagi di Prau", "public", emptyList())) }.statusCode)
        assertEquals(1, server.requestCount)

        val now = Instant.parse("2026-12-25T05:10:00Z")
        server.enqueue(MockResponse().setBody(PAGE))
        assertEquals(listOf(JejakChange.Created), changesDuring { assertTrue(repository.wasPosted("Pagi di Prau", now)) })
        server.enqueue(MockResponse().setBody(PAGE))
        runBlocking { assertFalse(repository.wasPosted("Caption lain", now)) }
        server.enqueue(MockResponse().setBody(PAGE))
        runBlocking { assertFalse("Jejak lama dengan caption sama", repository.wasPosted("Pagi di Prau", now.plusSeconds(90_000))) }
    }

    @Test
    fun jumlahKomentarHanyaMenghitungYangTampil() {
        val shown = JejakCommentDto(id = "c", postId = "p", authorId = "u", content = "Mantap")
        val hidden = shown.copy(isHidden = true)
        repeat(4) { server.enqueue(MockResponse().setBody("""{"ok":true}""")) }
        assertEquals(listOf(JejakChange.Commented("p", -1)), changesDuring { repository.setCommentHidden(shown, true) })
        assertEquals("""{"hidden":true}""", server.takeRequest().body.readUtf8())
        assertEquals(listOf(JejakChange.Commented("p", 1)), changesDuring { repository.setCommentHidden(hidden, false) })
        assertEquals(emptyList<JejakChange>(), changesDuring { repository.deleteComment(hidden) })
        assertEquals(listOf(JejakChange.Commented("p", -1)), changesDuring { repository.deleteComment(shown) })
    }

    @Test
    fun blokirDisimpanDiCacheDanDikosongkanSaatAkunBerganti() = runBlocking {
        server.enqueue(MockResponse().setBody("""{"users":[{"id":"u-9","username":"x","is_plus":false}]}"""))
        assertEquals("@x", blocks.load().single().label)
        server.enqueue(MockResponse().setBody("""{"ok":true}"""))
        blocks.block("u-8")
        assertEquals(setOf("u-9", "u-8"), blocks.ids.value)
        assertEquals(listOf("GET", "PUT"), List(2) { server.takeRequest().method })
        server.enqueue(MockResponse().setBody("""{"ok":true}"""))
        blocks.unblock("u-9")
        assertEquals(setOf("u-8"), blocks.ids.value)
        blocks.clearForAccountChange()
        assertEquals(emptySet<String>(), blocks.ids.value)
        repeat(3) { server.enqueue(MockResponse().setResponseCode(503)) }
        blocks.load()
        assertEquals("tanpa sinyal, daftar terakhir tetap berlaku", setOf("u-9"), blocks.ids.value)
    }

    private companion object {
        const val PAGE = """{"can_view_jejak":true,"nextCursor":"abc","items":[{"id":"p","author_id":"u","caption":"Pagi di Prau","mountain_id":"prau",
            "mountain_name":"Gunung Prau","trail_name":null,"hike_session_id":"s","visibility":"public","is_hidden":false,"likes_count":2,"comments_count":1,
            "created_at":"2026-12-25T05:00:00.123456Z","username":"raka","full_name":null,"avatar_url":null,"is_official":false,"is_plus":true,"viewer_liked":true,
            "session":{"activity_type":"hiking","distance_m":8240.5,"moving_seconds":11520,"elevation_gain_m":600,"max_elevation_m":null,"reached_summit":true},
            "has_plus_rim":true,"media":[{"id":"m","post_id":"p","public_url":"https://cdn.hiqeo.app/a.webp","media_type":"image","content_type":"image/webp","width":1080,"height":1350,"duration_sec":null,"thumbnail_url":null,"sort_order":0}]}]}"""
    }
}
