package id.nama.hiqeo.feature.home.domain

import id.nama.hiqeo.feature.kartu.domain.KartuProfilePoint
import id.nama.hiqeo.feature.map.data.GpxCatalog
import id.nama.hiqeo.feature.preparation.domain.SoloHikePlan
import id.nama.hiqeo.feature.weather.domain.WeatherCondition
import java.io.File
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class HomeCardsTest {
    @Test
    fun namesDropCommonPrefixes() {
        assertEquals("Agung", shortMountainName("Gunung Agung"))
        assertEquals("Sumbing", shortMountainName(" Gn. Sumbing"))
        assertEquals("Gunung", shortMountainName("Gunung"))
        assertEquals("Besakih", shortTrailName("Via Besakih"))
    }

    @Test
    fun distanceDigits() {
        assertEquals("-", homeDistanceDigits(null))
        assertEquals("-", homeDistanceDigits(0.0))
        assertEquals("4.1", homeDistanceDigits(4_120.0))
        assertEquals("123", homeDistanceDigits(123_400.0))
        assertEquals("-", homeMaxElevationDigits(emptyList(), null))
        assertEquals("690", homeMaxElevationDigits(emptyList(), 689.6))
    }

    @Test
    fun barsFollowProfileAndStayInRange() {
        val profile = List(40) { KartuProfilePoint(it / 39.0, if (it < 20) 100.0 + it * 10 else 300.0 - (it - 20) * 5) }
        val bars = kartuBarHeights(profile)
        assertEquals(KARTU_BAR_COUNT, bars.size)
        assertTrue(bars.all { it in 0.18..1.0 })
        assertEquals(0.18, bars.first(), 1e-9)
        val zones = slopeZones(bars)
        assertEquals(SlopeZone.Climb, zones[3])
        assertEquals(SlopeZone.Descent, zones.last())
        assertEquals(KARTU_BAR_COUNT, kartuBarHeights(null).size)
        assertEquals(0.30, kartuBarHeights(listOf(KartuProfilePoint(0.0, 50.0), KartuProfilePoint(1.0, 50.4))).first(), 1e-9)
    }

    private val assets = File("src/main/assets")
    private val packs = GpxCatalog.parse(File(assets, GpxCatalog.ASSET_PATH).readText())
        .buildPacks { path -> File(assets, path).takeIf { it.exists() }?.readText() }

    @Test
    fun cuacaMendahulukanJalurYangDirencanakan() {
        val planned = packs.last { it.pack.trails.size > 1 }
        val trail = planned.pack.trails.last()
        val pages = homeWeatherPages(packs, SoloHikePlan(planned.id, planned.name, trail.id, trail.name), emptyMap())
        assertEquals(HOME_WEATHER_PAGES, pages.size)
        assertEquals(planned.id to trail.id, pages.first().mountainId to pages.first().trailId)
        assertEquals(1, pages.count { it.mountainId == planned.id })
        assertEquals(packs.first().id, homeWeatherPages(packs, plan = null, emptyMap()).first().mountainId)
    }

    @Test
    fun cuacaMembedakanMemuatDanGagal() {
        val (loading, failed, ready) = homeWeatherPages(packs, plan = null, emptyMap())
        val reading = HomeWeatherReading(9, 40, WeatherCondition.entries.first())
        val pages = homeWeatherPages(packs, plan = null, mapOf(failed.trailId to null, ready.trailId to reading))
        assertEquals(null to false, pages[0].reading to pages[0].failed)
        assertEquals(loading.trailId, pages[0].trailId)
        assertEquals(null to true, pages[1].reading to pages[1].failed)
        assertEquals(reading to false, pages[2].reading to pages[2].failed)
    }

    @Test
    @OptIn(ExperimentalCoroutinesApi::class)
    fun jedaCuacaDihitungSetelahGulunganSelesai() = runTest {
        val rolling = MutableStateFlow(true)
        launch {
            delay(740)
            rolling.value = false
        }
        awaitWeatherTurn(rolling) { false }
        assertEquals(740 + WEATHER_HOLD_MS, currentTime)
        // Halaman pertama (atau gerak dikurangi) tidak bergulir, jadi hanya jedanya yang ditunggu.
        awaitWeatherTurn(rolling) { false }
        assertEquals(740 + 2 * WEATHER_HOLD_MS, currentTime)
    }

    @Test
    @OptIn(ExperimentalCoroutinesApi::class)
    fun kartuCuacaTidakBergantiSelamaTalkBackAktif() = runTest {
        awaitWeatherTurn(flowOf(false)) { currentTime < 4 * WEATHER_HOLD_MS }
        assertEquals(4 * WEATHER_HOLD_MS, currentTime)
    }
}
