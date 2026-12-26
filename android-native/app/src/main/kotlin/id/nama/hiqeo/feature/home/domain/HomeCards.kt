package id.nama.hiqeo.feature.home.domain

import id.nama.hiqeo.feature.kartu.domain.KartuProfilePoint
import id.nama.hiqeo.feature.map.domain.MountainPack
import id.nama.hiqeo.feature.preparation.domain.SoloHikePlan
import id.nama.hiqeo.feature.profile.domain.isMeaningfulCompletedSession
import id.nama.hiqeo.feature.tracking.domain.TrackingSession
import id.nama.hiqeo.feature.weather.domain.WeatherCondition
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.first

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

/** Angka prakiraan di puncak untuk jam ini. */
data class HomeWeatherReading(val temperatureC: Int, val rainPercent: Int, val condition: WeatherCondition)

/** Satu halaman kartu "CUACA RUTE". [reading] null = belum ada prakiraan: masih dimuat, atau gagal bila [failed]. */
data class HomeWeatherPage(
    val mountainId: String,
    val trailId: String,
    val label: String,
    val reading: HomeWeatherReading? = null,
    val failed: Boolean = false,
)

const val HOME_WEATHER_PAGES = 5

/**
 * Gunung dari Siapkan Pendakian di halaman pertama, lalu gunung lain sesuai urutan [packs]. [readings] per jalur: null =
 * gagal dimuat, tidak ada = belum dimuat. Flutter mengisi kartu dengan angka karangan sebelum prakiraan asli datang;
 * suhu dan peluang hujan palsu berbahaya untuk keputusan mendaki, jadi di sini halamannya kosong dulu.
 */
fun homeWeatherPages(packs: List<MountainPack>, plan: SoloHikePlan?, readings: Map<String, HomeWeatherReading?>): List<HomeWeatherPage> {
    val planned = packs.firstOrNull { it.id == plan?.mountainId }
    return (listOfNotNull(planned) + packs.filter { it !== planned }).mapNotNull { pack ->
        val trail = pack.pack.trails.firstOrNull { it.id == plan?.trailId } ?: pack.pack.trails.firstOrNull() ?: return@mapNotNull null
        val reading = readings[trail.id]
        HomeWeatherPage(pack.id, trail.id, shortMountainName(pack.name), reading, failed = reading == null && trail.id in readings)
    }.take(HOME_WEATHER_PAGES)
}

const val WEATHER_HOLD_MS = 3_000L

/** Menunggu gulungan berhenti ([rolling] = false), baru menghitung jeda. Selama [paused] (TalkBack) jedanya diulang. */
suspend fun awaitWeatherTurn(rolling: Flow<Boolean>, paused: () -> Boolean) {
    rolling.first { !it }
    do delay(WEATHER_HOLD_MS) while (paused())
}
