package id.nama.hiqeo.feature.map.offline

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.TrafficStats
import android.os.Build
import android.os.Process
import android.os.StatFs
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.hilt.work.HiltWorker
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ProcessLifecycleOwner
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.ForegroundInfo
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.Operation
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import androidx.work.workDataOf
import dagger.assisted.Assisted
import dagger.assisted.AssistedInject
import id.nama.hiqeo.MainActivity
import id.nama.hiqeo.R
import id.nama.hiqeo.feature.map.data.MountainCatalogRepository
import id.nama.hiqeo.feature.map.offline.OfflinePackRepository.Companion.downloadKeyFor
import id.nama.hiqeo.feature.trails.data.GpxRepository
import id.nama.hiqeo.feature.trails.domain.GpxFormatException
import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch

/**
 * Mengunduh satu jalur: GPX lalu ubinnya. Berjalan sebagai foreground service tipe `dataSync` milik WorkManager, jadi
 * tetap berlanjut saat pengguna meninggalkan layar atau menutup aplikasi, dan dilanjutkan sendiri setelah internet
 * terputus atau prosesnya dimatikan sistem. TileStore menyimpan ubin yang sudah masuk, jadi mengulang tidak mulai dari nol.
 */
@HiltWorker
class OfflineMapWorker @AssistedInject constructor(
    @Assisted context: Context,
    @Assisted params: WorkerParameters,
    private val catalog: MountainCatalogRepository,
    private val gpx: GpxRepository,
    private val store: OfflineMapStore,
    private val packs: OfflinePackRepository,
) : CoroutineWorker(context, params) {
    private val notifications = context.getSystemService(NotificationManager::class.java)

    override suspend fun doWork(): Result {
        val mountainId = inputData.getString(MOUNTAIN_ID).orEmpty()
        val trailId = inputData.getString(TRAIL_ID).orEmpty()
        val pack = catalog.pack(mountainId)
        val trail = pack?.pack?.trailById(trailId) ?: return Result.failure(workDataOf(MESSAGE to "Jalur ini sudah tidak ada di katalog."))
        val key = downloadKeyFor(mountainId, trailId)
        val geometry = catalog.geometryFor(pack, trailId)
        val id = key.hashCode()
        var totalBytes = 0L
        fun notification(progress: OfflineProgress) = progressNotification(trail.name, pack.name, progress, totalBytes)

        ensureChannel()
        val first = OfflineProgress(0.0, 0, "Mengunduh data jalur…")
        val foreground = goForeground(id, notification(first))
        return try {
            coroutineScope {
                val latest = MutableStateFlow(first)
                val reporter = launch {
                    latest.collect {
                        setProgress(workDataOf(FRACTION to it.fraction, BYTES to it.bytes, TOTAL_BYTES to totalBytes, MESSAGE to it.message))
                        if (notificationsEnabled()) notifications.notify(id, notification(it))
                        delay(REPORT_INTERVAL_MS)
                    }
                }
                val watchdog = launch { failWhenStalled(latest) }
                val estimate = store.estimate(key, pack, trailId, geometry)
                totalBytes = estimate?.storageBytes ?: 0
                val needed = (estimate?.transferBytes ?: 0) + DISK_MARGIN_BYTES
                if (StatFs(applicationContext.filesDir.path).availableBytes < needed) throw OfflineMapException(DISK_FULL, retryable = false)
                gpx.load(trailId) // Tanpa GPX, peta offline tidak punya garis jalur dan pos.
                store.load(key, pack, trailId, geometry, totalBytes) { latest.value = it }
                watchdog.cancel()
                reporter.cancel()
            }
            packs.refresh()
            announce(id, "Peta ${trail.name} siap dipakai offline", pack.name)
            Result.success()
        } catch (e: OfflineMapException) {
            retryOrFail(e.retryable, e.message.orEmpty(), id, trail.name)
        } catch (_: IOException) {
            retryOrFail(true, "Data jalur belum bisa diunduh. Periksa internet lalu coba lagi.", id, trail.name)
        } catch (_: GpxFormatException) {
            retryOrFail(false, "Data jalur dari server rusak. Coba lagi nanti.", id, trail.name)
        } finally {
            // Notifikasi foreground dilepas WorkManager; tanpa foreground service harus dibersihkan sendiri.
            if (!foreground) notifications.cancel(id)
        }
    }

    /**
     * Mapbox bisa menunggu selamanya tanpa galat setelah sambungan putus sesaat, padahal internet sudah kembali. Kemajuan saja
     * tidak cukup sebagai tanda: satu paket ubin bisa 50 MB dan baru dilaporkan setelah utuh, jadi data yang masuk ikut dilihat.
     */
    private suspend fun failWhenStalled(latest: StateFlow<OfflineProgress>) {
        fun snapshot() = latest.value to TrafficStats.getUidRxBytes(Process.myUid())
        var before = snapshot()
        while (true) {
            delay(STALL_MS)
            val now = snapshot()
            if (now.first == before.first && now.second - before.second < STALL_BYTES) {
                throw OfflineMapException("Unduhan peta tidak bergerak. Periksa internet lalu coba lagi.", retryable = true)
            }
            before = now
        }
    }

    private fun retryOrFail(retryable: Boolean, message: String, id: Int, trailName: String): Result {
        if (retryable && runAttemptCount + 1 < MAX_ATTEMPTS) return Result.retry()
        announce(id, "Peta $trailName gagal diunduh", message)
        return Result.failure(workDataOf(MESSAGE to message))
    }

    /** False bila sistem menolak foreground service (dilanjutkan dari latar di Android 12+); unduhan tetap jalan sebagai pekerjaan biasa. */
    private suspend fun goForeground(id: Int, notification: Notification): Boolean = try {
        setForeground(
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) ForegroundInfo(id, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
            else ForegroundInfo(id, notification),
        )
        true
    } catch (_: IllegalStateException) {
        false
    }

    private fun notificationsEnabled() = NotificationManagerCompat.from(applicationContext).areNotificationsEnabled()

    private fun builder(title: String, text: String) = NotificationCompat.Builder(applicationContext, CHANNEL)
        .setSmallIcon(R.drawable.ic_stat_hiqeo)
        .setContentTitle(title)
        .setContentText(text)
        .setContentIntent(
            PendingIntent.getActivity(
                applicationContext, 0,
                Intent(applicationContext, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            ),
        )

    private fun progressNotification(trailName: String, mountainName: String, progress: OfflineProgress, totalBytes: Long): Notification =
        builder("Mengunduh peta $trailName", if (progress.bytes == 0L) mountainName else "$mountainName · ${offlineProgressLabel(progress.bytes, totalBytes)}")
            .setProgress(100, (progress.fraction * 100).toInt(), progress.bytes == 0L)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .addAction(0, "Batal", WorkManager.getInstance(applicationContext).createCancelPendingIntent(getId()))
            .build()

    /** Hasil akhir hanya diberitahukan saat aplikasi tidak terlihat; selain itu barisnya sudah tampil di Detail Gunung. */
    private fun announce(id: Int, title: String, text: String) {
        if (!notificationsEnabled() || ProcessLifecycleOwner.get().lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)) return
        notifications.notify(RESULT_TAG, id, builder(title, text).setAutoCancel(true).build())
    }

    private fun ensureChannel() = notifications.createNotificationChannel(
        NotificationChannel(CHANNEL, applicationContext.getString(R.string.offline_map_channel_name), NotificationManager.IMPORTANCE_LOW),
    )

    companion object {
        const val TAG = "offline_map"
        const val KEY_TAG = "offline_map_key:"
        const val WIFI_TAG = "offline_map_wifi"
        const val FRACTION = "fraction"
        const val BYTES = "bytes"
        const val TOTAL_BYTES = "total_bytes"
        const val MESSAGE = "message"
        const val MOUNTAIN_ID = "mountain_id"
        const val TRAIL_ID = "trail_id"
        const val MAX_ATTEMPTS = 10
        private const val CHANNEL = "offline_map"
        private const val RESULT_TAG = "offline_map_result"
        private const val REPORT_INTERVAL_MS = 500L
        private const val STALL_MS = 3 * 60_000L

        // Di atas lalu lintas latar aplikasi sendiri (kehadiran, chat) selama [STALL_MS].
        private const val STALL_BYTES = 64 * 1024L
        private const val MB = 1024L * 1024

        // Sisakan ruang untuk database TileStore dan sistem setelah unduhan selesai.
        private const val DISK_MARGIN_BYTES = 50L * MB

        fun uniqueName(downloadKey: String) = "$TAG:$downloadKey"

        /** KEEP: mengetuk dua kali tidak memulai ulang unduhan jalur yang sama. */
        fun enqueue(context: Context, mountainId: String, trailId: String, wifiOnly: Boolean): Operation {
            val key = downloadKeyFor(mountainId, trailId)
            val request = OneTimeWorkRequestBuilder<OfflineMapWorker>()
                .setInputData(workDataOf(MOUNTAIN_ID to mountainId, TRAIL_ID to trailId))
                .setConstraints(constraints(wifiOnly))
                .setBackoffCriteria(BackoffPolicy.LINEAR, 10, TimeUnit.SECONDS)
                .addTag(TAG)
                .addTag(KEY_TAG + key)
                .apply { if (wifiOnly) addTag(WIFI_TAG) }
                .build()
            return WorkManager.getInstance(context).enqueueUniqueWork(uniqueName(key), ExistingWorkPolicy.KEEP, request)
        }

        /** Wi-Fi diminta lewat jenis jaringan, bukan `UNMETERED`: hotspot dari HP lain adalah Wi-Fi berkuota dan tetap boleh dipakai. */
        private fun constraints(wifiOnly: Boolean): Constraints {
            val builder = Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED)
            if (wifiOnly && Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val wifi = NetworkRequest.Builder()
                    .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                    .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
                    .build()
                builder.setRequiredNetworkRequest(wifi, NetworkType.CONNECTED)
            }
            return builder.build()
        }
    }
}
