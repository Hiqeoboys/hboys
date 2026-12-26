package id.nama.hiqeo.feature.weather.data

import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.BareHttpClient
import id.nama.hiqeo.core.network.OfflineGetCache
import id.nama.hiqeo.feature.map.domain.MapTrail
import id.nama.hiqeo.feature.map.domain.MountainPack
import id.nama.hiqeo.feature.trails.data.GpxRepository
import id.nama.hiqeo.feature.weather.domain.RouteWeatherException
import id.nama.hiqeo.feature.weather.domain.RouteWeatherForecast
import id.nama.hiqeo.feature.weather.domain.parseOpenMeteoForecast
import java.io.IOException
import java.io.InterruptedIOException
import java.time.Instant
import java.time.LocalDateTime
import java.time.temporal.ChronoUnit
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request

data class RouteWeatherResult(
    val forecast: RouteWeatherForecast,
    val fromCache: Boolean,
    val savedAtUtc: Instant,
)

/**
 * Prakiraan cuaca Siap Naik langsung ke Open-Meteo lewat [@BareHttpClient] (tanpa token Hiqeo) dengan timeout 12 detik.
 * Cache disimpan di namespace publik [OfflineGetCache] (`weather_<trailId>`, TTL 3 jam) supaya tidak ikut terhapus saat logout.
 */
@Singleton
class RouteWeatherRepository internal constructor(
    bareClient: OkHttpClient,
    private val cache: OfflineGetCache,
    private val gpx: GpxRepository?,
    private val json: Json,
    private val endpointUrl: String,
    private val nowLocal: () -> LocalDateTime,
) {
    @Inject
    constructor(
        @BareHttpClient bareClient: OkHttpClient,
        cache: OfflineGetCache,
        gpx: GpxRepository,
        json: Json,
    ) : this(bareClient, cache, gpx, json, OPEN_METEO_ENDPOINT, LocalDateTime::now)

    private val weatherClient: OkHttpClient = bareClient.newBuilder()
        .connectTimeout(TIMEOUT_SECONDS, TimeUnit.SECONDS)
        .readTimeout(TIMEOUT_SECONDS, TimeUnit.SECONDS)
        .callTimeout(TIMEOUT_SECONDS, TimeUnit.SECONDS)
        .build()

    /** Prakiraan terakhir per jalur, supaya halaman cuaca yang dibuka dari Beranda langsung terisi. */
    private val memory = ConcurrentHashMap<String, Recent>()

    /** Hasilnya bergantung pada masukan dan jam ini, jadi keduanya ikut dibandingkan. */
    private data class Input(val routeName: String, val basecampElevationM: Double, val summitElevationM: Double, val hour: LocalDateTime)

    private class Recent(val input: Input, val result: RouteWeatherResult)

    suspend fun load(pack: MountainPack, trail: MapTrail, forceRefresh: Boolean = false): RouteWeatherResult {
        val cachedGpx = gpx?.loadCached(trail.id)
        val highPt = cachedGpx?.summitPoint
        val coord = highPt?.position ?: trail.points.lastOrNull() ?: pack.pack.offline.bounds.center
        val summitElev = highPt?.ele?.takeIf { it.isFinite() }
            ?: cachedGpx?.maxElevationM?.takeIf { it.isFinite() }
            ?: trail.maxElevationM
            ?: pack.elevationM.toDouble()
        val rawBasecamp = cachedGpx?.points?.firstOrNull()?.ele?.takeIf { it.isFinite() }
            ?: cachedGpx?.minElevationM?.takeIf { it.isFinite() }
            ?: (summitElev - (trail.elevationGainM ?: 1100.0)).coerceIn(300.0, (summitElev - 200.0).coerceAtLeast(300.0))
        return loadForTarget(
            trailId = trail.id,
            routeName = "${pack.name} · ${trail.name}",
            coord = coord,
            basecampElevationM = rawBasecamp,
            summitElevationM = summitElev,
            forceRefresh = forceRefresh,
        )
    }

    suspend fun loadForTarget(
        trailId: String,
        routeName: String,
        coord: LatLng,
        basecampElevationM: Double,
        summitElevationM: Double,
        forceRefresh: Boolean = false,
    ): RouteWeatherResult {
        val key = weatherCacheKey(trailId)
        val input = Input(routeName, basecampElevationM, summitElevationM, nowLocal().truncatedTo(ChronoUnit.HOURS))
        if (!forceRefresh) {
            memory[key]?.takeIf { it.input == input && cache.isFresh(it.result.savedAtUtc.toEpochMilli(), CACHE_TTL_MS) }?.let { return it.result }
        }
        val url = buildForecastUrl(coord, endpointUrl)
        val entry = cache.get(key = key, userId = null, ttlMillis = if (forceRefresh) 0L else CACHE_TTL_MS) {
            fetchForecastJson(url, routeName, basecampElevationM, summitElevationM)
        }
        val savedAt = Instant.ofEpochMilli(entry.savedAtMillis)
        val obj = entry.payload as? JsonObject ?: throw ApiException(502, "OPEN_METEO_INVALID", "Format cuaca Open-Meteo tidak valid.")
        val forecast = try {
            parseOpenMeteoForecast(
                routeName = routeName,
                json = obj,
                nowLocal = nowLocal(),
                basecampElevationM = basecampElevationM,
                summitElevationM = summitElevationM,
                fetchedAtUtc = savedAt,
            )
        } catch (e: RouteWeatherException) {
            throw ApiException(502, "OPEN_METEO_INVALID", e.message ?: "Data cuaca tidak valid.")
        }
        val result = RouteWeatherResult(forecast = forecast, fromCache = entry.fromCache, savedAtUtc = savedAt)
        memory[key] = Recent(input, result.copy(fromCache = true))
        return result
    }

    private suspend fun fetchForecastJson(
        url: HttpUrl,
        routeName: String,
        basecampElevationM: Double,
        summitElevationM: Double,
    ): JsonObject = withContext(Dispatchers.IO) {
        val request = Request.Builder().url(url).get().build()
        val bodyText = try {
            weatherClient.newCall(request).execute().use { response ->
                val text = response.body.string()
                if (!response.isSuccessful) {
                    throw ApiException(response.code, "OPEN_METEO_HTTP_${response.code}", "Server cuaca Open-Meteo tidak merespons (${response.code}).")
                }
                text
            }
        } catch (e: ApiException) {
            throw e
        } catch (_: InterruptedIOException) {
            throw ApiException(504, "REQUEST_TIMEOUT", "Koneksi ke Open-Meteo kehabisan waktu.")
        } catch (_: IOException) {
            throw ApiException(0, "NETWORK_UNREACHABLE", "Tidak bisa terhubung ke Open-Meteo.")
        }

        val parsed = try {
            json.parseToJsonElement(bodyText) as? JsonObject
        } catch (_: IllegalArgumentException) {
            null
        } ?: throw ApiException(502, "OPEN_METEO_INVALID", "Format data cuaca Open-Meteo tidak valid.")

        // Validasi sebelum ditulis ke cache supaya respons rusak tidak menimpa cache lama yang baik.
        try {
            parseOpenMeteoForecast(routeName, parsed, nowLocal(), basecampElevationM, summitElevationM)
        } catch (e: RouteWeatherException) {
            throw ApiException(502, "OPEN_METEO_INVALID", e.message ?: "Data prakiraan harian Open-Meteo kosong.")
        }
        parsed
    }

    companion object {
        const val OPEN_METEO_ENDPOINT = "https://api.open-meteo.com/v1/forecast"
        const val TIMEOUT_SECONDS = 12L
        const val CACHE_TTL_MS = 3L * 60 * 60 * 1000L

        fun weatherCacheKey(trailId: String): String {
            val clean = trailId.trim().lowercase().replace(Regex("[^a-z0-9_]"), "_").trim('_').ifEmpty { "route" }
            return "weather_$clean"
        }

        /** Query identik dengan `OpenMeteoRouteWeatherRepository.buildForecastUri` Flutter. */
        fun buildForecastUrl(coord: LatLng, baseUrl: String = OPEN_METEO_ENDPOINT): HttpUrl =
            baseUrl.toHttpUrl().newBuilder()
                .addQueryParameter("latitude", String.format(Locale.ROOT, "%.4f", coord.lat))
                .addQueryParameter("longitude", String.format(Locale.ROOT, "%.4f", coord.lon))
                .addQueryParameter("current", "temperature_2m,relative_humidity_2m,weather_code,wind_speed_10m,precipitation_probability")
                .addQueryParameter("hourly", "temperature_2m,relative_humidity_2m,precipitation_probability,weather_code,wind_speed_10m,uv_index")
                .addQueryParameter("daily", "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,wind_speed_10m_max,uv_index_max,sunrise,sunset")
                .addQueryParameter("timezone", "auto")
                .addQueryParameter("forecast_days", "7")
                .build()
    }
}
