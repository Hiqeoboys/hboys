package id.nama.hiqeo.feature.achievements.data

import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.AchievementApi
import id.nama.hiqeo.core.network.buildApiClient
import id.nama.hiqeo.core.network.buildRetrofit
import id.nama.hiqeo.core.network.hiqeoJson
import id.nama.hiqeo.data.AccountPrefs
import id.nama.hiqeo.data.db.HiqeoDatabase
import id.nama.hiqeo.feature.achievements.domain.AchievementCatalogLookup
import id.nama.hiqeo.feature.tracking.data.RoomTrackingRepository
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionStatus
import id.nama.hiqeo.feature.tracking.inMemoryDb
import id.nama.hiqeo.feature.tracking.roomRepo
import id.nama.hiqeo.testAead
import id.nama.hiqeo.testDataStore
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class AchievementSyncerTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val server = MockWebServer()
    private lateinit var db: HiqeoDatabase
    private lateinit var repo: RoomTrackingRepository
    private lateinit var prefs: AccountPrefs
    private lateinit var syncer: AchievementSyncer
    private var now = Instant.parse("2026-11-03T03:00:00Z")

    @Before
    fun setUp() {
        server.start()
        val base = server.url("/").toString().trimEnd('/')
        val store = TokenStore(testDataStore(tmp.newFolder()), testAead(), hiqeoJson)
        val api = buildRetrofit(base, buildApiClient(base, store, hiqeoJson, sleep = {}), hiqeoJson).create(AchievementApi::class.java)
        db = inMemoryDb()
        repo = roomRepo(db) { "u-1" }
        prefs = AccountPrefs(testDataStore(tmp.newFolder()))
        syncer = AchievementSyncer(
            repo, api, hiqeoJson, prefs,
            catalog = { AchievementCatalogLookup.fromEntries(emptyList()) },
            currentUserId = { "u-1" },
            clock = { now },
            zone = { ZoneId.of("Asia/Jakarta") },
        )
        runBlocking {
            repo.saveSession(
                TrackingSession(
                    id = "s-1", startedAtUtc = Instant.parse("2026-11-02T00:00:00Z"), endedAtUtc = Instant.parse("2026-11-02T01:00:00Z"),
                    distanceM = 5000.0, movingSeconds = 3600, elevationGainM = 400.0, status = TrackingSessionStatus.Completed, ownerUserId = "u-1",
                ),
            )
        }
    }

    @After
    fun tearDown() {
        server.shutdown()
        db.close()
    }

    @Test
    fun hitungUlangHanyaBilaSesiAtauTanggalBerubah() = runBlocking {
        syncer.recomputeIfStale()
        val first = syncer.snapshot.value
        syncer.recomputeIfStale()
        assertSame("Membuka tab lagi tidak menghitung ulang", first, syncer.snapshot.value)

        now = now.plusSeconds(86_400)
        syncer.recomputeIfStale()
        val nextDay = syncer.snapshot.value
        assertNotSame(first, nextDay)

        repo.saveSession(
            TrackingSession(
                id = "s-2", startedAtUtc = Instant.parse("2026-11-03T00:00:00Z"), endedAtUtc = Instant.parse("2026-11-03T01:00:00Z"),
                distanceM = 4000.0, movingSeconds = 3000, elevationGainM = 300.0, status = TrackingSessionStatus.Completed, ownerUserId = "u-1",
            ),
        )
        syncer.recomputeIfStale()
        assertNotSame(nextDay, syncer.snapshot.value)
    }

    @Test
    fun tanpaHidrasiTidakAdaRequestDanDitandaiPending() = runBlocking {
        assertEquals(AchievementSyncResult.WaitingHydration, syncer.sync())
        assertEquals(0, server.requestCount)
        assertTrue(prefs.isAchievementSyncPending("u-1"))
    }

    @Test
    fun syncPertamaMengambilPinServerLaluMengirimBodyStrict() = runBlocking {
        prefs.setHistoryHydrated("u-1")
        server.enqueue(MockResponse().setBody("""{"can_view":true,"pinned_badges":[{"badge_id":"hobbit_adventure"}],"unlocked_badges":[]}"""))
        server.enqueue(MockResponse().setBody("""{"ok":true,"server_time":"2026-11-03T03:00:05.000Z"}"""))

        assertEquals(AchievementSyncResult.Synced, syncer.sync())
        assertEquals("/v1/users/u-1/achievements", server.takeRequest().path)
        val post = server.takeRequest()
        assertEquals("POST", post.method)
        assertEquals("/v1/achievements/sync", post.path)
        val body = hiqeoJson.parseToJsonElement(post.body.readUtf8()).jsonObject
        assertEquals(setOf("streak", "unlocked_badges", "pinned_badge_ids"), body.keys)
        val badges = body["unlocked_badges"]!!.jsonArray.map { it.jsonObject }
        assertEquals(listOf("hobbit_adventure"), badges.map { it["badge_id"]!!.jsonPrimitive.content })
        assertEquals("true", badges.single()["is_pinned"]!!.jsonPrimitive.content)
        assertNull(badges.single()["mountain_name"]) // Tanpa nama gunung: field tidak dikirim.
        assertEquals(Instant.parse("2026-11-03T03:00:05Z"), prefs.lastServerSync("u-1"))
        assertFalse(prefs.isAchievementSyncPending("u-1"))

        // Sudah tersinkron dan tidak ada yang tertunda: dibuka ulang tanpa request.
        assertEquals(AchievementSyncResult.Synced, syncer.syncIfNeeded())
        assertEquals(2, server.requestCount)
    }

    @Test
    fun gagalServerMenjadiPendingTanpaRetryOtomatisLaluDicobaSaatDibuka() = runBlocking {
        prefs.setHistoryHydrated("u-1")
        prefs.markAchievementSynced("u-1", Instant.parse("2026-11-01T00:00:00Z"))
        server.enqueue(MockResponse().setResponseCode(503))
        assertEquals(AchievementSyncResult.Pending, syncer.sync())
        assertEquals(1, server.requestCount) // POST tidak diulang interceptor.
        assertTrue(prefs.isAchievementSyncPending("u-1"))

        server.enqueue(MockResponse().setBody("""{"ok":true,"server_time":"2026-11-03T03:00:05Z"}"""))
        assertEquals(AchievementSyncResult.Synced, syncer.syncIfNeeded())
        assertFalse(prefs.isAchievementSyncPending("u-1"))
    }

    @Test
    fun payloadDitolakSkemaTidakDiulang() = runBlocking {
        prefs.setHistoryHydrated("u-1")
        prefs.markAchievementSynced("u-1", Instant.parse("2026-11-01T00:00:00Z"))
        server.enqueue(MockResponse().setResponseCode(400).setBody("""{"code":"INVALID_ACHIEVEMENTS_PAYLOAD","message":"x"}"""))
        assertEquals(AchievementSyncResult.Pending, syncer.sync())
        assertFalse(prefs.isAchievementSyncPending("u-1"))
    }

    @Test
    fun pinHanyaUntukLencanaTerbukaDanMaksimalTiga() = runBlocking {
        assertEquals("Hanya lencana yang sudah terbuka yang bisa disematkan.", syncer.togglePin("walk_mordor"))
        server.enqueue(MockResponse().setBody("""{"ok":true,"pinned_badge_ids":["hobbit_adventure"]}"""))
        assertNull(syncer.togglePin("hobbit_adventure"))
        val patch = server.takeRequest()
        assertEquals("PATCH", patch.method)
        assertEquals("""{"badge_ids":["hobbit_adventure"]}""", patch.body.readUtf8())
        assertEquals(listOf("hobbit_adventure"), prefs.pinnedBadgeIds("u-1"))
    }
}
