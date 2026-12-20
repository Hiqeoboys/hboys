package id.nama.hiqeo.core.network

import id.nama.hiqeo.core.auth.StoredSession
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.dto.GoogleLoginRequest
import id.nama.hiqeo.core.network.dto.LogoutRequest
import id.nama.hiqeo.core.network.dto.ProfilePatch
import id.nama.hiqeo.core.network.dto.RegisterRequest
import id.nama.hiqeo.core.network.dto.TokenPairResponse
import id.nama.hiqeo.testAead
import id.nama.hiqeo.testDataStore
import java.time.LocalDate
import kotlinx.coroutines.runBlocking
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class DtoContractTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val server = MockWebServer()
    private lateinit var store: TokenStore
    private lateinit var authApi: AuthApi
    private lateinit var profileApi: ProfileApi

    @Before
    fun setUp() {
        server.start()
        store = TokenStore(testDataStore(tmp.newFolder()), testAead(), hiqeoJson)
        val base = server.url("/").toString().trimEnd('/')
        val retrofit = buildRetrofit(base, buildApiClient(base, store, hiqeoJson, sleep = {}), hiqeoJson)
        authApi = retrofit.create(AuthApi::class.java)
        profileApi = retrofit.create(ProfileApi::class.java)
    }

    @After
    fun tearDown() = server.shutdown()

    @Test
    fun decodesTokenPairWithSnakeCaseUserAndUnknownFields() {
        val pair = hiqeoJson.decodeFromString<TokenPairResponse>(TOKEN_PAIR_FIXTURE)
        assertEquals("a.b.c", pair.accessToken)
        assertEquals(900, pair.expiresIn)
        val user = pair.user!!
        assertEquals("rani.daki", user.username)
        assertEquals("Rani", user.fullName)
        assertEquals("2000-01-02", user.birthDate)
        assertTrue(user.isPlus)
        assertEquals("annual", user.plusPlanId)
        assertFalse(user.isOfficial)
    }

    @Test
    fun decodesRefreshResponseWithNullUser() {
        val pair = hiqeoJson.decodeFromString<TokenPairResponse>(
            """{"accessToken":"x","refreshToken":"y","expiresIn":900,"tokenType":"Bearer","user":null}""",
        )
        assertNull(pair.user)
    }

    @Test
    fun requestBodiesMatchStrictZodSchemas() {
        assertEquals("{}", hiqeoJson.encodeToString(LogoutRequest()))
        assertEquals("""{"refreshToken":"r"}""", hiqeoJson.encodeToString(LogoutRequest("r")))
        assertEquals("""{"idToken":"tok"}""", hiqeoJson.encodeToString(GoogleLoginRequest("tok")))
        assertEquals(
            """{"username":"budi","publicKeyBase64":"$PUBLIC_KEY"}""",
            hiqeoJson.encodeToString(RegisterRequest("budi", PUBLIC_KEY)),
        )
    }

    @Test
    fun profilePatchSendsOnlyChangedFields() {
        assertEquals("""{"full_name":"Rani"}""", ProfilePatch().fullName("Rani").toJson().toString())
        assertEquals("""{"birth_date":"2000-01-02"}""", ProfilePatch().birthDate(LocalDate.of(2000, 1, 2)).toJson().toString())
        assertEquals("{}", ProfilePatch().toJson().toString())
    }

    @Test
    fun profilePatchKeepsExplicitNullOverRetrofit() = runBlocking {
        server.enqueue(MockResponse().setBody("""{"profile":{"id":"u1"}}"""))
        profileApi.patchMe(ProfilePatch().birthDate(null).toJson())

        val request = server.takeRequest()
        assertEquals("PATCH", request.method)
        assertEquals("/v1/profiles/me", request.path)
        assertEquals("""{"birth_date":null}""", request.body.readUtf8())
    }

    @Test
    fun errorEnvelopeMapsToApiException() {
        server.enqueue(
            MockResponse().setResponseCode(409)
                .setBody("""{"code":"USERNAME_UNAVAILABLE","message":"Username sudah dipakai oleh pendaki lain."}"""),
        )
        val error = assertThrows(ApiException::class.java) {
            runBlocking { apiCall(hiqeoJson) { profileApi.register(RegisterRequest("budi", PUBLIC_KEY)) } }
        }
        assertEquals(409, error.statusCode)
        assertEquals("USERNAME_UNAVAILABLE", error.code)
        assertEquals("Username sudah dipakai oleh pendaki lain.", error.message)
    }

    @Test
    fun publicEndpoint401KeepsServerCode() {
        store.saveBlocking(StoredSession("access", "refresh-0123456789abcdef"))
        server.enqueue(MockResponse().setResponseCode(401).setBody("""{"code":"GOOGLE_AUTH_FAILED","message":"x"}"""))
        val error = assertThrows(ApiException::class.java) {
            runBlocking { apiCall(hiqeoJson) { authApi.google(GoogleLoginRequest("id-token-123")) } }
        }
        assertEquals("GOOGLE_AUTH_FAILED", error.code)
        assertEquals(1, server.requestCount)
    }

    @Test
    fun unrecoverable401OnAuthedRequestIsSessionExpired() {
        store.saveBlocking(StoredSession("access", "refresh-0123456789abcdef"))
        server.enqueue(MockResponse().setResponseCode(401))
        server.enqueue(MockResponse().setResponseCode(401).setBody("""{"code":"REFRESH_TOKEN_REVOKED"}"""))
        val error = assertThrows(ApiException::class.java) {
            runBlocking { apiCall(hiqeoJson) { profileApi.me() } }
        }
        assertEquals("SESSION_EXPIRED", error.code)
        assertNull(store.current())
    }

    @Test
    fun connectionFailureMapsToNetworkUnreachable() {
        server.shutdown()
        val error = assertThrows(ApiException::class.java) {
            runBlocking { apiCall(hiqeoJson) { profileApi.me() } }
        }
        assertEquals("NETWORK_UNREACHABLE", error.code)
    }

    private companion object {
        const val PUBLIC_KEY = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="

        // Bentuk sesuai `sanitizeProfile` di backend/src/routes/auth.ts, ditambah field yang belum dikenal klien.
        val TOKEN_PAIR_FIXTURE = """
            {"accessToken":"a.b.c","refreshToken":"r","expiresIn":900,"tokenType":"Bearer",
             "user":{"id":"7f6c","username":"rani.daki","public_key":null,"full_name":"Rani",
             "avatar_url":null,"email":"rani@example.com","birth_date":"2000-01-02","role":"user",
             "is_plus":true,"plus_plan_id":"annual","plus_started_at":"2026-01-01T00:00:00.000Z",
             "plus_expires_at":null,"is_official":false,"last_seen_at":null,"username_changed_at":null,
             "stats_visibility":"everyone","student_verified_at":null,"student_verification_method":null,
             "student_institution_domain":null,"created_at":"2026-01-01T00:00:00.000Z",
             "updated_at":"2026-01-01T00:00:00.000Z","field_baru":1}}
        """.trimIndent()
    }
}
