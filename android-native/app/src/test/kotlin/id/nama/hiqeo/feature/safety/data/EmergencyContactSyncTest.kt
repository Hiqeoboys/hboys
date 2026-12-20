package id.nama.hiqeo.feature.safety.data

import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.SafetyApi
import id.nama.hiqeo.core.network.buildApiClient
import id.nama.hiqeo.core.network.buildRetrofit
import id.nama.hiqeo.core.network.hiqeoJson
import id.nama.hiqeo.data.db.EmergencyContactEntity
import id.nama.hiqeo.data.db.HiqeoDatabase
import id.nama.hiqeo.feature.safety.domain.LOCAL_EMERGENCY_CONTACT_OWNER
import id.nama.hiqeo.feature.tracking.inMemoryDb
import id.nama.hiqeo.testAead
import id.nama.hiqeo.testDataStore
import java.time.Instant
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class EmergencyContactSyncTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val server = MockWebServer()
    private lateinit var db: HiqeoDatabase
    private lateinit var repo: EmergencyContactRepository

    /** Repo yang sama di atas DB yang sama, tetapi API-nya port tertutup: koneksi ditolak = offline. */
    private lateinit var offline: EmergencyContactRepository
    private var userId: String? = "u-1"

    @Before
    fun setUp() {
        server.start()
        val base = server.url("/").toString().trimEnd('/')
        val store = TokenStore(testDataStore(tmp.newFolder()), testAead(), hiqeoJson)
        fun api(url: String) = buildRetrofit(url, buildApiClient(url, store, hiqeoJson, sleep = {}), hiqeoJson).create(SafetyApi::class.java)
        db = inMemoryDb()
        repo = EmergencyContactRepository(db.safetyDao(), api(base), hiqeoJson, { userId }, { Instant.parse("2026-12-20T05:00:00Z") })
        offline = EmergencyContactRepository(db.safetyDao(), api("http://127.0.0.1:1"), hiqeoJson, { userId }, { Instant.parse("2026-12-20T05:00:00Z") })
    }

    @After
    fun tearDown() {
        server.shutdown()
        db.close()
    }

    private fun row(id: String, owner: String, phone: String?, kind: String = "phone", target: String? = null, consent: String = "granted") =
        """{"id":"$id","user_id":"$owner","name":"Kontak $id","phone_e164":${phone?.let { "\"$it\"" } ?: "null"},"channel":"whatsapp",""" +
            """"contact_kind":"$kind","contact_user_id":${target?.let { "\"$it\"" } ?: "null"},"consent_status":"$consent",""" +
            """"created_at":"2026-12-01T00:00:00.000Z","owner_username":"budi","owner_full_name":"Budi Santoso"}"""

    @Test
    fun tambahSaatLoginMengirimBodyStrictDanMemakaiIdServer() = runBlocking {
        server.enqueue(MockResponse().setResponseCode(201).setBody("""{"contact":${row("srv-1", "u-1", "+6281234567890")}}"""))
        assertNull(repo.add(" Ibu ", "0812-3456-7890", "whatsapp"))

        val request = server.takeRequest()
        assertEquals("POST", request.method)
        assertEquals("/v1/safety/contacts", request.path)
        val body = Json.parseToJsonElement(request.body.readUtf8()).jsonObject
        assertEquals(setOf("name", "contact_kind", "phone_e164", "channel"), body.keys)
        assertEquals("phone", body["contact_kind"]!!.jsonPrimitive.content)
        assertEquals("+6281234567890", body["phone_e164"]!!.jsonPrimitive.content)
        assertEquals("Ibu", body["name"]!!.jsonPrimitive.content)
        assertEquals(listOf("srv-1"), db.safetyDao().contacts("u-1").map { it.id })
    }

    @Test
    fun tambahSaatOfflineDisimpanLokalLaluDidorongSaatSync() = runBlocking {
        assertNull(offline.add("Ayah", "081298765432", "sms"))
        val local = db.safetyDao().contacts("u-1").single()
        assertTrue(local.id.startsWith(EmergencyContactRepository.LOCAL_PREFIX))

        server.enqueue(MockResponse().setResponseCode(201).setBody("""{"contact":${row("srv-9", "u-1", "+6281298765432")}}"""))
        val incomingRow = row("req-1", "u-2", null, kind = "hiqeo_account", target = "u-1", consent = "pending")
        server.enqueue(MockResponse().setBody("""{"contacts":[${row("srv-9", "u-1", "+6281298765432")},$incomingRow]}"""))
        val incoming = repo.sync()

        assertEquals(listOf("srv-9"), db.safetyDao().contacts("u-1").map { it.id })
        assertEquals(listOf(IncomingContactRequest("req-1", "budi", "Budi Santoso")), incoming)
        assertEquals("Budi Santoso", incoming.single().label)
    }

    @Test
    fun syncServerMenangDanBarisTersinkronYangHilangDihapus() = runBlocking {
        val dao = db.safetyDao()
        val t = Instant.parse("2026-11-01T00:00:00Z")
        dao.upsertContact(EmergencyContactEntity("srv-old", "u-1", "Lama", "+6281111111111", createdAtUtc = t))
        dao.upsertContact(EmergencyContactEntity("srv-2", "u-1", "Nama lokal", "+6282222222222", createdAtUtc = t))
        // Baris milik orang lain dan baris non-E.164 tidak boleh masuk tabel lokal.
        server.enqueue(MockResponse().setBody("""{"contacts":[${row("srv-2", "u-1", "+6282222222222")},${row("srv-x", "u-3", "+6283333333333")},${row("srv-bad", "u-1", "123")}]}"""))
        assertTrue(repo.sync().isEmpty())
        val contacts = dao.contacts("u-1")
        assertEquals(listOf("srv-2"), contacts.map { it.id })
        assertEquals("Kontak srv-2", contacts.single().name)
    }

    @Test
    fun hapusKontakTersinkronButuhServer() = runBlocking {
        val dao = db.safetyDao()
        dao.upsertContact(EmergencyContactEntity("srv-2", "u-1", "Adik", "+6282222222222", createdAtUtc = Instant.EPOCH))
        val contact = dao.contacts("u-1").single()
        assertTrue(offline.delete(contact)!!.contains("koneksi"))
        assertEquals(1, dao.contacts("u-1").size)

        server.enqueue(MockResponse().setBody("""{"ok":true}"""))
        assertNull(repo.delete(contact))
        val request = server.takeRequest()
        assertEquals("DELETE", request.method)
        assertEquals("/v1/safety/contacts/srv-2", request.path)
        assertTrue(dao.contacts("u-1").isEmpty())
    }

    @Test
    fun tamuMenyimpanLokalDanBatasTigaKontak() = runBlocking {
        userId = null
        assertNull(repo.add("A", "081200000001", "sms"))
        assertNull(repo.add("B", "081200000002", "sms"))
        assertEquals("Nomor ini sudah ada di daftar.", repo.add("B2", "+6281200000002", "sms"))
        assertNull(repo.add("C", "081200000003", "whatsapp"))
        assertEquals("Maksimal 3 kontak darurat.", repo.add("D", "081200000004", "sms"))
        assertTrue(repo.add("E", "12345", "sms")!!.startsWith("Gunakan nomor Indonesia"))
        assertEquals(3, db.safetyDao().contacts(LOCAL_EMERGENCY_CONTACT_OWNER).size)
        assertTrue(repo.sync().isEmpty())
        assertEquals(0, server.requestCount)
    }

    @Test
    fun jawabPermintaanMasuk() = runBlocking {
        server.enqueue(MockResponse().setBody("""{"contact":${row("req-1", "u-2", null, kind = "hiqeo_account", target = "u-1")}}"""))
        repo.respond("req-1", accept = true)
        val request = server.takeRequest()
        assertEquals("/v1/safety/contacts/req-1/respond", request.path)
        assertEquals("""{"accept":true}""", request.body.readUtf8())
    }
}
