package id.nama.hiqeo.feature.map.offline

import android.content.Context
import android.util.Log
import androidx.core.content.ContextCompat
import com.mapbox.bindgen.Expected
import com.mapbox.bindgen.Value
import com.mapbox.common.NetworkRestriction
import com.mapbox.common.TileRegionErrorType
import com.mapbox.common.TileRegionLoadOptions
import com.mapbox.common.TileStore
import com.mapbox.geojson.Geometry
import com.mapbox.geojson.MultiPolygon
import com.mapbox.geojson.Point
import com.mapbox.geojson.Polygon
import com.mapbox.maps.GlyphsRasterizationMode
import com.mapbox.maps.OfflineManager
import com.mapbox.maps.Style
import com.mapbox.maps.StylePackErrorType
import com.mapbox.maps.StylePackLoadOptions
import com.mapbox.maps.TilesetDescriptorOptions
import dagger.Binds
import dagger.Module
import dagger.hilt.InstallIn
import dagger.hilt.android.qualifiers.ApplicationContext
import dagger.hilt.components.SingletonComponent
import id.nama.hiqeo.BuildConfig
import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.feature.map.domain.MountainPack
import id.nama.hiqeo.feature.map.domain.OfflineMapSizeEstimator
import id.nama.hiqeo.feature.map.domain.ResolvedOfflineRegionGeometry
import java.time.Instant
import javax.inject.Inject
import javax.inject.Singleton
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext

/** [retryable] false: mengulang tidak akan membantu, misalnya ruang penuh. */
class OfflineMapException(message: String, val retryable: Boolean) : Exception(message)

/** [bytes] hanya menghitung ubin, sama seperti [OfflineMapStore.estimateBytes]; gaya peta dipakai bersama semua jalur. */
data class OfflineProgress(val fraction: Double, val bytes: Long, val message: String)

/** [transferBytes] bisa jauh di bawah [storageBytes]: jalur di gunung yang sama memakai paket ubin yang sama. */
data class OfflineEstimate(val storageBytes: Long, val transferBytes: Long)

/** Ubin dan gaya peta di HP. Dipisah dari [OfflineMapWorker] supaya alur unduhannya bisa diuji tanpa pustaka native Mapbox. */
interface OfflineMapStore {
    val isConfigured: Boolean

    /** downloadKey region yang lengkap, dengan ukurannya di HP. */
    suspend fun completed(): Map<String, Long>

    /** Ukuran satu region dan berapa yang belum ada di HP; null bila Mapbox belum siap atau tidak terjangkau. */
    suspend fun estimate(downloadKey: String, pack: MountainPack, trailId: String?, geometry: ResolvedOfflineRegionGeometry): OfflineEstimate?

    /**
     * Selesai hanya bila region lengkap; selain itu melempar [OfflineMapException]. [onProgress] dipanggil dari thread mana pun.
     * [totalBytes] dari [OfflineEstimate.storageBytes], 0 bila tidak diketahui.
     */
    suspend fun load(downloadKey: String, pack: MountainPack, trailId: String?, geometry: ResolvedOfflineRegionGeometry, totalBytes: Long, onProgress: (OfflineProgress) -> Unit)

    suspend fun remove(downloadKey: String)
}

/**
 * Port offline_pack_service.dart: dua style pack (Outdoors + Satellite Streets) lalu satu tile region
 * `pack_<downloadKey>` berisi vektor z10–15, satelit sampai z14, dan terrain DEM sampai z14.
 *
 * [OfflineManager] hanya boleh dibuat dan dipanggil dari satu thread, yaitu main thread. Dari thread lain Mapbox cuma
 * mencatat galat dan tidak pernah memanggil callback-nya, sehingga unduhan menggantung tanpa pesan.
 */
@Singleton
class MapboxOfflineMapStore @Inject constructor(@param:ApplicationContext private val context: Context) : OfflineMapStore {
    private val offlineManager by lazy { OfflineManager() }
    private val tileStore by lazy { TileStore.create() }

    override val isConfigured: Boolean get() = BuildConfig.MAPBOX_ACCESS_TOKEN.isNotBlank()

    /** TileStore boleh dipanggil dari thread mana pun; daftar ini dibaca saat tab Peta dibuka, jadi jangan di main thread. */
    override suspend fun completed(): Map<String, Long> = withContext(Dispatchers.IO) {
        suspendCancellableCoroutine { cont ->
            tileStore.getAllTileRegions { result -> cont.resume(result.valueOrNull().orEmpty()) }
        }
    }.filter { it.id.startsWith(REGION_PREFIX) && it.requiredResourceCount > 0 && it.completedResourceCount >= it.requiredResourceCount }
        .associate { it.id.removePrefix(REGION_PREFIX) to it.completedResourceSize }

    override suspend fun estimate(downloadKey: String, pack: MountainPack, trailId: String?, geometry: ResolvedOfflineRegionGeometry): OfflineEstimate? = onMain {
        suspendCancellableCoroutine { cont ->
            val cancelable = tileStore.estimateTileRegion(regionId(downloadKey), loadOptions(downloadKey, pack, trailId, geometry), { }) { result ->
                cont.resume(result.valueOrNull()?.let { OfflineEstimate(it.storageSize, it.transferSize) })
            }
            cont.invokeOnCancellation { runOnMain { cancelable.cancel() } }
        }
    }

    override suspend fun load(
        downloadKey: String,
        pack: MountainPack,
        trailId: String?,
        geometry: ResolvedOfflineRegionGeometry,
        totalBytes: Long,
        onProgress: (OfflineProgress) -> Unit,
    ) = onMain {
        STYLE_URIS.forEachIndexed { i, uri ->
            val message = if (i == 0) "Mengunduh gaya peta standar…" else "Mengunduh gaya peta satelit…"
            loadStylePack(uri, downloadKey, pack, trailId) { done, required ->
                onProgress(OfflineProgress((i + done.toDouble() / required.coerceAtLeast(1)) / STYLE_URIS.size * STYLE_SHARE, 0, message))
            }
        }
        loadTileRegion(downloadKey, pack, trailId, geometry) { done, required, bytes ->
            // Ukuran paket ubin sangat beragam (ratusan KB sampai 50 MB), jadi persen dihitung dari byte, bukan jumlah paket.
            val share = if (totalBytes > 0) bytes.toDouble() / totalBytes else done.toDouble() / required.coerceAtLeast(1)
            onProgress(OfflineProgress(STYLE_SHARE + share.coerceIn(0.0, 1.0) * (0.99 - STYLE_SHARE), bytes, "Mengunduh ubin peta…"))
        }
    }

    override suspend fun remove(downloadKey: String) = onMain {
        suspendCancellableCoroutine { cont -> tileStore.removeTileRegion(regionId(downloadKey)) { cont.resume(Unit) } }
    }

    private suspend fun <T> onMain(block: suspend () -> T): T = withContext(Dispatchers.Main.immediate) { block() }

    private fun runOnMain(block: () -> Unit) = ContextCompat.getMainExecutor(context).execute(block)

    private suspend fun loadStylePack(uri: String, key: String, pack: MountainPack, trailId: String?, onProgress: (Long, Long) -> Unit): Unit =
        suspendCancellableCoroutine { cont ->
            val options = StylePackLoadOptions.Builder()
                .glyphsRasterizationMode(GlyphsRasterizationMode.IDEOGRAPHS_RASTERIZED_LOCALLY)
                .metadata(metadata(key, pack, trailId, mapOf("style_uri" to Value(uri))))
                .acceptExpired(false)
                .build()
            val cancelable = offlineManager.loadStylePack(
                uri, options,
                { p -> onProgress(p.completedResourceCount, p.requiredResourceCount) },
            ) { result ->
                if (result.isValue) {
                    cont.resume(Unit)
                } else {
                    cont.resumeWithException(failure("gaya $uri", result.error?.message, permanent = DISK_FULL.takeIf { result.error?.type == StylePackErrorType.DISK_FULL }))
                }
            }
            cont.invokeOnCancellation { runOnMain { cancelable.cancel() } }
        }

    private suspend fun loadTileRegion(key: String, pack: MountainPack, trailId: String?, geometry: ResolvedOfflineRegionGeometry, onProgress: (Long, Long, Long) -> Unit): Unit =
        suspendCancellableCoroutine { cont ->
            val cancelable = tileStore.loadTileRegion(
                regionId(key), loadOptions(key, pack, trailId, geometry),
                { p -> onProgress(p.completedResourceCount, p.requiredResourceCount, p.completedResourceSize) },
            ) { result ->
                val region = result.valueOrNull()
                Log.i(TAG, "region $key ${region?.completedResourceCount}/${region?.requiredResourceCount} bytes=${region?.completedResourceSize} err=${result.error}")
                when {
                    region == null -> cont.resumeWithException(
                        failure(
                            "ubin $key", result.error?.message,
                            permanent = when (result.error?.type) {
                                TileRegionErrorType.DISK_FULL -> DISK_FULL
                                TileRegionErrorType.TILE_COUNT_EXCEEDED -> "Area jalur ini terlalu besar untuk diunduh sekaligus."
                                else -> null
                            },
                        ),
                    )
                    region.completedResourceCount < region.requiredResourceCount ->
                        cont.resumeWithException(failure("ubin $key", "${region.completedResourceCount}/${region.requiredResourceCount}", permanent = null))
                    else -> cont.resume(Unit)
                }
            }
            cont.invokeOnCancellation { runOnMain { cancelable.cancel() } }
        }

    /** Pesan Mapbox berbahasa Inggris dan teknis, jadi hanya dicatat di logcat. */
    private fun failure(what: String, detail: String?, permanent: String?): OfflineMapException {
        Log.w(TAG, "Unduhan $what gagal: $detail")
        return OfflineMapException(permanent ?: "Unduhan peta terputus. Periksa internet lalu coba lagi.", retryable = permanent == null)
    }

    private fun loadOptions(key: String, pack: MountainPack, trailId: String?, geometry: ResolvedOfflineRegionGeometry): TileRegionLoadOptions {
        val minZoom = pack.pack.offline.minZoom.coerceIn(MIN_ZOOM, 14)
        val maxZoom = pack.pack.offline.maxZoom.coerceIn(minZoom, MAX_ZOOM)
        val descriptors = listOf(
            descriptor(Style.OUTDOORS, minZoom, maxZoom),
            descriptor(Style.SATELLITE_STREETS, minZoom, OfflineMapSizeEstimator.satelliteMaxZoomFor(maxZoom)),
            descriptor(Style.OUTDOORS, minZoom, OfflineMapSizeEstimator.terrainDemMaxZoomFor(maxZoom), listOf(TERRAIN_DEM_TILESET)),
        )
        return TileRegionLoadOptions.Builder()
            .geometry(geometry.rings.toMapboxGeometry())
            .descriptors(descriptors)
            .metadata(
                metadata(
                    key, pack, trailId,
                    mapOf(
                        "uses_geojson" to Value(geometry.usesGeoJson),
                        "offline_modes_version" to Value(OFFLINE_MODES_VERSION.toLong()),
                        "downloaded_at" to Value(Instant.now().toString()),
                    ),
                ),
            )
            .acceptExpired(true)
            .networkRestriction(NetworkRestriction.NONE)
            .build()
    }

    private fun descriptor(style: String, minZoom: Int, maxZoom: Int, tilesets: List<String>? = null) =
        offlineManager.createTilesetDescriptor(
            TilesetDescriptorOptions.Builder().styleURI(style).minZoom(minZoom.toByte()).maxZoom(maxZoom.toByte())
                .apply { tilesets?.let(::tilesets) }
                .build(),
        )

    private fun metadata(key: String, pack: MountainPack, trailId: String?, extra: Map<String, Value>) = Value(
        HashMap<String, Value>().apply {
            put("pack_id", Value(key))
            put("mountain_id", Value(pack.id))
            trailId?.let { put("trail_id", Value(it)) }
            put("version", Value(pack.pack.version.toLong()))
            putAll(extra)
        },
    )

    private companion object {
        const val TAG = "OfflineMapStore"
        const val REGION_PREFIX = "pack_"
        const val MIN_ZOOM = 10
        const val MAX_ZOOM = 15
        const val OFFLINE_MODES_VERSION = 3
        const val STYLE_SHARE = 0.05
        const val TERRAIN_DEM_TILESET = "mapbox://mapbox.mapbox-terrain-dem-v1"
        val STYLE_URIS = listOf(Style.OUTDOORS, Style.SATELLITE_STREETS)

        fun regionId(downloadKey: String) = "$REGION_PREFIX$downloadKey"
    }
}

internal const val DISK_FULL = "Ruang penyimpanan HP tidak cukup untuk peta ini. Kosongkan ruang lalu coba lagi."

@Module
@InstallIn(SingletonComponent::class)
abstract class OfflineMapModule {
    @Binds
    abstract fun offlineMapStore(impl: MapboxOfflineMapStore): OfflineMapStore
}

private fun <E, V> Expected<E, V>.valueOrNull(): V? = if (isValue) value else null

private fun List<List<LatLng>>.toMapboxGeometry(): Geometry {
    val polygons = map { ring -> listOf(ring.map { Point.fromLngLat(it.lon, it.lat) }) }
    return if (polygons.size == 1) Polygon.fromLngLats(polygons.first()) else MultiPolygon.fromLngLats(polygons)
}
