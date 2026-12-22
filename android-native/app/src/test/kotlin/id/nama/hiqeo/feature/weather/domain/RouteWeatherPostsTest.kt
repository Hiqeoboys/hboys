package id.nama.hiqeo.feature.weather.domain

import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class RouteWeatherPostsTest {
    @Test
    fun `tanpa pos GPX memakai tiga titik dan lapse rate dari puncak`() {
        val posts = weatherPosts(null, 1000.0, 3000.0)
        assertEquals(listOf("Basecamp", "Pos Tengah", "Puncak"), posts.map { it.name })
        val day = RouteWeatherDay(LocalDate.of(2026, 11, 24), peakTemperatureC = 10.0, peakRainPercent = 40, condition = WeatherCondition.LightRain)
        val forecast = RouteWeatherForecast("Uji", OPEN_METEO_SOURCE, Instant.EPOCH, listOf(day), basecampElevationM = 1000.0, summitElevationM = 3000.0)
        val rows = forecast.postsForDay(0, LocalDateTime.of(2026, 11, 24, 9, 0), posts)
        assertEquals(listOf(23.0, 16.5, 10.0), rows.map { it.temperatureC })
        assertEquals(40, rows.first().rainPercent)
    }

    @Test
    fun `angin dan suhu terasa`() {
        assertEquals(13.0, postWindKmh(20.0, 1000.0, 1000.0, 3000.0)!!, 1e-9)
        assertEquals(20.0, postWindKmh(20.0, 3000.0, 1000.0, 3000.0)!!, 1e-9)
        assertEquals(15.0, feelsLikeC(15.0, 2.0), 1e-9)
        assertTrue(feelsLikeC(5.0, 30.0) < 1.0)
        assertEquals(18.2, feelsLikeC(20.0, 30.0), 1e-9)
    }
}
