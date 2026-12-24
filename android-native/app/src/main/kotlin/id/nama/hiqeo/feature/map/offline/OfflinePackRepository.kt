package id.nama.hiqeo.feature.map.offline

import android.content.Context
import androidx.work.WorkInfo
import androidx.work.WorkManager
import androidx.work.await
import dagger.hilt.android.qualifiers.ApplicationContext
import id.nama.hiqeo.core.network.internetAvailability
import id.nama.hiqeo.core.network.isOnCellularOnly
import id.nama.hiqeo.feature.map.domain.MountainPack
import id.nama.hiqeo.feature.map.domain.ResolvedOfflineRegionGeometry
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.stateIn

sealed interface OfflineDownloadState {
    /** [bytes] 0 = masih mengantre atau menyiapkan gaya peta; [totalBytes] 0 = ukuran tidak diketahui. */
    data class Downloading(val fraction: Double, val bytes: Long, val totalBytes: Long, val message: String) : OfflineDownloadState
    data class Failed(val message: String) : OfflineDownloadState
}

/**
 * Status peta offline per jalur. Unduhannya milik [OfflineMapWorker]; status dibaca dari WorkManager, jadi tetap benar
 * setelah layar atau aplikasi ditutup lalu dibuka lagi.
 */
@Singleton
class OfflinePackRepository @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val store: OfflineMapStore,
) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val work get() = WorkManager.getInstance(context)

    private val _downloaded = MutableStateFlow<Set<String>>(emptySet())
    /** downloadKey yang region-nya lengkap di HP. */
    val downloaded: StateFlow<Set<String>> = _downloaded.asStateFlow()

    private val _sizes = MutableStateFlow<Map<String, Long>>(emptyMap())
    /** Ukuran sebenarnya di HP untuk setiap isi [downloaded]. */
    val sizes: StateFlow<Map<String, Long>> = _sizes.asStateFlow()

    val states: StateFlow<Map<String, OfflineDownloadState>> by lazy {
        combine(work.getWorkInfosByTagFlow(OfflineMapWorker.TAG), context.internetAvailability()) { infos, online ->
            offlineStates(infos, online, context.isOnCellularOnly())
        }.stateIn(scope, SharingStarted.WhileSubscribed(5_000), emptyMap())
    }

    val isConfigured: Boolean get() = store.isConfigured

    suspend fun refresh() {
        if (!isConfigured) return
        val completed = store.completed()
        _sizes.value = completed
        _downloaded.value = completed.keys
    }

    /** Byte yang masih harus diunduh; null bila tidak perlu atau tidak bisa dihitung. */
    suspend fun downloadBytes(downloadKey: String, pack: MountainPack, trailId: String?, geometry: ResolvedOfflineRegionGeometry): Long? {
        if (!isConfigured || downloadKey in downloaded.value || downloadKey in activeKeys()) return null
        return store.estimate(downloadKey, pack, trailId, geometry)?.transferBytes
    }

    /** Unduhan yang mengantre atau berjalan, dibaca langsung dari WorkManager (tidak menunggu [states] diperbarui). */
    suspend fun activeKeys(): Set<String> = work.getWorkInfosByTagFlow(OfflineMapWorker.TAG).first().filterNot { it.state.isFinished }.mapNotNull { it.downloadKey }.toSet()

    /** Hanya jalur [trailId]. Selesai setelah tercatat di WorkManager, jadi [activeKeys] sudah memuatnya. */
    suspend fun download(mountainId: String, trailId: String, wifiOnly: Boolean) {
        OfflineMapWorker.enqueue(context, mountainId, trailId, wifiOnly).await()
    }

    /** Membatalkan unduhan; ubin yang sudah masuk tetap di TileStore dan dilanjutkan saat unduh ulang. */
    fun cancel(downloadKey: String) {
        work.cancelUniqueWork(OfflineMapWorker.uniqueName(downloadKey))
    }

    suspend fun delete(downloadKey: String) {
        work.cancelUniqueWork(OfflineMapWorker.uniqueName(downloadKey)).await()
        if (!isConfigured) return
        store.remove(downloadKey)
        _downloaded.value -= downloadKey
        _sizes.value -= downloadKey
    }

    companion object {
        /** Utamakan trailId (region per jalur), jatuh ke mountainId. */
        fun downloadKeyFor(mountainId: String, trailId: String?) = trailId?.trim()?.takeIf { it.isNotEmpty() } ?: mountainId
    }
}

internal fun offlineSizeLabel(bytes: Long): String = if (bytes < MB) "< 1 MB" else "${bytes / MB} MB"

internal fun offlineProgressLabel(bytes: Long, totalBytes: Long): String = if (totalBytes > 0) "${bytes / MB} dari ${totalBytes / MB} MB" else "${bytes / MB} MB"

private const val MB = 1024L * 1024

private val WorkInfo.downloadKey: String? get() = tags.firstOrNull { it.startsWith(OfflineMapWorker.KEY_TAG) }?.removePrefix(OfflineMapWorker.KEY_TAG)

/** Unduhan yang selesai atau dibatalkan tidak punya status; hasilnya terlihat di [OfflinePackRepository.downloaded]. */
internal fun offlineStates(infos: List<WorkInfo>, online: Boolean, cellularOnly: Boolean): Map<String, OfflineDownloadState> = infos.mapNotNull { info ->
    val state = when (info.state) {
        WorkInfo.State.RUNNING -> OfflineDownloadState.Downloading(
            info.progress.getDouble(OfflineMapWorker.FRACTION, 0.0),
            info.progress.getLong(OfflineMapWorker.BYTES, 0),
            info.progress.getLong(OfflineMapWorker.TOTAL_BYTES, 0),
            info.progress.getString(OfflineMapWorker.MESSAGE) ?: PREPARING,
        )
        WorkInfo.State.ENQUEUED, WorkInfo.State.BLOCKED -> OfflineDownloadState.Downloading(0.0, 0, 0, waitingMessage(online, cellularOnly && OfflineMapWorker.WIFI_TAG in info.tags, info.runAttemptCount))
        WorkInfo.State.FAILED -> OfflineDownloadState.Failed(info.outputData.getString(OfflineMapWorker.MESSAGE) ?: "Unduhan peta gagal. Coba lagi.")
        WorkInfo.State.SUCCEEDED, WorkInfo.State.CANCELLED -> return@mapNotNull null
    }
    info.downloadKey?.let { it to state }
}.toMap()

private fun waitingMessage(online: Boolean, needsWifi: Boolean, attempts: Int) = when {
    needsWifi -> "Menunggu Wi-Fi…"
    !online -> "Menunggu koneksi internet…"
    attempts > 0 -> "Sambungan terputus, mencoba lagi…"
    else -> PREPARING
}

private const val PREPARING = "Menyiapkan unduhan…"
