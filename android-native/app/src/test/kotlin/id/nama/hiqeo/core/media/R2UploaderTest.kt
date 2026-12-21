package id.nama.hiqeo.core.media

import id.nama.hiqeo.core.auth.StoredSession
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.MediaApi
import id.nama.hiqeo.core.network.buildApiClient
import id.nama.hiqeo.core.network.buildRetrofit
import id.nama.hiqeo.core.network.hiqeoJson
import id.nama.hiqeo.testAead
import id.nama.hiqeo.testDataStore
import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class R2UploaderTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val api = MockWebServer()
    private val r2 = MockWebServer()
    private lateinit var uploader: R2Uploader

    @Before
    fun setUp() {
        api.start()
        r2.start()
        val base = api.url("/").toString().trimEnd('/')
        val store = TokenStore(testDataStore(tmp.newFolder()), testAead(), hiqeoJson)
        store.saveBlocking(StoredSession("access-hiqeo", "refresh-hiqeo"))
        val mediaApi = buildRetrofit(base, buildApiClient(base, store, hiqeoJson, sleep = {}), hiqeoJson).create(MediaApi::class.java)
        // URL presign wajib https; di tes host R2 dialihkan ke MockWebServer sebelum BridgeInterceptor menambah header.
        val bare = OkHttpClient.Builder().addInterceptor { chain ->
            val original = chain.request().url
            chain.proceed(chain.request().newBuilder().url(r2.url(original.encodedPath + "?" + original.encodedQuery)).build())
        }.build()
        uploader = R2Uploader(mediaApi, bare, hiqeoJson)
    }

    @After
    fun tearDown() {
        api.shutdown()
        r2.shutdown()
    }

    private fun grant(publicUrl: String = "https://media.hiqeo.id/avatars/u.webp") = MockResponse().setBody(
        """{"uploadUrl":"https://acc.r2.cloudflarestorage.com/pub/avatars/u.webp?X-Amz-Signature=abc","publicUrl":"$publicUrl",
           "objectKey":"avatars/u.webp","bucketTier":"public","headers":{"Content-Type":"image/webp","Cache-Control":"public, max-age=3600"}}""",
    )

    @Test
    fun presignBertokenLaluPutBersihDenganHeaderPersis() = runBlocking {
        val bytes = ByteArray(1234) { it.toByte() }
        api.enqueue(grant())
        r2.enqueue(MockResponse().setResponseCode(200))

        assertEquals("https://media.hiqeo.id/avatars/u.webp", uploader.upload("avatar", bytes, "image/webp"))

        val presign = api.takeRequest()
        assertEquals("/v1/media/presign", presign.path)
        assertEquals("Bearer access-hiqeo", presign.getHeader("Authorization"))
        assertEquals("""{"kind":"avatar","contentType":"image/webp","bytes":1234}""", presign.body.readUtf8())

        val put = r2.takeRequest()
        assertEquals("PUT", put.method)
        assertEquals("/pub/avatars/u.webp?X-Amz-Signature=abc", put.path)
        assertNull(put.getHeader("Authorization"))
        assertEquals("image/webp", put.getHeader("Content-Type"))
        assertEquals("public, max-age=3600", put.getHeader("Cache-Control"))
        assertEquals("1234", put.getHeader("Content-Length"))
        assertEquals(1234L, put.bodySize)
    }

    @Test
    fun putGagalTidakDiulang() = runBlocking {
        for (code in listOf(403, 503)) {
            api.enqueue(grant())
            r2.enqueue(MockResponse().setResponseCode(code))
            try {
                uploader.upload("avatar", ByteArray(10), "image/webp")
                fail("PUT $code harus gagal")
            } catch (e: ApiException) {
                assertEquals(code, e.statusCode)
            }
        }
        assertEquals(2, r2.requestCount)
    }

    @Test
    fun urlPublikPresignedDitolakSebelumPut() = runBlocking {
        api.enqueue(grant(publicUrl = "https://acc.r2.cloudflarestorage.com/x?X-Amz-Signature=1"))
        try {
            uploader.upload("avatar", ByteArray(10), "image/webp")
            fail("URL publik presigned harus ditolak")
        } catch (e: ApiException) {
            assertEquals("INVALID_PUBLIC_URL", e.code)
        }
        assertEquals(0, r2.requestCount)
    }

    @Test
    fun videoDariBerkasMembawaCommunityIdDanUkuranPersis() = runBlocking {
        val video = tmp.newFile("chat.mp4").apply { writeBytes(ByteArray(4321) { (it % 7).toByte() }) }
        api.enqueue(
            MockResponse().setBody(
                """{"uploadUrl":"https://acc.r2.cloudflarestorage.com/pub/community-media/c-1/v.mp4?X-Amz-Signature=abc",
                   "publicUrl":"https://media.hiqeo.id/community-media/c-1/v.mp4","objectKey":"community-media/c-1/v.mp4",
                   "bucketTier":"public","headers":{"Content-Type":"video/mp4","Cache-Control":"public, max-age=31536000"}}""",
            ),
        )
        r2.enqueue(MockResponse().setResponseCode(200))

        assertEquals("https://media.hiqeo.id/community-media/c-1/v.mp4", uploader.upload("community-media", video, "video/mp4", communityId = "c-1"))
        assertEquals("""{"kind":"community-media","contentType":"video/mp4","bytes":4321,"communityId":"c-1"}""", api.takeRequest().body.readUtf8())
        val put = r2.takeRequest()
        assertEquals("video/mp4", put.getHeader("Content-Type"))
        assertEquals("4321", put.getHeader("Content-Length"))
        assertEquals(video.readBytes().toList(), put.body.readByteArray().toList())
    }
}
