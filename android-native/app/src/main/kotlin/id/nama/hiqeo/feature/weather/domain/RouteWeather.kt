package id.nama.hiqeo.feature.weather.domain

import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.temporal.ChronoUnit
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull

// Port dari app/lib/features/plus/domain/route_weather.dart dan parseOpenMeteoForecast
// (open_meteo_route_weather.dart).

class RouteWeatherException(message: String) : IllegalStateException(message)

enum class WeatherCondition(val label: String) {
    Clear("Cerah"),
    PartlyCloudy("Berawan"),
    LightRain("Hujan ringan"),
    Rain("Hujan"),
    HeavyRain("Hujan lebat");

    companion object {
        fun fromWmoCode(code: Int?): WeatherCondition = when (code) {
            null -> PartlyCloudy
            0, 1 -> Clear
            2, 3, 45, 48 -> PartlyCloudy
            51, 53, 56, 61, 80 -> LightRain
            55, 57, 63, 66, 71, 73, 81 -> Rain
            else -> HeavyRain
        }
    }
}

const val OPEN_METEO_SOURCE = "Open-Meteo"

/** Laju penurunan suhu udara standar di gunung: -0,65 °C per 100 m kenaikan elevasi. */
const val STANDARD_LAPSE_RATE_PER_100M = 0.65

fun adjustTempByLapseRate(refTempC: Double, refElevationM: Double, targetElevationM: Double): Double =
    refTempC - ((targetElevationM - refElevationM) / 100.0) * STANDARD_LAPSE_RATE_PER_100M

fun formatRelativeUpdatedAgo(fetchedAtUtc: Instant, nowUtc: Instant): String {
    val diff = Duration.between(fetchedAtUtc, nowUtc)
    val minutes = diff.toMinutes()
    if (diff.isNegative || minutes < 1) return "Diperbarui baru saja"
    if (minutes < 60) return "Diperbarui $minutes menit lalu"
    val hours = diff.toHours()
    if (hours < 24) return "Diperbarui $hours jam lalu"
    return "Diperbarui ${diff.toDays()} hari lalu"
}

enum class WeatherAlertSeverity { Medium, High }

data class RouteWeatherAlert(
    val id: String,
    val title: String,
    val message: String,
    val severity: WeatherAlertSeverity,
)

/** Peringatan keselamatan: hipotermia (< 8 °C), badai/hujan lebat (≥ 75%), angin (≥ 35 km/jam), UV (≥ 8). */
fun evaluateWeatherSafetyWarnings(
    day: RouteWeatherDay,
    currentSummitTempC: Double? = null,
    currentWindKmh: Double? = null,
    currentRainPercent: Int? = null,
    currentCondition: WeatherCondition? = null,
    currentWeatherCode: Int? = null,
): List<RouteWeatherAlert> {
    val alerts = mutableListOf<RouteWeatherAlert>()
    val coldestSummitC = currentSummitTempC ?: day.minTemperatureC ?: day.peakTemperatureC
    if (coldestSummitC < 8.0) {
        alerts += RouteWeatherAlert(
            id = "hypothermia",
            title = "Peringatan suhu dingin / hipotermia",
            message = "Suhu puncak dapat turun ke ${coldestSummitC.roundToInt()}°C (< 8°C). " +
                "Wajib bawa jaket insulasi, sarung tangan, kupluk, dan emergency blanket.",
            severity = WeatherAlertSeverity.High,
        )
    }

    val effectiveCode = currentWeatherCode ?: day.weatherCode
    val effectiveCondition = currentCondition ?: day.condition
    val effectiveRainPct = currentRainPercent ?: day.peakRainPercent
    val isThunderstorm = effectiveCode != null && effectiveCode >= 95
    if (effectiveCondition == WeatherCondition.HeavyRain || isThunderstorm || effectiveRainPct >= 75) {
        alerts += RouteWeatherAlert(
            id = "storm",
            title = if (isThunderstorm) "Peringatan badai petir & hujan lebat" else "Potensi hujan tinggi di jalur",
            message = "Peluang hujan mencapai $effectiveRainPct%. Hindari area terbuka punggung gunung saat awan gelap dan siapkan jas hujan waterproof.",
            severity = WeatherAlertSeverity.High,
        )
    }

    val peakWind = currentWindKmh ?: day.windSpeedKmh ?: 0.0
    if (peakWind >= 35.0) {
        alerts += RouteWeatherAlert(
            id = "wind",
            title = "Peringatan angin kencang puncak",
            message = "Kecepatan angin mencapai ${peakWind.roundToInt()} km/jam. Waspadai terpaan wind chill di punggungan terbuka.",
            severity = WeatherAlertSeverity.High,
        )
    }

    val uv = day.uvIndexMax ?: 0.0
    if (uv >= 8.0) {
        val uvText = String.format(Locale.ROOT, "%.1f", uv).replace('.', ',')
        alerts += RouteWeatherAlert(
            id = "uv",
            title = "Paparan UV tinggi",
            message = "Indeks UV maks $uvText. Gunakan tabir surya, topi, dan kacamata hitam di area terbuka.",
            severity = WeatherAlertSeverity.Medium,
        )
    }

    return alerts
}

data class RouteWeatherHour(
    val timeLocal: LocalDateTime,
    val temperatureC: Double,
    val rainPercent: Int,
    val condition: WeatherCondition,
    val windSpeedKmh: Double? = null,
    val humidityPercent: Int? = null,
    val uvIndex: Double? = null,
    val weatherCode: Int? = null,
)

data class RouteWeatherDay(
    val dateLocal: LocalDate,
    val peakTemperatureC: Double,
    val peakRainPercent: Int,
    val condition: WeatherCondition,
    val dayHours: List<RouteWeatherHour> = emptyList(),
    val basecampTemperatureC: Double? = null,
    val minTemperatureC: Double? = null,
    val maxTemperatureC: Double? = null,
    val windSpeedKmh: Double? = null,
    val humidityPercent: Int? = null,
    val uvIndexMax: Double? = null,
    val sunriseLocal: LocalDateTime? = null,
    val sunsetLocal: LocalDateTime? = null,
    val weatherCode: Int? = null,
)

data class RouteWeatherCurrentSummary(
    val summitTemperatureC: Double,
    val rainPercent: Int,
    val condition: WeatherCondition,
    val basecampTemperatureC: Double? = null,
    val windSpeedKmh: Double? = null,
    val humidityPercent: Int? = null,
    val uvIndex: Double? = null,
    val weatherCode: Int? = null,
)

data class RouteWeatherForecast(
    val routeName: String,
    val source: String,
    val fetchedAtUtc: Instant,
    val days: List<RouteWeatherDay>,
    val basecampElevationM: Double? = null,
    val summitElevationM: Double? = null,
    val currentBasecampTempC: Double? = null,
    val currentSummitTempC: Double? = null,
    val currentRainPercent: Int? = null,
    val currentWindSpeedKmh: Double? = null,
    val currentHumidityPercent: Int? = null,
    val currentUvIndex: Double? = null,
    val currentCondition: WeatherCondition? = null,
    val next24Hours: List<RouteWeatherHour> = emptyList(),
) {
    fun upcoming24HoursAt(nowLocal: LocalDateTime): List<RouteWeatherHour> {
        if (next24Hours.isEmpty()) return emptyList()
        val floor = nowLocal.truncatedTo(ChronoUnit.HOURS)
        val filtered = next24Hours.filter { !it.timeLocal.isBefore(floor) }
        return filtered.ifEmpty { next24Hours }
    }

    fun currentSummaryAt(nowLocal: LocalDateTime): RouteWeatherCurrentSummary {
        val today = days.first()
        val upcoming = upcoming24HoursAt(nowLocal)
        val matched = upcoming.firstOrNull {
            it.timeLocal.year == nowLocal.year &&
                it.timeLocal.monthValue == nowLocal.monthValue &&
                it.timeLocal.dayOfMonth == nowLocal.dayOfMonth &&
                it.timeLocal.hour == nowLocal.hour
        } ?: upcoming.firstOrNull()

        val summitTemp = matched?.temperatureC ?: currentSummitTempC ?: today.peakTemperatureC
        val rainPct = (matched?.rainPercent ?: currentRainPercent ?: today.peakRainPercent).coerceIn(0, 100)
        val condition = matched?.condition ?: currentCondition ?: today.condition

        var basecampTemp = currentBasecampTempC ?: today.basecampTemperatureC
        if (matched != null && currentSummitTempC != null && basecampElevationM != null && summitElevationM != null &&
            abs(matched.temperatureC - currentSummitTempC) > 0.25
        ) {
            basecampTemp = round1(adjustTempByLapseRate(matched.temperatureC, summitElevationM, basecampElevationM))
        }

        return RouteWeatherCurrentSummary(
            summitTemperatureC = summitTemp,
            rainPercent = rainPct,
            condition = condition,
            basecampTemperatureC = basecampTemp,
            windSpeedKmh = matched?.windSpeedKmh ?: currentWindSpeedKmh ?: today.windSpeedKmh,
            humidityPercent = matched?.humidityPercent ?: currentHumidityPercent ?: today.humidityPercent,
            uvIndex = matched?.uvIndex ?: currentUvIndex ?: today.uvIndexMax,
            weatherCode = matched?.weatherCode ?: today.weatherCode,
        )
    }

    fun daySummaryAt(dayIndex: Int, nowLocal: LocalDateTime): RouteWeatherCurrentSummary {
        if (dayIndex <= 0) return currentSummaryAt(nowLocal)
        val day = days[dayIndex]
        if (day.dayHours.isNotEmpty()) {
            summarizeHikingWindow(day.dayHours, basecampElevationM, summitElevationM)?.let { w ->
                return RouteWeatherCurrentSummary(
                    summitTemperatureC = w.summitTemperatureC,
                    rainPercent = w.rainPercent,
                    condition = w.condition,
                    basecampTemperatureC = w.basecampTemperatureC ?: day.basecampTemperatureC,
                    windSpeedKmh = w.windSpeedKmh ?: day.windSpeedKmh,
                    humidityPercent = w.humidityPercent ?: day.humidityPercent,
                    uvIndex = day.uvIndexMax ?: w.uvIndex,
                    weatherCode = w.weatherCode ?: day.weatherCode,
                )
            }
        }
        return RouteWeatherCurrentSummary(
            summitTemperatureC = day.peakTemperatureC,
            rainPercent = day.peakRainPercent,
            condition = day.condition,
            basecampTemperatureC = day.basecampTemperatureC,
            windSpeedKmh = day.windSpeedKmh,
            humidityPercent = day.humidityPercent,
            uvIndex = day.uvIndexMax,
            weatherCode = day.weatherCode,
        )
    }

    fun warningsAt(nowLocal: LocalDateTime): List<RouteWeatherAlert> {
        val current = currentSummaryAt(nowLocal)
        return evaluateWeatherSafetyWarnings(
            day = days.first(),
            currentSummitTempC = current.summitTemperatureC,
            currentWindKmh = current.windSpeedKmh,
            currentRainPercent = current.rainPercent,
            currentCondition = current.condition,
            currentWeatherCode = current.weatherCode,
        )
    }
}

/**
 * Merangkum prakiraan per jam pada jendela jam pendakian aktif (06:00–17:00, bobot 06–14 = 1.2, 15–17 = 0.8)
 * supaya lonjakan hujan tengah malam tidak menyesatkan keputusan naik.
 */
fun summarizeHikingWindow(
    dayHours: List<RouteWeatherHour>,
    basecampElevationM: Double? = null,
    summitElevationM: Double? = null,
): RouteWeatherCurrentSummary? {
    if (dayHours.isEmpty()) return null
    val active = dayHours.filter { it.timeLocal.hour in 6..17 }
    val samples = active.ifEmpty { dayHours }

    var totalW = 0.0
    var tempSum = 0.0
    var rainSum = 0.0
    var windSum = 0.0
    var windW = 0.0
    var humSum = 0.0
    var humW = 0.0
    var maxUv: Double? = null
    val condWeights = LinkedHashMap<WeatherCondition, Double>()
    val codeWeightsByCond = LinkedHashMap<WeatherCondition, MutableMap<Int, Double>>()

    for (h in samples) {
        val w = if (active.isEmpty()) 1.0 else if (h.timeLocal.hour <= 14) 1.2 else 0.8
        totalW += w
        tempSum += h.temperatureC * w
        rainSum += h.rainPercent * w
        h.windSpeedKmh?.let { windSum += it * w; windW += w }
        h.humidityPercent?.let { humSum += it * w; humW += w }
        h.uvIndex?.let { uv ->
            val currentMax = maxUv
            if (currentMax == null || uv > currentMax) maxUv = uv
        }
        condWeights[h.condition] = (condWeights[h.condition] ?: 0.0) + w
        h.weatherCode?.let { code ->
            val byCode = codeWeightsByCond.getOrPut(h.condition) { LinkedHashMap() }
            byCode[code] = (byCode[code] ?: 0.0) + w
        }
    }

    val safeW = if (totalW > 0) totalW else 1.0
    val summitTemp = round1(tempSum / safeW)
    val rainPct = (rainSum / safeW).roundToInt().coerceIn(0, 100)

    var chosenCond = samples.first().condition
    var bestCondW = -1.0
    for (cond in WeatherCondition.entries) {
        val w = condWeights[cond] ?: 0.0
        if (w > 0 && w >= bestCondW - 1e-6) {
            bestCondW = w
            chosenCond = cond
        }
    }

    if (rainPct < 20 && (chosenCond == WeatherCondition.Rain || chosenCond == WeatherCondition.HeavyRain)) {
        chosenCond = if ((condWeights[WeatherCondition.LightRain] ?: 0.0) > 0.0) WeatherCondition.LightRain else WeatherCondition.PartlyCloudy
    } else if (rainPct >= 80 && chosenCond == WeatherCondition.Clear) {
        chosenCond = WeatherCondition.LightRain
    }

    val matchingCodes = codeWeightsByCond[chosenCond]
    val chosenCode: Int = if (!matchingCodes.isNullOrEmpty()) {
        var bestCodeW = -1.0
        var bestCode = defaultWmoCode(chosenCond)
        for ((code, weight) in matchingCodes) {
            if (weight > bestCodeW || (weight == bestCodeW && code > bestCode)) {
                bestCodeW = weight
                bestCode = code
            }
        }
        bestCode
    } else {
        defaultWmoCode(chosenCond)
    }

    val basecampTemp = if (basecampElevationM != null && summitElevationM != null) {
        round1(adjustTempByLapseRate(summitTemp, summitElevationM, basecampElevationM))
    } else {
        null
    }

    return RouteWeatherCurrentSummary(
        summitTemperatureC = summitTemp,
        rainPercent = rainPct,
        condition = chosenCond,
        basecampTemperatureC = basecampTemp,
        windSpeedKmh = if (windW > 0) round1(windSum / windW) else null,
        humidityPercent = if (humW > 0) (humSum / humW).roundToInt().coerceIn(0, 100) else null,
        uvIndex = maxUv?.let(::round1),
        weatherCode = chosenCode,
    )
}

/** Mem-parsing JSON `/v1/forecast` Open-Meteo menjadi [RouteWeatherForecast]. Melempar [RouteWeatherException] bila rusak/kosong. */
fun parseOpenMeteoForecast(
    routeName: String,
    json: JsonObject,
    nowLocal: LocalDateTime,
    basecampElevationM: Double,
    summitElevationM: Double,
    fetchedAtUtc: Instant = Instant.now(),
): RouteWeatherForecast {
    val modelElev = json["elevation"].asDouble() ?: basecampElevationM
    val currentMap = json["current"] as? JsonObject
    val hourlyMap = json["hourly"] as? JsonObject
    val dailyMap = json["daily"] as? JsonObject

    val hourlyTimes = hourlyMap?.get("time").asStringList()
    val hourlyTemps = hourlyMap?.get("temperature_2m").asDoubleList()
    val hourlyRain = hourlyMap?.get("precipitation_probability").asIntList()
    val hourlyHumidity = hourlyMap?.get("relative_humidity_2m").asIntList()
    val hourlyCodes = hourlyMap?.get("weather_code").asIntList()
    val hourlyWinds = hourlyMap?.get("wind_speed_10m").asDoubleList()
    val hourlyUvs = hourlyMap?.get("uv_index").asDoubleList()

    val allHours = mutableListOf<RouteWeatherHour>()
    val rawHourlyTemps = HashMap<LocalDateTime, Double>()
    for (i in hourlyTimes.indices) {
        val time = parseLocalDateTime(hourlyTimes[i]) ?: continue
        val rawTemp = hourlyTemps.getOrNull(i) ?: continue
        rawHourlyTemps[time] = rawTemp
        val summitTemp = adjustTempByLapseRate(rawTemp, modelElev, summitElevationM)
        val rainPct = (hourlyRain.getOrNull(i) ?: 0).coerceIn(0, 100)
        val code = hourlyCodes.getOrNull(i)
        allHours += RouteWeatherHour(
            timeLocal = time,
            temperatureC = round1(summitTemp),
            rainPercent = rainPct,
            condition = WeatherCondition.fromWmoCode(code),
            windSpeedKmh = hourlyWinds.getOrNull(i)?.let(::round1),
            humidityPercent = hourlyHumidity.getOrNull(i)?.coerceIn(0, 100),
            uvIndex = hourlyUvs.getOrNull(i)?.let(::round1),
            weatherCode = code,
        )
    }

    val nowFloor = nowLocal.truncatedTo(ChronoUnit.HOURS)
    val next24Hours = allHours.filter { !it.timeLocal.isBefore(nowFloor) }.take(24)

    val dailyTimes = dailyMap?.get("time").asStringList()
    val dailyMaxTemps = dailyMap?.get("temperature_2m_max").asDoubleList()
    val dailyMinTemps = dailyMap?.get("temperature_2m_min").asDoubleList()
    val dailyRainMax = dailyMap?.get("precipitation_probability_max").asIntList()
    val dailyCodes = dailyMap?.get("weather_code").asIntList()
    val dailyWindMax = dailyMap?.get("wind_speed_10m_max").asDoubleList()
    val dailyUvMax = dailyMap?.get("uv_index_max").asDoubleList()
    val dailySunrises = dailyMap?.get("sunrise").asStringList()
    val dailySunsets = dailyMap?.get("sunset").asStringList()

    val days = mutableListOf<RouteWeatherDay>()
    for (d in dailyTimes.indices) {
        val dayDate = parseLocalDate(dailyTimes[d]) ?: continue
        val dayHoursFull = allHours.filter { it.timeLocal.toLocalDate() == dayDate }
        val rawMax = dailyMaxTemps.getOrNull(d)
        val rawMin = dailyMinTemps.getOrNull(d)
        val fallback = rawMax ?: 18.0

        val summitMax = adjustTempByLapseRate(rawMax ?: fallback, modelElev, summitElevationM)
        val summitMin = adjustTempByLapseRate(rawMin ?: (fallback - 6.0), modelElev, summitElevationM)
        val basecampMax = adjustTempByLapseRate(rawMax ?: fallback, modelElev, basecampElevationM)

        val rawRainPct = (dailyRainMax.getOrNull(d) ?: 0).coerceIn(0, 100)
        val rawCode = dailyCodes.getOrNull(d)
        val rawCondition = WeatherCondition.fromWmoCode(rawCode)
        val windMax = dailyWindMax.getOrNull(d)
        val uvMax = dailyUvMax.getOrNull(d)
        val humidities = dayHoursFull.mapNotNull { it.humidityPercent }
        val avgHumidity = if (humidities.isEmpty()) null else (humidities.sum().toDouble() / humidities.size).roundToInt()

        val windowSummary = summarizeHikingWindow(dayHoursFull, basecampElevationM, summitElevationM)
        days += RouteWeatherDay(
            dateLocal = dayDate,
            peakTemperatureC = windowSummary?.summitTemperatureC ?: round1(summitMax),
            peakRainPercent = (windowSummary?.rainPercent ?: rawRainPct).coerceIn(0, 100),
            condition = windowSummary?.condition ?: rawCondition,
            dayHours = dayHoursFull,
            basecampTemperatureC = windowSummary?.basecampTemperatureC ?: round1(basecampMax),
            minTemperatureC = round1(summitMin),
            maxTemperatureC = round1(summitMax),
            windSpeedKmh = windowSummary?.windSpeedKmh ?: windMax?.let(::round1),
            humidityPercent = windowSummary?.humidityPercent ?: avgHumidity,
            uvIndexMax = uvMax?.let(::round1),
            sunriseLocal = dailySunrises.getOrNull(d)?.let(::parseLocalDateTime),
            sunsetLocal = dailySunsets.getOrNull(d)?.let(::parseLocalDateTime),
            weatherCode = windowSummary?.weatherCode ?: rawCode,
        )
    }

    if (days.isEmpty()) throw RouteWeatherException("Data prakiraan harian Open-Meteo kosong.")

    val currentHour = next24Hours.firstOrNull()
    val rawCurrentTemp = currentHour?.let { rawHourlyTemps[it.timeLocal] } ?: currentMap?.get("temperature_2m").asDouble()
    val currentBasecamp = rawCurrentTemp?.let { round1(adjustTempByLapseRate(it, modelElev, basecampElevationM)) }
        ?: days.first().basecampTemperatureC
    val currentSummit = currentHour?.temperatureC
        ?: rawCurrentTemp?.let { round1(adjustTempByLapseRate(it, modelElev, summitElevationM)) }
        ?: days.first().peakTemperatureC
    val currentWind = currentHour?.windSpeedKmh ?: currentMap?.get("wind_speed_10m").asDouble() ?: days.first().windSpeedKmh
    val currentHum = currentHour?.humidityPercent ?: currentMap?.get("relative_humidity_2m").asInt() ?: days.first().humidityPercent
    val currentRain = currentHour?.rainPercent ?: currentMap?.get("precipitation_probability").asInt() ?: days.first().peakRainPercent
    val currentCode = currentHour?.weatherCode ?: currentMap?.get("weather_code").asInt()
    val currentUv = currentHour?.uvIndex ?: days.first().uvIndexMax
    val currentCondition = currentHour?.condition ?: currentCode?.let(WeatherCondition::fromWmoCode) ?: days.first().condition

    return RouteWeatherForecast(
        routeName = routeName,
        source = OPEN_METEO_SOURCE,
        fetchedAtUtc = fetchedAtUtc,
        days = days,
        basecampElevationM = basecampElevationM,
        summitElevationM = summitElevationM,
        currentBasecampTempC = currentBasecamp,
        currentSummitTempC = currentSummit,
        currentRainPercent = currentRain.coerceIn(0, 100),
        currentWindSpeedKmh = currentWind?.let(::round1),
        currentHumidityPercent = currentHum?.coerceIn(0, 100),
        currentUvIndex = currentUv?.let(::round1),
        currentCondition = currentCondition,
        next24Hours = next24Hours,
    )
}

private fun round1(v: Double): Double = (v * 10.0).roundToInt() / 10.0

private fun defaultWmoCode(cond: WeatherCondition): Int = when (cond) {
    WeatherCondition.Clear -> 0
    WeatherCondition.PartlyCloudy -> 2
    WeatherCondition.LightRain -> 61
    WeatherCondition.Rain -> 63
    WeatherCondition.HeavyRain -> 65
}

private fun parseLocalDateTime(raw: String): LocalDateTime? =
    runCatching { LocalDateTime.parse(raw.trim().substringBefore('Z').substringBefore('+')) }.getOrNull()

private fun parseLocalDate(raw: String): LocalDate? =
    runCatching { LocalDate.parse(raw.trim().take(10)) }.getOrNull()

private fun JsonElement?.asDouble(): Double? = (this as? JsonPrimitive)?.doubleOrNull?.takeIf { it.isFinite() }

private fun JsonElement?.asInt(): Int? {
    val p = this as? JsonPrimitive ?: return null
    return p.intOrNull ?: p.doubleOrNull?.takeIf { it.isFinite() }?.roundToInt()
}

private fun JsonElement?.asStringList(): List<String> =
    (this as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.content }.orEmpty()

private fun JsonElement?.asDoubleList(): List<Double?> =
    (this as? JsonArray)?.map { it.asDouble() }.orEmpty()

private fun JsonElement?.asIntList(): List<Int?> =
    (this as? JsonArray)?.map { it.asInt() }.orEmpty()
