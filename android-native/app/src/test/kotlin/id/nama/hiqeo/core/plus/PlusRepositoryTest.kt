package id.nama.hiqeo.core.plus

import id.nama.hiqeo.core.auth.StoredSession
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.OfflineGetCache
import id.nama.hiqeo.core.network.PlusApi
import id.nama.hiqeo.core.network.buildApiClient
import id.nama.hiqeo.core.network.buildRetrofit
import id.nama.hiqeo.core.network.dto.ProfileDto
import id.nama.hiqeo.core.network.hiqeoJson
import id.nama.hiqeo.testAead
import id.nama.hiqeo.testDataStore
import java.time.Duration
import java.time.Instant
import kotlinx.coroutines.runBlocking
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class PlusRepositoryTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val me = "11111111-1111-1111-1111-111111111111"
    private val server = MockWebServer()
    private lateinit var tokens: TokenStore
    private lateinit var store: EntitlementStore
    private lateinit var repository: PlusRepository
    private var now = Instant.parse("2026-06-01T00:00:00Z")

    @Before
    fun setUp() {
        server.start()
        tokens = TokenStore(testDataStore(tmp.newFolder()), testAead(), hiqeoJson)
        store = EntitlementStore(testDataStore(tmp.newFolder()), testAead())
        repository = newRepository(keepTokenOnFreeAccount = true)
    }

    private fun newRepository(keepTokenOnFreeAccount: Boolean): PlusRepository {
        val base = server.url("/").toString().trimEnd('/')
        val retrofit = buildRetrofit(base, buildApiClient(base, tokens, hiqeoJson, sleep = {}), hiqeoJson)
        return PlusRepository(
            tokens,
            store,
            retrofit.create(PlusApi::class.java),
            OfflineGetCache(tmp.newFolder(), hiqeoJson),
            hiqeoJson,
            EntitlementVerifier(DEV_PUBLIC_KEY),
            keepTokenOnFreeAccount,
        ) { now }
    }

    @After
    fun tearDown() = server.shutdown()

    private fun signIn(user: ProfileDto = ProfileDto(id = me)) = tokens.saveBlocking(StoredSession("a", "r", user))

    @Test
    fun grantAkunTanpaTokenDipakaiLangsung() = runBlocking {
        signIn(ProfileDto(id = me, isPlus = true, plusPlanId = "annual", plusExpiresAt = "2026-12-01T00:00:00Z"))
        val access = repository.refresh()
        assertEquals(PlusAccessState.Active, access.state)
        assertTrue(access.hasFullSocialAccess)
    }

    @Test
    fun tokenMilikAkunLainDibuang() = runBlocking {
        signIn()
        store.saveToken(devToken("akun-lain", "annual", now, Duration.ofDays(30)))
        assertEquals(PlusAccessState.Free, repository.refresh().state)
        assertNull(store.token())
    }

    @Test
    fun installTokenMenolakSubjekLainDanMenerimaSubjekSendiri() = runBlocking {
        signIn()
        assertFalse(repository.installToken(devToken("akun-lain", "annual", now, Duration.ofDays(30))))
        assertFalse(repository.installToken("rusak.token"))
        assertTrue(repository.installToken(devToken(me, "annual", now, Duration.ofDays(30))))
        assertEquals(PlusAccessState.Active, repository.access.value.state)
    }

    @Test
    fun keluarAkunMembuangTokenAkun() = runBlocking {
        signIn()
        assertTrue(repository.installToken(devToken(me, "annual", now, Duration.ofDays(30))))
        tokens.clear()
        assertEquals(PlusAccessState.Free, repository.refresh().state)
        assertNull(store.token())
    }

    @Test
    fun jamMundurTidakMemperpanjangToken() = runBlocking {
        signIn()
        assertTrue(repository.installToken(devToken(me, "alam_monthly", now, Duration.ofDays(1))))
        now = now.plus(Duration.ofDays(10)) // lewat tenggang 3 hari
        assertEquals(PlusAccessState.Expired, repository.refresh().state)
        now = Instant.parse("2026-06-01T12:00:00Z") // jam perangkat diputar mundur
        assertEquals(PlusAccessState.Expired, repository.refresh().state)
    }

    @Test
    fun statusTertinggiMenangAntaraAkunDanToken() = runBlocking {
        signIn(ProfileDto(id = me, isPlus = false, plusPlanId = "annual", plusExpiresAt = "2026-01-01T00:00:00Z"))
        assertEquals(PlusAccessState.Expired, repository.refresh().state)
        assertTrue(repository.installToken(devToken(me, "starter", now, Duration.ofDays(3))))
        val access = repository.access.value
        assertEquals(PlusAccessState.Active, access.state)
        assertEquals("starter", access.planId)
        assertFalse(access.hasFullSocialAccess)
    }

    @Test
    fun releaseMencabutTokenSaatAkunBukanPlus() = runBlocking {
        val release = newRepository(keepTokenOnFreeAccount = false)
        signIn(ProfileDto(id = me, isPlus = true, plusPlanId = "annual", plusExpiresAt = "2026-12-01T00:00:00Z"))
        store.saveToken(devToken(me, "annual", now, Duration.ofDays(30)))
        assertEquals(PlusAccessState.Active, release.refresh().state)
        assertTrue(store.token() != null)

        signIn(ProfileDto(id = me, isPlus = false))
        assertEquals(PlusAccessState.Free, release.refresh().state)
        assertNull(store.token())
    }

    @Test
    fun debugMempertahankanTokenUjiDiAkunGratis() = runBlocking {
        signIn(ProfileDto(id = me, isPlus = false))
        store.saveToken(devToken(me, "annual", now, Duration.ofDays(30)))
        assertEquals(PlusAccessState.Active, repository.refresh().state)
        assertTrue(store.token() != null)
    }

    @Test
    fun releaseMempertahankanTokenTamu() = runBlocking {
        val release = newRepository(keepTokenOnFreeAccount = false)
        store.saveToken(devToken(PlusRepository.GUEST_SUBJECT, "annual", now, Duration.ofDays(30)))
        assertTrue(release.refresh().hasPlus)
        assertTrue(store.token() != null)
    }

    @Test
    fun tamuMemakaiSubjekLocalDevice() = runBlocking {
        assertEquals(PlusRepository.GUEST_SUBJECT, repository.currentSubject())
        assertTrue(repository.installToken(devToken("local-device", "annual", now, Duration.ofDays(30))))
        assertTrue(repository.access.value.hasPlus)
    }

    @Test
    fun paketDariServerMelewatiEntriRusak() = runBlocking {
        server.enqueue(
            MockResponse().setBody(
                """{"version":2,"graceDays":3,"plans":[
                    {"id":"starter","title":"Tiket Sekali Naik","priceIdr":15000,"durationDays":3},
                    {"id":"","title":"Kosong","priceIdr":1},
                    {"id":"annual","title":"Hiqeo Plus Tahunan","priceIdr":149000,"durationDays":365},
                    {"id":"annual","title":"Ganda","priceIdr":1,"durationDays":365},
                    {"id":"rusak","title":"Harga negatif","priceIdr":-5},
                    "bukan objek"
                ]}""",
            ),
        )
        val result = repository.plans()
        assertFalse(result.unavailable)
        assertEquals(listOf("starter", "annual"), result.plans.map { it.id })
        assertEquals("Rp149.000", result.plans[1].priceLabel)
        assertEquals("/v1/plus/config", server.takeRequest().path)
    }

    @Test
    fun paketGagalTanpaCacheMemakaiFallbackIdServer() = runBlocking {
        repeat(3) { server.enqueue(MockResponse().setResponseCode(503)) } // GET diulang maks 3 kali
        val result = repository.plans()
        assertTrue(result.unavailable)
        assertEquals(listOf("starter", "alam_monthly", "student_alam", "annual"), result.plans.map { it.id })
        assertTrue(result.plans.all { it.priceIdr == null })
    }

    @Test
    fun paketGagalDenganCacheMemakaiCache() = runBlocking {
        server.enqueue(MockResponse().setBody("""{"plans":[{"id":"starter","title":"Tiket","priceIdr":15000,"durationDays":3}]}"""))
        repository.plans()
        repeat(3) { server.enqueue(MockResponse().setResponseCode(503)) }
        val result = repository.plans()
        assertFalse(result.unavailable)
        assertTrue(result.fromCache)
        assertEquals(listOf("starter"), result.plans.map { it.id })
    }

    @Test
    fun formatRupiahMemakaiTitikRibuan() {
        assertEquals("Rp0", formatRupiah(0))
        assertEquals("Rp7.900", formatRupiah(7900))
        assertEquals("Rp1.490.000", formatRupiah(1_490_000))
    }
}
