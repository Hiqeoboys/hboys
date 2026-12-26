package id.nama.hiqeo.feature.weather.data

import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.core.network.OfflineGetCache
import id.nama.hiqeo.core.network.buildBareClient
import id.nama.hiqeo.core.network.hiqeoJson
import java.time.LocalDateTime
import kotlinx.coroutines.runBlocking
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class RouteWeatherRepositoryTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val server = MockWebServer()
    private var clockMs = 1_764_633_600_000L
    private lateinit var cache: OfflineGetCache
    private lateinit var repo: RouteWeatherRepository

    private val validBody = """
        {
          "elevation": 1800.0,
          "current": {
            "temperature_2m": 16.0,
            "relative_humidity_2m": 80,
            "weather_code": 2,
            "wind_speed_10m": 12.0,
            "precipitation_probability": 20
          },
          "hourly": {
            "time": ["2026-12-02T08:00", "2026-12-02T09:00"],
            "temperature_2m": [16.0, 17.0],
            "precipitation_probability": [20, 25],
            "relative_humidity_2m": [80, 78],
            "weather_code": [2, 2],
            "wind_speed_10m": [12.0, 14.0],
            "uv_index": [4.0, 5.5]
          },
          "daily": {
            "time": ["2026-12-02"],
            "temperature_2m_max": [18.0],
            "temperature_2m_min": [12.0],
            "precipitation_probability_max": [30],
            "weather_code": [2],
            "wind_speed_10m_max": [15.0],
            "uv_index_max": [6.0],
            "sunrise": ["2026-12-02T05:15"],
            "sunset": ["2026-12-02T17:45"]
          }
        }
    """.trimIndent()

    @Before
    fun setUp() {
        server.start()
        cache = OfflineGetCache(tmp.newFolder(), hiqeoJson, now = { clockMs })
        repo = RouteWeatherRepository(
            bareClient = buildBareClient(),
            cache = cache,
            gpx = null,
            json = hiqeoJson,
            endpointUrl = server.url("/v1/forecast").toString(),
            nowLocal = { LocalDateTime.of(2026, 12, 2, 8, 0) },
        )
    }

    @After
    fun tearDown() = server.shutdown()

    @Test
    fun querySesuaiOpenMeteoDanTanpaHeaderAuthorization() = runBlocking {
        server.enqueue(MockResponse().setBody(validBody))
        val res = repo.loadForTarget(
            trailId = "merbabu_selo",
            routeName = "Gunung Merbabu · Selo",
            coord = LatLng(-7.4542, 110.4401),
            basecampElevationM = 1800.0,
            summitElevationM = 3142.0,
        )
        assertFalse(res.fromCache)
        val req = server.takeRequest()
        val url = req.requestUrl!!
        assertEquals("/v1/forecast", url.encodedPath)
        assertEquals("-7.4542", url.queryParameter("latitude"))
        assertEquals("110.4401", url.queryParameter("longitude"))
        assertEquals("auto", url.queryParameter("timezone"))
        assertEquals("7", url.queryParameter("forecast_days"))
        assertTrue(url.queryParameter("hourly")!!.contains("uv_index"))
        assertTrue(url.queryParameter("daily")!!.contains("sunrise"))
        assertNull(req.getHeader("Authorization"))
    }

    @Test
    fun cacheTtlTigaJamBertahanSaatLogoutDanDipakaiSaatOffline() = runBlocking {
        server.enqueue(MockResponse().setBody(validBody))
        val first = repo.loadForTarget("merbabu_selo", "Merbabu", LatLng(-7.45, 110.44), 1800.0, 3142.0)
        assertFalse(first.fromCache)
        assertEquals(1, server.requestCount)

        // Logout menghapus namespace privat, tetapi cache cuaca publik harus tetap utuh.
        cache.clearPrivate()

        // Dalam TTL 3 jam: tidak menyentuh jaringan.
        clockMs += 2 * 60 * 60 * 1000L
        val withinTtl = repo.loadForTarget("merbabu_selo", "Merbabu", LatLng(-7.45, 110.44), 1800.0, 3142.0)
        assertTrue(withinTtl.fromCache)
        assertEquals(1, server.requestCount)

        // Lewat 3 jam dan server gagal (503): jatuh kembali ke cache lama dengan timestamp asli.
        clockMs += 2 * 60 * 60 * 1000L
        server.enqueue(MockResponse().setResponseCode(503))
        val stale = repo.loadForTarget("merbabu_selo", "Merbabu", LatLng(-7.45, 110.44), 1800.0, 3142.0)
        assertTrue(stale.fromCache)
        assertEquals(first.savedAtUtc, stale.savedAtUtc)
        assertEquals(2, server.requestCount)
    }

    @Test
    fun prakiraanSegarDibacaDariMemoriTanpaDisk() = runBlocking {
        server.enqueue(MockResponse().setBody(validBody))
        val target = suspend { repo.loadForTarget("merbabu_selo", "Merbabu", LatLng(-7.45, 110.44), 1800.0, 3142.0) }
        val first = target()
        val again = target()
        assertSame(first.forecast, again.forecast)
        assertTrue("Ditandai sebagai data tersimpan, seperti hasil baca disk", again.fromCache)
        // Ketinggian dari GPX baru tersedia: suhunya dihitung ulang, bukan memakai hasil lama.
        val corrected = repo.loadForTarget("merbabu_selo", "Merbabu", LatLng(-7.45, 110.44), 1900.0, 3000.0)
        assertEquals(3000.0, corrected.forecast.summitElevationM!!, 0.0)
        assertEquals(1, server.requestCount)
        // Tarik-segarkan selalu ke server.
        server.enqueue(MockResponse().setBody(validBody))
        assertFalse(repo.loadForTarget("merbabu_selo", "Merbabu", LatLng(-7.45, 110.44), 1800.0, 3142.0, forceRefresh = true).fromCache)
        assertEquals(2, server.requestCount)
    }
}
