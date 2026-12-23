package id.nama.hiqeo.feature.profile.ui

import android.os.Looper
import androidx.lifecycle.SavedStateHandle
import id.nama.hiqeo.core.auth.StoredSession
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.AchievementApi
import id.nama.hiqeo.core.network.FriendApi
import id.nama.hiqeo.core.network.OfflineGetCache
import id.nama.hiqeo.core.network.ProfileApi
import id.nama.hiqeo.core.network.ReportApi
import id.nama.hiqeo.core.network.buildApiClient
import id.nama.hiqeo.core.network.buildRetrofit
import id.nama.hiqeo.core.network.dto.ProfileDto
import id.nama.hiqeo.core.network.hiqeoJson
import id.nama.hiqeo.feature.profile.data.UserDirectory
import id.nama.hiqeo.feature.social.data.SocialRepository
import id.nama.hiqeo.testAead
import id.nama.hiqeo.testDataStore
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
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

/** Akun yang tidak ada dibedakan dari sinyal buruk, dan muat ulang yang gagal tidak menghapus profil dari layar. */
@RunWith(RobolectricTestRunner::class)
class PublicProfileRefreshTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val server = MockWebServer()
    private val me = "11111111-1111-1111-1111-111111111111"
    private val other = "22222222-2222-2222-2222-222222222222"

    @Volatile
    private var profileStatus = 200

    @Before
    fun setUp() {
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse = when {
                request.path == "/v1/profiles/$other" ->
                    if (profileStatus == 200) MockResponse().setBody("""{"profile":{"id":"$other","username":"rani"}}""") else MockResponse().setResponseCode(profileStatus)
                request.path!!.startsWith("/v1/friends") ->
                    MockResponse().setBody("""{"friendships":[{"id":"f","requester_id":"$other","addressee_id":"$me","status":"pending"}]}""")
                else -> MockResponse().setResponseCode(404)
            }
        }
        server.start()
    }

    @After
    fun tearDown() = server.shutdown()

    private fun viewModel(): PublicProfileViewModel {
        val base = server.url("/").toString().trimEnd('/')
        val tokens = TokenStore(testDataStore(tmp.newFolder()), testAead(), hiqeoJson)
        tokens.saveBlocking(StoredSession("a", "r", ProfileDto(id = me)))
        val retrofit = buildRetrofit(base, buildApiClient(base, tokens, hiqeoJson, sleep = {}), hiqeoJson)
        return PublicProfileViewModel(
            SavedStateHandle(mapOf("userId" to other)),
            UserDirectory(retrofit.create(ProfileApi::class.java), hiqeoJson),
            retrofit.create(AchievementApi::class.java),
            SocialRepository(retrofit.create(FriendApi::class.java), retrofit.create(ReportApi::class.java), OfflineGetCache(tmp.newFolder(), hiqeoJson), tokens, hiqeoJson),
            tokens,
            hiqeoJson,
        )
    }

    private fun PublicProfileViewModel.settle(done: (PublicProfileState) -> Boolean): PublicProfileState {
        val deadline = System.nanoTime() + 10_000_000_000
        while (!done(state.value)) {
            assertTrue("Tidak selesai: ${state.value}", System.nanoTime() < deadline)
            shadowOf(Looper.getMainLooper()).idle()
            Thread.sleep(5)
        }
        return state.value
    }

    @Test
    fun akunHilangBukanMasalahSinyal() {
        profileStatus = 404
        assertEquals(PublicProfileError.NotFound, viewModel().settle { it.error != null }.error)
        profileStatus = 400
        assertEquals(PublicProfileError.Unreachable, viewModel().settle { it.error != null }.error)
    }

    @Test
    fun muatUlangGagalMempertahankanProfil() {
        val viewModel = viewModel()
        assertEquals(FRIEND_AWAITS_ME, viewModel.settle { it.profile != null }.friendStatus)
        profileStatus = 400
        viewModel.load()
        assertTrue(viewModel.state.value.refreshing)
        val state = viewModel.settle { !it.refreshing }
        assertEquals("rani", state.profile?.username)
        assertNull(state.error)
        assertNotNull(state.notice)
    }
}
