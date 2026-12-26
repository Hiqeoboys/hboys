package id.nama.hiqeo.core.network

import id.nama.hiqeo.core.auth.StoredSession
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.dto.AchievementSyncRequest
import id.nama.hiqeo.core.network.dto.CommunityMemberDto
import id.nama.hiqeo.core.network.dto.FriendRequestBody
import id.nama.hiqeo.core.network.dto.FriendshipDto
import id.nama.hiqeo.core.network.dto.GoogleLoginRequest
import id.nama.hiqeo.core.network.dto.JejakCommentDto
import id.nama.hiqeo.core.network.dto.JejakPostDto
import id.nama.hiqeo.core.network.dto.LeaderboardEntryDto
import id.nama.hiqeo.core.network.dto.PresignRequest
import id.nama.hiqeo.core.network.dto.PublicProfileEnvelope
import id.nama.hiqeo.core.network.dto.RecentHikeDto
import id.nama.hiqeo.core.network.dto.ReportRequest
import id.nama.hiqeo.core.network.dto.StreakDto
import id.nama.hiqeo.core.network.dto.UnlockedBadgeDto
import id.nama.hiqeo.core.network.dto.LogoutRequest
import id.nama.hiqeo.core.network.dto.ProfilePatch
import id.nama.hiqeo.core.network.dto.RegisterRequest
import id.nama.hiqeo.core.network.dto.TokenPairResponse
import id.nama.hiqeo.core.network.dto.UserSummaryDto
import id.nama.hiqeo.testAead
import id.nama.hiqeo.testDataStore
import id.nama.hiqeo.ui.components.AvatarBorder
import id.nama.hiqeo.ui.components.avatarBorderFor
import java.net.InetAddress
import java.net.ServerSocket
import java.time.LocalDate
import kotlin.concurrent.thread
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonObject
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
    fun fase5RequestBodiesMatchStrictZodSchemas() {
        assertEquals("""{"targetUserId":"u2"}""", hiqeoJson.encodeToString(FriendRequestBody("u2")))
        assertEquals(
            """{"report_type":"user_account","target_id":"u2","reason":"Spam","metadata":{}}""",
            hiqeoJson.encodeToString(ReportRequest("user_account", "u2", "Spam", metadata = JsonObject(emptyMap()))),
        )
        assertEquals("""{"kind":"avatar","contentType":"image/webp","bytes":10}""", hiqeoJson.encodeToString(PresignRequest("avatar", "image/webp", 10)))
        val sync = AchievementSyncRequest(
            StreakDto(1, 2, "ACTIVE", false, null, 0, 0, "INACTIVE", "2026-12-01T00:00:00Z"),
            listOf(UnlockedBadgeDto("hobbit_adventure", "2026-11-01T00:00:00Z", isPinned = true)),
            listOf("hobbit_adventure"),
        )
        assertEquals(
            """{"streak":{"weekly_current":1,"weekly_longest":2,"weekly_status":"ACTIVE","has_recovery_shield":false,""" +
                """"monthly_current":0,"monthly_longest":0,"monthly_status":"INACTIVE","computed_at":"2026-12-01T00:00:00Z"},""" +
                """"unlocked_badges":[{"badge_id":"hobbit_adventure","unlocked_at":"2026-11-01T00:00:00Z","is_pinned":true}],""" +
                """"pinned_badge_ids":["hobbit_adventure"]}""",
            hiqeoJson.encodeToString(sync),
        )
        assertEquals("""{"avatar_url":"https://x/a.webp","stats_visibility":"friends"}""", ProfilePatch().avatarUrl("https://x/a.webp").statsVisibility("friends").toJson().toString())
    }

    @Test
    fun decodesPublicProfileWithHiddenStats() {
        val dto = hiqeoJson.decodeFromString<PublicProfileEnvelope>(
            """{"profile":{"id":"u2","username":"rani","full_name":null,"role":"user","can_view_stats":false,"mountains_climbed":0,""" +
                """"total_distance_m":0,"total_moving_seconds":0,"recent_hikes":[],"has_plus_rim":true,"last_seen_at":null}}""",
        ).profile
        assertFalse(dto.canViewStats)
        assertTrue(dto.hasPlusRim)
        assertEquals("@rani", dto.label)
    }

    @Test
    fun hasRouteStaysOffForServersWithoutTheColumn() {
        fun hike(extra: String) = hiqeoJson.decodeFromString<RecentHikeDto>("{\"id\":\"h\",\"distance_m\":1200$extra}")
        assertFalse(hike("").hasRoute)
        assertTrue(hike(",\"has_route\":true").hasRoute)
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

    @Test
    fun failedTlsHandshakeIsNotReportedAsMissingInternet() {
        // Alert fatal `protocol_version` (70), jawaban server yang hanya menerima TLS 1.3 kepada Android 8 dan 9.
        val alert = byteArrayOf(21, 3, 3, 0, 2, 2, 70)
        ServerSocket(0, 50, InetAddress.getLoopbackAddress()).use { tls ->
            thread(isDaemon = true) {
                while (!tls.isClosed) {
                    runCatching {
                        tls.accept().use { client ->
                            client.getInputStream().read(ByteArray(4096))
                            client.getOutputStream().write(alert)
                        }
                    }
                }
            }
            val url = "https://127.0.0.1:${tls.localPort}"
            val api = buildRetrofit(url, buildApiClient(url, store, hiqeoJson, sleep = {}), hiqeoJson).create(ProfileApi::class.java)
            val error = assertThrows(ApiException::class.java) { runBlocking { apiCall(hiqeoJson) { api.me() } } }
            assertEquals("SECURE_CONNECTION_FAILED", error.code)
            assertEquals(0, error.statusCode)
        }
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

    /** Bingkai avatar dipilih dari `plus_plan_id`; DTO yang membuangnya membuat semua orang tampil sebagai paket Tahunan. */
    @Test
    fun everySocialRowKeepsPlanAndOfficialBadge() {
        val marks = """"is_official":true,"has_plus_rim":true,"plus_plan_id":"student_annual""""
        val post = hiqeoJson.decodeFromString<JejakPostDto>("""{"id":"p","author_id":"u",$marks}""")
        val comment = hiqeoJson.decodeFromString<JejakCommentDto>("""{"id":"c","post_id":"p","author_id":"u","content":"halo",$marks}""")
        val friend = hiqeoJson.decodeFromString<FriendshipDto>("""{"id":"f","requester_id":"u","addressee_id":"v","status":"accepted",$marks}""")
        val profile = hiqeoJson.decodeFromString<PublicProfileEnvelope>("""{"profile":{"id":"u",$marks}}""").profile
        val summary = hiqeoJson.decodeFromString<UserSummaryDto>("""{"id":"u",$marks}""")
        val member = hiqeoJson.decodeFromString<CommunityMemberDto>("""{"user_id":"u",$marks}""")
        val entry = hiqeoJson.decodeFromString<LeaderboardEntryDto>("""{"rank_pos":1,"user_id":"u",$marks}""")
        val rows = listOf(
            Triple(post.isOfficial, post.hasPlusRim, post.plusPlanId),
            post.author.run { Triple(isOfficial, hasPlusRim, plusPlanId) },
            Triple(comment.isOfficial, comment.hasPlusRim, comment.plusPlanId),
            comment.author.run { Triple(isOfficial, hasPlusRim, plusPlanId) },
            Triple(friend.isOfficial, friend.hasPlusRim, friend.plusPlanId),
            Triple(profile.isOfficial, profile.hasPlusRim, profile.plusPlanId),
            Triple(summary.isOfficial, summary.hasPlusRim, summary.plusPlanId),
            Triple(member.isOfficial, member.hasPlusRim, member.plusPlanId),
            Triple(entry.isOfficial, entry.hasPlusRim, entry.plusPlanId),
        )
        rows.forEachIndexed { i, (official, rim, plan) ->
            assertTrue("baris $i", official)
            assertEquals("baris $i", AvatarBorder.Student, avatarBorderFor(rim, plan))
        }
    }
}
