package id.nama.hiqeo.feature.safety.data

import android.content.Context
import androidx.hilt.work.HiltWorker
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import dagger.assisted.Assisted
import dagger.assisted.AssistedInject
import id.nama.hiqeo.feature.tracking.sync.FlushResult
import java.util.concurrent.TimeUnit

/**
 * Pengganti timer backoff `SosOfflineQueueService` Flutter. Backoff WorkManager minimal 10 detik dan tidak bisa dibatasi
 * 300 detik, jadi jeda `5·2^n + jitter` dihitung sendiri: setelah gagal, worker menjadwalkan dirinya lagi lewat
 * `setInitialDelay` (APPEND_OR_REPLACE, jalan setelah worker ini selesai) lalu selesai sukses.
 */
@HiltWorker
class SosSyncWorker @AssistedInject constructor(
    @Assisted context: Context,
    @Assisted params: WorkerParameters,
    private val syncer: SosSyncer,
) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        if (syncer.flush() == FlushResult.Retry) enqueue(applicationContext, syncer.retryDelaySeconds(), ExistingWorkPolicy.APPEND_OR_REPLACE)
        return Result.success()
    }

    companion object {
        private const val UNIQUE_NAME = "sos_sync"

        /** SOS baru/batal: REPLACE (jalan segera saat ada jaringan). Saat aplikasi dibuka: KEEP. */
        fun enqueue(context: Context, delaySeconds: Long = 0, policy: ExistingWorkPolicy = ExistingWorkPolicy.REPLACE) {
            val request = OneTimeWorkRequestBuilder<SosSyncWorker>()
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                .setInitialDelay(delaySeconds, TimeUnit.SECONDS)
                .build()
            WorkManager.getInstance(context).enqueueUniqueWork(UNIQUE_NAME, policy, request)
        }
    }
}
