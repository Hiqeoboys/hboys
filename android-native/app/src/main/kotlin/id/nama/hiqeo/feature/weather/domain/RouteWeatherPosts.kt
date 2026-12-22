package id.nama.hiqeo.feature.weather.domain

import id.nama.hiqeo.feature.trails.domain.TrackRoute
import java.time.LocalDateTime
import kotlin.math.pow
import kotlin.math.roundToInt

// Port bagian "Per pos" dari route_weather.dart (`postsForDay`), open_meteo_route_weather.dart (daftar pos), dan
// route_weather_page.dart (suhu terasa). Dihitung saat tampil, jadi format cache cuaca tidak berubah.

data class WeatherPost(val name: String, val elevationM: Double)

data class RouteWeatherPost(val name: String, val altitudeM: Double, val temperatureC: Double, val rainPercent: Int, val condition: WeatherCondition, val weatherCode: Int?)

/** Pos dari GPX, atau Basecamp/Pos Tengah/Puncak bila jalur belum punya pos. Pos puncak memakai elevasi puncak rute. */
fun weatherPosts(route: TrackRoute?, basecampM: Double, summitM: Double): List<WeatherPost> {
    val waypoints = route?.waypoints.orEmpty()
    if (waypoints.isEmpty()) {
        return listOf(WeatherPost("Basecamp", basecampM), WeatherPost("Pos Tengah", ((basecampM + summitM) / 2).roundToInt().toDouble()), WeatherPost("Puncak", summitM))
    }
    val total = route?.totalDistanceM ?: 0.0
    val summit = waypoints.filter { wp -> wp.elevationM?.isFinite() == true && listOf("puncak", "summit").any { it in wp.name.lowercase() } }
        .maxByOrNull { it.elevationM ?: 0.0 }
    return listOf(WeatherPost("Basecamp", basecampM)) + waypoints.map { wp ->
        val fraction = if (total > 0) (wp.distanceFromStartM / total).coerceIn(0.0, 1.0) else 0.5
        WeatherPost(wp.name, if (wp === summit) maxOf(summitM, wp.elevationM ?: summitM) else wp.elevationM ?: (basecampM + (summitM - basecampM) * fraction))
    }
}

/** Suhu tiap pos dari suhu puncak hari itu dan laju penurunan 0,65 °C/100 m. */
fun RouteWeatherForecast.postsForDay(dayIndex: Int, nowLocal: LocalDateTime, posts: List<WeatherPost>): List<RouteWeatherPost> {
    val summitM = summitElevationM ?: return emptyList()
    val summary = daySummaryAt(dayIndex, nowLocal)
    return posts.map { post ->
        val temperature = (adjustTempByLapseRate(summary.summitTemperatureC, summitM, post.elevationM) * 10).roundToInt() / 10.0
        RouteWeatherPost(post.name, post.elevationM, temperature, summary.rainPercent, summary.condition, summary.weatherCode)
    }
}

/** Wind chill (≤ 10 °C) atau koreksi angin ringan. */
fun feelsLikeC(temperatureC: Double, windKmh: Double?): Double {
    if (windKmh == null || windKmh < 4.8) return temperatureC
    if (temperatureC <= 10) {
        val v = windKmh.pow(0.16)
        return 13.12 + 0.6215 * temperatureC - 11.37 * v + 0.3965 * temperatureC * v
    }
    return temperatureC - (windKmh * 0.06).coerceIn(0.0, 3.0)
}

/** Angin di pos: 65% angin puncak di basecamp, naik linear ke 100% di puncak. */
fun postWindKmh(routeWindKmh: Double?, altitudeM: Double, basecampM: Double?, summitM: Double?): Double? {
    if (routeWindKmh == null || basecampM == null || summitM == null || summitM <= basecampM) return routeWindKmh
    val fraction = ((altitudeM - basecampM) / (summitM - basecampM)).coerceIn(0.0, 1.0)
    return (routeWindKmh * (0.65 + fraction * 0.35)).coerceIn(1.0, 150.0)
}
