package id.nama.hiqeo.feature.social.ui

import android.os.Looper
import androidx.test.core.app.ApplicationProvider
import id.nama.hiqeo.core.auth.StoredSession
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.media.R2Uploader
import id.nama.hiqeo.core.network.CommunityApi
import id.nama.hiqeo.core.network.HikeApi
import id.nama.hiqeo.core.network.LeaderboardApi
import id.nama.hiqeo.core.network.MediaApi
import id.nama.hiqeo.core.network.MuteApi
import id.nama.hiqeo.core.network.OfflineGetCache
import id.nama.hiqeo.core.network.PlusApi
import id.nama.hiqeo.core.network.buildApiClient
import id.nama.hiqeo.core.network.buildRetrofit
import id.nama.hiqeo.core.network.dto.ProfileDto
import id.nama.hiqeo.core.network.hiqeoJson
import id.nama.hiqeo.core.plus.EntitlementStore
import id.nama.hiqeo.core.plus.PlusRepository
import id.nama.hiqeo.data.AccountPrefs
import id.nama.hiqeo.feature.social.data.ChatMuteRepository
import id.nama.hiqeo.feature.social.data.CommunityRepository
import id.nama.hiqeo.feature.social.data.LeaderboardCategory
import id.nama.hiqeo.feature.social.data.LeaderboardRepository
import id.nama.hiqeo.feature.tracking.inMemoryDb
import id.nama.hiqeo.feature.tracking.roomRepo
import id.nama.hiqeo.feature.tracking.sync.HikeSyncer
import id.nama.hiqeo.testAead
import id.nama.hiqeo.testDataStore
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import retrofit2.Retrofit

/** Indikator tarik dan pesan muat ulang di tab Sosial. */
@RunWith(RobolectricTestRunner::class)
class SocialRefreshTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val server = MockWebServer()
    private val db by lazy { inMemoryDb() }
    private lateinit var tokens: TokenStore
    private lateinit var retrofit: Retrofit

    @Volatile
    private var status = 200

    /** Menahan jawaban server selama diisi, supaya keadaan "sedang memuat" bisa diperiksa. */
    @Volatile
    private var hold: CountDownLatch? = null

    @Before
    fun setUp() {
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                hold?.await(10, TimeUnit.SECONDS)
                if (status != 200) return MockResponse().setResponseCode(status)
                return MockResponse().setBody("""{"entries":[],"communities":[],"items":[],"mutes":[]}""")
            }
        }
        server.start()
        val base = server.url("/").toString().trimEnd('/')
        tokens = TokenStore(testDataStore(tmp.newFolder()), testAead(), hiqeoJson)
        tokens.saveBlocking(StoredSession("a", "r", ProfileDto(id = "11111111-1111-1111-1111-111111111111")))
        retrofit = buildRetrofit(base, buildApiClient(base, tokens, hiqeoJson, sleep = {}), hiqeoJson)
    }

    @After
    fun tearDown() {
        hold?.countDown()
        server.shutdown()
        db.close()
    }

    private fun await(what: String, condition: () -> Boolean) {
        val deadline = System.nanoTime() + 10_000_000_000
        while (!condition()) {
            assertTrue("Tidak tercapai: $what", System.nanoTime() < deadline)
            shadowOf(Looper.getMainLooper()).idle()
            Thread.sleep(5)
        }
    }

    private fun cache() = OfflineGetCache(tmp.newFolder(), hiqeoJson)

    private fun leaderboard(): LeaderboardViewModel {
        val tracking = roomRepo(db)
        return LeaderboardViewModel(
            LeaderboardRepository(retrofit.create(LeaderboardApi::class.java), cache(), tokens, hiqeoJson),
            tokens,
            tracking,
            HikeSyncer(tracking, retrofit.create(HikeApi::class.java), hiqeoJson, isSignedIn = { true }, catalogName = { _, _ -> null }),
            PlusRepository(tokens, EntitlementStore(testDataStore(tmp.newFolder()), testAead()), retrofit.create(PlusApi::class.java), cache(), hiqeoJson),
        )
    }

    @Test
    fun indikatorLeaderboardMengikutiMuatUlangKategoriYangTampil() {
        val viewModel = leaderboard()
        val state = { viewModel.state.value }
        viewModel.load(force = false)
        assertFalse("muat pertama memakai kerangka", state().refreshing)
        await("muat pertama") { state().status is LeaderboardStatus.Loaded }

        hold = CountDownLatch(1)
        viewModel.load(force = true)
        await("indikator menyala") { state().refreshing }
        assertTrue("daftar lama tetap tampil", state().status is LeaderboardStatus.Loaded)
        viewModel.select(LeaderboardCategory.Distance)
        assertFalse("kategori lain tidak ikut memutar", state().refreshing)
        viewModel.select(LeaderboardCategory.Mountains)
        assertTrue(state().refreshing)
        hold?.countDown()
        await("indikator padam") { state().reloading == null }
    }

    @Test
    fun indikatorLeaderboardPadamSaatGagalDanSaatKeluarAkun() {
        val viewModel = leaderboard()
        status = 400
        viewModel.load(force = true)
        await("galat tampil") { viewModel.state.value.status is LeaderboardStatus.Failed }
        assertNull(viewModel.state.value.reloading)

        tokens.saveBlocking(StoredSession("a", "r", null))
        viewModel.load(force = true)
        await("keluar akun") { viewModel.state.value.status == LeaderboardStatus.SignedOut }
        assertNull(viewModel.state.value.reloading)
    }

    @Test
    fun pesanOfflineHanyaDiulangBilaDimintaPengguna() {
        val viewModel = SocialViewModel(
            ApplicationProvider.getApplicationContext(),
            CommunityRepository(
                retrofit.create(CommunityApi::class.java), R2Uploader(retrofit.create(MediaApi::class.java), OkHttpClient(), hiqeoJson),
                cache(), tokens, hiqeoJson, AccountPrefs(testDataStore(tmp.newFolder())),
            ),
            ChatMuteRepository(retrofit.create(MuteApi::class.java), AccountPrefs(testDataStore(tmp.newFolder())), tokens, hiqeoJson),
            tokens,
        )
        fun refresh(manual: Boolean): String? {
            viewModel.refresh(manual)
            await("muat ulang selesai") { !viewModel.state.value.loading }
            return viewModel.state.value.message
        }
        assertNull(refresh(manual = false))
        status = 503
        assertNull("tab dibuka lagi tanpa sinyal", refresh(manual = false))
        val offline = "Offline: menampilkan daftar tersimpan."
        assertEquals(offline, refresh(manual = true))
        viewModel.messageShown()
        assertNull(viewModel.state.value.message)
        assertEquals(offline, refresh(manual = true))
    }
}
