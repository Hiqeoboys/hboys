package id.nama.hiqeo.feature.map.data

import android.content.Context
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.core.network.ApiException
import id.nama.hiqeo.core.network.CatalogApi
import id.nama.hiqeo.core.network.OfflineGetCache
import id.nama.hiqeo.core.network.apiCall
import id.nama.hiqeo.core.network.dto.TrailGuideDto
import id.nama.hiqeo.feature.map.domain.MountainPack
import id.nama.hiqeo.feature.map.domain.ResolvedOfflineRegionGeometry
import java.io.IOException
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.jsonObject

/** Paket gunung dari katalog bundel (`catalog/gpx_catalog.json` + 37 GeoJSON) dan info jalur dari backend. */
@Singleton
class MountainCatalogRepository @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val api: CatalogApi,
    private val cache: OfflineGetCache,
    private val json: Json,
) {
    private val catalog by lazy { GpxCatalog.parse(checkNotNull(readAsset(GpxCatalog.ASSET_PATH)) { "Katalog GPX bundel hilang" }) }
    private val packs = lazy { catalog.buildPacks(::readAsset) }

    /** Paket gunung bila sudah pernah dibaca, tanpa menunggu; dipakai sebagai isi awal layar. */
    val loadedPacks: List<MountainPack>? get() = if (packs.isInitialized()) packs.value else null

    /** Nama gunung katalog untuk trailId, atau mountainId bila trailId tidak ada di katalog. */
    fun mountainDisplayName(mountainId: String?, trailId: String?): String? =
        (catalog.entries.firstOrNull { trailId != null && it.trailId == trailId } ?: catalog.entries.firstOrNull { it.mountainId == mountainId })
            ?.mountainName

    suspend fun catalogEntries(): List<GpxCatalogEntry> = withContext(Dispatchers.IO) { catalog.entries }

    suspend fun packs(): List<MountainPack> = loadedPacks ?: withContext(Dispatchers.IO) { packs.value }

    suspend fun pack(id: String): MountainPack? = packs().firstOrNull { it.id == id }

    suspend fun geometryFor(pack: MountainPack, trailId: String?): ResolvedOfflineRegionGeometry =
        withContext(Dispatchers.IO) { catalog.geometryFor(pack, trailId, ::readAsset) }

    /** Info jalur per trailId; kosong bila server dan cache sama-sama tidak tersedia. */
    suspend fun guides(): Map<String, TrailGuideDto> = try {
        val payload = cache.get(GUIDES_CACHE_KEY) { apiCall(json) { api.mountains() } }.payload
        val trails = payload.jsonObject["trails"] as? JsonArray ?: JsonArray(emptyList())
        trails.mapNotNull { runCatching { json.decodeFromJsonElement<TrailGuideDto>(it) }.getOrNull() }.associateBy { it.trailId }
    } catch (_: ApiException) {
        emptyMap()
    }

    private fun readAsset(path: String): String? = try {
        context.assets.open(path).use { it.readBytes().decodeToString() }
    } catch (_: IOException) {
        null
    }

    private companion object {
        const val GUIDES_CACHE_KEY = "trail_guides_all"
    }
}
