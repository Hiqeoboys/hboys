package id.nama.hiqeo.feature.weather.domain

import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter
import kotlin.math.roundToInt
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

// Port kasus cuaca dari app/test/unit/hiqeo21_hotfix_weather_kartu_sync_test.dart.
class RouteWeatherParseTest {
    private val dateFmt = DateTimeFormatter.ISO_LOCAL_DATE
    private val dateTimeFmt = DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm")

    private fun welirangPayload(nowLocal: LocalDateTime): JsonObject {
        val day0 = nowLocal.toLocalDate().atStartOfDay()
        val times = mutableListOf<JsonPrimitive>()
        val temps = mutableListOf<JsonPrimitive>()
        val rains = mutableListOf<JsonPrimitive>()
        val hums = mutableListOf<JsonPrimitive>()
        val codes = mutableListOf<JsonPrimitive>()
        val winds = mutableListOf<JsonPrimitive>()
        val uvs = mutableListOf<JsonPrimitive>()

        for (h in 0 until 72) {
            val t = day0.plusHours(h.toLong())
            times += JsonPrimitive(t.format(dateTimeFmt))
            val isNowHour = t.toLocalDate() == nowLocal.toLocalDate() && t.hour == nowLocal.hour
            val isNightSpike = t.hour == 22
            when {
                h < 24 -> {
                    temps += JsonPrimitive(if (isNowHour) 13.4 else 14.0)
                    rains += JsonPrimitive(if (isNowHour) 17 else 14)
                    codes += JsonPrimitive(2)
                }
                h < 48 -> {
                    temps += JsonPrimitive(if (isNightSpike) 16.0 else 20.4)
                    rains += JsonPrimitive(if (isNightSpike) 100 else 28)
                    codes += JsonPrimitive(if (isNightSpike) 95 else 2)
                }
                else -> {
                    temps += JsonPrimitive(if (isNightSpike) 15.0 else 19.4)
                    rains += JsonPrimitive(if (isNightSpike) 98 else 35)
                    codes += JsonPrimitive(if (isNightSpike) 95 else 2)
                }
            }
            hums += JsonPrimitive(94)
            winds += JsonPrimitive(1.0)
            uvs += JsonPrimitive(0.0)
        }

        val d0 = nowLocal.toLocalDate()
        val d1 = d0.plusDays(1)
        val d2 = d0.plusDays(2)

        return JsonObject(
            mapOf(
                "elevation" to JsonPrimitive(2001.0),
                "current" to JsonObject(
                    mapOf(
                        "temperature_2m" to JsonPrimitive(20.4),
                        "relative_humidity_2m" to JsonPrimitive(94),
                        "weather_code" to JsonPrimitive(61),
                        "wind_speed_10m" to JsonPrimitive(1.0),
                        "precipitation_probability" to JsonPrimitive(16),
                    ),
                ),
                "hourly" to JsonObject(
                    mapOf(
                        "time" to JsonArray(times),
                        "temperature_2m" to JsonArray(temps),
                        "precipitation_probability" to JsonArray(rains),
                        "relative_humidity_2m" to JsonArray(hums),
                        "weather_code" to JsonArray(codes),
                        "wind_speed_10m" to JsonArray(winds),
                        "uv_index" to JsonArray(uvs),
                    ),
                ),
                "daily" to JsonObject(
                    mapOf(
                        "time" to JsonArray(listOf(d0, d1, d2).map { JsonPrimitive(it.format(dateFmt)) }),
                        "temperature_2m_max" to JsonArray(listOf(20.4, 21.4, 20.4).map(::JsonPrimitive)),
                        "temperature_2m_min" to JsonArray(listOf(13.4, 14.4, 13.4).map(::JsonPrimitive)),
                        "precipitation_probability_max" to JsonArray(listOf(100, 95, 98).map(::JsonPrimitive)),
                        "weather_code" to JsonArray(listOf(61, 95, 95).map(::JsonPrimitive)),
                        "wind_speed_10m_max" to JsonArray(listOf(12.0, 15.0, 14.0).map(::JsonPrimitive)),
                        "uv_index_max" to JsonArray(listOf(5.0, 4.0, 4.0).map(::JsonPrimitive)),
                        "sunrise" to JsonArray(listOf(d0, d1, d2).map { JsonPrimitive("${it.format(dateFmt)}T05:02") }),
                        "sunset" to JsonArray(listOf(d0, d1, d2).map { JsonPrimitive("${it.format(dateFmt)}T17:35") }),
                    ),
                ),
            ),
        )
    }

    @Test
    fun lapseRateMenurunkanSuhuNolKomaEnamLimaPerSeratusMeter() {
        val summit = adjustTempByLapseRate(20.0, refElevationM = 1000.0, targetElevationM = 3000.0)
        assertEquals(7.0, summit, 0.001)
    }

    @Test
    fun parseOpenMeteoSinkronJamSekarangDanJendelaPendakianMenahanLonjakanMalam() {
        val nowLocal = LocalDateTime.of(2026, 12, 2, 0, 15)
        val forecast = parseOpenMeteoForecast(
            routeName = "Gunung Welirang · Via Sumber Brantas",
            json = welirangPayload(nowLocal),
            nowLocal = nowLocal,
            basecampElevationM = 2001.0,
            summitElevationM = 3136.0,
        )

        // 13.4 - ((3136 - 2001)/100)*0.65 = 6.02 -> 6.0 C, Berawan, 17%
        val current = forecast.currentSummaryAt(nowLocal)
        assertEquals(6, current.summitTemperatureC.roundToInt())
        assertEquals(17, current.rainPercent)
        assertEquals(WeatherCondition.PartlyCloudy, current.condition)

        // Besok: jam aktif 06-17 = 28% Berawan (13 C), bukan puncak 95%/100% jam 22:00.
        val day1 = forecast.daySummaryAt(1, nowLocal)
        assertEquals(13.0, day1.summitTemperatureC, 0.1)
        assertEquals(28, day1.rainPercent)
        assertEquals(WeatherCondition.PartlyCloudy, day1.condition)

        val day2 = forecast.daySummaryAt(2, nowLocal)
        assertEquals(12.0, day2.summitTemperatureC, 0.1)
        assertEquals(35, day2.rainPercent)
        assertEquals(WeatherCondition.PartlyCloudy, day2.condition)
    }

    @Test
    fun peringatanKeselamatanMendeteksiHipotermiaBadaiAnginDanUv() {
        val day = RouteWeatherDay(
            dateLocal = LocalDate.of(2026, 12, 2),
            peakTemperatureC = 5.0,
            peakRainPercent = 85,
            condition = WeatherCondition.HeavyRain,
            minTemperatureC = 4.0,
            windSpeedKmh = 42.0,
            uvIndexMax = 9.2,
            weatherCode = 95,
        )
        val ids = evaluateWeatherSafetyWarnings(day).map { it.id }
        assertEquals(listOf("hypothermia", "storm", "wind", "uv"), ids)
    }

    @Test
    fun jsonRusakAtauHarianKosongMelemparRouteWeatherException() {
        val now = LocalDateTime.of(2026, 12, 2, 8, 0)
        assertThrows(RouteWeatherException::class.java) {
            parseOpenMeteoForecast("Gunung X", JsonObject(emptyMap()), now, 1000.0, 3000.0)
        }
        assertThrows(RouteWeatherException::class.java) {
            parseOpenMeteoForecast(
                "Gunung X",
                JsonObject(mapOf("daily" to JsonObject(mapOf("time" to JsonArray(emptyList()))))),
                now,
                1000.0,
                3000.0,
            )
        }
    }

    @Test
    fun formatUmurCacheRelatifBenar() {
        val t0 = Instant.parse("2026-12-02T00:00:00Z")
        assertEquals("Diperbarui baru saja", formatRelativeUpdatedAgo(t0, t0.plusSeconds(30)))
        assertEquals("Diperbarui 15 menit lalu", formatRelativeUpdatedAgo(t0, t0.plusSeconds(15 * 60)))
        assertEquals("Diperbarui 2 jam lalu", formatRelativeUpdatedAgo(t0, t0.plusSeconds(2 * 3600)))
        assertTrue(formatRelativeUpdatedAgo(t0, t0.plusSeconds(48 * 3600)).contains("2 hari lalu"))
    }
}
