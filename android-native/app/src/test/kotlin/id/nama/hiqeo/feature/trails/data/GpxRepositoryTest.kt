package id.nama.hiqeo.feature.trails.data

import id.nama.hiqeo.core.auth.TokenStore
import id.nama.hiqeo.core.network.CatalogApi
import id.nama.hiqeo.core.network.buildApiClient
import id.nama.hiqeo.core.network.buildRetrofit
import id.nama.hiqeo.core.network.hiqeoJson
import id.nama.hiqeo.testAead
import id.nama.hiqeo.testDataStore
import java.io.File
import java.io.IOException
import kotlinx.coroutines.runBlocking
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.SocketPolicy
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

// Skenario gpx_remote_cache_geojson_size_anon_limit_test.dart: unduh sekali, lalu jalan offline dari cache disk.
class GpxRepositoryTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val server = MockWebServer()
    private lateinit var api: CatalogApi
    private lateinit var repo: GpxRepository
    private lateinit var cacheDir: File

    @Before
    fun setUp() {
        server.start()
        val base = server.url("/").toString().trimEnd('/')
        val store = TokenStore(testDataStore(tmp.newFolder()), testAead(), hiqeoJson)
        api = buildRetrofit(base, buildApiClient(base, store, hiqeoJson, sleep = {}), hiqeoJson).create(CatalogApi::class.java)
        cacheDir = tmp.newFolder("gpx_cache")
        repo = GpxRepository(api, cacheDir)
    }

    @After
    fun tearDown() = server.shutdown()

    @Test
    fun unduhLalu304LaluOffline() = runBlocking {
        server.enqueue(MockResponse().setBody(SAMPLE).setHeader("ETag", "\"etag-agung-v1\""))
        assertEquals(3, repo.load("agung_besakih").points.size)
        val first = server.takeRequest()
        assertEquals("/v1/catalog/gpx/agung_besakih", first.path)
        assertNull(first.getHeader("If-None-Match"))
        assertNull(first.getHeader("Authorization"))

        server.enqueue(MockResponse().setResponseCode(304))
        assertEquals(3, repo.load("agung_besakih").points.size)
        assertEquals("\"etag-agung-v1\"", server.takeRequest().getHeader("If-None-Match"))

        repeat(3) { server.enqueue(MockResponse().setSocketPolicy(SocketPolicy.DISCONNECT_AT_START)) }
        assertEquals(3, repo.load("agung_besakih").points.size)
    }

    @Test
    fun gpxRusakTidakMenimpaCache() = runBlocking {
        server.enqueue(MockResponse().setBody(SAMPLE).setHeader("ETag", "\"v1\""))
        repo.load("agung_besakih")
        server.enqueue(MockResponse().setBody("<gpx><trk>").setHeader("ETag", "\"v2\""))
        assertEquals(3, repo.load("agung_besakih").points.size)
        assertEquals(SAMPLE, File(cacheDir, "agung_besakih.gpx").readText())
        assertEquals("\"v1\"", File(cacheDir, "agung_besakih.etag").readText())
    }

    @Test
    fun tanpaCacheDanServer404Gagal() {
        server.enqueue(MockResponse().setResponseCode(404).setBody("""{"code":"GPX_NOT_FOUND"}"""))
        val e = assertThrows(IOException::class.java) { runBlocking { repo.load("tidak_ada") } }
        assertEquals("Data GPX tidak_ada belum tersedia di cache maupun server.", e.message)
    }

    @Test
    fun trailIdDivalidasi() {
        assertThrows(IllegalArgumentException::class.java) { runBlocking { repo.load("../etc") } }
        assertEquals(0, server.requestCount)
    }

    private companion object {
        val SAMPLE = """<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1"><trk><name>Agung via Besakih</name><trkseg>
<trkpt lat="-8.3700" lon="115.4500"><ele>1100</ele></trkpt>
<trkpt lat="-8.3600" lon="115.4600"><ele>1600</ele></trkpt>
<trkpt lat="-8.3420" lon="115.5080"><ele>3031</ele></trkpt>
</trkseg></trk></gpx>"""
    }

    @Test
    fun cacheMemoriMengikutiUnduhanTerbaru() = runBlocking {
        assertNull("Belum ada berkas", repo.loadCached("agung_besakih"))
        server.enqueue(MockResponse().setBody(SAMPLE))
        val fresh = repo.load("agung_besakih")
        assertSame("Hasil unduhan menggantikan catatan kosong", fresh, repo.loadCached("agung_besakih"))
        // Proses baru membaca disk sekali, lalu memakai memori.
        val restarted = GpxRepository(api, cacheDir)
        val stored = restarted.loadCached("agung_besakih")
        assertEquals(3, stored?.points?.size)
        assertTrue(File(cacheDir, "agung_besakih.gpx").delete())
        assertSame(stored, restarted.loadCached("agung_besakih"))
        assertEquals("loadCached tidak pernah memanggil server", 1, server.requestCount)
        assertNull(restarted.loadCached("../etc"))
    }
}
