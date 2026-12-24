package id.nama.hiqeo.feature.auth

import android.os.Looper
import androidx.credentials.exceptions.GetCredentialCancellationException
import androidx.credentials.exceptions.GetCredentialException
import androidx.credentials.exceptions.NoCredentialException
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.emptyPreferences
import androidx.lifecycle.SavedStateHandle
import id.nama.hiqeo.core.auth.StoredSession
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.crypto.IdentityKeyStore
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.AuthApi
import id.nama.hiqeo.core.network.PresenceApi
import id.nama.hiqeo.core.network.ProfileApi
import id.nama.hiqeo.core.network.buildApiClient
import id.nama.hiqeo.core.network.buildRetrofit
import id.nama.hiqeo.core.network.dto.ProfileDto
import id.nama.hiqeo.core.network.hiqeoJson
import id.nama.hiqeo.core.push.PushTokenRegistrar
import id.nama.hiqeo.core.realtime.RealtimeClient
import id.nama.hiqeo.core.realtime.RefreshResult
import id.nama.hiqeo.testAead
import id.nama.hiqeo.testDataStore
import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import okhttp3.mockwebserver.SocketPolicy
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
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

/** Alur login dari jawaban server sampai state layar: setiap kegagalan harus terlihat, dan akun yang sudah masuk tidak boleh lepas diam-diam. */
@RunWith(RobolectricTestRunner::class)
class AuthFlowTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val server = MockWebServer()
    private lateinit var tokens: TokenStore
    private lateinit var repository: AuthRepository
    private val routes = mutableMapOf<String, () -> MockResponse>()

    @Before
    fun setUp() {
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest) = routes[request.path.orEmpty().substringBefore('?')]?.invoke() ?: MockResponse().setResponseCode(404)
        }
        server.start()
        tokens = TokenStore(testDataStore(tmp.newFolder()), testAead(), hiqeoJson)
        repository = repository(tokens)
    }

    @After
    fun tearDown() = server.shutdown()

    private fun repository(tokens: TokenStore): AuthRepository {
        val base = server.url("/").toString().trimEnd('/')
        val retrofit = buildRetrofit(base, buildApiClient(base, tokens, hiqeoJson, sleep = {}), hiqeoJson)
        return AuthRepository(
            retrofit.create(AuthApi::class.java), retrofit.create(ProfileApi::class.java), tokens,
            IdentityKeyStore(testDataStore(tmp.newFolder()), testAead()), GoogleCredentialClient(), hiqeoJson,
            PushTokenRegistrar(retrofit.create(PresenceApi::class.java), hiqeoJson, { null }, { null }, { "hp" }, { null }),
            RealtimeClient(OkHttpClient(), "ws://localhost/", { null }, { RefreshResult.Ok }, hiqeoJson, CoroutineScope(Dispatchers.Default)),
        )
    }

    private fun json(body: String, code: Int = 200) = MockResponse().setResponseCode(code).setBody(body)

    private fun pair(user: String = """{"id":"u","full_name":"Raka","username":"raka"}""") =
        json("""{"accessToken":"a1","refreshToken":"r1","expiresIn":900,"tokenType":"Bearer","user":$user}""")

    private fun failure(block: suspend () -> Unit): ApiException = runBlocking {
        try {
            block()
            throw AssertionError("Seharusnya gagal")
        } catch (e: ApiException) {
            e
        }
    }

    private fun await(what: String, condition: () -> Boolean) {
        val deadline = System.nanoTime() + 10_000_000_000
        while (!condition()) {
            assertTrue("Tidak tercapai: $what", System.nanoTime() < deadline)
            shadowOf(Looper.getMainLooper()).idle()
            Thread.sleep(5)
        }
    }

    @Test
    fun akunBaruLangsungTampilTanpaMembukaUlangAplikasi() {
        routes[EXCHANGE] = { pair() }
        val vm = AuthViewModel(repository, SavedStateHandle())
        await("mulai sebagai tamu") { !vm.state.value.signedIn }
        vm.completeOAuth("kode")
        await("masuk") { vm.state.value.signedIn && !vm.state.value.busy }
        assertEquals("Raka", vm.state.value.user?.fullName)
        assertNull(vm.state.value.error)
    }

    @Test
    fun kegagalanTukarTokenSelaluPunyaPesan() {
        val cases = mapOf(
            json("""{"code":"GOOGLE_NOT_CONFIGURED"}""", 503) to 503,
            json("""{"code":"CODE_EXPIRED_OR_INVALID"}""", 401) to 401,
            json("<html>502</html>") to 502,
            MockResponse().setSocketPolicy(SocketPolicy.DISCONNECT_AT_START) to 0,
        )
        cases.forEach { (response, status) ->
            routes[EXCHANGE] = { response }
            val vm = AuthViewModel(repository, SavedStateHandle())
            vm.completeOAuth("kode")
            await("galat $status tampil") { vm.state.value.error != null && !vm.state.value.busy }
            assertTrue(vm.state.value.error!!.isNotBlank())
            assertFalse(vm.state.value.signedIn)
        }
        assertEquals("Waktu masuk lewat browser habis. Coba masuk lagi.", failure { routes[EXCHANGE] = { json("{}", 401) }; repository.completeOAuth("x") }.message)
    }

    @Test
    fun tokenTanpaProfilMengambilProfilDulu() {
        routes[EXCHANGE] = { pair("null") }
        routes[ME] = { json("""{"profile":{"id":"u","full_name":"Raka"}}""") }
        runBlocking { repository.completeOAuth("kode") }
        assertEquals("Raka", tokens.current()?.user?.fullName)

        routes[ME] = { json("""{"profile":null}""") }
        assertEquals("PROFILE_NOT_FOUND", failure { repository.completeOAuth("kode") }.code)
        assertNull("Tidak tertinggal token tanpa akun", tokens.current())
    }

    @Test
    fun layarYangTertutupTidakMembatalkanPenukaranToken() {
        routes[EXCHANGE] = { pair().setHeadersDelay(300, TimeUnit.MILLISECONDS) }
        runBlocking {
            val login = launch(Dispatchers.IO) { repository.completeOAuth("kode") }
            delay(100)
            login.cancelAndJoin()
        }
        assertEquals("a1", tokens.current()?.accessToken)
    }

    @Test
    fun membukaAplikasiDenganSinyalBurukTidakMengeluarkanAkun() {
        tokens.saveBlocking(StoredSession("a", "r", ProfileDto(id = "u", fullName = "Raka")))
        routes[ME] = { MockResponse().setResponseCode(401) }
        routes[REFRESH] = { MockResponse().setSocketPolicy(SocketPolicy.DISCONNECT_AT_START) }
        runBlocking { repository.restore() }
        assertEquals("r", tokens.current()?.refreshToken)
    }

    @Test
    fun sesiYangDitolakServerDiberitahukan() {
        tokens.saveBlocking(StoredSession("a", "r", ProfileDto(id = "u")))
        routes[ME] = { MockResponse().setResponseCode(401) }
        routes[REFRESH] = { json("""{"code":"REFRESH_INVALID"}""", 401) }
        val vm = AuthViewModel(repository, SavedStateHandle())
        await("sesi berakhir") { vm.state.value.errorCode == "SESSION_EXPIRED" }
        assertFalse(vm.state.value.signedIn)
        assertNotNull(vm.state.value.error)
    }

    @Test
    fun loginYangTerputusKarenaProsesMatiDiberitahukan() {
        val vm = AuthViewModel(repository, SavedStateHandle(mapOf("picking_account" to true)))
        await("pesan terputus") { vm.state.value.errorCode == "GOOGLE_INTERRUPTED" }
        assertTrue(vm.state.value.offerBrowser)
    }

    @Test
    fun hpYangMenolakMenyimpanTetapMasukDanMemberiTahu() {
        val broken = object : DataStore<Preferences> {
            override val data: Flow<Preferences> = flowOf(emptyPreferences())
            override suspend fun updateData(transform: suspend (t: Preferences) -> Preferences): Preferences = throw IOException("disk penuh")
        }
        val store = TokenStore(broken, testAead(), hiqeoJson)
        routes[EXCHANGE] = { pair() }
        assertEquals(TokenStore.SESSION_NOT_SAVED, failure { repository(store).completeOAuth("kode") }.code)
        assertEquals("u", store.current()?.user?.id)
    }

    @Test
    fun refreshAkunLamaTidakMenimpaAkunBaru() {
        tokens.saveBlocking(StoredSession("lama", "r-lama", ProfileDto(id = "lama")))
        tokens.saveBlocking(StoredSession("baru", "r-baru", ProfileDto(id = "baru")))
        assertFalse(tokens.replaceBlocking({ it.refreshToken == "r-lama" }) { null })
        runBlocking { tokens.updateUser(ProfileDto(id = "lama", fullName = "Akun lama")) }
        assertEquals("baru", tokens.current()?.user?.id)
    }

    @Test
    fun hanyaPembatalanPenggunaYangDianggapBatal() {
        fun code(e: GetCredentialException) = googleSignInError(e).code
        assertEquals("GOOGLE_CANCELLED", code(GetCredentialCancellationException("activity is cancelled by the user.")))
        // Play services memakai tipe "dibatalkan" juga untuk akun yang ditolak; dulu ini kembali ke tamu tanpa pesan.
        val blocked = googleSignInError(GetCredentialCancellationException("[16] Account reauth failed."))
        assertEquals("GOOGLE_AUTH_FAILED", blocked.code)
        assertTrue("(kode 16)" in blocked.message.orEmpty())
        assertEquals("GOOGLE_NO_ACCOUNT", code(NoCredentialException()))
    }

    private companion object {
        const val EXCHANGE = "/v1/auth/oauth/exchange"
        const val REFRESH = "/v1/auth/refresh"
        const val ME = "/v1/profiles/me"
    }
}
