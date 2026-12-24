package id.nama.hiqeo.feature.plus.ui

import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import android.os.Looper
import androidx.lifecycle.SavedStateHandle
import androidx.test.core.app.ApplicationProvider
import id.nama.hiqeo.core.auth.StoredSession
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.crypto.IdentityKeyStore
import id.nama.hiqeo.core.media.R2Uploader
import id.nama.hiqeo.core.network.AuthApi
import id.nama.hiqeo.core.network.MediaApi
import id.nama.hiqeo.core.network.OfflineGetCache
import id.nama.hiqeo.core.network.PlusApi
import id.nama.hiqeo.core.network.PresenceApi
import id.nama.hiqeo.core.network.ProfileApi
import id.nama.hiqeo.core.network.buildApiClient
import id.nama.hiqeo.core.network.buildRetrofit
import id.nama.hiqeo.core.network.dto.ProfileDto
import id.nama.hiqeo.core.network.hiqeoJson
import id.nama.hiqeo.core.network.withoutSilentRetry
import id.nama.hiqeo.core.plus.EntitlementStore
import id.nama.hiqeo.core.plus.PlusRepository
import id.nama.hiqeo.core.push.PushTokenRegistrar
import id.nama.hiqeo.core.realtime.RealtimeClient
import id.nama.hiqeo.core.realtime.RefreshResult
import id.nama.hiqeo.feature.auth.AuthRepository
import id.nama.hiqeo.feature.auth.GoogleCredentialClient
import id.nama.hiqeo.feature.plus.data.StudentVerificationRepository
import id.nama.hiqeo.feature.plus.domain.StudentStatus
import id.nama.hiqeo.testAead
import id.nama.hiqeo.testDataStore
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import okhttp3.mockwebserver.SocketPolicy
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class StudentVerificationViewModelTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val server = MockWebServer()
    private val requests = CopyOnWriteArrayList<String>()
    private lateinit var tokens: TokenStore
    private val saved = SavedStateHandle()

    @Volatile
    private var latest = "null"

    @Volatile
    private var statusCode = 200

    @Volatile
    private var submit: () -> MockResponse = { MockResponse().setResponseCode(201).setBody("""{"verification":{}}""") }

    @Volatile
    private var otpRequest = MockResponse().setBody("""{"ok":true}""")

    @Before
    fun setUp() {
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val path = request.path.orEmpty().substringBefore('?')
                requests += "${request.method} $path"
                return when (path) {
                    "/v1/plus/student-verification" -> MockResponse().setResponseCode(statusCode).setBody("""{"latest":$latest,"items":[]}""")
                    "/v1/plus/student-verification/ktm-upload-url" -> MockResponse().setBody(
                        """{"uploadUrl":"https://r2.example/put?X-Amz-Signature=a","publicUrl":null,"objectKey":"student-verifications/u/a.webp","headers":{"Content-Type":"image/webp"}}""",
                    )
                    "/put" -> MockResponse()
                    "/v1/plus/student-verification/manual" -> submit()
                    "/v1/plus/student-verification/otp/request" -> otpRequest
                    "/v1/plus/student-verification/otp/confirm" -> MockResponse().setBody("""{"ok":true,"verified":true,"domain":"itb.ac.id"}""")
                    "/v1/profiles/me" -> MockResponse().setBody("""{"profile":{"id":"u","student_verified_at":"2026-12-24T00:00:00Z","student_verification_method":"academic_email_otp"}}""")
                    else -> MockResponse().setResponseCode(404)
                }
            }
        }
        server.start()
        tokens = TokenStore(testDataStore(tmp.newFolder()), testAead(), hiqeoJson)
        tokens.saveBlocking(StoredSession("a", "r", ProfileDto(id = "u", fullName = "Raka")))
    }

    @After
    fun tearDown() = server.shutdown()

    private fun viewModel(): StudentVerificationViewModel {
        val base = server.url("/").toString().trimEnd('/')
        val retrofit = buildRetrofit(base, buildApiClient(base, tokens, hiqeoJson, sleep = {}), hiqeoJson)
        val bare = OkHttpClient.Builder().addInterceptor { chain ->
            chain.proceed(chain.request().newBuilder().url(server.url(chain.request().url.encodedPath)).build())
        }.build()
        val plusApi = retrofit.withoutSilentRetry().create(PlusApi::class.java)
        val auth = AuthRepository(
            retrofit.create(AuthApi::class.java), retrofit.create(ProfileApi::class.java), tokens,
            IdentityKeyStore(testDataStore(tmp.newFolder()), testAead()), GoogleCredentialClient(), hiqeoJson,
            PushTokenRegistrar(retrofit.create(PresenceApi::class.java), hiqeoJson, { null }, { null }, { "hp" }, { null }),
            RealtimeClient(OkHttpClient(), "ws://localhost/", { null }, { RefreshResult.Ok }, hiqeoJson, CoroutineScope(Dispatchers.Default)),
        )
        val plus = PlusRepository(tokens, EntitlementStore(testDataStore(tmp.newFolder()), testAead()), plusApi, OfflineGetCache(tmp.newFolder(), hiqeoJson), hiqeoJson)
        return StudentVerificationViewModel(
            ApplicationProvider.getApplicationContext<Context>(), saved, auth, plus,
            StudentVerificationRepository(plusApi, R2Uploader(retrofit.create(MediaApi::class.java), bare, hiqeoJson), hiqeoJson),
        )
    }

    private fun await(what: String, condition: () -> Boolean) {
        val deadline = System.nanoTime() + 10_000_000_000
        while (!condition()) {
            assertTrue("Tidak tercapai: $what", System.nanoTime() < deadline)
            shadowOf(Looper.getMainLooper()).idle()
            Thread.sleep(5)
        }
    }

    private fun card(): Uri {
        val file: File = tmp.newFile()
        file.outputStream().use { Bitmap.createBitmap(40, 25, Bitmap.Config.ARGB_8888).compress(Bitmap.CompressFormat.PNG, 100, it) }
        return Uri.fromFile(file)
    }

    private fun readyToSubmit() = viewModel().also { vm ->
        vm.refresh()
        await("status dimuat") { vm.state.value.status == StudentStatus.NotSubmitted }
        vm.pickPhoto(card())
        await("foto siap") { vm.state.value.document != null && !vm.state.value.preparing }
    }

    @Test
    fun jawabanPengajuanYangHilangTidakMembukaFormLagi() {
        val vm = readyToSubmit()
        submit = {
            latest = """{"id":"v","status":"pending","institution_name":"ITB"}"""
            MockResponse().setSocketPolicy(SocketPolicy.DISCONNECT_AFTER_REQUEST)
        }
        vm.submitCard("Raka", "ITB", "")
        await("menunggu ditinjau") { vm.state.value.status is StudentStatus.Pending && !vm.state.value.busy }
        assertNull(vm.state.value.document)
        assertEquals("POST tidak diulang", 1, requests.count { it.endsWith("/manual") })
    }

    @Test
    fun pengajuanYangTidakTercatatBisaDikirimLagiTanpaMemilihUlangKartu() {
        val vm = readyToSubmit()
        submit = { MockResponse().setResponseCode(503) }
        vm.submitCard("Raka", "ITB", "")
        await("form terbuka lagi") { vm.state.value.status == StudentStatus.NotSubmitted && !vm.state.value.busy }
        assertNotNull(vm.state.value.document)
        assertNotNull(vm.state.value.documentError)
    }

    @Test
    fun kodeBaruSajaDimintaTetapMembukaIsianKodeLaluVerifikasiMemperbaruiProfil() {
        val vm = viewModel()
        vm.requestOtp("nama@gmail.com")
        assertTrue("email pribadi ditolak tanpa jaringan", vm.state.value.suggestDocument && requests.isEmpty())

        otpRequest = MockResponse().setResponseCode(429).setBody("""{"code":"OTP_COOLDOWN"}""")
        vm.requestOtp(" Nama@Students.ITB.ac.id ")
        await("tahap kode") { vm.otpEmail.value == "nama@students.itb.ac.id" && !vm.state.value.busy }

        vm.confirmOtp("123")
        assertNotNull("kode kurang dari 6 angka", vm.state.value.otpError)
        vm.confirmOtp("123456")
        await("terverifikasi") { vm.state.value.status is StudentStatus.Approved && !vm.state.value.busy }
        assertNull(vm.otpEmail.value)
        assertNotNull(tokens.session.value?.user?.studentVerifiedAt)
    }

    @Test
    fun tamuDanGagalMemuatPunyaKeadaanSendiri() {
        statusCode = 500
        val vm = viewModel()
        vm.refresh()
        await("gagal memuat") { vm.state.value.loadError != null }
        assertNull("form tidak ditampilkan selama status belum jelas", vm.state.value.status)

        tokens.saveBlocking(StoredSession("a", "r", null))
        vm.refresh()
        await("tamu") { !vm.state.value.signedIn }
    }
}
