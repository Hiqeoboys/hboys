package id.nama.hiqeo.feature.map.offline

import android.content.Context
import android.os.StatFs
import com.mapbox.bindgen.Expected
import com.mapbox.bindgen.Value
import com.mapbox.common.Cancelable
import com.mapbox.common.NetworkRestriction
import com.mapbox.common.TileRegionLoadOptions
import com.mapbox.common.TileStore
import com.mapbox.geojson.Geometry
import com.mapbox.geojson.MultiPolygon
import com.mapbox.geojson.Point
import com.mapbox.geojson.Polygon
import com.mapbox.maps.GlyphsRasterizationMode
import com.mapbox.maps.OfflineManager
import com.mapbox.maps.Style
import com.mapbox.maps.StylePackLoadOptions
import com.mapbox.maps.TilesetDescriptorOptions
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.BuildConfig
import id.nama.hiqeo.core.geo.LatLng
import id.nama.hiqeo.feature.map.domain.MountainPack
import id.nama.hiqeo.feature.map.domain.OfflineMapSizeEstimator
import id.nama.hiqeo.feature.map.domain.ResolvedOfflineRegionGeometry
import java.time.Instant
import java.util.concurrent.ConcurrentHashMap
import javax.inject.Inject
import javax.inject.Singleton
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine

/** Izin mengunduh peta offline. Implementasinya [PlusOfflineMapGuard] (Plus tanpa batas, gratis 1 slot). */
fun interface OfflineMapAccessGuard {
    /** [occupiedKeys]: region yang sudah lengkap plus unduhan yang sedang berjalan (termasuk [downloadKey] sendiri). */
    suspend fun canDownload(downloadKey: String, occupiedKeys: Set<String>): Boolean
}

sealed interface OfflineDownloadState {
    data class Downloading(val fraction: Double, val bytes: Long, val totalBytes: Long, val message: String) : OfflineDownloadState
    data class Failed(val message: String) : OfflineDownloadState
}

/**
 * Port offline_pack_service.dart: dua style pack (Outdoors + Satellite Streets) lalu satu tile region
 * `pack_<downloadKey>` berisi vektor z10–15, satelit sampai z14, dan terrain DEM sampai z14.
 */
@Singleton
class OfflinePackRepository @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val accessGuard: OfflineMapAccessGuard,
) {

    private val offlineManager by lazy { OfflineManager() }
    private val tileStore by lazy { TileStore.create() }
    private val jobs = ConcurrentHashMap<String, Job>()

    // Unduhan hidup selama proses aplikasi, bukan selama layar.
    // shortcut: tanpa foreground service, unduhan bisa dihentikan sistem di latar belakang; pindah ke WorkManager bila perlu.
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    private val _downloaded = MutableStateFlow<Set<String>>(emptySet())
    /** downloadKey yang region-nya lengkap di TileStore. */
    val downloaded: StateFlow<Set<String>> = _downloaded.asStateFlow()

    private val _states = MutableStateFlow<Map<String, OfflineDownloadState>>(emptyMap())
    val states: StateFlow<Map<String, OfflineDownloadState>> = _states.asStateFlow()

    val isConfigured: Boolean get() = BuildConfig.MAPBOX_ACCESS_TOKEN.isNotBlank()

    suspend fun refresh() {
        if (!isConfigured) return
        val regions = suspendCancellableCoroutine { cont ->
            tileStore.getAllTileRegions { result -> cont.resume(result.valueOrNull().orEmpty()) }
        }
        _downloaded.value = regions
            .filter { it.id.startsWith(REGION_PREFIX) && it.requiredResourceCount > 0 && it.completedResourceCount >= it.requiredResourceCount }
            .map { it.id.removePrefix(REGION_PREFIX) }
            .toSet()
    }

    /** Ukuran simpan dari TileStore; null bila Mapbox belum siap atau gagal (UI tetap memakai estimasi lokal). */
    suspend fun estimateBytes(downloadKey: String, pack: MountainPack, geometry: ResolvedOfflineRegionGeometry): Long? {
        if (!isConfigured || jobs.containsKey(downloadKey)) return null
        return try {
            suspendCancellableCoroutine { cont ->
                val cancelable = tileStore.estimateTileRegion(
                    regionId(downloadKey), loadOptions(downloadKey, pack, null, geometry), { },
                ) { result -> cont.resume(result.valueOrNull()?.storageSize) }
                cont.invokeOnCancellation { cancelable.cancel() }
            }
        } catch (e: CancellationException) {
            throw e
        } catch (_: RuntimeException) {
            null
        }
    }

    fun download(pack: MountainPack, trailId: String?, geometry: ResolvedOfflineRegionGeometry, estimatedBytes: Long) {
        val key = downloadKeyFor(pack.id, trailId)
        if (jobs.containsKey(key)) return
        // LAZY: job harus sudah tercatat sebelum badannya jalan, karena finally menghapusnya.
        val job = scope.launch(start = CoroutineStart.LAZY) {
            try {
                check(isConfigured) { "Token Mapbox belum dikonfigurasi." }
                check(accessGuard.canDownload(key, _downloaded.value + jobs.keys)) { "Batas peta offline gratis tercapai. Hapus peta lain atau pakai Hiqeo Plus." }
                val free = StatFs(context.filesDir.path).availableBytes
                check(free >= estimatedBytes + DISK_MARGIN_BYTES) { "Ruang penyimpanan tidak cukup untuk peta ini." }

                var styleBytes = 0L
                STYLE_URIS.forEachIndexed { i, uri ->
                    val start = 0.05 + i * 0.15 / STYLE_URIS.size
                    val message = if (i == 0) "Mengunduh gaya peta standar…" else "Mengunduh gaya peta satelit…"
                    styleBytes += awaitStylePack(uri, key, pack, trailId) { done, required, bytes ->
                        emit(key, start + (done.toDouble() / required.coerceAtLeast(1)) * 0.15 / STYLE_URIS.size, styleBytes + bytes, estimatedBytes, message)
                    }
                }
                awaitTileRegion(key, pack, trailId, geometry) { done, required, bytes ->
                    val fraction = 0.20 + (done.toDouble() / required.coerceAtLeast(1)).coerceIn(0.0, 1.0) * 0.75
                    emit(key, fraction, styleBytes + bytes, estimatedBytes, "Mengunduh ubin peta…")
                }
                _downloaded.update { it + key }
                _states.update { it - key }
            } catch (e: CancellationException) {
                _states.update { it - key }
                throw e
            } catch (e: Exception) {
                _states.update { it + (key to OfflineDownloadState.Failed(e.message ?: "Unduhan peta gagal.")) }
            } finally {
                jobs.remove(key)
            }
        }
        if (jobs.putIfAbsent(key, job) == null) job.start() else job.cancel()
    }

    /** Membatalkan unduhan; ubin yang sudah masuk tetap di TileStore dan dilanjutkan saat unduh ulang. */
    fun cancel(downloadKey: String) {
        jobs.remove(downloadKey)?.cancel()
    }

    suspend fun delete(downloadKey: String) {
        cancel(downloadKey)
        if (!isConfigured) return
        suspendCancellableCoroutine { cont -> tileStore.removeTileRegion(regionId(downloadKey)) { cont.resume(Unit) } }
        _downloaded.update { it - downloadKey }
        _states.update { it - downloadKey }
    }

    private fun emit(key: String, fraction: Double, bytes: Long, estimated: Long, message: String) {
        // Jangan sampai progres byte melebihi total: total ikut naik bila ukuran asli lebih besar dari estimasi.
        val state = OfflineDownloadState.Downloading(fraction.coerceIn(0.0, 0.99), bytes, maxOf(estimated, bytes), message)
        if (jobs.containsKey(key)) _states.update { it + (key to state) }
    }

    private suspend fun awaitStylePack(
        uri: String,
        key: String,
        pack: MountainPack,
        trailId: String?,
        onProgress: (Long, Long, Long) -> Unit,
    ): Long = suspendCancellableCoroutine { cont ->
        val options = StylePackLoadOptions.Builder()
            .glyphsRasterizationMode(GlyphsRasterizationMode.IDEOGRAPHS_RASTERIZED_LOCALLY)
            .metadata(metadata(key, pack, trailId, mapOf("style_uri" to Value(uri))))
            .acceptExpired(false)
            .build()
        val cancelable: Cancelable = offlineManager.loadStylePack(
            uri, options,
            { p -> onProgress(p.completedResourceCount, p.requiredResourceCount, p.completedResourceSize) },
        ) { result ->
            if (result.isValue) cont.resume(result.value!!.completedResourceSize)
            else cont.resumeWithException(IllegalStateException(result.error?.message ?: "Gaya peta gagal diunduh."))
        }
        cont.invokeOnCancellation { cancelable.cancel() }
    }

    private suspend fun awaitTileRegion(
        key: String,
        pack: MountainPack,
        trailId: String?,
        geometry: ResolvedOfflineRegionGeometry,
        onProgress: (Long, Long, Long) -> Unit,
    ): Unit = suspendCancellableCoroutine { cont ->
        val cancelable = tileStore.loadTileRegion(
            regionId(key), loadOptions(key, pack, trailId, geometry),
            { p -> onProgress(p.completedResourceCount, p.requiredResourceCount, p.completedResourceSize) },
        ) { result ->
            if (result.isValue) cont.resume(Unit)
            else cont.resumeWithException(IllegalStateException(result.error?.message ?: "Ubin peta gagal diunduh."))
        }
        cont.invokeOnCancellation { cancelable.cancel() }
    }

    private fun loadOptions(key: String, pack: MountainPack, trailId: String?, geometry: ResolvedOfflineRegionGeometry): TileRegionLoadOptions {
        val minZoom = pack.pack.offline.minZoom.coerceIn(MIN_ZOOM, 14)
        val maxZoom = pack.pack.offline.maxZoom.coerceIn(minZoom, MAX_ZOOM)
        val safeMin = minZoom.coerceIn(0, 14)
        val descriptors = listOf(
            descriptor(Style.OUTDOORS, minZoom, maxZoom),
            descriptor(Style.SATELLITE_STREETS, safeMin, OfflineMapSizeEstimator.satelliteMaxZoomFor(maxZoom)),
            descriptor(Style.OUTDOORS, safeMin, OfflineMapSizeEstimator.terrainDemMaxZoomFor(maxZoom), listOf(TERRAIN_DEM_TILESET)),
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

    companion object {
        const val REGION_PREFIX = "pack_"
        const val MIN_ZOOM = 10
        const val MAX_ZOOM = 15
        const val OFFLINE_MODES_VERSION = 3
        const val TERRAIN_DEM_TILESET = "mapbox://mapbox.mapbox-terrain-dem-v1"
        private val STYLE_URIS = listOf(Style.OUTDOORS, Style.SATELLITE_STREETS)
        // Sisakan ruang untuk database TileStore dan sistem setelah unduhan selesai.
        private const val DISK_MARGIN_BYTES = 50L * 1024 * 1024

        /** Utamakan trailId (region per jalur), jatuh ke mountainId. */
        fun downloadKeyFor(mountainId: String, trailId: String?) = trailId?.trim()?.takeIf { it.isNotEmpty() } ?: mountainId

        fun regionId(downloadKey: String) = "$REGION_PREFIX$downloadKey"
    }
}

private fun <E, V> Expected<E, V>.valueOrNull(): V? = if (isValue) value else null

private fun List<List<LatLng>>.toMapboxGeometry(): Geometry {
    val polygons = map { ring -> listOf(ring.map { Point.fromLngLat(it.lon, it.lat) }) }
    return if (polygons.size == 1) Polygon.fromLngLats(polygons.first()) else MultiPolygon.fromLngLats(polygons)
}
