package id.nama.hiqeo.feature.safety.data

import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.SafetyApi
import id.nama.hiqeo.core.network.buildApiClient
import id.nama.hiqeo.core.network.buildRetrofit
import id.nama.hiqeo.core.network.hiqeoJson
import id.nama.hiqeo.data.db.HiqeoDatabase
import id.nama.hiqeo.data.db.SosEventEntity
import id.nama.hiqeo.data.db.SosSyncQueueEntity
import id.nama.hiqeo.feature.safety.domain.SosCategory
import id.nama.hiqeo.feature.safety.domain.SosFix
import id.nama.hiqeo.feature.tracking.inMemoryDb
import id.nama.hiqeo.feature.tracking.sync.FlushResult
import id.nama.hiqeo.testAead
import id.nama.hiqeo.testDataStore
import java.time.Instant
import java.util.UUID
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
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

@RunWith(RobolectricTestRunner::class)
class SosSyncerTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val server = MockWebServer()
    private lateinit var db: HiqeoDatabase
    private lateinit var syncer: SosSyncer
    private var signedIn = true
    private var now = Instant.parse("2026-12-20T05:00:00Z")
    private val scheduled = mutableListOf<Long>()
    private val id = UUID.randomUUID().toString()

    @Before
    fun setUp() {
        server.start()
        val base = server.url("/").toString().trimEnd('/')
        val store = TokenStore(testDataStore(tmp.newFolder()), testAead(), hiqeoJson)
        val api = buildRetrofit(base, buildApiClient(base, store, hiqeoJson, sleep = {}), hiqeoJson).create(SafetyApi::class.java)
        db = inMemoryDb()
        syncer = SosSyncer(db.safetyDao(), api, hiqeoJson, { signedIn }, { scheduled += it }, { now })
        runBlocking {
            db.safetyDao().insertSosEvent(SosEventEntity(id = id, authorId = "u-1", categoryCode = 1, lat = -7.454, lon = 110.44, createdAtUtc = now, receivedAtUtc = now))
        }
    }

    @After
    fun tearDown() {
        server.shutdown()
        db.close()
    }

    private fun payload() = buildSosActivatePayload(
        id, SosCategory.Injury, SosFix(-7.454, 110.44, accuracyM = 4.4, altitudeM = 2840.0), 45, "Gunung Merbabu", "DARURAT SOS HIQEO", now, "12:00",
    )

    private fun ok(nearby: Int = 2, contacts: Int = 1) =
        MockResponse().setBody("""{"ok":true,"sosId":"$id","nearbyCount":$nearby,"anonymousNearbyCount":0,"emergencyContactsNotified":$contacts}""")

    private fun error(status: Int, code: String) = MockResponse().setResponseCode(status).setBody("""{"code":"$code","message":"ditolak $code"}""")

    private suspend fun queued() = db.safetyDao().queueItem(id)

    @Test
    fun payloadHanyaKunciSkemaStrictTanpaAuthorIdDanStatus() = runBlocking {
        server.enqueue(ok())
        val result = syncer.activate(id, payload()) as SosSendResult.Accepted
        assertEquals(2, result.response.nearbyCount)
        assertEquals(1, result.response.emergencyContactsNotified)

        val request = server.takeRequest()
        assertEquals("/v1/sos/activate", request.path)
        val body = Json.parseToJsonElement(request.body.readUtf8()).jsonObject
        assertTrue(body.keys.toString(), SOS_ACTIVATE_ALLOWED_KEYS.containsAll(body.keys))
        assertEquals(
            setOf("id", "category", "lat", "lon", "accuracy_m", "altitude_m", "battery_pct", "sos_mode", "local_time_hhmm", "mountain_name", "message", "created_at"),
            body.keys,
        )
        assertEquals(1, body["category"]!!.jsonPrimitive.int)
        assertEquals(4, body["accuracy_m"]!!.jsonPrimitive.int)
        assertEquals("solo_hike", body["sos_mode"]!!.jsonPrimitive.content)
        assertNull(queued())
    }

    @Test
    fun galatSementaraMasukAntreanLaluFlushMengirim() = runBlocking {
        server.enqueue(error(503, "UNAVAILABLE"))
        assertEquals(SosSendResult.Queued, syncer.activate(id, payload()))
        assertEquals(SosSyncQueueEntity.ACTION_ACTIVATE, queued()!!.action)
        assertEquals(1, scheduled.size)
        assertTrue(scheduled.single() in 10L..13L) // 1 kali gagal: 5·2^1 + jitter.

        server.enqueue(error(429, "SOS_RATE_LIMITED"))
        assertEquals(FlushResult.Retry, syncer.flush())
        assertEquals(2, queued()!!.attempts)
        assertTrue(syncer.retryDelaySeconds() in 20L..23L)

        val event = async(start = CoroutineStart.UNDISPATCHED) { syncer.events.first() }
        server.enqueue(ok(nearby = 0))
        assertEquals(FlushResult.Done, syncer.flush())
        assertNull(queued())
        assertEquals(SosSyncEvent.Activated::class, event.await()::class)
        // Body antrean sama persis dengan body kirim langsung (idempoten per id).
        server.takeRequest()
        server.takeRequest()
        assertEquals(payload(), Json.parseToJsonElement(server.takeRequest().body.readUtf8()))
    }

    @Test
    fun ditolakPermanenTidakDiantre() = runBlocking {
        server.enqueue(error(400, "SOS_ACCURACY_TOO_POOR"))
        assertEquals("ditolak SOS_ACCURACY_TOO_POOR", (syncer.activate(id, payload()) as SosSendResult.Rejected).message)
        server.enqueue(error(403, "SOS_ID_OWNERSHIP_CONFLICT"))
        assertTrue(syncer.activate(id, payload()) is SosSendResult.Rejected)
        assertNull(queued())
        assertTrue(scheduled.isEmpty())
    }

    @Test
    fun sesiHabisDiantreTanpaJadwalUlangOtomatis() = runBlocking {
        server.enqueue(error(401, "UNAUTHORIZED"))
        assertEquals(SosSendResult.Queued, syncer.activate(id, payload()))
        assertNotNull(queued())
        assertTrue(scheduled.isEmpty())
    }

    @Test
    fun tamuTidakMengirimApaPun() = runBlocking {
        signedIn = false
        assertEquals(SosSendResult.LocalOnly, syncer.activate(id, payload()))
        assertEquals(FlushResult.Blocked, syncer.flush())
        assertEquals(0, server.requestCount)
    }

    @Test
    fun batalSaatAktivasiAntreTidakMengirimAktivasiLagiTetapiTetapMengirimBatal() = runBlocking {
        // 504: server bisa saja sudah menerima SOS walau jawabannya tidak sampai.
        server.enqueue(error(504, "GATEWAY_TIMEOUT"))
        syncer.activate(id, payload())
        server.enqueue(error(503, "UNAVAILABLE"))
        syncer.cancel(id)
        assertEquals("cancelled", db.safetyDao().sosEvent(id)!!.status)
        assertEquals(SosSyncQueueEntity.ACTION_CANCEL, queued()!!.action)

        server.enqueue(error(404, "SOS_NOT_FOUND"))
        assertEquals(FlushResult.Done, syncer.flush())
        assertNull(queued())
        assertEquals(
            listOf("/v1/sos/activate", "/v1/sos/$id/cancel", "/v1/sos/$id/cancel"),
            List(server.requestCount) { server.takeRequest().path },
        )
    }

    @Test
    fun batalSetelahKeluarAkunMenghapusAktivasiYangAntre() = runBlocking {
        server.enqueue(error(503, "UNAVAILABLE"))
        syncer.activate(id, payload())
        signedIn = false
        syncer.cancel(id)
        assertNull(queued())
        assertEquals(1, server.requestCount)
    }

    @Test
    fun batalSetelahAktifMengirimCancelDan404DianggapSelesai() = runBlocking {
        server.enqueue(ok())
        syncer.activate(id, payload())
        server.enqueue(error(404, "SOS_NOT_FOUND"))
        syncer.cancel(id)
        server.takeRequest()
        val cancel = server.takeRequest()
        assertEquals("/v1/sos/$id/cancel", cancel.path)
        assertEquals("POST", cancel.method)
        assertEquals(0L, cancel.bodySize)
        assertNull(queued())
    }

    @Test
    fun batalSaatOfflineDiantreLaluDikirimSaatFlush() = runBlocking {
        server.enqueue(ok())
        syncer.activate(id, payload())
        server.enqueue(MockResponse().setBodyDelay(10, TimeUnit.SECONDS).setBody("{}"))
        // Timeout 6 detik pada kirim langsung: batal masuk antrean.
        syncer.cancel(id)
        assertEquals(SosSyncQueueEntity.ACTION_CANCEL, queued()!!.action)
        assertEquals(1, scheduled.size)

        server.enqueue(MockResponse().setBody("""{"ok":true,"sos":{"id":"$id","status":"cancelled"}}"""))
        assertEquals(FlushResult.Done, syncer.flush())
        assertNull(queued())
    }

    /** GPS belum didapat: `sos_events` belum punya baris, jadi antrean batal akan melanggar foreign key. */
    @Test
    fun batalSosYangBelumTersimpanTidakMengirimAtauMengantre() = runBlocking {
        server.enqueue(error(503, "UNAVAILABLE"))
        syncer.cancel("sos-tanpa-lokasi")
        assertNull(db.safetyDao().queueItem("sos-tanpa-lokasi"))
        assertEquals(0, server.requestCount)
    }

    @Test
    fun antreanLebihDari12JamDibuangTanpaRequest() = runBlocking {
        db.safetyDao().upsertQueue(SosSyncQueueEntity(id, SosSyncQueueEntity.ACTION_ACTIVATE, payload().toString(), now.minusSeconds(13 * 3600)))
        assertEquals(FlushResult.Done, syncer.flush())
        assertNull(queued())
        assertEquals(0, server.requestCount)
    }

    @Test
    fun barisAntreanTerhapusBersamaSosEvent() = runBlocking {
        db.safetyDao().upsertQueue(SosSyncQueueEntity(id, SosSyncQueueEntity.ACTION_ACTIVATE, "{}", now))
        db.openHelper.writableDatabase.execSQL("DELETE FROM sos_events WHERE id = '$id'")
        assertNull(queued())
    }
}
