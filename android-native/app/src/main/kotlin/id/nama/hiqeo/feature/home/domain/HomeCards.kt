package id.nama.hiqeo.feature.home.domain

import id.nama.hiqeo.feature.kartu.domain.KartuProfilePoint
import id.nama.hiqeo.feature.map.domain.MountainPack
import id.nama.hiqeo.feature.profile.domain.isMeaningfulCompletedSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.weather.domain.WeatherCondition
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlin.random.Random

// Logika murni kartu Beranda: port dari beranda_page.dart, last_trip_summary_card.dart, dan home_route_weather_card.dart.

private val MOUNTAIN_PREFIX = Regex("^(?:Gunung|Gn\\.?|Mt\\.?)\\s+", RegexOption.IGNORE_CASE)
private val VIA_PREFIX = Regex("^via\\s+", RegexOption.IGNORE_CASE)

fun shortMountainName(name: String): String = name.trim().replaceFirst(MOUNTAIN_PREFIX, "").trim().ifEmpty { name.trim() }

fun shortTrailName(name: String): String = name.trim().replaceFirst(VIA_PREFIX, "").trim()

/** Kilometer "Hiking Terakhir": satu desimal bertitik, bulat mulai 100 km, "-" bila kosong. */
fun homeDistanceDigits(distanceM: Double?): String {
    if (distanceM == null || !distanceM.isFinite() || distanceM <= 0) return "-"
    val km = distanceM / 1000
    return if (km >= 100) "${km.roundToInt()}" else String.format(Locale.ROOT, "%.1f", km)
}

/** "Elevasi Maks": tertinggi dari semua sesi selesai (jogging ikut), termasuk titik GPS sesi terbaru [latestTrackMaxM]. */
fun homeMaxElevationDigits(sessions: List<TrackingSession>, latestTrackMaxM: Double?): String {
    val best = (sessions.filter(::isMeaningfulCompletedSession).mapNotNull { it.maxElevationM } + listOfNotNull(latestTrackMaxM))
        .filter { it.isFinite() && it > 0 }
        .maxOrNull()
    return best?.roundToInt()?.toString() ?: "-"
}

const val KARTU_BAR_COUNT = 18

private val EMPTY_KARTU_BARS = listOf(
    0.22, 0.28, 0.34, 0.34, 0.42, 0.50, 0.48, 0.56, 0.64, 0.64, 0.72, 0.80, 0.74, 0.66, 0.58, 0.52, 0.44, 0.36,
)

/** Tinggi 18 bar "LIHAT KARTU" (0,18..1). [profile] null = belum ada kartu; kosong = sesi tanpa data elevasi. */
fun kartuBarHeights(profile: List<KartuProfilePoint>?): List<Double> {
    if (profile == null) return EMPTY_KARTU_BARS
    val last = KARTU_BAR_COUNT - 1
    if (profile.size < 2) return List(KARTU_BAR_COUNT) { (0.20 + it.toDouble() / last * 0.72).coerceIn(0.18, 0.95) }
    val raw = List(KARTU_BAR_COUNT) { i -> profile.minBy { abs(it.fraction - i.toDouble() / last) }.altitudeM }
    val min = raw.min()
    val span = raw.max() - min
    return raw.mapIndexed { i, v -> if (span < 1.0) 0.30 + i.toDouble() / last * 0.45 else (0.18 + (v - min) / span * 0.82).coerceIn(0.18, 1.0) }
}

enum class SlopeZone { Climb, Flat, Descent }

fun slopeZones(heights: List<Double>): List<SlopeZone> = heights.mapIndexed { i, h ->
    val slope = if (i == 0) 0.08 else h - heights[i - 1]
    when {
        slope > 0.025 -> SlopeZone.Climb
        slope < -0.025 -> SlopeZone.Descent
        else -> SlopeZone.Flat
    }
}

/** Ringkasan cuaca satu gunung di kartu "CUACA RUTE". */
data class HomeWeatherEntry(
    val mountainId: String,
    val trailId: String?,
    val label: String,
    val temperatureC: Int,
    val rainPercent: Int,
    val condition: WeatherCondition,
)

private val BASELINE_CONDITIONS = listOf(
    WeatherCondition.LightRain, WeatherCondition.PartlyCloudy, WeatherCondition.Clear,
    WeatherCondition.Rain, WeatherCondition.PartlyCloudy, WeatherCondition.Clear,
)
private val BASELINE_RAIN = listOf(100, 35, 10, 85, 40, 15)

/** Perkiraan awal dari ketinggian sebelum prakiraan Open-Meteo gunung itu dimuat (sama dengan Flutter). */
fun baselineWeatherEntries(packs: List<MountainPack>): List<HomeWeatherEntry> = packs.mapIndexed { i, pack ->
    HomeWeatherEntry(
        mountainId = pack.id,
        trailId = pack.pack.trails.firstOrNull()?.id,
        label = shortMountainName(pack.name),
        temperatureC = (26.5 - pack.elevationM / 100.0 * 0.52).roundToInt().coerceIn(4, 24),
        rainPercent = BASELINE_RAIN[i % BASELINE_RAIN.size],
        condition = BASELINE_CONDITIONS[i % BASELINE_CONDITIONS.size],
    )
}

/** Urutan acak tanpa pengulangan; kartu pertama siklus baru tidak sama dengan [avoidFirst], kartu terakhir siklus lama. */
fun shuffledDeck(size: Int, random: Random, avoidFirst: Int? = null): List<Int> {
    val deck = (0 until size).toMutableList().apply { shuffle(random) }
    if (size > 1 && deck[0] == avoidFirst) deck[0] = deck[1].also { deck[1] = deck[0] }
    return deck
}
