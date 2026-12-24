package id.nama.hiqeo.feature.plus.data

import android.graphics.Bitmap
import id.nama.hiqeo.core.auth.StoredSession
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.media.R2Uploader
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.MediaApi
import id.nama.hiqeo.core.network.PlusApi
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
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class StudentVerificationRepositoryTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val api = MockWebServer()
    private val r2 = MockWebServer()
    private lateinit var repository: StudentVerificationRepository

    @Before
    fun setUp() {
        api.start()
        r2.start()
        val base = api.url("/").toString().trimEnd('/')
        val store = TokenStore(testDataStore(tmp.newFolder()), testAead(), hiqeoJson)
        store.saveBlocking(StoredSession("access-hiqeo", "refresh-hiqeo"))
        val retrofit = buildRetrofit(base, buildApiClient(base, store, hiqeoJson, sleep = {}), hiqeoJson)
        val bare = OkHttpClient.Builder().addInterceptor { chain ->
            val original = chain.request().url
            chain.proceed(chain.request().newBuilder().url(r2.url(original.encodedPath + "?" + original.encodedQuery)).build())
        }.build()
        repository = StudentVerificationRepository(retrofit.create(PlusApi::class.java), R2Uploader(retrofit.create(MediaApi::class.java), bare, hiqeoJson), hiqeoJson)
    }

    @After
    fun tearDown() {
        api.shutdown()
        r2.shutdown()
    }

    private fun document() = StudentDocument("%PDF-1.7 isi".toByteArray(), StudentDocument.PDF_MIME, Bitmap.createBitmap(1, 1, Bitmap.Config.ARGB_8888))

    @Test
    fun kartuDiunggahKeBucketPrivatTanpaTokenLaluDiajukan() = runBlocking {
        api.enqueue(
            MockResponse().setBody(
                """{"uploadUrl":"https://acc.r2.cloudflarestorage.com/priv/student-verifications/u/a.pdf?X-Amz-Signature=abc","publicUrl":null,
                   "objectKey":"student-verifications/u/a.pdf","bucketTier":"private",
                   "headers":{"Content-Type":"application/pdf","Cache-Control":"private, no-store"}}""",
            ),
        )
        r2.enqueue(MockResponse().setResponseCode(200))
        api.enqueue(MockResponse().setResponseCode(201).setBody("""{"verification":{"id":"v","status":"pending","created_at":"2026-12-24T00:00:00.000Z"}}"""))

        val key = repository.uploadCard(document())
        repository.submitCard(" Raka ", "ITB", " ", StudentDocument.PDF_MIME, key)

        assertEquals("""{"contentType":"application/pdf","bytes":12}""", api.takeRequest().body.readUtf8())
        val put = r2.takeRequest()
        assertNull(put.getHeader("Authorization"))
        assertEquals("application/pdf", put.getHeader("Content-Type"))
        assertEquals("private, no-store", put.getHeader("Cache-Control"))
        assertEquals("%PDF-1.7 isi", put.body.readUtf8())
        val submit = api.takeRequest()
        assertEquals("/v1/plus/student-verification/manual", submit.path)
        assertEquals("Bearer access-hiqeo", submit.getHeader("Authorization"))
        // Nomor induk kosong tidak dikirim: body server `.strict()` dan kolomnya opsional.
        assertEquals(
            """{"fullName":"Raka","institutionName":"ITB","documentPath":"student-verifications/u/a.pdf","contentType":"application/pdf"}""",
            submit.body.readUtf8(),
        )
    }

    @Test
    fun otpDikirimSesuaiKontrakDanTidakDiulangSaatGagal() = runBlocking {
        api.enqueue(MockResponse().setBody("""{"ok":true,"domain":"itb.ac.id","expiresInSec":600}"""))
        api.enqueue(MockResponse().setResponseCode(503).setBody("""{"code":"DOWN"}"""))
        repository.requestOtp("nama@itb.ac.id")
        try {
            repository.confirmOtp("nama@itb.ac.id", "012345")
            fail("503 harus gagal")
        } catch (e: ApiException) {
            assertEquals(503, e.statusCode)
        }
        assertEquals("""{"email":"nama@itb.ac.id"}""", api.takeRequest().body.readUtf8())
        assertEquals("""{"email":"nama@itb.ac.id","otp":"012345"}""", api.takeRequest().body.readUtf8())
        assertEquals(2, api.requestCount)
    }

    @Test
    fun berkasDibatasiDanTandaPdfDiperiksa() {
        assertArrayEquals(ByteArray(10), readCapped(ByteArray(10).inputStream(), 10))
        assertNull(readCapped(ByteArray(11).inputStream(), 10))
        assertTrue(isPdf("%PDF-1.4".toByteArray()))
        assertFalse(isPdf("%PDF".toByteArray()))
        assertFalse(isPdf(byteArrayOf(0x50, 0x4b, 3, 4, 0, 0, 0)))
    }
}
