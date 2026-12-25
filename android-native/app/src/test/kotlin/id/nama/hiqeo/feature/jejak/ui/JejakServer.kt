package id.nama.hiqeo.feature.jejak.ui

import android.os.Looper
import id.nama.hiqeo.core.auth.StoredSession
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.media.R2Uploader
import id.nama.hiqeo.core.network.FriendApi
import id.nama.hiqeo.core.network.JejakApi
import id.nama.hiqeo.core.network.MediaApi
import id.nama.hiqeo.core.network.OfflineGetCache
import id.nama.hiqeo.core.network.ReportApi
import id.nama.hiqeo.core.network.buildApiClient
import id.nama.hiqeo.core.network.buildRetrofit
import id.nama.hiqeo.core.network.dto.ProfileDto
import id.nama.hiqeo.core.network.hiqeoJson
import id.nama.hiqeo.core.network.withoutSilentRetry
import id.nama.hiqeo.feature.jejak.data.JejakRepository
import id.nama.hiqeo.feature.social.data.BlockRepository
import id.nama.hiqeo.feature.social.data.SocialRepository
import id.nama.hiqeo.testAead
import id.nama.hiqeo.testDataStore
import java.util.concurrent.CopyOnWriteArrayList
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.Assert.assertTrue
import org.junit.rules.ExternalResource
import org.junit.rules.TemporaryFolder
import org.robolectric.Shadows.shadowOf

const val ME = "11111111-1111-1111-1111-111111111111"
const val OTHER = "22222222-2222-2222-2222-222222222222"

/** Server tiruan beserta repositori Jejak, blokir, dan sosial yang memakainya. [answer] menjawab "METODE /jalur". */
class JejakServer : ExternalResource() {
    private val tmp = TemporaryFolder()
    val web = MockWebServer()
    val calls = CopyOnWriteArrayList<String>()

    @Volatile
    var answer: (call: String, body: String) -> MockResponse = { _, _ -> MockResponse().setResponseCode(404) }
    lateinit var tokens: TokenStore
    lateinit var jejak: JejakRepository
    lateinit var blocks: BlockRepository
    lateinit var social: SocialRepository
    val retrofit by lazy { web.url("/").toString().trimEnd('/').let { buildRetrofit(it, buildApiClient(it, tokens, hiqeoJson, sleep = {}), hiqeoJson) } }

    override fun before() {
        tmp.create()
        web.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val call = "${request.method} ${request.path}"
                calls += call
                return answer(call, request.body.readUtf8())
            }
        }
        web.start()
        tokens = TokenStore(testDataStore(tmp.newFolder()), testAead(), hiqeoJson)
        tokens.saveBlocking(StoredSession("a", "r", ProfileDto(id = ME, username = "aku")))
        val cache = OfflineGetCache(tmp.newFolder(), hiqeoJson)
        // Unggahan ke penyimpanan foto ikut dijawab [answer] sebagai "PUT /r2".
        val storage = OkHttpClient.Builder().addInterceptor { it.proceed(it.request().newBuilder().url(web.url("/r2")).build()) }.build()
        jejak = JejakRepository(retrofit.withoutSilentRetry().create(JejakApi::class.java), R2Uploader(retrofit.create(MediaApi::class.java), storage, hiqeoJson), cache, tokens, hiqeoJson)
        blocks = BlockRepository(retrofit.create(FriendApi::class.java), cache, tokens, hiqeoJson)
        social = SocialRepository(retrofit.create(FriendApi::class.java), retrofit.create(ReportApi::class.java), cache, tokens, hiqeoJson)
    }

    override fun after() {
        web.shutdown()
        tmp.delete()
    }
}

fun json(body: String, code: Int = 200): MockResponse = MockResponse().setResponseCode(code).setBody(body)

fun post(id: String, author: String = OTHER, more: String = "") = """{"id":"$id","author_id":"$author","caption":"c-$id","username":"rani","created_at":"2026-12-20T03:00:00Z"$more}"""

fun page(vararg posts: String, next: String? = null) = json("""{"can_view_jejak":true,"items":[${posts.joinToString()}],"nextCursor":${next?.let { "\"$it\"" }}}""")

/** Menjalankan looper utama sampai [done] terpenuhi. */
fun settle(what: () -> Any?, done: () -> Boolean) {
    val deadline = System.nanoTime() + 10_000_000_000
    while (!done()) {
        assertTrue("Tidak selesai: ${what()}", System.nanoTime() < deadline)
        shadowOf(Looper.getMainLooper()).idle()
        Thread.sleep(5)
    }
}
