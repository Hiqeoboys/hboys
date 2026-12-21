package id.nama.hiqeo.feature.history.data

import id.nama.hiqeo.core.auth.StoredSession
import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.BackupApi
import id.nama.hiqeo.core.network.buildApiClient
import id.nama.hiqeo.core.network.buildRetrofit
import id.nama.hiqeo.core.network.dto.ProfileDto
import id.nama.hiqeo.core.network.hiqeoJson
import id.nama.hiqeo.data.AccountPrefs
import id.nama.hiqeo.data.db.HiqeoDatabase
import id.nama.hiqeo.feature.tracking.data.RoomTrackingRepository
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSessionStatus
import id.nama.hiqeo.feature.tracking.inMemoryDb
import id.nama.hiqeo.feature.tracking.roomRepo
import id.nama.hiqeo.feature.trails.domain.TrackPoint
import id.nama.hiqeo.testAead
import id.nama.hiqeo.testDataStore
import java.time.Instant
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class CloudBackupSyncerTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val server = MockWebServer()
    private lateinit var db: HiqeoDatabase
    private lateinit var repo: RoomTrackingRepository
    private lateinit var prefs: AccountPrefs
    private lateinit var api: BackupApi
    private val now = Instant.parse("2026-12-21T10:00:00Z")

    private var user: ProfileDto? = ProfileDto(
        id = "u-1",
        username = "pendaki",
        isPlus = true,
        plusPlanId = "annual",
        plusExpiresAt = "2027-12-21T00:00:00Z",
    )
    private var wifiConnected = true
    private var hasInternet = true

    private lateinit var syncer: CloudBackupSyncer

    @Before
    fun setUp() {
        server.start()
        val base = server.url("/").toString().trimEnd('/')
        val store = TokenStore(testDataStore(tmp.newFolder()), testAead(), hiqeoJson)
        runBlocking { store.save(StoredSession("tok", "ref", user)) }
        api = buildRetrofit(base, buildApiClient(base, store, hiqeoJson, sleep = {}), hiqeoJson).create(BackupApi::class.java)
        db = inMemoryDb()
        repo = roomRepo(db) { user?.id }
        prefs = AccountPrefs(testDataStore(tmp.newFolder()))
        syncer = CloudBackupSyncer(
            api = api,
            repository = repo,
            json = hiqeoJson,
            prefs = prefs,
            currentUser = { user },
            isWifiConnected = { wifiConnected },
            hasInternet = { hasInternet },
            deviceName = { "Pixel 9" },
            clock = { now },
        )
    }

    @After
    fun tearDown() {
        server.shutdown()
        db.close()
    }

    private fun sampleSession(id: String, startOffsetSec: Long = 0L) = TrackingSession(
        id = id,
        startedAtUtc = Instant.parse("2026-12-01T01:00:00Z").plusSeconds(startOffsetSec),
        endedAtUtc = Instant.parse("2026-12-01T03:00:00Z").plusSeconds(startOffsetSec),
        distanceM = 4500.0,
        movingSeconds = 6000,
        elevationGainM = 700.0,
        status = TrackingSessionStatus.Completed,
        mountainName = "Gunung Merbabu",
        trailName = "Via Selo",
        ownerUserId = "u-1",
        syncStatus = TrackingSession.SYNC_SYNCED,
    )

    @Test
    fun unggahMengirimKunciBodyStrictDanTidakDiulangSaat503() = runBlocking {
        val s = sampleSession("sess-1")
        repo.saveSession(s)
        repo.addPoint(s.id, TrackPoint(-7.45, 110.44, s.startedAtUtc, 5.0, 1800.0))
        repo.addPoint(s.id, TrackPoint(-7.44, 110.45, s.startedAtUtc.plusSeconds(60), 5.0, 1900.0))

        server.enqueue(MockResponse().setBody("""{"backup":{"session_id":"sess-1","updated_at":"2026-12-21T10:00:00Z"}}"""))
        assertTrue(syncer.backupSessionAfterSync(s))

        val req = server.takeRequest()
        assertEquals("PUT", req.method)
        assertEquals("/v1/backups/sessions/sess-1", req.path)
        val bodyObj: JsonObject = hiqeoJson.parseToJsonElement(req.body.readUtf8()).jsonObject
        val allowed = setOf("activity_type", "started_at", "ended_at", "bundle_gzip_b64", "bundle_bytes", "device_name")
        assertTrue(bodyObj.keys.all { it in allowed })
        assertEquals(allowed, bodyObj.keys)

        // 503 pada PUT backup tidak boleh diulang otomatis (NO_RETRY).
        server.enqueue(MockResponse().setResponseCode(503))
        server.enqueue(MockResponse().setBody("""{"backup":{"session_id":"sess-1"}}"""))
        assertFalse(syncer.backupSessionAfterSync(s))
        assertEquals(2, server.requestCount)
    }

    @Test
    fun masaTenggangTidakBolehUnggahDan403MenghentikanPercobaanSampaiStatusBerubah() = runBlocking {
        val s = sampleSession("sess-grace")
        repo.saveSession(s)

        // Kedaluwarsa 1 hari lalu (masa tenggang 3 hari klien): server butuh isActivePlus tanpa tenggang.
        user = user!!.copy(plusExpiresAt = "2026-12-20T10:00:00Z")
        assertFalse(syncer.backupSessionAfterSync(s))
        assertEquals(0, server.requestCount)

        // Aktif kembali, namun server menolak 403 HIQEO_PLUS_REQUIRED -> hentikan percobaan sampai status berubah.
        user = user!!.copy(plusExpiresAt = "2027-01-01T00:00:00Z")
        server.enqueue(MockResponse().setResponseCode(403).setBody("""{"code":"HIQEO_PLUS_REQUIRED","message":"Butuh Plus"}"""))
        assertFalse(syncer.backupSessionAfterSync(s))
        assertEquals(1, server.requestCount)

        // Percobaan kedua dengan profil sama tidak memanggil server.
        assertFalse(syncer.backupSessionAfterSync(s))
        assertEquals(1, server.requestCount)

        // Profil Plus berubah -> boleh mencoba lagi.
        user = user!!.copy(plusExpiresAt = "2028-01-01T00:00:00Z")
        server.enqueue(MockResponse().setBody("""{"backup":{"session_id":"sess-grace"}}"""))
        assertTrue(syncer.backupSessionAfterSync(s))
        assertEquals(2, server.requestCount)
    }

    @Test
    fun aturanWifiOnlyDefaultAktifMemblokirUnggahDiSeluler() = runBlocking {
        val s = sampleSession("sess-wifi")
        repo.saveSession(s)
        wifiConnected = false
        hasInternet = true

        assertFalse(syncer.backupSessionAfterSync(s))
        assertEquals(0, server.requestCount)

        prefs.setBackupWifiOnly("u-1", false)
        server.enqueue(MockResponse().setBody("""{"backup":{"session_id":"sess-wifi"}}"""))
        assertTrue(syncer.backupSessionAfterSync(s))
        assertEquals(1, server.requestCount)
    }

    @Test
    fun pemulihanMelewatiSesiYangCocokDanMenyimpanSisanyaKeRoom() = runBlocking {
        val localExisting = sampleSession("lokal-1", startOffsetSec = 0)
        val localByTime = sampleSession("lokal-waktu", startOffsetSec = 10_000)
        repo.saveSession(localExisting)
        repo.saveSession(localByTime)

        val dupById = encodeSessionBundle(localExisting, emptyList())
        val dupByTime = encodeSessionBundle(sampleSession("remote-waktu-beda-id", startOffsetSec = 10_003), emptyList())
        val missingSession = sampleSession("remote-hilang", startOffsetSec = 50_000)
        val missingPts = listOf(
            TrackPoint(-7.45, 110.44, missingSession.startedAtUtc, 5.0, 1800.0),
            TrackPoint(-7.44, 110.45, missingSession.startedAtUtc.plusSeconds(30), 5.0, 1850.0),
        )
        val missingBundle = encodeSessionBundle(missingSession, missingPts)

        server.enqueue(
            MockResponse().setBody(
                """{"backups":[""" +
                    """{"session_id":"lokal-1","bundle_gzip_b64":"${dupById.gzipBase64}","bundle_bytes":${dupById.byteLength}},""" +
                    """{"session_id":"remote-waktu-beda-id","bundle_gzip_b64":"${dupByTime.gzipBase64}","bundle_bytes":${dupByTime.byteLength}},""" +
                    """{"session_id":"remote-hilang","bundle_gzip_b64":"${missingBundle.gzipBase64}","bundle_bytes":${missingBundle.byteLength}}]}""",
            ),
        )

        assertEquals(1, syncer.restoreOnLogin())
        val all = repo.watchSessions().first()
        assertEquals(setOf("lokal-1", "lokal-waktu", "remote-hilang"), all.map { it.id }.toSet())
        val restored = repo.findSession("remote-hilang")
        assertNotNull(restored)
        assertEquals("u-1", restored!!.ownerUserId)
        assertEquals(2, repo.points("remote-hilang").size)
    }
}
